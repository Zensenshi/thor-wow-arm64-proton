#!/usr/bin/env python3
"""ThorSplit viewer: takes the game's tall picture once and shows its top part on the top
screen and its bottom part on the bottom screen. Keys, clicks and taps each screen receives are
passed on to the game at the matching spot of the tall picture (one input in = the same input out).

  viewer.py --serial N --game-display :3 --tall-w 960 --tall-h 1376 --top-h 540 [--bottom-wayland NAME]
  The top screen shows the picture's top-left TOP_W x TOP_H; the bottom screen shows the box
  --bottom-x/-y/-w/-h (default: everything below the top part; or beside it, see split).

Top screen: an X11 video window on $DISPLAY (Steam's game display); its keys and clicks are
passed on. Bottom screen: a fullscreen GTK window on --bottom-wayland (Armada's bottom-screen
desktop); its taps, drags and keys are passed on. Touches reach that window only while it is
showing, so a keyboard or menu opened over it keeps its own taps.
"""
import argparse
import ctypes
import os
import sys
import threading
import time

import gi
gi.require_version("Gst", "1.0")
gi.require_version("GstVideo", "1.0")
from gi.repository import GLib, Gst, GstVideo  # noqa: E402

LOG = None
BOTTOM_FPS = 20


def log(msg):
    if LOG:
        LOG.write(f"{time.strftime('%H:%M:%S')} {msg}\n")
        LOG.flush()


