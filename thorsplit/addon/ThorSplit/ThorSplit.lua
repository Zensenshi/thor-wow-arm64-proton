-- ThorSplit: the 3D world in one box of the game's window (the Thor's top screen) and the
-- whole UI in another (the bottom screen). Uses only the UI API, out of combat.
--   /thorsplit on | off        turn the split on or off
--   /thorsplit scale 1.2       UI size on the bottom screen (1 = the default UI just fits)
--   /thorsplit text 1.2        text size on top of that (1 = WoW's own)
--   /thorsplit chat top|bottom which screen the chat window is on
--   /thorsplit menutext 1.3    extra text size in the settings window and the map's quest list
--   /thorsplit menubar on|off  keep the menu bar and bag buttons shown with the controller UI
--   /thorsplit bags one|all    one backpack button (move it in Edit Mode) or WoW's bag bar
--   /thorsplit bags reset      put the backpack button back in its first place (top right)
--   /thorsplit bagsize 1.5     size of the backpack button (1 = like the menu bar's buttons)
--   /thorsplit xpbar above|game experience bar above the menu bar, or where Edit Mode puts it
--   /thorsplit grips on|off    drag windows to move them, their corner to resize, double-tap to fill
--   /thorsplit windows reset   every window back to its automatic size and place
--   /thorsplit layout import   add ThorSplit's Edit Mode layout ("ThorSplit") and switch to it
--   /thorsplit layout export   save the Edit Mode layout in use, for ThorSplit's maker (Layout.lua)

-- The game's window holds a 16:9 box for the top screen (top-left corner) and a box for the
-- bottom screen, either beside it ("side": a wide, short window) or under it ("stacked": a tall
-- window). Returns: side?, the top box's share of the width or height, the UI box's width in pixels.
local function layout()
    local w, h = GetPhysicalScreenSize()
    if not w or not h or w <= 0 or h <= 0 then return false, 720 / 1836, 1280 end
    if w / h > 2 then
        local topW = h * 16 / 9
        return true, math.min(1, topW / w), w - topW
    end
    return false, math.min(1, (w * 9 / 16) / h), w
end

-- WoW's default layout needs about this many UI units across. At size 1 the UI box is exactly
-- this wide, like a 1024x768 monitor, so nothing overlaps.
local FIT_WIDTH = 1024

local _, ns = ...   -- ns.layout: ThorSplit's Edit Mode layout (Layout.lua)

ThorSplitDB = ThorSplitDB or {}
local pending = false

-- Defaults for a new install: what works well on the AYN Thor's bottom screen.
local DEFAULT_BAGPOS = { "TOPRIGHT", "TOPRIGHT", -87.5, -19 }   -- the backpack button, top right
local DEFAULT_WIN = {   -- windows sized and placed by hand (see the grips below)
    WorldMapFrame = { s = 1.058, x = 403.5, y = 392.4 },
    ProfessionsFrame = { s = 1.045, x = 374.1, y = 360.2 },
    CommunitiesFrame = { s = 1.656, x = 439.7, y = 349.9 },
    PlayerSpellsFrame = { s = 0.931, x = 344.8, y = 335.1 },
}

local function say(msg)
    print("|cff66ccffThorSplit:|r " .. msg)
end

local function settings()
    if ThorSplitDB.on == nil then ThorSplitDB.on = true end
    ThorSplitDB.size = tonumber(ThorSplitDB.size) or 1.3
    ThorSplitDB.text = tonumber(ThorSplitDB.text) or 1
    if ThorSplitDB.chat ~= "bottom" then ThorSplitDB.chat = "top" end
    ThorSplitDB.menutext = tonumber(ThorSplitDB.menutext) or 1.6
    if ThorSplitDB.win == nil then
        ThorSplitDB.win = {}
        for name, v in pairs(DEFAULT_WIN) do ThorSplitDB.win[name] = { s = v.s, x = v.x, y = v.y } end
    end
    if ThorSplitDB.menubar == nil then ThorSplitDB.menubar = true end
    if ThorSplitDB.onebag == nil then ThorSplitDB.onebag = true end
    if ThorSplitDB.xpbar ~= "game" then ThorSplitDB.xpbar = "above" end
    if ThorSplitDB.grips == nil then ThorSplitDB.grips = true end
    return ThorSplitDB
end

-- WoW's own UI scale, as its options set it.
local function baseScale()
    if GetCVarBool("useUiScale") then
        return tonumber(GetCVar("uiScale")) or 1
    end
    return 1
end

-- The UIParent scale at which the UI box is FIT_WIDTH units wide. At scale 1, WoW makes the
-- whole window 768 units tall, so one unit is (window height / 768) pixels.
local function fitScale()
    local _, h = GetPhysicalScreenSize()
    local _, _, uiWidth = layout()
    return (uiWidth / FIT_WIDTH) / (h / 768)
end

-- A tiny mark in the window's bottom-right corner (a magenta and a green square, 4 pixels each)
-- tells the ThorSplit viewer that the UI is laid out for two screens. Without it (login,
-- character select, /thorsplit off) the viewer shows the whole picture on both screens.
local marker
local function showMarker(on)
    if not marker then
        marker = CreateFrame("Frame")      -- no parent: stays put when the UI is moved or hidden
        marker:SetFrameStrata("TOOLTIP")
        marker:SetSize(8, 4)
        local a = marker:CreateTexture(nil, "OVERLAY")
        a:SetColorTexture(1, 0, 1, 1)
        a:SetPoint("TOPLEFT")
        a:SetSize(4, 4)
        local b = marker:CreateTexture(nil, "OVERLAY")
        b:SetColorTexture(0, 1, 0, 1)
        b:SetPoint("TOPRIGHT")
        b:SetSize(4, 4)
    end
    local _, h = GetPhysicalScreenSize()
    marker:SetScale(768 / h)               -- one unit = one pixel
    marker:ClearAllPoints()
    marker:SetPoint("BOTTOMRIGHT", nil, "BOTTOMRIGHT", 0, 0)
    marker:SetShown(on)
end

-- WoW's windows (character, map, spells, bags, ...) fill the bottom screen when they open,
-- leaving the menu bar uncovered: each is scaled up as far as it fits and centred. Some load later (ADDON_LOADED hooks them).
local FILL = 0.98   -- share of the bottom screen a window may cover
local FILL_FRAMES = {
    "CharacterFrame", "WorldMapFrame", "PlayerSpellsFrame", "ContainerFrameCombinedBags",
    "ProfessionsBookFrame", "ProfessionsFrame", "CollectionsJournal", "PVEFrame",
    "EncounterJournal", "AchievementFrame", "FriendsFrame", "CommunitiesFrame",
    "QuestFrame", "GossipFrame", "MerchantFrame", "MailFrame", "BankFrame", "DressUpFrame",
    "SpellBookFrame", "QuestLogFrame", "TalentFrame", "PlayerTalentFrame", "SettingsPanel",
}
-- Windows that sit at the top of the bottom screen, keeping this share of it free at the
-- bottom (the controller's button hints cover it; the bags' money line is at their bottom).
local FILL_TOP = { ContainerFrameCombinedBags = 0.12 }
-- Separate bags (when "combine bags" is off) stack in columns, so they keep a fixed size.
local BAG_SCALE = 1.4
local BAG_FRAMES = {}
for i = 1, 13 do BAG_FRAMES[#BAG_FRAMES + 1] = "ContainerFrame" .. i end

local menuFrame      -- (set further down) the menu bar shown: ThorSplit's copy or WoW's own
local updateMenuBar  -- (set further down) shows ThorSplit's menu bar copy when it is needed

-- Is the menu bar a row (true) or a column (false)? nil when it is hidden.
local function menuIsRow()
    local mm = menuFrame()
    if not (mm and mm:IsVisible() and mm:GetTop()) then return nil end
    return mm:GetWidth() >= mm:GetHeight()
end

-- The part of the bottom screen a window may cover, in pixels (left, right, bottom, top): the
-- whole screen, less the menu bar's strip (a row at the top or bottom, or a column at either
-- side) so it stays usable over any window.
local function roomFor(free)
    local ue = UIParent:GetEffectiveScale()
    local left, right = UIParent:GetLeft() * ue, UIParent:GetRight() * ue
    local lo, hi = UIParent:GetBottom() * ue, UIParent:GetTop() * ue
    local row = menuIsRow()
    if row ~= nil then
        local mm = menuFrame()
        local me = mm:GetEffectiveScale()
        local mL, mR = mm:GetLeft() * me, mm:GetRight() * me
        local mB, mT = mm:GetBottom() * me, mm:GetTop() * me
        if row then
            if (mT + mB) / 2 < (lo + hi) / 2 then lo = math.max(lo, mT + 4)
            else hi = math.min(hi, mB - 4) end
        else
            if (mL + mR) / 2 > (left + right) / 2 then right = math.min(right, mL - 4)
            else left = math.max(left, mR + 4) end
        end
    end
    if free then lo = math.max(lo, UIParent:GetBottom() * ue + free * UIParent:GetHeight() * ue) end
    return left, right, lo, hi
end

-- A window the player moved or resized (with ThorSplit's grips, below) keeps that size and place,
-- saved by its name in ThorSplitDB.win: { s = its scale, x, y = its middle, in UIParent units
-- from the bottom-left corner }.
local adjusting = {}   -- windows being dragged right now: left alone by the fill and contain code

-- The bottom screen in pixels: left, right, bottom, top.
local function screenRect()
    local ue = UIParent:GetEffectiveScale()
    return UIParent:GetLeft() * ue, UIParent:GetRight() * ue, UIParent:GetBottom() * ue, UIParent:GetTop() * ue
end

-- Put window f's middle at (x, y) pixels, kept inside the bottom screen.
local function placeCenter(f, x, y)
    local L, R, B, T = screenRect()
    local fe = f:GetEffectiveScale()
    local w, h = f:GetWidth() * fe, f:GetHeight() * fe
    x = (w >= R - L) and (L + R) / 2 or math.min(math.max(x, L + w / 2), R - w / 2)
    y = (h >= T - B) and (B + T) / 2 or math.min(math.max(y, B + h / 2), T - h / 2)
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", (x - L) / fe, (y - B) / fe)
end

-- The largest scale at which window f still fits on the bottom screen.
local function maxScale(f)
    local L, R, B, T = screenRect()
    local pe = (f:GetParent() or UIParent):GetEffectiveScale()
    local w, h = f:GetWidth(), f:GetHeight()
    if not w or not h or w <= 0 or h <= 0 then return 1 end
    return math.min((R - L) / (w * pe), (T - B) / (h * pe))
end

local function savedFor(f)
    local name = f:GetName()
    return name and ThorSplitDB.win and ThorSplitDB.win[name]
end

local function applySaved(f, sv)
    local L, _, B = screenRect()
    local ue = UIParent:GetEffectiveScale()
    f:SetScale(math.min(tonumber(sv.s) or 1, maxScale(f)))
    placeCenter(f, L + (tonumber(sv.x) or 0) * ue, B + (tonumber(sv.y) or 0) * ue)
end

-- The scale at which window f fills the given room (pixels), FILL of it at most.
local function fitIn(f, left, right, lo, hi)
    local pe = (f:GetParent() or UIParent):GetEffectiveScale()
    return math.min((right - left) * FILL / (f:GetWidth() * pe), (hi - lo) * FILL / (f:GetHeight() * pe))
end

local refreshGrips   -- (set further down) keeps a window's grips their size after it is resized

local filling = {}
local function fillFrame(f)
    if filling[f] or adjusting[f] or not f:IsShown() or InCombatLockdown() or not ThorSplitDB.on then return end
    filling[f] = true
    pcall(function()
        local w, h = f:GetWidth(), f:GetHeight()
        local ue = UIParent:GetEffectiveScale()
        if not w or not h or w <= 0 or h <= 0 then return end
        local sv = savedFor(f)
        if sv then applySaved(f, sv); return end
        local free = FILL_TOP[f:GetName() or ""]
        local left, right, lo, hi = roomFor(free)
        f:SetScale(fitIn(f, left, right, lo, hi))
        local fe = f:GetEffectiveScale()
        local bottom, uleft = UIParent:GetBottom() * ue, UIParent:GetLeft() * ue
        local cx = ((left + right) / 2 - uleft) / fe
        f:ClearAllPoints()
        if free then
            f:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx, (hi - bottom - 2) / fe)
        else
            f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, ((lo + hi) / 2 - bottom) / fe)
        end
    end)
    filling[f] = nil
    if refreshGrips then pcall(refreshGrips, f) end
end

local hooked = {}

-- Moving and resizing windows by touch (out of combat only; /thorsplit grips off turns it off):
--   * drag an empty part of a window (its title, its frame) to move it;
--   * drag the corner grabber at its bottom-right to resize it (the top-left corner stays put);
--   * double-tap an empty part of it to make it fill the bottom screen again.
-- ThorSplit only listens to the window's presses (it does not change how the window handles
-- them) and moves the window the way the fill code does.
-- windows whose bottom-right corner is busy (the map: the quest list's scroll bar) get the
-- grabber at the bottom-left instead
local GRIP_LEFT = { WorldMapFrame = true }
local GRIP = 40   -- size of the corner grabber, in UIParent units (big enough for a finger)
local grips = {}  -- window -> its corner grabber
local placed = {} -- other addons' windows already put where the player saved them, this showing
local drag        -- the press or drag in progress: { f, kind, cx0, cy0, x0, y0, d0, s0, moved }
local lastTap     -- { f, t, x, y } of the last tap on a window, to spot a double-tap
local dragger = CreateFrame("Frame")

local function gesturesOn() return ThorSplitDB.on and ThorSplitDB.grips end

local function middle(f)
    local fe = f:GetEffectiveScale()
    return (f:GetLeft() + f:GetRight()) / 2 * fe, (f:GetBottom() + f:GetTop()) / 2 * fe
end

local function saveWindow(f)
    if not (f:GetName() and f:GetLeft()) then return end
    local L, _, B = screenRect()
    local ue = UIParent:GetEffectiveScale()
    local x, y = middle(f)
    ThorSplitDB.win = ThorSplitDB.win or {}
    ThorSplitDB.win[f:GetName()] = { s = f:GetScale(), x = (x - L) / ue, y = (y - B) / ue }
end

-- Double-tap: fill the bottom screen (above the menu bar) and forget any size the player set.
local function fillWindow(f)
    if InCombatLockdown() then return end
    if f:GetName() and ThorSplitDB.win then ThorSplitDB.win[f:GetName()] = nil end
    if hooked[f] then
        fillFrame(f)        -- WoW's own windows: the automatic fill
        return
    end
    pcall(function()        -- other addons' windows: as big as fits, in the middle
        local w, h = f:GetWidth(), f:GetHeight()
        if not w or not h or w <= 0 or h <= 0 then return end
        local left, right, lo, hi = roomFor()
        f:SetScale(fitIn(f, left, right, lo, hi))
        placeCenter(f, (left + right) / 2, (lo + hi) / 2)
        saveWindow(f)       -- so it opens like this next time too
    end)
    if refreshGrips then pcall(refreshGrips, f) end
end

local function endDrag()
    dragger:SetScript("OnUpdate", nil)
    local d = drag
    drag = nil
    if not d then return end
    local f = d.f
    adjusting[f] = nil
    if d.moved and d.kind ~= "press" then
        saveWindow(f)
        lastTap = nil
    elseif not d.moved and d.kind == "press" then
        -- a tap: a second one soon after, in about the same place, is a double-tap
        local now = GetTime()
        local cx, cy = GetCursorPosition()
        local tap = lastTap
        if tap and tap.f == f and now - tap.t < 0.45 and math.abs(cx - tap.x) + math.abs(cy - tap.y) < 60 then
            lastTap = nil
            fillWindow(f)
        else
            lastTap = { f = f, t = now, x = cx, y = cy }
        end
    end
    pcall(refreshGrips, f)
end

local function dragStep()
    local d = drag
    if not d then return end
    if InCombatLockdown() or not IsMouseButtonDown("LeftButton") or not d.f:IsShown() then
        endDrag()
        return
    end
    local cx, cy = GetCursorPosition()
    if not d.moved then
        if math.abs(cx - d.cx0) + math.abs(cy - d.cy0) <= 8 then return end
        d.moved = true
        if d.kind == "press" then
            -- a press that moves on a window that moves itself (many addons' windows) is left to it
            if d.selfMoving then drag = nil; dragger:SetScript("OnUpdate", nil); return end
            d.kind = "move"
        end
        adjusting[d.f] = true
    end
    pcall(function()
        if d.kind == "move" then
            placeCenter(d.f, d.x0 + cx - d.cx0, d.y0 + cy - d.cy0)
        else
            -- resize: the top corner on the other side from the grabber stays where it was
            local k = math.sqrt((cx - d.tlx) ^ 2 + (cy - d.tly) ^ 2) / d.d0
            local s = math.max(0.25, math.min(d.s0 * k, maxScale(d.f)))
            d.f:SetScale(s)
            local fe = d.f:GetEffectiveScale()
            placeCenter(d.f, d.tlx + d.side * d.f:GetWidth() * fe / 2, d.tly - d.f:GetHeight() * fe / 2)
            refreshGrips(d.f)
        end
    end)
end

local function startDrag(f, kind)
    if drag or InCombatLockdown() or not gesturesOn() or not f:GetLeft() then return end
    local cx, cy = GetCursorPosition()
    local x0, y0 = middle(f)
    local fe = f:GetEffectiveScale()
    local left = GRIP_LEFT[f:GetName() or ""]
    local tlx, tly = (left and f:GetRight() or f:GetLeft()) * fe, f:GetTop() * fe
    drag = { f = f, kind = kind, cx0 = cx, cy0 = cy, x0 = x0, y0 = y0, s0 = f:GetScale(),
             tlx = tlx, tly = tly, side = left and -1 or 1, d0 = math.max(20, math.sqrt((cx - tlx) ^ 2 + (cy - tly) ^ 2)),
             selfMoving = (not hooked[f]) and f:IsMovable() }
    dragger:SetScript("OnUpdate", dragStep)
end

local STRATA_ABOVE = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG",
                       DIALOG = "FULLSCREEN", FULLSCREEN = "FULLSCREEN_DIALOG",
                       FULLSCREEN_DIALOG = "TOOLTIP", TOOLTIP = "TOOLTIP" }
refreshGrips = function(f)
    local g = grips[f]
    if not g then return end
    local fe = f:GetEffectiveScale()
    if fe and fe > 0 then g:SetScale(UIParent:GetEffectiveScale() / fe) end   -- same size on every window
    -- one layer above the window, so none of its own parts (e.g. the map's quest list) cover it
    g:SetFrameStrata(STRATA_ABOVE[f:GetFrameStrata()] or "DIALOG")
    g:SetShown(gesturesOn() and true or false)
end

-- Does f look like a window (not an empty holder of buttons or bars)? WoW's own windows (the
-- fill list) always count; another frame counts when it takes presses and can be seen, and is
-- not one of WoW's bars (those are placed in Edit Mode).
local GRIP_SKIP = { MicroButtonAndBagsBar = true, MicroMenuContainer = true, MicroMenu = true,
                    BagsBar = true, ThorSplitMenuBar = true, ThorSplitBagButton = true }
local function looksLikeWindow(f)
    if hooked[f] then return true end
    local name = f:GetName()
    if not name or GRIP_SKIP[name] or f.system or f:IsProtected() then return false end
    return f:IsMouseEnabled() and f:GetEffectiveAlpha() > 0.5
end

local function attachGrips(f)
    if grips[f] or not f:GetName() or not looksLikeWindow(f) then return end
    -- the corner grabber, like the chat window's
    local g = CreateFrame("Button", nil, f)
    grips[f] = g
    g:SetSize(GRIP, GRIP)
    local left = GRIP_LEFT[f:GetName()]
    if left then g:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 2, 2)
    else g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2) end
    g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    if left then   -- the picture mirrored, pointing to the bottom-left corner
        for _, t in ipairs({ g:GetNormalTexture(), g:GetPushedTexture(), g:GetHighlightTexture() }) do
            if t then t:SetTexCoord(1, 0, 0, 1) end
        end
    end
    g:SetScript("OnMouseDown", function() startDrag(f, "size") end)
    g:SetScript("OnMouseUp", function() if drag then endDrag() end end)
    g:SetScript("OnShow", function() pcall(refreshGrips, f) end)
    -- presses on the window itself (and its title bar): drag to move, double-tap to fill
    local function listen(frame)
        if frame and frame.HookScript and frame:IsMouseEnabled() then
            frame:HookScript("OnMouseDown", function(_, button)
                if button == "LeftButton" then startDrag(f, "press") end
            end)
        end
    end
    listen(f)
    listen(f.TitleContainer)
    listen(f.TitleBar)
    f:HookScript("OnHide", function()
        placed[f] = nil
        if drag and drag.f == f then endDrag() end
    end)
    refreshGrips(f)
