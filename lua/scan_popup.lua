-- scan_popup.lua (Search & Destroy)
-- The scan window ('xset smartscan window'): where the last scan saw your
-- target.
-- Dependencies: window.lua (xg_apply_fonts_to, xg_palette, xg_round_box).

require "movewindow"

local SC_WIN      = "snd_sc"
local SC_W        = 300
local SC_PAD      = 6
local SC_MAX_ROWS = 12

local _created = false
local _winfo   = nil
local _hits    = {}
local _room    = nil    -- where the scan was made
local _moved   = false  -- its directions are from another room

local function is_shown()
    return _created and WindowInfo(SC_WIN, 5) and true or false
end

local function draw()
    local normal, bold, small = xg_apply_fonts_to(SC_WIN)
    local P = xg_palette()
    local lh = Theme.TextHeight(SC_WIN, normal)
    local row_h = lh + 4
    local _, top = Theme.BodyMetrics(SC_WIN, normal, lh, 1)
    local shown = math.min(#_hits, SC_MAX_ROWS)
    local height = top + 4 + (math.max(1, shown) + (_moved and 1 or 0)) * row_h + 4

    WindowResize(SC_WIN, SC_W, height, P.bg)
    WindowRectOp(SC_WIN, miniwin.rect_fill, 0, 0, SC_W, height, P.bg)

    local y = top + 4
    if #_hits == 0 then
        WindowText(SC_WIN, small, "No target in sight.", SC_PAD, y + 2, SC_W - SC_PAD, 0, P.dim, false)
    end
    for k = 1, shown do
        local h = _hits[k]
        WindowText(SC_WIN, bold, h.where, SC_PAD, y + 2, SC_PAD + 78, 0, P.text, false)
        WindowText(SC_WIN, normal, "[" .. h.tag .. "] " .. h.mob, SC_PAD + 84, y + 2,
                   SC_W - SC_PAD, 0, P.text, false)
        y = y + row_h
    end
    if _moved then
        WindowText(SC_WIN, small, "You have moved since this scan.", SC_PAD, y + 2,
                   SC_W - SC_PAD, 0, P.dim, false)
    end

    Theme.DressWindow(SC_WIN, normal, "SnD Scan")

    -- Left of Window Dock's own button when there is one.
    local right = SC_W - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(SC_WIN, "0mwdock_" .. SC_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(SC_WIN, normal, "[x]") - 6
    local ty = math.max(0, math.floor((top - lh) / 2))
    xg_round_box(SC_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(SC_WIN, normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    WindowDeleteHotspot(SC_WIN, "snd_sc_close")
    WindowAddHotspot(SC_WIN, "snd_sc_close", x1, 0, right, top, "", "", "", "",
        "snd_sc_close_click", "Close the scan window", miniwin.cursor_hand, 0)

    Repaint()
end

-- hits: { { where = "2 North", mob = "...", tag = "CP" }, ... } from one scan.
-- A scan that saw the target opens the window; one that did not only updates it.
function scan_popup_show(hits)
    _hits = hits or {}
    _room, _moved = gmcp("room.info.num"), false
    if #_hits == 0 and not is_shown() then return end
    if not _created then
        local sx = tonumber(GetInfo(281)) or 1920
        _winfo = movewindow.install(SC_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, nil,
            { x = math.max(0, sx - SC_W - 40), y = 380 })
        WindowCreate(SC_WIN, _winfo.window_left, _winfo.window_top, SC_W, 100,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    WindowShow(SC_WIN, true)
    draw()
end

function scan_popup_on_room(rmid)
    if _moved or not is_shown() or tostring(rmid) == tostring(_room) then return end
    _moved = true
    draw()
end

function scan_popup_hide()
    _hits = {}
    if is_shown() then WindowShow(SC_WIN, false) end
end

function snd_sc_close_click()
    scan_popup_hide()
end

function scan_popup_save_state()
    if _created then movewindow.save_state(SC_WIN) end
end

function scan_popup_destroy()
    if not _created then return end
    if WindowInfo(SC_WIN, 1) then WindowDelete(SC_WIN) end
    _created = false
end