class GameInput:
    """Replays input into the game's X display through XTEST."""

    def __init__(self, display):
        self.X = ctypes.CDLL("libX11.so.6")
        self.T = ctypes.CDLL("libXtst.so.6")
        self.X.XInitThreads()
        self.X.XOpenDisplay.restype = ctypes.c_void_p
        self.X.XStringToKeysym.restype = ctypes.c_ulong
        self.X.XStringToKeysym.argtypes = [ctypes.c_char_p]
        self.X.XKeysymToKeycode.restype = ctypes.c_ubyte
        self.X.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
        dpy = self.X.XOpenDisplay(display.encode())
        if not dpy:
            raise SystemExit(f"cannot open game display {display}")
        self.d = ctypes.c_void_p(dpy)
        self.lock = threading.Lock()
        X = self.X
        X.XDefaultRootWindow.restype = ctypes.c_ulong
        X.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
        X.XInternAtom.restype = ctypes.c_ulong
        X.XInternAtom.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int]
        X.XGetWindowProperty.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
            ctypes.c_long, ctypes.c_long, ctypes.c_int, ctypes.c_ulong,
            ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_ulong), ctypes.POINTER(ctypes.c_ulong),
            ctypes.POINTER(ctypes.c_void_p)]
        X.XGetGeometry.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_ulong)] + \
            [ctypes.POINTER(ctypes.c_int)] * 2 + [ctypes.POINTER(ctypes.c_uint)] * 4
        X.XTranslateCoordinates.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_ulong,
            ctypes.c_int, ctypes.c_int, ctypes.POINTER(ctypes.c_int),
            ctypes.POINTER(ctypes.c_int), ctypes.POINTER(ctypes.c_ulong)]
        X.XFree.argtypes = [ctypes.c_void_p]
        X.XFetchName.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(ctypes.c_void_p)]
        X.XMoveResizeWindow.argtypes = [ctypes.c_void_p, ctypes.c_ulong, ctypes.c_int, ctypes.c_int,
                                        ctypes.c_uint, ctypes.c_uint]
        self.root = X.XDefaultRootWindow(self.d)
        self.focus_atom = X.XInternAtom(self.d, b"GAMESCOPE_FOCUSED_WINDOW", 0)
        self.fit, self.fit_time = None, 0.0
        self.resized = {}   # Battle.net window -> (times resized lately, when last)
        self.seen = {}      # Battle.net window -> when it was first seen

    # gamescope shows its focused window scaled to fit the picture and centred, wherever the
    # window really is (Battle.net's is 1580x640 at 0,0, shown 1333x540 in the middle). Pointer
    # positions sent here pass through gamescope, which counts them from that window's own corner
    # and adds the window's place itself: adding it here too put every tap on Battle.net's login
    # window (412x540 at 609,0) on its right edge. A window that fills the picture (the game) is 1:1.
    def _geometry(self, w):
        X, c = self.X, ctypes
        r, x, y = c.c_ulong(), c.c_int(), c.c_int()
        W, H, b, d = c.c_uint(), c.c_uint(), c.c_uint(), c.c_uint()
        if not X.XGetGeometry(self.d, w, c.byref(r), c.byref(x), c.byref(y), c.byref(W),
                              c.byref(H), c.byref(b), c.byref(d)):
            return None
        rx, ry, child = c.c_int(), c.c_int(), c.c_ulong()
        X.XTranslateCoordinates(self.d, w, self.root, 0, 0, c.byref(rx), c.byref(ry), c.byref(child))
        return rx.value, ry.value, W.value, H.value

    def _focused(self):
        """gamescope's focused window, or None. Call with the lock held."""
        c = ctypes
        t, f, n, rest, p = c.c_ulong(), c.c_int(), c.c_ulong(), c.c_ulong(), c.c_void_p()
        self.X.XGetWindowProperty(self.d, self.root, self.focus_atom, 0, 1, 0, 0, c.byref(t),
                                  c.byref(f), c.byref(n), c.byref(rest), c.byref(p))
        if not p.value:
            return None
        win = c.cast(p, c.POINTER(c.c_ulong))[0] if n.value else None
        self.X.XFree(p)
        return win

    def _fit(self):
        """(window x, y, w, h, shown x, y, scale) of gamescope's focused window; cached 0.5 s.
        Call with the lock held."""
        now = time.monotonic()
        if now - self.fit_time < 0.5:
            return self.fit
        self.fit_time, self.fit = now, None
        try:
            win = self._focused()
            if not win:
                return None
            g, rg = self._geometry(win), self._geometry(self.root)
            if not g or not rg or g[2] <= 0 or g[3] <= 0:
                return None
            wx, wy, ww, wh = g
            W, H = rg[2], rg[3]
            s = min(W / ww, H / wh)
            self.fit = (wx, wy, ww, wh, (W - ww * s) / 2, (H - wh * s) / 2, s)
        except Exception as e:
            log(f"input: focused window not readable ({e!r})")
        return self.fit

    def _to_window(self, x, y):
        """Picture coordinates (as shown) -> coordinates inside gamescope's focused window."""
        fit = self._fit()
        if not fit:
            return int(x), int(y)
        _, _, _, _, sx, sy, s = fit
        return int((x - sx) / s), int((y - sy) / s)

    def fit_launcher(self, aspect):
        """Battle.net's main window -> the top screen's shape. It sizes itself to the picture's
        width (1580x640), which leaves bars above and below on the top screen; at 1280x720 it
        fills it. Only the main window (named "Battle.net" and wide; not the login box or the
        settings). Not while it is still loading (its first LAUNCHER_SETTLE seconds): resized
        then, it can stay blank. At most twice in a row: a window that resizes itself straight
        back keeps its size, but it is tried again once it has been left alone for 30 s."""
        c = ctypes
        with self.lock:
            try:
                win = self._focused()
                if not win:
                    return
                now = time.monotonic()
                tries, last = self.resized.get(win, (0, 0.0))
                if now - last > 30:
                    tries = 0
                if tries >= 2:
                    return
                name = c.c_void_p()
                self.X.XFetchName(self.d, win, c.byref(name))
                title = c.string_at(name.value) if name.value else b""
                if name.value:
                    self.X.XFree(name)
                g = self._geometry(win)
                if title != b"Battle.net" or not g or g[2] < 1000 or g[3] <= 0:
                    return
                if now - self.seen.setdefault(win, now) < LAUNCHER_SETTLE:
                    return
                h = 720
                w = int(round(h * aspect / 2)) * 2
                if abs(g[2] / g[3] - aspect) < 0.02:
                    return
                self.resized[win] = (tries + 1, now)
                self.X.XMoveResizeWindow(self.d, win, g[0], g[1], w, h)
                self.X.XFlush(self.d)
                self.fit_time = 0.0          # measure the window again
                log(f"launcher: Battle.net window {g[2]}x{g[3]} -> {w}x{h} (top screen shape)")
            except Exception as e:
                log(f"launcher: window not resized ({e!r})")

    def shown_rect(self):
        """Where the focused window is shown in the picture: (x, y, w, h), even numbers."""
        with self.lock:
            fit = self._fit()
        if not fit:
            return None
        _, _, ww, wh, sx, sy, s = fit
        even = lambda v: int(v) // 2 * 2
        return even(sx), even(sy), even(ww * s), even(wh * s)

    def move(self, x, y):
        with self.lock:
            x, y = self._to_window(x, y)
            self.T.XTestFakeMotionEvent(self.d, -1, int(x), int(y), 0)
            self.X.XFlush(self.d)

    def button(self, button, down, x=None, y=None):
        with self.lock:
            if x is not None:
                x, y = self._to_window(x, y)
                self.T.XTestFakeMotionEvent(self.d, -1, int(x), int(y), 0)
            self.T.XTestFakeButtonEvent(self.d, int(button), 1 if down else 0, 0)
            self.X.XFlush(self.d)

    def key(self, name, down):
        with self.lock:
            sym = self.X.XStringToKeysym(name.encode())
            if not sym and len(name) == 1:
                sym = ord(name)
            code = self.X.XKeysymToKeycode(self.d, sym) if sym else 0
            if not code:
                log("a key with no match on the game's keyboard was skipped")
                return
            self.T.XTestFakeKeyEvent(self.d, code, 1 if down else 0, 0)
            self.X.XFlush(self.d)


# A key that shows / hides the on-screen keyboard instead of reaching the game (a controller
# button can be mapped to it in Steam's controller settings).
TOGGLE_KEYS = {"Scroll_Lock"}
LAUNCHER_SETTLE = 12   # seconds Battle.net's main window is left alone after it appears


LONG_PRESS_MS = 500   # top screen: holding still this long is a right-click
TOP_SLOP = 6          # top screen: pixels (of the picture) a touch may wander and still be a tap