end

local function hookPages()
    for _, name in ipairs(FILL_FRAMES) do
        local f = _G[name]
        if f and not hooked[f] and f.HookScript and f.SetScale then
            hooked[f] = true
            local queued = false
            local function later()
                if filling[f] or queued then return end
                queued = true
                C_Timer.After(0, function() queued = false; fillFrame(f) end)
            end
            f:HookScript("OnShow", later)
            -- WoW re-places and re-sizes its windows (e.g. when another one opens): fill again
            hooksecurefunc(f, "SetPoint", later)
            hooksecurefunc(f, "SetScale", later)
            f:HookScript("OnSizeChanged", later)   -- e.g. the map's quest list shown or hidden
            pcall(attachGrips, f)
            if f:IsShown() then later() end
        end
    end
end

-- Every other window (addon settings, addon windows, ...) is kept inside the bottom screen: once
-- a second, any shown window that sticks out is shrunk if it is too big and moved back in, so
-- nothing spills onto the top screen. Chat (on the top screen on purpose), tooltips, small
-- bits and protected frames are left alone. Out of combat only.
local CONTAIN_SKIP = { WorldFrame = true, ChatFrame1 = true, GeneralDockManager = true,
                       GamepadRadial = true, ThorSplitBagButton = true }
local CONTAIN_STRATA = { MEDIUM = true, HIGH = true, DIALOG = true, FULLSCREEN = true,
                         FULLSCREEN_DIALOG = true }