def top_probe(game, offset, on_toggle=None, on_buzz=None):
    """Keys and clicks the top video window receives -> the game. offset = [x, y] of the part
    of the picture the top screen shows (changed by Layout). Steam turns touches on the top
    screen into one mouse pointer, so a right-click there is a long press: hold still for
    LONG_PRESS_MS (a short buzz says it happened). For that, the left press is sent once the
    finger moves or lifts (a tap = one left-click when it lifts)."""
    N = GstVideo.NavigationEventType
    nav = GstVideo.Navigation
    lock = threading.Lock()
    st = {"down": False, "start": (0, 0), "pressed": False, "right": False, "timer": None, "gen": 0}

    def at(x, y):
        return x + offset[0], y + offset[1]

    def long_press(gen):
        with lock:
            if gen != st["gen"] or not st["down"] or st["pressed"] or st["right"]:
                return False
            st["right"], st["timer"] = True, None
            x, y = at(*st["start"])
        game.button(3, True, x, y)
        game.button(3, False, x, y)
        buzz = on_buzz and on_buzz[0]
        if buzz:
            buzz()
        return False

    def stop_timer():
        if st["timer"]:
            GLib.source_remove(st["timer"])
            st["timer"] = None

    def left_down(x, y):
        with lock:
            stop_timer()
            st["gen"] += 1
            st.update(down=True, start=(x, y), pressed=False, right=False)
            st["timer"] = GLib.timeout_add(LONG_PRESS_MS, long_press, st["gen"])
        game.move(*at(x, y))

    def left_move(x, y):
        with lock:
            press = (st["down"] and not st["pressed"] and not st["right"]
                     and abs(x - st["start"][0]) + abs(y - st["start"][1]) > TOP_SLOP)
            if press:
                stop_timer()
                st["pressed"] = True
            follow = not st["right"] or not st["down"]
            start = st["start"]
        if press:
            game.button(1, True, *at(*start))   # a drag: press where it started, then follow
        if follow:
            game.move(*at(x, y))

    def left_up(x, y):
        with lock:
            stop_timer()
            down, pressed, right, start = st["down"], st["pressed"], st["right"], st["start"]
            st["down"] = False
        if not down or right:
            return                               # the right-click was this touch's one click
        if pressed:
            game.button(1, False, *at(x, y))
        else:                                    # a tap: one left-click where it touched down
            game.button(1, True, *at(*start))
            game.button(1, False, *at(*start))

    def on_event(pad, info):
        ev = info.get_event()
        if ev.type != Gst.EventType.NAVIGATION:
            return Gst.PadProbeReturn.OK
        t = nav.event_get_type(ev)
        try:
            if t in (N.KEY_PRESS, N.KEY_RELEASE):
                ok, k = nav.event_parse_key_event(ev)
                if ok and k in TOGGLE_KEYS:
                    if t == N.KEY_PRESS and on_toggle:
                        GLib.idle_add(on_toggle)
                    return Gst.PadProbeReturn.DROP
                if ok:
                    game.key(k, t == N.KEY_PRESS)   # never logged: it could be a password
                    return Gst.PadProbeReturn.DROP
            elif t == N.MOUSE_MOVE:
                ok, x, y = nav.event_parse_mouse_move_event(ev)
                if ok:
                    left_move(x, y)
                return Gst.PadProbeReturn.DROP
            elif t in (N.MOUSE_BUTTON_PRESS, N.MOUSE_BUTTON_RELEASE):
                ok, b, x, y = nav.event_parse_mouse_button_event(ev)
                if ok and b == 1:
                    (left_down if t == N.MOUSE_BUTTON_PRESS else left_up)(x, y)
                elif ok:
                    game.button(b, t == N.MOUSE_BUTTON_PRESS, x + offset[0], y + offset[1])
            elif t == N.MOUSE_SCROLL:
                ok, x, y, dx, dy = nav.event_parse_mouse_scroll_event(ev)
                if ok and dy:
                    b = 4 if dy > 0 else 5
                    game.button(b, True, x + offset[0], y + offset[1])
                    game.button(b, False)
        except Exception as e:  # one bad event must not stop the picture
            log(f"top: input error {e!r}")
        return Gst.PadProbeReturn.DROP

    return on_event


def make_pixel_view(Gtk, Gdk):
    """A widget that draws a picture as large as fits. At (nearly) whole-number enlargements it
    doubles pixels exactly (sharp text); otherwise it smooths."""
    gi.require_version("Gsk", "4.0")
    gi.require_version("Graphene", "1.0")
    from gi.repository import Graphene, Gsk

    class PixelView(Gtk.Widget):
        def __init__(self):
            super().__init__()
            self.tex = None
            self.blank = False   # draw black instead of the picture

        def set_blank(self, blank):
            if blank != self.blank:
                self.blank = blank
                self.queue_draw()

        def set_texture(self, tex):
            self.tex = tex
            self.queue_draw()

        def placement(self, tw, th):
            """(x, y, scale, sharp) for a tw x th picture in this widget, in widget units."""
            ww, wh = self.get_width(), self.get_height()
            if ww <= 0 or wh <= 0 or tw <= 0 or th <= 0:
                return None
            ds = 1.0
            native = self.get_native()
            if native and native.get_surface():
                ds = native.get_surface().get_scale() or 1.0
            s = min(ww / tw, wh / th)
            sharp = False
            dev = s * ds                       # enlargement in real screen pixels
            if dev >= 1 and abs(dev - round(dev)) < 0.2:
                s, sharp = round(dev) / ds, True
            return (ww - tw * s) / 2, (wh - th * s) / 2, s, sharp

        def do_snapshot(self, snap):
            ww, wh = self.get_width(), self.get_height()
            black = Gdk.RGBA()
            black.parse("black")
            snap.append_color(black, Graphene.Rect().init(0, 0, ww, wh))
            if not self.tex or self.blank:
                return
            tw, th = self.tex.get_width(), self.tex.get_height()
            place = self.placement(tw, th)
            if not place:
                return
            x, y, s, sharp = place
            filt = Gsk.ScalingFilter.NEAREST if sharp else Gsk.ScalingFilter.LINEAR
            snap.append_scaled_texture(self.tex, filt, Graphene.Rect().init(x, y, tw * s, th * s))

    return PixelView


HAPTICS_ENABLED = True


class Haptics:
    """A short buzz through the controller's motor, the way JarnGrip does it: the effect goes to
    InputPlumber's virtual "X-Box 360 pad", which passes it on to the controller (the same buzz as
    Steam's keyboard). The separate "qcom-hv-haptics" motor is never used: once it has buzzed it
    stays powered (about 1.6 W, and a hot spot on the back) until closed.
    Every buzz is started and also stopped explicitly: InputPlumber does not end one by itself."""
    EV_FF, FF_RUMBLE = 0x15, 0x50
    EVIOCGRAB = 0x40044590
    LENGTH_MS = 40

    def __init__(self, strength=0.8):
        import fcntl
        import struct
        self.struct, self.fd, self.id = struct, None, None
        try:
            dev = None
            for e in sorted(os.listdir("/sys/class/input")):
                if not e.startswith("event"):
                    continue
                with open(f"/sys/class/input/{e}/device/name") as f:
                    name = f.read().strip()
                if "x-box 360 pad" in name.lower():
                    dev = f"/dev/input/{e}"
                    break
            if not dev:
                log("haptics: no controller gamepad found; no buzz")
                return
            fd = os.open(dev, os.O_RDWR | os.O_NONBLOCK)
            # A device another program has grabbed takes the effect but never plays it.
            try:
                fcntl.ioctl(fd, self.EVIOCGRAB, 1)
                fcntl.ioctl(fd, self.EVIOCGRAB, 0)
            except OSError:
                os.close(fd)
                log(f"haptics: {dev} is held by another program; no buzz")
                return
            # struct ff_effect: type, id (-1 = new), direction, trigger, replay {length, delay};
            # then the union (pointer-aligned, 32 bytes): rumble = strong, weak magnitude
            effect = bytearray(struct.pack("@HhHHHHH", self.FF_RUMBLE, -1, 0, 0, 0,
                                           self.LENGTH_MS, 0))
            effect += bytes(struct.calcsize("@HhHHHHH0P") - len(effect)) + bytes(32)
            level = int(max(0.05, min(1.0, strength)) * 0xFFFF)
            struct.pack_into("@HH", effect, struct.calcsize("@HhHHHHH0P"), level, level)
            ioc = (1 << 30) | (len(effect) << 16) | (ord("E") << 8) | 0x80   # EVIOCSFF
            fcntl.ioctl(fd, ioc, effect, True)
            self.fd, self.id = fd, struct.unpack_from("@h", effect, 2)[0]
            log(f"haptics: ready on {dev} ({name})")
        except Exception as e:
            log(f"haptics: not available ({e})")

    def _send(self, value):
        if self.fd is None:
            return False
        try:
            os.write(self.fd, self.struct.pack("@qqHHi", 0, 0, self.EV_FF, self.id, value))
        except OSError as e:
            log(f"haptics: lost ({e})")
            try:
                os.close(self.fd)
            except OSError:
                pass
            self.fd = None
        return False

    def buzz(self):
        if self.fd is not None:
            self._send(1)
            GLib.timeout_add(self.LENGTH_MS, self._send, 0)   # and stop it

    def close(self):
        """Stop any buzz and let go of the motor (when the viewer ends)."""
        if self.fd is not None:
            self._send(0)
            try:
                os.close(self.fd)
            except OSError:
                pass
            self.fd = None


# On-screen keyboard, phone style: a letters page and a numbers/symbols page. Each row is 20
# half-key columns wide. A key is (label, action, width in half-keys); actions:
#   ("char", c)  type that character      ("key", name)  press that key
#   ("shift",)   capital for the next letter   ("page", name)  switch page   ("hide",)
#   None         empty space
_SYM = {"`": "grave", "-": "minus", "=": "equal", "[": "bracketleft", "]": "bracketright",
        "\\": "backslash", ";": "semicolon", "'": "apostrophe", ",": "comma", ".": "period",
        "/": "slash", " ": "space"}
_SHIFT_OF = dict(zip("~!@#$%^&*()_+{}|:\"<>?", "`1234567890-=[]\\;',./"))


def char_key(c):
    """X key name for character c on a US keyboard, and whether it needs Shift."""
    if c.isalpha():
        return c.lower(), c.isupper()
    if c in _SHIFT_OF:
        base = _SHIFT_OF[c]
        return _SYM.get(base, base), True
    return _SYM.get(c, c), False


def _chars(text):
    return [(c, ("char", c), 2) for c in text]


_BOTTOM_ROW = [(",", ("char", ","), 2), ("space", ("char", " "), 8), (".", ("char", "."), 2),
               ("Enter", ("key", "Return"), 3), ("⌄", ("hide",), 2)]
_TOP_ROW = [("Esc", ("key", "Escape"), 3), ("", None, 14), ("/", ("char", "/"), 3)]
KEY_PAGES = {
    "abc": [
        _TOP_ROW,
        _chars("qwertyuiop"),
        [("", None, 1)] + _chars("asdfghjkl") + [("", None, 1)],
        [("⇧", ("shift",), 3)] + _chars("zxcvbnm") + [("⌫", ("key", "BackSpace"), 3)],
        [("123", ("page", "sym"), 3)] + _BOTTOM_ROW,
    ],
    "sym": [
        _TOP_ROW,
        _chars("1234567890"),
        _chars("-/:;()$&@\""),
        _chars("?!'#%*+=_") + [("⌫", ("key", "BackSpace"), 2)],
        [("abc", ("page", "abc"), 3)] + _BOTTOM_ROW,
    ],
}