local function onTopScreen(f)
    -- anchored (directly or through a few frames) to the 3D view or to the chat: leave it
    for _ = 1, 6 do
        if not f or not f.GetPoint then return false end
        local name = f.GetName and f:GetName() or ""
        if f == WorldFrame or CONTAIN_SKIP[name] or name:find("^ChatFrame") then return true end
        local _, rel = f:GetPoint(1)
        if not rel or rel == UIParent then return false end
        f = rel
    end
    return false
end
local function containOne(f, L, R, B, T)
    if hooked[f] or adjusting[f] or f:IsProtected() or not CONTAIN_STRATA[f:GetFrameStrata()] then return end
    local name = f:GetName() or ""
    if CONTAIN_SKIP[name] or name:find("^ContainerFrame%d") or onTopScreen(f) then return end
    -- a window the player sized and placed with the grips: put it back there each time it opens
    local sv = looksLikeWindow(f) and savedFor(f)
    if sv and not placed[f] then
        placed[f] = true
        applySaved(f, sv)
        attachGrips(f)
        return
    end
    local e = f:GetEffectiveScale()
    local l, r, b, t = f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
    if not l then return end
    l, r, b, t = l * e, r * e, b * e, t * e
    local w, h = r - l, t - b
    if w < 60 or h < 60 then return end
    if l >= L - 2 and r <= R + 2 and b >= B - 2 and t <= T + 2 then return end
    -- too big: shrink to fit
    local k = math.min(1, (R - L) * 0.98 / w, (T - B) * 0.98 / h)
    if k < 1 then
        local cx, cy = (l + r) / 2, (b + t) / 2   -- shrink about its centre
        f:SetScale(f:GetScale() * k)
        e = f:GetEffectiveScale()
        w, h = w * k, h * k
        l, t = cx - w / 2, cy + h / 2
    end
    -- then slide it in (keeping it as close to where it was as fits)
    local nl = math.min(math.max(l, L), R - w)
    local nt = math.max(math.min(t, T), B + h)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (nl - L) / e, (nt - B) / e)
    -- a window that needed pulling in gets grips, so the player can size and place it better
    attachGrips(f)
end
local function containShown(f, L, R, B, T)
    if f:IsVisible() then containOne(f, L, R, B, T) end
end
local function containWindows()
    if InCombatLockdown() or not ThorSplitDB.on then return end
    if updateMenuBar then pcall(updateMenuBar) end
    local L, R, B, T = screenRect()
    for _, f in ipairs({ UIParent:GetChildren() }) do
        -- frames WoW forbids addons to touch are skipped before anything else is asked of them
        if not (f.IsForbidden and f:IsForbidden()) then pcall(containShown, f, L, R, B, T) end
    end
end
local containTicker
local function startContain()
    if not containTicker then containTicker = C_Timer.NewTicker(1, containWindows) end
end

local function scalePages(on)
    hookPages()
    for f in pairs(hooked) do
        if on then
            fillFrame(f)
        elseif f:GetScale() ~= 1 then
            filling[f] = true          -- back to WoW's own size and place
            pcall(function()
                f:SetScale(1)
            end)
            filling[f] = nil
        end
    end
    -- At UIParent scale S the window is 768 / S units tall.
    local room = 768 / UIParent:GetScale() - 20
    for _, name in ipairs(BAG_FRAMES) do
        local f = _G[name]
        if f and f.SetScale then
            local scale = 1
            if on then
                local h = f:GetHeight() or 0
                scale = BAG_SCALE
                if h > 0 then scale = math.max(0.6, math.min(BAG_SCALE, room / h)) end
            end
            f:SetScale(scale)
        end
    end
end

-- Text size: every WoW font gets FACTOR x its own size (frames keep their size).
local fontBase = {}
local fontFactor = 1
-- The quest tracker's fonts are left alone, so its own Text Size setting in Edit Mode works
-- (changing a font here would pin it to one size). At size 1 nothing is touched at all.
local function scaleFonts(factor)
    if factor == 1 and fontFactor == 1 then return end
    fontFactor = factor
    for name, obj in pairs(_G) do
        pcall(function()
            if type(name) == "string" and name:find("^ObjectiveTracker") then return end
            if type(obj) == "table" and obj.GetObjectType and obj:GetObjectType() == "Font" then
                local base = fontBase[obj]
                if not base then
                    local path, size, flags = obj:GetFont()
                    if not path or not size or size <= 0 then return end
                    base = { path, size, flags }
                    fontBase[obj] = base
                end
                obj:SetFont(base[1], base[2] * factor, base[3])
            end
        end)
    end
end

-- Bigger text in a few windows only (settings, the map's quest list): each text in them gets
-- menutext x its size, on top of /thorsplit text. While one is open, new or reset texts are
-- picked up every 0.3 s (their lists make rows as you scroll).
local MENU_FRAMES = { "SettingsPanel", "QuestMapFrame" }
-- text -> its size before / after, the factor used (weak: texts WoW throws away are forgotten)
local menuBase = setmetatable({}, { __mode = "k" })
local menuSet = setmetatable({}, { __mode = "k" })
local menuK = setmetatable({}, { __mode = "k" })
local function growText(frame, k, depth)
    local grew = false
    for _, r in ipairs({ frame:GetRegions() }) do
        if r:GetObjectType() == "FontString" then
            local path, size, flags = r:GetFont()
            if path and size and size > 0 and (menuSet[r] ~= size or menuK[r] ~= k) then
                if menuSet[r] ~= size then menuBase[r] = size end   -- new, or WoW reset it
                r:SetFont(path, menuBase[r] * k, flags)
                menuSet[r], menuK[r] = select(2, r:GetFont()), k
                grew = true
            end
        end
    end
    if depth < 14 then
        for _, c in ipairs({ frame:GetChildren() }) do
            if c:IsVisible() and growText(c, k, depth + 1) then grew = true end
        end
    end
    return grew
end

local menuTicker = nil
local function menuTick()
    local k = ThorSplitDB.on and tonumber(ThorSplitDB.menutext) or 1
    -- at size 1 with nothing made bigger yet, there is nothing to do
    if k == 1 and next(menuBase) == nil then
        if menuTicker then menuTicker:Cancel(); menuTicker = nil end
        return
    end
    local open = false
    for _, name in ipairs(MENU_FRAMES) do
        local f = _G[name]
        if f and f:IsVisible() then
            open = true
            -- (WoW lays the quest list out again by itself on its next update; calling its
            -- update from here would taint it)
            pcall(growText, f, k, 0)
        end
    end
    if not open and menuTicker then menuTicker:Cancel(); menuTicker = nil end
end
local menuHooked = {}
local function hookMenus()
    for _, name in ipairs(MENU_FRAMES) do
        local f = _G[name]
        if f and not menuHooked[f] then
            menuHooked[f] = true
            f:HookScript("OnShow", function()
                if not menuTicker then menuTicker = C_Timer.NewTicker(0.3, menuTick) end
                C_Timer.After(0, menuTick)
            end)
        end
    end
end

-- Chat on the top screen: the main chat window sits in the lower-left of the 3D view, so it
-- stays readable while the on-screen keyboard covers the bottom screen. Whenever something else
-- (Edit Mode, chat settings) moves it, it is put back.
local chatMoving, chatMoved = false, false
local function placeChat()
    local cf = ChatFrame1
    if not cf then return end
    local db = settings()
    if db.on and db.chat == "top" then
        chatMoving = true
        pcall(function()
            local k = WorldFrame:GetEffectiveScale() / cf:GetEffectiveScale()
            local ww, wh = WorldFrame:GetWidth() * k, WorldFrame:GetHeight() * k
            cf:ClearAllPoints()
            cf:SetPoint("BOTTOMLEFT", WorldFrame, "BOTTOMLEFT", ww * 0.015, 40)
            cf:SetSize(ww * 0.42, wh * 0.32)
        end)
        chatMoving, chatMoved = false, true
    elseif chatMoved then
        -- back where WoW keeps it
        chatMoving = true
        chatMoved = false
        pcall(function()
            if cf.ApplySystemAnchor then cf:ApplySystemAnchor()
            elseif FCF_RestorePositionAndDimensions then FCF_RestorePositionAndDimensions(cf) end
        end)
        chatMoving = false
    end
end
if ChatFrame1 then
    hooksecurefunc(ChatFrame1, "SetPoint", function()
        if not chatMoving and chatMoved then C_Timer.After(0, placeChat) end
    end)
end

-- The controller's radial menu (Start) draws its wheel and lists off to one side of its own
-- centre, and is taller than the bottom screen. Each time it opens, measure where its parts
-- really are, then shrink and shift it so they sit centred on the bottom screen.
local function unionRect(frame, ue, maxW, maxH)
    local L, R, B, T
    local function add(obj)
        if not obj:IsVisible() then return end
        local l, r, b, t = obj:GetLeft(), obj:GetRight(), obj:GetBottom(), obj:GetTop()
        if not l then return end
        local e = obj:GetEffectiveScale()
        l, r, b, t = l * e, r * e, b * e, t * e
        if (r - l) < 1 or (t - b) < 1 or (r - l) > maxW or (t - b) > maxH then return end
        L, R = math.min(L or l, l), math.max(R or r, r)
        B, T = math.min(B or b, b), math.max(T or t, t)
    end
    local function walk(f, depth)
        for _, region in ipairs({ f:GetRegions() }) do pcall(add, region) end
        if depth < 4 then
            for _, child in ipairs({ f:GetChildren() }) do
                pcall(add, child)
                walk(child, depth + 1)
            end
        end
    end
    walk(frame, 0)
    return L, R, B, T
end

local fitting = false
local function fitRadial()
    local f = GamepadRadial
    if fitting or not f or not f:IsVisible() or InCombatLockdown() then return end
    local db = settings()
    if not db.on then return end
    fitting = true
    pcall(function()
        f.thorSplitBase = f.thorSplitBase or f:GetScale()
        f:SetScale(f.thorSplitBase)
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        local ue = UIParent:GetEffectiveScale()
        local uw, uh = UIParent:GetWidth() * ue, UIParent:GetHeight() * ue
        local ucx = (UIParent:GetLeft() + UIParent:GetRight()) / 2 * ue
        local ucy = (UIParent:GetBottom() + UIParent:GetTop()) / 2 * ue
        local L, R, B, T = unionRect(f, ue, uw * 1.5, uh * 1.5)
        if not L then return end
        local k = math.min(1, 0.96 * uw / (R - L), 0.96 * uh / (T - B))
        local dx, dy = (L + R) / 2 - ucx, (B + T) / 2 - ucy   -- how far off centre, in pixels
        f:SetScale(f.thorSplitBase * k)
        local e = f:GetEffectiveScale()
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "CENTER", -dx * k / e, -dy * k / e)
    end)
    fitting = false
end
local radialHooked = false
local function hookRadial()
    if radialHooked or not GamepadRadial then return end
    radialHooked = true
    GamepadRadial:HookScript("OnShow", function() C_Timer.After(0, fitRadial) end)