KEYBOARD_CSS = b"""
.tskb { background: rgba(0, 0, 0, 0.6); padding: 4px; }
.tskb button { background: rgba(70, 70, 82, 0.85); color: white; font-size: 28px;
               font-weight: bold; min-height: 64px; min-width: 0; padding: 0; margin: 3px;
               border-radius: 8px; border: none; box-shadow: none; }
.tskb button:active { background: rgba(140, 140, 160, 0.95); }
.tskb button.armed { background: rgba(70, 130, 220, 0.95); }
.tsbubble { background: rgba(235, 235, 245, 0.97); color: black; font-size: 46px;
             font-weight: bold; border-radius: 12px; }
.tstoggle { background: rgba(0, 0, 0, 0.45); color: white; border-radius: 10px;
            min-width: 52px; min-height: 52px; padding: 0; margin: 4px; border: none; }
"""


class Keyboard:
    """Phone-style keyboard; each tap types one key into the game."""

    def __init__(self, Gtk, game, on_hide, on_down=None, on_up=None):
        self.Gtk, self.game, self.on_hide = Gtk, game, on_hide
        self.on_down, self.on_up = on_down, on_up
        self.shift = False
        self.page = None
        self.letter_buttons = []
        self.shift_button = None
        self.widget = Gtk.Box()
        self.widget.add_css_class("tskb")
        self.grid = None
        self.show_page("abc")

    def show_page(self, name):
        Gtk = self.Gtk
        if self.grid:
            self.widget.remove(self.grid)
        self.page, self.shift = name, False
        self.letter_buttons, self.shift_button = [], None
        grid = Gtk.Grid(column_homogeneous=True, row_homogeneous=True, hexpand=True)
        for r, row in enumerate(KEY_PAGES[name]):
            col = 0
            for label, action, width in row:
                if action is not None:
                    b = Gtk.Button(label=label)
                    b.set_can_focus(False)
                    b.set_focus_on_click(False)
                    b.connect("clicked", lambda _b, a=action: self.press(a))
                    b.connect("state-flags-changed", self.on_state)
                    if action[0] == "char" and label.isalpha():
                        self.letter_buttons.append(b)
                    if action[0] == "shift":
                        self.shift_button = b
                    grid.attach(b, col, r, width, 1)
                col += width
        self.grid = grid
        self.widget.append(grid)
        return False

    def on_state(self, b, old):
        """Finger down on a key / lifted (the key's "active" state)."""
        active = self.Gtk.StateFlags.ACTIVE
        now = bool(b.get_state_flags() & active)
        if now == bool(old & active):
            return
        if now and self.on_down:
            self.on_down(b)
        elif not now and self.on_up:
            self.on_up(b)

    def press(self, action):
        kind = action[0]
        if kind == "hide":
            self.on_hide()
        elif kind == "page":
            self.show_page(action[1])
        elif kind == "shift":
            self.set_shift(not self.shift)
        elif kind == "key":
            self.tap(action[1], False)
        elif kind == "char":
            c = action[1]
            if self.shift and c.isalpha():
                c = c.upper()
            name, shifted = char_key(c)
            self.tap(name, shifted)
            if self.shift:
                self.set_shift(False)

    def tap(self, name, shifted):
        if shifted:
            self.game.key("Shift_L", True)
        self.game.key(name, True)
        self.game.key(name, False)
        if shifted:
            self.game.key("Shift_L", False)

    def set_shift(self, on):
        self.shift = on
        if self.shift_button:
            if on:
                self.shift_button.add_css_class("armed")
            else:
                self.shift_button.remove_css_class("armed")
        for b in self.letter_buttons:
            t = b.get_label()
            b.set_label(t.upper() if on else t.lower())


class BottomWindow:
    """Fullscreen GTK window on the bottom screen showing the bottom part of the picture."""

    def __init__(self, game, Gtk, Gdk, box, on_marker):
        self.Gtk, self.Gdk = Gtk, Gdk
        self.game, self.on_marker = game, on_marker
        self.set_box(box)
        self.pending = None
        self.pending_lock = threading.Lock()
        self.drag_start = None     # where the finger touched down (window coordinates)
        self.pressed = False       # the left button was sent down for this touch
        self.right_done = False    # this touch became a right-click

        self.win = Gtk.Window(title="ThorSplit bottom screen")
        self.win.set_decorated(False)
        self.pic = make_pixel_view(Gtk, Gdk)()
        self.pic.set_hexpand(True)
        self.pic.set_vexpand(True)

        css = Gtk.CssProvider()
        css.load_from_data(KEYBOARD_CSS, len(KEYBOARD_CSS))
        Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css,
                                                  Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        overlay = Gtk.Overlay()
        overlay.set_child(self.pic)
        self.haptics = Haptics() if HAPTICS_ENABLED else None
        self.overlay = overlay
        self.bubble = Gtk.Label()
        self.bubble.add_css_class("tsbubble")
        self.bubble.set_halign(Gtk.Align.START)
        self.bubble.set_valign(Gtk.Align.START)
        self.bubble.set_can_target(False)        # never takes a touch itself
        self.bubble.set_visible(False)
        self.bubble_hide = None
        self.kb = Keyboard(Gtk, game, self.toggle_keyboard, self.key_down, self.key_up)
        self.kb.widget.set_valign(Gtk.Align.END)
        self.kb.widget.set_halign(Gtk.Align.FILL)
        self.kb.widget.set_visible(False)
        overlay.add_overlay(self.kb.widget)
        # The keyboard button: bottom-right corner.
        theme = Gtk.IconTheme.get_for_display(Gdk.Display.get_default())
        if theme.has_icon("input-keyboard-symbolic"):
            self.kb_button = Gtk.Button.new_from_icon_name("input-keyboard-symbolic")
        else:
            self.kb_button = Gtk.Button(label="⌨")
        self.kb_button.add_css_class("tstoggle")
        self.kb_button.set_can_focus(False)
        self.kb_button.set_valign(Gtk.Align.END)
        self.kb_button.set_halign(Gtk.Align.END)
        self.kb_button.connect("clicked", lambda *_: self.toggle_keyboard())
        overlay.add_overlay(self.kb_button)
        overlay.add_overlay(self.bubble)
        self.win.set_child(overlay)

        # A tap = press + release at that spot; a drag = press, moves, release; holding still for
        # LONG_PRESS_MS = a right-click there (like the top screen). The press is sent once the
        # finger moves or lifts, so a long press gets no left-click first.
        self.hold = None           # the long-press timer
        drag = Gtk.GestureDrag()
        drag.set_touch_only(False)
        drag.connect("drag-begin", lambda g, x, y: self.on_begin(x, y))
        drag.connect("drag-update", lambda g, dx, dy: self.on_update(dx, dy))
        drag.connect("drag-end", lambda g, dx, dy: self.on_end(dx, dy))
        self.pic.add_controller(drag)

        keys = Gtk.EventControllerKey()
        keys.connect("key-pressed", lambda c, kv, code, st: self.on_key(kv, True))
        keys.connect("key-released", lambda c, kv, code, st: self.on_key(kv, False))
        self.win.add_controller(keys)

        self.win.fullscreen()
        self.win.present()

    # --- picture -------------------------------------------------------------------------
    def on_sample(self, sink):
        sample = sink.emit("pull-sample")   # already thinned to BOTTOM_FPS (see main)
        buf = sample.get_buffer()
        s = sample.get_caps().get_structure(0)
        w, h = s.get_value("width"), s.get_value("height")
        data = buf.extract_dup(0, buf.get_size())
        self.on_marker(has_marker(data, w, h))
        with self.pending_lock:
            first = self.pending is None
            self.pending = (w, h, data)
        if first:
            GLib.idle_add(self.show_frame)
        return Gst.FlowReturn.OK

    def show_frame(self):
        with self.pending_lock:
            item, self.pending = self.pending, None
        if item and not self.pic.blank:   # (nothing to show while the screen is dark)
            w, h, data = item
            tex = self.Gdk.MemoryTexture.new(w, h, self.Gdk.MemoryFormat.B8G8R8A8,
                                             GLib.Bytes.new(data), w * 4)
            self.pic.set_texture(tex)
        return False

    # --- input ---------------------------------------------------------------------------
    def set_box(self, box):
        """Which part of the game's picture this screen shows (x, y, width, height)."""
        self.x_offset, self.y_offset, self.vw, self.vh = box
        return False

    def set_blank(self, blank):
        """Dark screen that ignores taps on the picture (the keyboard button stays)."""
        self.pic.set_blank(blank)
        if blank:
            self.stop_hold()
        if blank and self.drag_start:      # a drag started before: let go of the button
            self.drag_start = None
            if self.pressed:
                self.game.button(1, False)
            self.pressed = False
        return False

    def to_game(self, x, y):
        """Window coordinates -> game picture coordinates (where the picture is drawn)."""
        place = self.pic.placement(self.vw, self.vh)
        if not place:
            return None
        ox, oy, s, _ = place
        gx, gy = (x - ox) / s, (y - oy) / s
        gx = min(max(gx, 0), self.vw - 1)
        gy = min(max(gy, 0), self.vh - 1)
        return gx + self.x_offset, gy + self.y_offset

    DRAG_SLOP = 6   # pixels the finger may wander before a touch counts as a drag

    def on_begin(self, x, y):
        if self.pic.blank:
            return
        p = self.to_game(x, y)
        if p:
            self.drag_start = (x, y)
            self.pressed = self.right_done = False
            self.game.move(*p)             # (the pointer goes there; the press comes later)
            self.stop_hold()
            self.hold = GLib.timeout_add(LONG_PRESS_MS, self.on_hold)

    def on_update(self, dx, dy):
        if not self.drag_start or self.right_done:
            return
        if not self.pressed:
            if abs(dx) + abs(dy) <= self.DRAG_SLOP:
                return
            p0 = self.to_game(*self.drag_start)
            if not p0:
                return
            self.stop_hold()
            self.game.button(1, True, *p0)  # a drag: press where it started, then follow
            self.pressed = True
        p = self.to_game(self.drag_start[0] + dx, self.drag_start[1] + dy)
        if p:
            self.game.move(*p)

    def on_end(self, dx, dy):
        if not self.drag_start:
            return
        self.stop_hold()
        p = self.to_game(self.drag_start[0] + dx, self.drag_start[1] + dy)
        start = self.drag_start
        self.drag_start = None
        if self.right_done:
            return                          # the right-click was this touch's one click
        if self.pressed:
            self.game.button(1, False, *(p or (None, None)))
        else:                               # a tap: one left-click where it touched down
            p0 = self.to_game(*start)
            if p0:
                self.game.button(1, True, *p0)
                self.game.button(1, False, *p0)
        self.pressed = False

    def stop_hold(self):
        if self.hold:
            GLib.source_remove(self.hold)
            self.hold = None

    def on_hold(self):
        """Held still long enough: one right-click where the finger is (and nothing else)."""
        self.hold = None
        if self.drag_start and not self.pressed and not self.right_done and not self.pic.blank:
            p0 = self.to_game(*self.drag_start)
            if p0:
                self.right_done = True
                self.game.button(3, True, *p0)
                self.game.button(3, False, *p0)
                if self.haptics:
                    self.haptics.buzz()
        return False

    def key_down(self, b):
        """Buzz, and show the key larger just above the finger (letters, digits, symbols)."""
        if self.haptics:
            self.haptics.buzz()
        label = b.get_label() or ""
        if len(label) != 1:
            return
        ok, r = b.compute_bounds(self.overlay)
        if not ok:
            return
        kx, ky, kw, kh = r.get_x(), r.get_y(), r.get_width(), r.get_height()
        w, h = max(kw * 1.5, 70), kh * 1.5
        x = min(max(kx + kw / 2 - w / 2, 0), self.overlay.get_width() - w)
        y = max(ky - h + kh * 0.2, 0)
        if self.bubble_hide:
            GLib.source_remove(self.bubble_hide)
            self.bubble_hide = None
        self.bubble.set_label(label)
        self.bubble.set_size_request(int(w), int(h))
        self.bubble.set_margin_start(int(x))
        self.bubble.set_margin_top(int(y))
        self.bubble.set_visible(True)

    def key_up(self, b):
        def hide():
            self.bubble.set_visible(False)
            self.bubble_hide = None
            return False
        if self.bubble.get_visible() and not self.bubble_hide:
            self.bubble_hide = GLib.timeout_add(70, hide)

    def toggle_keyboard(self):
        show = not self.kb.widget.get_visible()
        self.kb.widget.set_visible(show)
        self.kb_button.set_visible(not show)
        log("keyboard " + ("shown" if show else "hidden"))
        return False

    def on_key(self, keyval, down):
        name = self.Gdk.keyval_name(keyval)
        if name in TOGGLE_KEYS:
            if down:
                self.toggle_keyboard()
            return True
        if name:
            self.game.key(name, down)
        return True