end

-- One bag button instead of the bag bar: the whole bag bar is hidden and a single backpack
-- icon opens and closes all bags. It sits right of the menu bar; in Edit Mode it is outlined
-- in blue and can be dragged to a new place.
local function oneBag() return ThorSplitDB.on and ThorSplitDB.onebag end
local bagButton
local function placeBagButton()
    if InCombatLockdown() then return end
    local b = bagButton
    local k = tonumber(ThorSplitDB.bagsize) or 1.5
    b:SetScale(k)
    b:ClearAllPoints()
    -- offsets kept in UIParent units, so a new size stays put
    local pos = ThorSplitDB.bagpos or DEFAULT_BAGPOS
    b:SetPoint(pos[1], UIParent, pos[2], pos[3] / k, pos[4] / k)
end
local function makeBagButton()
    if bagButton then return end
    -- A secure button that "clicks" WoW's own (hidden) backpack button, so the bags open from
    -- WoW's own code. Opening them from addon code (ToggleAllBags) taints the bag windows, and
    -- WoW then blocks using items from them ("blocked from an action only available to the
    -- Blizzard UI").
    local b = CreateFrame("Button", "ThorSplitBagButton", UIParent, "SecureActionButtonTemplate")
    b:SetAttribute("type", "click")
    b:SetAttribute("clickbutton", MainMenuBarBackpackButton)
    bagButton = b
    local size = (CharacterMicroButton and CharacterMicroButton:GetHeight()) or 36
    b:SetSize(size, size)
    b:SetFrameStrata("MEDIUM")
    -- the same picture as WoW's own backpack button
    local art = b:CreateTexture(nil, "ARTWORK")
    art:SetAllPoints()
    local own = MainMenuBarBackpackButton and (MainMenuBarBackpackButton.icon or
                                               MainMenuBarBackpackButtonIconTexture)
    local atlas, file = own and own:GetAtlas(), own and own:GetTexture()
    if atlas then art:SetAtlas(atlas)
    elseif file then art:SetTexture(file)
    else art:SetTexture("Interface\\Buttons\\Button-Backpack-Up") end
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:RegisterForClicks("AnyUp", "AnyDown")   -- the template acts on the one the game uses
    local editing = false
    b:SetMovable(true)
    b:SetClampedToScreen(true)
    -- Edit Mode look: a blue box with a label, like WoW's own movable parts
    local box = b:CreateTexture(nil, "OVERLAY")
    box:SetPoint("TOPLEFT", -3, 3)
    box:SetPoint("BOTTOMRIGHT", 3, -3)
    box:SetColorTexture(0.25, 0.55, 1, 0.45)
    box:Hide()
    local label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("BOTTOM", b, "TOP", 0, 4)
    label:SetText(BAGSLOTTEXT or "Bags")
    label:Hide()
    local function setEditing(on)
        if InCombatLockdown() then return end
        editing = on
        b:SetAttribute("type", (not on) and "click" or nil)   -- no bags opening while moving it
        box:SetShown(on)
        label:SetShown(on)
        if on then b:RegisterForDrag("LeftButton") else b:RegisterForDrag() end
    end
    if EventRegistry and EventRegistry.RegisterCallback then
        EventRegistry:RegisterCallback("EditMode.Enter", function() setEditing(true) end, b)
        EventRegistry:RegisterCallback("EditMode.Exit", function() setEditing(false) end, b)
    end
    if EditModeManagerFrame then
        EditModeManagerFrame:HookScript("OnShow", function() setEditing(true) end)
        EditModeManagerFrame:HookScript("OnHide", function() setEditing(false) end)
        setEditing(EditModeManagerFrame:IsShown())
    else
        setEditing(false)
    end
    b:SetScript("OnDragStart", function(self) if editing then self:StartMoving() end end)
    b:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local pt, _, rpt, x, y = self:GetPoint(1)
        local k = self:GetScale()
        ThorSplitDB.bagpos = { pt, rpt, x * k, y * k }
    end)
    placeBagButton()
end
local function oneBagButton()
    if InCombatLockdown() then return end
    makeBagButton()
    bagButton:SetShown(oneBag())
    -- WoW's bag bar: see-through and not clickable instead of hidden. Hiding or showing WoW's
    -- own frames from an addon runs their code "tainted", and WoW then blocks actions later.
    local bar = BagsBar
    if bar then
        local off = oneBag()
        bar:SetAlpha(off and 0 or 1)
        local function mouse(f, depth)
            for _, child in ipairs({ f:GetChildren() }) do
                if child.EnableMouse and not child:IsProtected() then child:EnableMouse(not off) end
                if depth < 3 then mouse(child, depth + 1) end
            end
        end
        pcall(mouse, bar, 0)
    end
end

-- The menu bar with the controller UI on: the controller UI hides WoW's menu bar, so ThorSplit
-- shows a copy, as a column at the right edge of the bottom screen. Each copy is a secure button that "clicks" WoW's own (hidden)
-- menu button, so the windows open and close through WoW's own code. (Showing WoW's own bar
-- from the addon made WoW block the controller's actions.) With the controller UI off, WoW's
-- own bar is shown and the copy is hidden. Out of combat only.
local MICRO_NAMES = { "CharacterMicroButton", "ProfessionMicroButton", "PlayerSpellsMicroButton",
    "SpellbookMicroButton", "TalentMicroButton", "AchievementMicroButton", "QuestLogMicroButton",
    "HousingMicroButton", "GuildMicroButton", "LFDMicroButton", "CollectionsMicroButton",
    "EJMicroButton", "StoreMicroButton", "MainMenuMicroButton", "HelpMicroButton" }
local menuBar
-- buttons left off ThorSplit's menu bar (the shop, help and housing), to make room
local MENU_LEAVE_OUT = { StoreMicroButton = true, HelpMicroButton = true, HousingMicroButton = true,
                         MainMenuMicroButton = true }   -- (the "?": the game menu, also on the controller)
local MENU_FREE_BOTTOM = 0.15   -- share of the screen's height kept free under a menu column
local function copyLook(dst, src)
    local function copy(getter, setter, layer)
        local t = src[getter] and src[getter](src)
        if not t then return end
        local atlas, file = t:GetAtlas(), t:GetTexture()
        local tex = dst:CreateTexture(nil, layer)
        tex:SetAllPoints()
        if atlas then tex:SetAtlas(atlas) elseif file then tex:SetTexture(file)
            tex:SetTexCoord(t:GetTexCoord()) else return end
        dst[setter](dst, tex)
    end
    copy("GetNormalTexture", "SetNormalTexture", "ARTWORK")
    copy("GetPushedTexture", "SetPushedTexture", "ARTWORK")
    copy("GetHighlightTexture", "SetHighlightTexture", "HIGHLIGHT")