def has_marker(data, w, h):
    """True if the ThorSplit addon's mark is in the picture's bottom-right corner: a magenta
    square, then a green one, 4 pixels each. That mark is all the viewer looks for; it says
    only whether the addon has laid the UI out for two screens."""
    if w < 8 or h < 4 or len(data) < w * h * 4:
        return False

    def rgb(x, y):
        i = (y * w + x) * 4          # BGRA
        return data[i + 2], data[i + 1], data[i]

    r, g, b = rgb(w - 6, h - 2)
    r2, g2, b2 = rgb(w - 2, h - 2)
    return r > 200 and g < 60 and b > 200 and r2 < 60 and g2 > 200 and b2 < 60


def game_running():
    """Is the WoW client running (as opposed to only Battle.net)? Looks at process names only."""
    for pid in os.listdir("/proc"):
        if pid.isdigit():
            try:
                with open(f"/proc/{pid}/cmdline", "rb") as f:
                    if b"wow-arm64.exe" in f.read(4096).lower():
                        return True
            except OSError:
                pass
    return False


class Layout:
    """Split (3D box on top, UI box on the bottom) while the addon's mark is showing. Otherwise
    (login, character select, /thorsplit off): the middle of the picture fills the top screen,
    where login boxes sit, and the whole picture is on the bottom screen for tapping. Before
    the game runs (Battle.net), its window fills the top screen (it is resized to that shape)
    and the bottom screen is dark, apart from the keyboard button."""
    STEADY = 8   # frames in a row before switching, so a stray frame never flips it

    def __init__(self, pipe, tall, top_box, bottom_box):
        self.pipe, self.tall = pipe, tall
        self.top_box, self.bottom_box = top_box, bottom_box
        self.bottom = None
        self.top_offset = [top_box[0], top_box[1]]
        self.split = None
        self.seen, self.count = None, 0
        self.game, self.checked = False, 0.0
        self.input = None          # GameInput, for where the launcher window is shown
        self.launch_rect = None

    def crop(self, name, box):
        x, y, w, h = box
        el = self.pipe.get_by_name(name)
        if el:
            el.set_property("left", x)
            el.set_property("top", y)
            el.set_property("right", self.tall[0] - x - w)
            el.set_property("bottom", self.tall[1] - y - h)

    def apply(self, split):
        """split: True (addon on), False (game, no mark) or "launcher" (no game yet)."""
        if split == self.split:
            return
        self.split = split
        whole = (0, 0) + self.tall
        tw, th = self.top_box[2], self.top_box[3]
        middle = ((self.tall[0] - tw) // 2, (self.tall[1] - th) // 2, tw, th)
        launcher = self.launch_rect or whole
        top = self.top_box if split is True else launcher if split == "launcher" else middle
        self.top_offset[:] = top[:2]
        self.crop("topcrop", top)
        bottom_box = self.bottom_box if split is True else launcher if split == "launcher" else whole
        self.crop("botcrop", bottom_box)
        if self.bottom:
            GLib.idle_add(self.bottom.set_box, bottom_box)
            GLib.idle_add(self.bottom.set_blank, split == "launcher")
        log("layout: " + ("split (addon is on)" if split is True else
                          "launcher on top, bottom dark" if split == "launcher" else
                          "middle on top, whole on bottom"))

    def marker(self, present):
        if not present:
            now = time.monotonic()
            if now - self.checked > 2:      # a look at the process list every 2 s at most
                self.checked = now
                self.game = game_running()
                if not self.game and self.input:
                    self.input.fit_launcher(self.top_box[2] / self.top_box[3])
            if not self.game:
                present = "launcher"
                # follow the launcher's window as it changes (login box, then main window)
                rect = self.input.shown_rect() if self.input else None
                if rect and rect != self.launch_rect and self.split == "launcher":
                    self.launch_rect = rect
                    self.split = None        # apply it again with the new area
                    self.apply("launcher")
                    return
                self.launch_rect = rect or self.launch_rect
        if present == self.seen:
            self.count += 1
        else:
            self.seen, self.count = present, 1
        if self.count == self.STEADY:
            self.apply(present)


def main():
    global LOG
    ap = argparse.ArgumentParser()
    ap.add_argument("--serial", required=True)
    ap.add_argument("--game-display", required=True)
    ap.add_argument("--top-h", type=int, default=720)
    ap.add_argument("--tall-h", type=int, default=1836)
    ap.add_argument("--tall-w", type=int, default=1280)
    ap.add_argument("--top-w", type=int, help="default: the whole width")
    ap.add_argument("--bottom-x", type=int, default=0)
    ap.add_argument("--bottom-y", type=int, help="default: right below the top part")
    ap.add_argument("--bottom-w", type=int, help="default: the whole width")
    ap.add_argument("--bottom-h", type=int, help="default: the rest of the height")
    ap.add_argument("--bottom-wayland", help="Wayland display for the bottom screen; none = top only")
    ap.add_argument("--log")
    a = ap.parse_args()
    if a.log:
        LOG = open(a.log, "a", buffering=1)

    Gst.init(None)
    game = GameInput(a.game_display)
    top_w = a.top_w or a.tall_w
    bx = a.bottom_x
    by = a.top_h if a.bottom_y is None else a.bottom_y
    bw = a.bottom_w or (a.tall_w - bx)
    bh = a.bottom_h or (a.tall_h - by)

    q = "queue leaky=downstream max-size-buffers=1 max-size-bytes=0 max-size-time=0"
    desc = (f"pipewiresrc target-object={a.serial} ! videoconvert ! tee name=t "
            f"t. ! {q} ! videocrop name=topcrop ! "
            f"glimagesink name=top sync=false force-aspect-ratio=true ")
    bottom = None
    if a.bottom_wayland:
        desc += (f"t. ! {q} ! videocrop name=botcrop ! videoconvert ! "
                 f"video/x-raw,format=BGRA ! appsink name=bottom emit-signals=true "
                 f"max-buffers=1 drop=true sync=false")
    log(desc)
    pipe = Gst.parse_launch(desc)
    layout = Layout(pipe, (a.tall_w, a.tall_h), (0, 0, top_w, a.top_h), (bx, by, bw, bh))
    layout.input = game
    if a.bottom_wayland:
        # Thin the bottom screen's frames to BOTTOM_FPS before they are cropped and
        # converted, so the frames it would not show cost nothing.
        last = [0.0]
        def thin(pad, info):
            now = time.monotonic()
            if now - last[0] < 0.95 / BOTTOM_FPS:
                return Gst.PadProbeReturn.DROP
            last[0] = now
            return Gst.PadProbeReturn.OK
        pipe.get_by_name("botcrop").get_static_pad("sink").add_probe(
            Gst.PadProbeType.BUFFER, thin)
    top_pad = pipe.get_by_name("top").get_static_pad("sink")
    toggle = [None]   # the bottom screen's keyboard toggle, once that window exists
    buzz = [None]     # its controller-motor buzz, likewise
    top_pad.add_probe(Gst.PadProbeType.EVENT_UPSTREAM,
                      top_probe(game, layout.top_offset, lambda: toggle[0] and toggle[0](), buzz))

    # Frames per second reaching the top screen, logged every 10 seconds (for tuning).
    frames = [0]

    def count(_pad, _info):
        frames[0] += 1
        return Gst.PadProbeReturn.OK

    def report():
        log(f"top screen: {frames[0] / 10:.1f} fps")
        frames[0] = 0
        return True

    top_pad.add_probe(Gst.PadProbeType.BUFFER, count)
    GLib.timeout_add_seconds(10, report)

    if a.bottom_wayland:
        # GTK draws on the bottom screen's Wayland desktop; the top video window stays on X11.
        os.environ["WAYLAND_DISPLAY"] = a.bottom_wayland
        os.environ["GDK_BACKEND"] = "wayland"
        gi.require_version("Gtk", "4.0")
        gi.require_version("Gdk", "4.0")
        from gi.repository import Gdk, Gtk
        Gtk.init()
        bottom = BottomWindow(game, Gtk, Gdk, (0, 0, a.tall_w, a.tall_h), layout.marker)
        layout.bottom = bottom
        toggle[0] = bottom.toggle_keyboard
        buzz[0] = bottom.haptics.buzz if bottom.haptics else None
        pipe.get_by_name("bottom").connect("new-sample", bottom.on_sample)
        layout.apply(False)   # the addon's mark switches it to split once it shows
    else:
        layout.apply(True)    # no bottom screen to watch for the mark: always split

    loop = GLib.MainLoop()
    # ./split ends the viewer with SIGTERM when the game closes: end the loop, so the clean-up
    # below (the motor stopped) runs
    import signal
    GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGTERM, lambda: (loop.quit(), False)[1])

    def on_msg(_bus, msg):
        if msg.type == Gst.MessageType.ERROR:
            err, dbg = msg.parse_error()
            log(f"error: {err.message} ({dbg})")
            loop.quit()
        elif msg.type == Gst.MessageType.EOS:
            loop.quit()

    bus = pipe.get_bus()
    bus.add_signal_watch()
    bus.connect("message", on_msg)
    if bottom:
        bottom.win.connect("close-request", lambda *_: (loop.quit(), True)[1])
    pipe.set_state(Gst.State.PLAYING)
    try:
        loop.run()
    except KeyboardInterrupt:
        pass
    pipe.set_state(Gst.State.NULL)
    if bottom and bottom.haptics:
        bottom.haptics.close()   # a buzz started just before the end is stopped too
    return 1


if __name__ == "__main__":
    sys.exit(main())