end
local function buildMenuBar()
    if menuBar or InCombatLockdown() then return end
    local names = (type(MICRO_BUTTONS) == "table" and #MICRO_BUTTONS > 0) and MICRO_BUTTONS or MICRO_NAMES
    local list, seen = {}, {}
    for _, n in ipairs(names) do
        local src = _G[n]
        -- (some buttons have two names, e.g. the talents button: each button is copied once)
        if src and not seen[src] and not MENU_LEAVE_OUT[n] and src.GetObjectType and src:GetObjectType() == "Button" and src:IsShown() then
            seen[src] = true
            list[#list + 1] = src
        end
    end
    -- Two different buttons with the same picture (this version of WoW has two talents buttons):
    -- only the later one is kept (the earlier one did nothing when tapped).
    local function look(b)
        local t = b.GetNormalTexture and b:GetNormalTexture()
        return t and (t:GetAtlas() or t:GetTexture())
    end
    local last = {}
    for i, src in ipairs(list) do
        local ok, key = pcall(look, src)
        if ok and key then last[key] = i end
    end
    local kept = {}
    for i, src in ipairs(list) do
        local ok, key = pcall(look, src)
        if not (ok and key) or last[key] == i then kept[#kept + 1] = src end
    end
    list = kept
    if #list == 0 then return end
    -- A map button, after the quest log's: it "clicks" the zone name over the minimap, which opens
    -- the map the way the M key does (full-screen if it was full-screen last time). The quest log
    -- button always opens it as a window with the quest list.
    local zone = MinimapCluster and MinimapCluster.ZoneTextButton or MinimapZoneTextButton
    local mapAt
    if zone and zone.GetObjectType and zone:GetObjectType() == "Button" then
        mapAt = #list + 1
        for i, src in ipairs(list) do
            if src == QuestLogMicroButton then mapAt = i + 1 end
        end
        table.insert(list, mapAt, zone)
    end
    local size = list[1]
    menuBar = CreateFrame("Frame", "ThorSplitMenuBar", UIParent)
    menuBar:SetFrameStrata("MEDIUM")
    menuBar.buttons = {}
    for i, src in ipairs(list) do
        local b = CreateFrame("Button", "ThorSplitMenuButton" .. i, menuBar, "SecureActionButtonTemplate")
        b:SetAttribute("type", "click")
        b:SetAttribute("clickbutton", src)
        b:RegisterForClicks("AnyUp", "AnyDown")   -- the template acts on the one the game uses
        if i == mapAt then
            b:SetSize(size:GetWidth(), size:GetHeight())   -- like the other buttons
            local w, h = b:GetSize()
            local side = math.min(w, h) * 0.8
            local icon = b:CreateTexture(nil, "ARTWORK")
            icon:SetSize(side, side)
            icon:SetPoint("CENTER")
            icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(icon)
            hl:SetColorTexture(1, 1, 1, 0.25)
        else
            b:SetSize(src:GetWidth(), src:GetHeight())
            pcall(copyLook, b, src)
        end
        menuBar.buttons[i] = b
    end
end
local lastLayout   -- what the menu bar was last laid out for: done again only when that changes
local function layoutMenuBar()
    local inner = MicroMenu or MicroMenuContainer
    local bag = bagButton
    local key = table.concat({ UIParent:GetEffectiveScale(), UIParent:GetLeft() or 0, UIParent:GetTop() or 0,
        UIParent:GetRight() or 0, UIParent:GetBottom() or 0, inner and inner:GetEffectiveScale() or 0,
        bag and bag:IsShown() and (bag:GetLeft() or 0) or 0, bag and bag:IsShown() and (bag:GetBottom() or 0) or 0,
        bag and bag:GetEffectiveScale() or 0 }, " ")
    if key == lastLayout then return end
    lastLayout = key
    local buttons = menuBar.buttons
    local bw, bh = 0, 0
    for _, b in ipairs(buttons) do bw = math.max(bw, b:GetWidth()); bh = math.max(bh, b:GetHeight()) end
    -- as large as WoW's own buttons are shown
    local scale = inner and (inner:GetEffectiveScale() / UIParent:GetEffectiveScale()) or 1
    menuBar:ClearAllPoints()
    -- Always a column, whatever shape the Edit Mode layout gives WoW's own (hidden) bar: a row of
    -- all the buttons does not fit across the bottom screen.
    -- A column at the right edge, from the top (under the backpack button when that is in the
    -- way) down to above the on-screen keyboard button in the bottom-right corner; the icons as
    -- big as fit there, up to 1.3x WoW's own size.
    local ue = UIParent:GetEffectiveScale()
    local top = UIParent:GetTop() - 4                     -- UIParent units
    local bottom = UIParent:GetBottom() + UIParent:GetHeight() * MENU_FREE_BOTTOM
    local n = #buttons
    local cols = 1
    scale = scale * 1.3
    local width = bw * scale
    if bag and bag:IsShown() and bag:GetLeft() then
        local k = bag:GetEffectiveScale() / ue
        if bag:GetRight() * k > UIParent:GetRight() - width - 4 and bag:GetBottom() * k < top + 4
           and bag:GetTop() * k > bottom then
            top = bag:GetBottom() * k - 4                -- start under the backpack button
        end
    end
    local rows = math.ceil(n / cols)
    -- the icons 1.5x bigger again (the player's choice). WoW's buttons have empty space above
    -- and below the picture, so the buttons may overlap a little before the icons get smaller.
    scale = scale * 1.5
    local step = bh
    if rows * step * scale > top - bottom then
        step = math.max(0.7 * bh, (top - bottom) / (rows * scale))
    end
    if rows * step * scale > top - bottom then scale = (top - bottom) / (rows * step) end   -- too tall: smaller
    for i, b in ipairs(buttons) do
        local c, r = math.floor((i - 1) / rows), (i - 1) % rows   -- down the first column, then the next
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", menuBar, "TOPLEFT", c * bw, -r * step)
    end
    menuBar:SetSize(cols * bw, (rows - 1) * step + bh)
    menuBar:SetScale(scale)
    menuBar:SetPoint("TOPRIGHT", UIParent, "BOTTOMRIGHT", -4 / scale, (top - UIParent:GetBottom()) / scale)
end
updateMenuBar = function()
    if InCombatLockdown() then return end
    -- WoW's own bar counts as shown when its character button can be seen (the controller UI
    -- may hide the bar, the buttons or the frame they sit in)
    local own = CharacterMicroButton or MicroMenuContainer
    local want = ThorSplitDB.on and ThorSplitDB.menubar and not (own and own:IsVisible())
    if want then buildMenuBar() end
    if not menuBar then return end
    if want and not pcall(layoutMenuBar) then lastLayout = nil end   -- (a failed layout is tried again)
    menuBar:SetShown(want and true or false)
end
-- (No hooks on WoW's own menu bar: the controller UI shows and hides it, and nothing of the
-- addon should run inside that. A look once a second, from the window check, is enough.)
local function keepMenuBar()
    pcall(oneBagButton)
    updateMenuBar()
end
-- The menu bar a window must leave free: the copy while it is shown, else WoW's own.
menuFrame = function()
    if menuBar and menuBar:IsVisible() then return menuBar end
    return MicroMenuContainer
end

-- The experience bar (and the reputation bar, when shown) sit just above the menu bar while
-- that is a row along the bottom, centred on the bottom screen: dragging it near the bottom edge
-- opens the Plasma panel. Edit Mode or WoW moving it puts it back (except while Edit Mode is
-- open). With the menu bar anywhere else, the bars stay where Edit Mode puts them; and when Edit
-- Mode opens, a bar at an edge or off the screen is brought to the middle so it can be dragged.
local XP_BARS = { "MainStatusTrackingBarContainer", "SecondaryStatusTrackingBarContainer" }
local xpBusy, xpHooked = false, {}
local function placeXpBars()
    local mm = menuFrame()
    if xpBusy or not mm or InCombatLockdown() or not ThorSplitDB.on or ThorSplitDB.xpbar ~= "above"
        or (EditModeManagerFrame and EditModeManagerFrame:IsShown()) then return end
    -- only for a menu row along the bottom
    if not menuIsRow() then return end
    local ue = UIParent:GetEffectiveScale()
    if (mm:GetTop() + mm:GetBottom()) / 2 * mm:GetEffectiveScale()
        > (UIParent:GetTop() + UIParent:GetBottom()) / 2 * ue then return end
    xpBusy = true
    pcall(function()
        local below = mm
        for _, name in ipairs(XP_BARS) do
            local bar = _G[name]
            if bar and bar:IsShown() then
                -- centres in pixels; the offset is in the bar's own units
                local ucx = (UIParent:GetLeft() + UIParent:GetRight()) / 2 * UIParent:GetEffectiveScale()
                local bcx = (below:GetLeft() + below:GetRight()) / 2 * below:GetEffectiveScale()
                bar:ClearAllPoints()
                bar:SetPoint("BOTTOM", below, "TOP", (ucx - bcx) / bar:GetEffectiveScale(), 4)
                below = bar
            end
        end
    end)
    xpBusy = false
end
local function keepXpBars()
    for _, name in ipairs(XP_BARS) do
        local bar = _G[name]
        if bar and not xpHooked[bar] then
            xpHooked[bar] = true
            local function later() if not xpBusy then C_Timer.After(0, placeXpBars) end end
            hooksecurefunc(bar, "SetPoint", later)
            bar:HookScript("OnShow", later)
            bar:HookScript("OnHide", later)
        end
    end
    if EditModeManagerFrame and not xpHooked.edit then
        xpHooked.edit = true
        EditModeManagerFrame:HookScript("OnHide", function() C_Timer.After(0, placeXpBars) end)
        -- Edit Mode opens: bring a bar that is at an edge or off the screen to the middle
        EditModeManagerFrame:HookScript("OnShow", function()
            C_Timer.After(0.2, function()
                if InCombatLockdown() or not ThorSplitDB.on then return end
                local ue = UIParent:GetEffectiveScale()
                local L, R = UIParent:GetLeft() * ue, UIParent:GetRight() * ue
                local B, T = UIParent:GetBottom() * ue, UIParent:GetTop() * ue
                local margin = 30 * ue
                local y = 0
                for _, name in ipairs(XP_BARS) do
                    local bar = _G[name]
                    if bar and bar:IsShown() and bar:GetTop() then
                        local e = bar:GetEffectiveScale()
                        local b, t = bar:GetBottom() * e, bar:GetTop() * e
                        local l, r = bar:GetLeft() * e, bar:GetRight() * e
                        if b < B + margin or t > T - margin or l < L - 2 or r > R + 2 then
                            pcall(function()
                                bar:ClearAllPoints()
                                bar:SetPoint("CENTER", UIParent, "CENTER", 0, y / e)
                            end)
                            y = y - (t - b) - 8
                        end
                    end
                end
            end)
        end)
    end
    placeXpBars()
end

local function apply(quiet)
    if InCombatLockdown() then
        pending = true
        return
    end
    pending = false
    local db = settings()
    local ok, err = pcall(function()
        -- Measure the whole window first: after a /reload the 3D view may still be shrunk.
        WorldFrame:ClearAllPoints()
        WorldFrame:SetAllPoints()
        local fullWidth, fullHeight = WorldFrame:GetWidth(), WorldFrame:GetHeight()
        WorldFrame:ClearAllPoints()
        UIParent:ClearAllPoints()
        if db.on then
            local side, share = layout()
            WorldFrame:SetPoint("TOPLEFT", 0, 0)
            UIParent:SetScale(fitScale() * db.size)
            if side then
                -- 3D world: the left box; UI: the box to its right.
                WorldFrame:SetPoint("BOTTOMRIGHT", -fullWidth * (1 - share), 0)
                UIParent:SetPoint("TOPLEFT", WorldFrame, "TOPRIGHT", 0, 0)
            else
                -- 3D world: the top rows; UI: the area below them.
                WorldFrame:SetPoint("BOTTOMRIGHT", 0, fullHeight * (1 - share))
                UIParent:SetPoint("TOPLEFT", WorldFrame, "BOTTOMLEFT", 0, 0)
            end
            UIParent:SetPoint("BOTTOMRIGHT", nil, "BOTTOMRIGHT", 0, 0)
            scalePages(true)
        else
            WorldFrame:SetAllPoints()
            UIParent:SetScale(baseScale())
            UIParent:SetAllPoints()
            scalePages(false)
        end
    end)
    showMarker(ok and db.on)
    scaleFonts((ok and db.on) and db.text or 1)
    if ok then placeChat() end
    pcall(hookRadial)
    pcall(hookMenus)
    pcall(keepMenuBar)
    pcall(keepXpBars)
    pcall(startContain)
    if not ok then
        say("the game refused the layout: " .. tostring(err))
    elseif not quiet then
        say(db.on and ("ON, UI size " .. db.size .. ", text " .. db.text ..
                       ". /thorsplit scale 1.3 or /thorsplit text 1.3 to resize, /thorsplit off to undo.")
                  or "OFF (normal layout).")
    end
end

local fontsQueued = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")   -- a change asked for during a fight
ev:RegisterEvent("UI_SCALE_CHANGED")       -- WoW's own scale setting resets UIParent
ev:RegisterEvent("DISPLAY_SIZE_CHANGED")
ev:RegisterEvent("ADDON_LOADED")           -- e.g. the talent window loads when first opened
ev:RegisterEvent("PLAYER_ENTERING_WORLD")  -- chat and Edit Mode settle their positions here
ev:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
ev:RegisterEvent("UPDATE_CHAT_WINDOWS")
-- WoW blocking something and blaming an addon: note which action (for ThorSplit's maker)
ev:RegisterEvent("ADDON_ACTION_BLOCKED")
ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")
ev:SetScript("OnEvent", function(_, event, a1, a2)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        ThorSplitDB.blocked = ThorSplitDB.blocked or {}
        if #ThorSplitDB.blocked < 30 then
            table.insert(ThorSplitDB.blocked, string.format("%s %s %s %s", date("%H:%M:%S"),
                event, tostring(a1), tostring(a2)))
        end
        return
    end
    if event == "ADDON_LOADED" then
        pcall(hookRadial)   -- the radial menu may come with a Blizzard add-on that loads later
        pcall(hookMenus)
        if settings().on then
            if InCombatLockdown() then pending = true else scalePages(true) end
            -- fonts that addon brought get the text size too (once all of this moment's loads are in)
            if fontFactor ~= 1 and not fontsQueued then
                fontsQueued = true
                C_Timer.After(0, function() fontsQueued = false; scaleFonts(fontFactor) end)
            end
        end
    elseif event == "PLAYER_LOGIN" then
        ThorSplitDB.menudiag = nil   -- (old versions' report)
        ThorSplitDB.found = nil   -- the last /thorsplit find list, already saved to disk
        ThorSplitDB.blocked = nil
        -- 0.37 put a corner on an invisible frame (where raid warnings show): forget its size
        if ThorSplitDB.win then ThorSplitDB.win.PrivateRaidBossEmoteFrameAnchor = nil end
        apply(false)
        if not ThorSplitDB.layoutHint and ns.layout and ns.layout.text ~= "" then
            ThorSplitDB.layoutHint = true   -- (said once)
            say("to place the action bars, unit frames and minimap for the bottom screen, type " ..
                "/thorsplit layout import")
        end
        C_Timer.After(5, function() pcall(keepMenuBar) end)
    elseif event == "PLAYER_ENTERING_WORLD" or event == "EDIT_MODE_LAYOUTS_UPDATED"
        or event == "UPDATE_CHAT_WINDOWS" then
        C_Timer.After(0.5, placeChat)
    elseif event == "PLAYER_REGEN_ENABLED" then
        -- a window opened during the fight sits where WoW put it: fill the screen now
        if pending then apply(true) elseif settings().on then scalePages(true); pcall(keepMenuBar) end
    else
        C_Timer.After(0, function() apply(true) end)  -- after WoW has applied its own change
    end
end)

-- ThorSplit's Edit Mode layout (unit frames, action bars, minimap... placed for the bottom
-- screen). "/thorsplit layout import" adds it as an account layout named ThorSplit and makes it
-- the one in use, the way Edit Mode's own Import does; a /reload then loads it cleanly (Edit Mode
-- changed from an addon should not stay loaded, or WoW may block actions later). Only on request:
-- a player's own layouts are never changed or removed.
local LAYOUT_NAME = "ThorSplit"
local function presetCount()
    return Enum and Enum.EditModePresetLayoutsMeta and Enum.EditModePresetLayoutsMeta.NumValues or 2
end
local function importLayout()
    if InCombatLockdown() then say("not during combat"); return end
    if EditModeManagerFrame and EditModeManagerFrame:IsShown() then say("close Edit Mode first"); return end
    local text = ns.layout and ns.layout.text
    if not (text and text ~= "" and C_EditMode and C_EditMode.ConvertStringToLayoutInfo
            and EditModePresetLayoutManager and Enum and Enum.EditModeLayoutType) then
        say("this version of WoW cannot import ThorSplit's layout here; set it up in Edit Mode")
        return
    end
    local new = C_EditMode.ConvertStringToLayoutInfo(text)
    local info = C_EditMode.GetLayouts()
    if not (new and info and info.layouts) then say("the layout could not be read"); return end
    local account = Enum.EditModeLayoutType.Account
    -- like Edit Mode: WoW's own layouts first, then the account layouts, then the character ones
    local layouts = EditModePresetLayoutManager:GetCopyOfPresetLayouts()
    local at = #layouts + 1
    for _, l in ipairs(info.layouts) do
        if l.layoutName == LAYOUT_NAME then
            say("you already have a layout named " .. LAYOUT_NAME .. ": pick it in Edit Mode")
            return
        end
        layouts[#layouts + 1] = l
        if l.layoutType == account then at = #layouts + 1 end
    end
    new.layoutType, new.layoutName = account, LAYOUT_NAME
    table.insert(layouts, at, new)
    info.layouts, info.activeLayout = layouts, at
    C_EditMode.SaveLayouts(info)
    if C_EditMode.OnLayoutAdded then C_EditMode.OnLayoutAdded(at, true, true)
    else C_EditMode.SetActiveLayout(at) end
    say("added the " .. LAYOUT_NAME .. " layout and switched to it. Type /reload to finish.")
end
local function exportLayout()
    local info = C_EditMode and C_EditMode.GetLayouts()
    local active = info and info.layouts and info.layouts[(info.activeLayout or 0) - presetCount()]
    if not active then say("the layout in use is one of WoW's own: nothing to save"); return end
    ThorSplitDB.layoutExport = { name = active.layoutName, text = C_EditMode.ConvertLayoutInfoToString(active) }
    say("saved the layout \"" .. tostring(active.layoutName) .. "\" for ThorSplit's maker; it is written at the next /reload")
end

SLASH_THORSPLIT1 = "/thorsplit"
SlashCmdList.THORSPLIT = function(arg)
    local db = settings()
    local cmd, rest = (arg or ""):lower():match("^(%S*)%s*(.-)$")
    if cmd == "off" then db.on = false
    elseif cmd == "on" then db.on = true
    elseif cmd == "scale" then
        local n = tonumber(rest)
        if not n or n < 0.5 or n > 3 then
            say("usage: /thorsplit scale 1.2  (between 0.5 and 3; 1 = the default UI just fits)")
            return
        end
        db.size = n
    elseif cmd == "text" then
        local n = tonumber(rest)
        if not n or n < 0.8 or n > 2 then
            say("usage: /thorsplit text 1.3  (between 0.8 and 2; 1 = WoW's own text size)")
            return
        end
        db.text = n
    elseif cmd == "find" then
        -- in 5 seconds, list the shown windows that stick out past the bottom screen's edges
        say("listing windows that stick out in 5 seconds...")
        C_Timer.After(5, function()
            local ue = UIParent:GetEffectiveScale()
            local L, R = UIParent:GetLeft() * ue, UIParent:GetRight() * ue
            local B, T = UIParent:GetBottom() * ue, UIParent:GetTop() * ue
            local n, f = 0, EnumerateFrames()
            ThorSplitDB.found = {}
            while f do
                local ok, line = pcall(function()
                    if not f:IsVisible() or f == UIParent or f == WorldFrame then return end
                    local name = f:GetName() or "(no name)"
                    local p = f:GetParent()
                    if p and p ~= UIParent and p ~= SettingsPanel then return end
                    local e = f:GetEffectiveScale()
                    local l, r, b, t = f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
                    if not l then return end
                    l, r, b, t = l * e, r * e, b * e, t * e
                    if l < L - 2 or r > R + 2 or b < B - 2 or t > T + 2 then
                        local pt, rel, rpt = f:GetPoint(1)
                        return string.format("%s  (%s to %s %s, %dx%d, parent %s, %s%s)", name,
                            tostring(pt), rel and (rel.GetName and rel:GetName() or "?") or "screen",
                            tostring(rpt), (r - l), (t - b),
                            p and (p:GetName() or "?") or "none", f:GetFrameStrata(),
                            f:IsProtected() and ", protected" or "")
                    end
                end)
                if ok and line then
                    say(line); n = n + 1
                    table.insert(ThorSplitDB.found, line)
                end
                f = EnumerateFrames(f)
            end
            -- everything shown over ThorSplit's menu bar (to track down stray icons)
            if menuBar and menuBar:IsVisible() then
                local be = menuBar:GetEffectiveScale()
                local ml, mr = menuBar:GetLeft() * be, menuBar:GetRight() * be
                local mb, mt = menuBar:GetBottom() * be, menuBar:GetTop() * be
                local over, g = 0, EnumerateFrames()
                while g and over < 60 do
                    local ok, line = pcall(function()
                        if not g:IsVisible() or g == UIParent or g == WorldFrame then return end
                        local p = g
                        while p do if p == menuBar then return end; p = p:GetParent() end
                        local e = g:GetEffectiveScale()
                        local l, r, b, t = g:GetLeft(), g:GetRight(), g:GetBottom(), g:GetTop()
                        if not l then return end
                        l, r, b, t = l * e, r * e, b * e, t * e
                        if r - l > 400 or t - b > 400 then return end   -- big panels
                        if r < ml or l > mr or t < mb or b > mt then return end
                        local par = g:GetParent()
                        return string.format("over menu: %s (%s) parent %s, %s %d, mouse %s, %dx%d at %d,%d",
                            g:GetName() or "(no name)", g:GetObjectType(),
                            par and (par:GetName() or "?") or "none", g:GetFrameStrata(), g:GetFrameLevel(),
                            tostring(g:IsMouseEnabled()), r - l, t - b, l, b)
                    end)
                    if ok and line then over = over + 1; table.insert(ThorSplitDB.found, line) end
                    g = EnumerateFrames(g)
                end
                table.insert(ThorSplitDB.found, string.format("menu bar at %d,%d %dx%d", ml, mb, mr - ml, mt - mb))
            end
            for f, grip in pairs(grips) do
                pcall(function()
                    table.insert(ThorSplitDB.found, string.format("grips: %s shown=%s grip=%s",
                        f:GetName() or "?", tostring(f:IsVisible()), tostring(grip:IsVisible())))
                end)
            end
            say(n .. " found. Done: you can /reload now (that saves the list for ThorSplit's maker).")
        end)
        return
    elseif cmd == "menutext" then
        local n = tonumber(rest)
        if not n or n < 0.8 or n > 2 then
            say("usage: /thorsplit menutext 1.3  (between 0.8 and 2; settings and quest list only)")
            return
        end
        db.menutext = n
        say("settings and quest list text " .. n .. ")")
        return
    elseif cmd == "xpbar" then
        if rest ~= "above" and rest ~= "game" then
            say("usage: /thorsplit xpbar above  or  /thorsplit xpbar game")
            return
        end
        db.xpbar = rest
        if rest == "game" then say("experience bar: left to Edit Mode (a /reload puts it back there)") end
    elseif cmd == "bagsize" then
        local n = tonumber(rest)
        if not n or n < 0.5 or n > 4 then
            say("usage: /thorsplit bagsize 1.5  (between 0.5 and 4)")
            return
        end
        db.bagsize = n
        if bagButton then placeBagButton() end
        return
    elseif cmd == "bags" then
        if rest == "reset" then
            db.bagpos = nil
            if bagButton then placeBagButton() end
            return
        elseif rest ~= "one" and rest ~= "all" then
            say("usage: /thorsplit bags one  |  bags all  |  bags reset")
            return
        end
        db.onebag = (rest == "one")
    elseif cmd == "menubar" then
        if rest ~= "on" and rest ~= "off" then
            say("usage: /thorsplit menubar on  or  /thorsplit menubar off  (now " ..
                (db.menubar and "on" or "off") .. ")")
            return
        end
        db.menubar = (rest == "on")
        if not db.menubar then say("menu bar: left to the game (a /reload puts it back how WoW wants)") end
    elseif cmd == "grips" then
        if rest ~= "on" and rest ~= "off" then
            say("usage: /thorsplit grips on  or  /thorsplit grips off")
            return
        end
        db.grips = (rest == "on")
        for f in pairs(grips) do pcall(refreshGrips, f) end
        return
    elseif cmd == "windows" then
        if rest ~= "reset" then
            say("usage: /thorsplit windows reset")
            return
        end
        if InCombatLockdown() then say("not during combat"); return end
        db.win = {}
        for f in pairs(grips) do
            if f:IsShown() then pcall(fillWindow, f) end
        end
        db.win = {}   -- (empty, not missing: missing means "a new install", which gets the defaults)
        say("windows back to their automatic size and place")
        return
    elseif cmd == "layout" then
        if rest == "import" then pcall(importLayout)
        elseif rest == "export" then pcall(exportLayout)
        else say("usage: /thorsplit layout import  (ThorSplit's screen layout)  or  layout export") end
        return
    elseif cmd == "chat" then
        if rest ~= "top" and rest ~= "bottom" then
            say("usage: /thorsplit chat top  or  /thorsplit chat bottom")
            return
        end
        db.chat = rest
    else
        -- anything else (a typo) only shows the commands: it never switches the layout
        say("commands: /thorsplit on | off | scale 1.3 | text 1.4 | menutext 1.3 | menubar on|off | bags one|all | bagsize 1.5 | xpbar above|game | grips on|off | windows reset | layout import | chat top|bottom" ..
            "  (now " .. (db.on and "ON" or "OFF") .. ")")
        return
    end
    if InCombatLockdown() then say("will apply when combat ends") end
    apply(false)
end
