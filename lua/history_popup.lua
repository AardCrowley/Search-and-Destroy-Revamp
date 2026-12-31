-- history_popup.lua (Search & Destroy)
-- The statistics window: every statistics tile for each tab, whatever the main
-- window is showing. Open with 'snd stats win' or 'snd history win'.
-- Dependencies: window.lua (xg_stat_blocks, xg_apply_fonts_to, xg_palette),
-- history.lua (history_activity_panel).

require "movewindow"
require "scrollbar"

local HP_WIN     = "snd_hp"
local HP_MIN_W   = 300
local HP_MIN_H   = 220
local HP_DEF_W   = 460
local HP_DEF_H   = 560
local HP_PAD     = 6
local HP_SB_W    = 10
-- Hotspots are matched in name order: this one has to come last, as it lies
-- under the others.
local HP_BODY_HS = "zz_snd_hp_body"

local TABS = {
    { key = "quest", label = "Quest" },
    { key = "cp",    label = "CP" },
    { key = "gq",    label = "GQ" },
}

local _hp_created = false
local _hp_width   = HP_DEF_W
local _hp_height  = HP_DEF_H
local _hp_tab     = "quest"
local _hp_scroll  = 0
local _hp_max_off = 0
local _hp_sb      = nil
local _hp_spots   = {}
local _hp_winfo   = nil
local _hp_drag_x, _hp_drag_y = 0, 0
local _hp_drawn = ""      -- the 'ago' text and day on screen

local function history_type(tab)
    if tab == "cp" then return HISTORY_TYPE_CP end
    if tab == "gq" then return HISTORY_TYPE_GQ end
    return HISTORY_TYPE_QUEST
end

-- The tabs the main window offers: CP and GQ can be switched off.
local function shown_tabs()
    local out = {}
    for _, t in ipairs(TABS) do
        if t.key == "quest" or snd_get_setting("tab_show_" .. t.key, "on") ~= "off" then
            out[#out + 1] = t
        end
    end
    return out
end

local function clear_spots()
    for _, id in ipairs(_hp_spots) do WindowDeleteHotspot(HP_WIN, id) end
    _hp_spots = {}
end

local function add_spot(id, x1, y1, x2, y2, up, tip, cursor)
    _hp_spots[#_hp_spots + 1] = id
    WindowDeleteHotspot(HP_WIN, id)
    WindowAddHotspot(HP_WIN, id, x1, y1, x2, y2, "", "", "", "", up or "",
        tip or "", cursor or miniwin.cursor_arrow or 0, 0)
end

-- What time alone can change: the 'ago' text and the day Today counts from.
local function time_stamp(data)
    return tostring(type(xg_ago_text) == "function" and xg_ago_text(data)) ..
           "/" .. tostring(data and data.day)
end

-- Everything under the tabs, as blocks of { h = height, draw = function(y) }.
local function body_blocks(view, fonts)
    local htype = history_type(_hp_tab)
    local data = type(history_activity_panel) == "function" and history_activity_panel(htype)
    _hp_drawn = time_stamp(data)
    if data then return xg_stat_blocks(data, _hp_tab, view) end
    local P = xg_palette()
    return { { h = 24, draw = function(y)
        WindowText(HP_WIN, fonts.small, "No statistics yet.", HP_PAD + 6, y + 4,
                   view.width - HP_PAD, 0, P.dim, false)
    end } }
end

function hp_draw()
    if not _hp_created then return end
    local f1, f2, f3 = xg_apply_fonts_to(HP_WIN)
    local fonts = { normal = f1, bold = f2, small = f3 }
    clear_spots()

    local P = xg_palette()
    local font_h = Theme.TextHeight(HP_WIN, fonts.normal)
    local _, body_top = Theme.BodyMetrics(HP_WIN, fonts.normal, font_h, 1)
    local lh = WindowFontInfo(HP_WIN, fonts.normal, 1) or 14
    WindowRectOp(HP_WIN, 2, 0, body_top, _hp_width, _hp_height, P.bg)

    -- Tabs
    local tabs = shown_tabs()
    local present = false
    for _, t in ipairs(tabs) do present = present or t.key == _hp_tab end
    if not present then _hp_tab = "quest" end
    local tab_top, tab_bot = body_top + 3, body_top + lh + 11
    local tab_w = (_hp_width - 2 * HP_PAD) / #tabs
    for i, t in ipairs(tabs) do
        local x1 = math.floor(HP_PAD + (i - 1) * tab_w)
        local x2 = math.floor(HP_PAD + i * tab_w) - 4
        local active = t.key == _hp_tab
        local font = active and fonts.bold or fonts.normal
        xg_round_box(HP_WIN, x1, tab_top, x2, tab_bot, active and P.sel or P.panel, P.edge)
        local tw = WindowTextWidth(HP_WIN, font, t.label)
        WindowText(HP_WIN, font, t.label, x1 + math.max(4, math.floor((x2 - x1 - tw) / 2)),
                   tab_top + 4, x2 - 3, 0, active and P.text or P.muted, false)
        add_spot("snd_hp_tab_" .. t.key, x1, tab_top, x2, tab_bot, "snd_hp_tab_click",
                 "Show " .. t.label .. " statistics", miniwin.cursor_hand)
    end

    local top, bottom = tab_bot + 4, _hp_height - 14

    -- Measure first: whether a scrollbar is needed decides the width.
    local function layout(width)
        local spots = {}
        return body_blocks({ win = HP_WIN, width = width, spots = spots, reset = "snd_hp_reset_click" },
                           fonts), spots
    end
    local blocks, spots = layout(_hp_width)
    local total = 0
    for _, b in ipairs(blocks) do total = total + b.h end
    local need_sb = total > bottom - top
    if need_sb then blocks, spots = layout(_hp_width - HP_SB_W - 2) end

    -- The last position is the first one from which everything left fits.
    local max_off, rest = 0, 0
    for i = #blocks, 1, -1 do
        rest = rest + blocks[i].h
        if rest > bottom - top then max_off = math.min(i, #blocks - 1); break end
    end
    _hp_max_off = max_off
    _hp_scroll = math.max(0, math.min(_hp_scroll, max_off))

    local y = top
    for i = _hp_scroll + 1, #blocks do
        if y + blocks[i].h > bottom + 4 then break end
        blocks[i].draw(y)
        y = y + blocks[i].h
    end

    add_spot(HP_BODY_HS, 0, top, _hp_width - (need_sb and HP_SB_W + 6 or 0), bottom, "snd_hp_menu")
    for _, id in ipairs(spots) do _hp_spots[#_hp_spots + 1] = id end
    for _, id in ipairs(_hp_spots) do WindowScrollwheelHandler(HP_WIN, id, "snd_hp_scroll") end

    if need_sb then
        local x = _hp_width - HP_PAD - HP_SB_W
        -- Ending above the resize grip, which would otherwise lie under its arrow.
        local sb_bottom = bottom - 6
        if not _hp_sb then
            _hp_sb = ScrollBar.new(HP_WIN, "hp", x, top, x + HP_SB_W, sb_bottom)
            _hp_sb:addUpdateCallback(nil, function(step)
                _hp_scroll = step - 1
                hp_draw()
            end)
        else
            _hp_sb:setRect(x, top, x + HP_SB_W, sb_bottom)
        end
        _hp_sb:setScroll(_hp_scroll + 1, math.max(1, #blocks - max_off), #blocks, true)
        _hp_sb:draw(true)
    elseif _hp_sb then
        _hp_sb.keepscrolling = ""
        _hp_sb:unInit()
        _hp_sb = nil
    end

    Theme.DressWindow(HP_WIN, fonts.normal, snd_title("SnD Statistics"))
    Theme.AddResizeTag(HP_WIN, 1, nil, nil,
        "snd_hp_resize_dn", "snd_hp_resize_mv", "snd_hp_resize_up")

    -- [x] on the title bar, left of Window Dock's own button when there is one.
    local right = _hp_width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(HP_WIN, "0mwdock_" .. HP_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(HP_WIN, fonts.normal, "[x]") - 6
    local ty = math.max(0, math.floor((body_top - lh) / 2))
    xg_round_box(HP_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(HP_WIN, fonts.normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    add_spot("snd_hp_close", x1, 0, right, body_top, "snd_hp_close_click",
             "Close Statistics", miniwin.cursor_hand)

    Repaint()
end

-- ─── PUBLIC API ──────────────────────────────────────────────────────────────

function hp_is_open()
    return _hp_created and WindowInfo(HP_WIN, 5) and true or false
end

function hp_draw_if_open()
    if hp_is_open() then hp_draw() end
end

-- Called by the quest timer: redraws only when the time shown has moved on.
function hp_tick()
    if not hp_is_open() or type(history_activity_panel) ~= "function" then return end
    if time_stamp(history_activity_panel(history_type(_hp_tab))) ~= _hp_drawn then hp_draw() end
end

-- tab: "quest" | "cp" | "gq"; defaults to the one the main window is showing.
function hp_open(tab)
    tab = tab or (type(xg_get_active_tab) == "function" and xg_get_active_tab())
    if tab == "quest" or tab == "cp" or tab == "gq" then _hp_tab = tab end

    if not _hp_created then
        local sx = tonumber(GetInfo(281)) or 1920
        local sy = tonumber(GetInfo(280)) or 1080
        _hp_width  = math.max(HP_MIN_W, tonumber(GetVariable("snd_hp_w")) or HP_DEF_W)
        _hp_height = math.max(HP_MIN_H, tonumber(GetVariable("snd_hp_h")) or HP_DEF_H)
        _hp_winfo = movewindow.install(HP_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_hp_menu },
            { x = math.max(0, math.floor((sx - _hp_width) / 2)),
              y = math.max(0, math.floor((sy - _hp_height) / 2)) })
        WindowCreate(HP_WIN, _hp_winfo.window_left, _hp_winfo.window_top,
            _hp_width, _hp_height, _hp_winfo.window_mode, _hp_winfo.window_flags,
            Theme.SECONDARY_BODY)
        _hp_created = true
    end

    _hp_scroll = 0
    WindowShow(HP_WIN, true)
    hp_draw()
    if type(z_order_boost) == "function" then z_order_boost(HP_WIN) end
end

function hp_close()
    if _hp_created then WindowShow(HP_WIN, false) end
end

function hp_toggle()
    if hp_is_open() then hp_close() else hp_open() end
end

function hp_save_state()
    if not _hp_created then return end
    movewindow.save_state(HP_WIN)
    SetVariable("snd_hp_w", tostring(_hp_width))
    SetVariable("snd_hp_h", tostring(_hp_height))
end

function hp_destroy()
    if not _hp_created then return end
    if WindowInfo(HP_WIN, 1) then WindowDelete(HP_WIN) end
    _hp_created, _hp_sb, _hp_spots = false, nil, {}
end

function hp_reset_position()
    if not _hp_created then return end
    _hp_winfo.window_left, _hp_winfo.window_top = 0, 0
    WindowPosition(HP_WIN, 0, 0, _hp_winfo.window_mode, _hp_winfo.window_flags)
end

function snd_hp_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(HP_WIN, flags)
end

-- ─── HOTSPOT CALLBACKS ───────────────────────────────────────────────────────

function snd_hp_tab_click(flags, hotspot_id)
    if snd_hp_menu(flags) then return end
    local key = tostring(hotspot_id):match("^snd_hp_tab_(%a+)$")
    if not key then return end
    _hp_tab, _hp_scroll = key, 0
    hp_draw()
end

function snd_hp_reset_click(flags, hotspot_id)
    if snd_hp_menu(flags) then return end
    if utils.msgbox("Start these totals again from now?\n\nNo history is deleted.",
                    "Search & Destroy", "yesno", "?", 2) ~= "yes" then
        return
    end
    if type(history_stats_reset) == "function" then history_stats_reset(history_type(_hp_tab)) end
    xg_draw_window()
    hp_draw_if_open()
end

function snd_hp_close_click(flags)
    if snd_hp_menu(flags) then return end
    hp_close()
end

function snd_hp_scroll(flags, hotspot_id)
    local step = bit.band(flags or 0, 0x100) ~= 0 and 3 or -3
    local to = math.max(0, math.min(_hp_max_off, _hp_scroll + step))
    if to == _hp_scroll then return end
    _hp_scroll = to
    if _hp_sb then _hp_sb.step = to + 1 end
    hp_draw()
end

function snd_hp_resize_dn()
    _hp_drag_x, _hp_drag_y = WindowInfo(HP_WIN, 17), WindowInfo(HP_WIN, 18)
end

function snd_hp_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local x, y = WindowInfo(HP_WIN, 17), WindowInfo(HP_WIN, 18)
    _hp_width  = math.max(HP_MIN_W, _hp_width  + x - _hp_drag_x)
    _hp_height = math.max(HP_MIN_H, _hp_height + y - _hp_drag_y)
    _hp_drag_x, _hp_drag_y = x, y
    WindowResize(HP_WIN, _hp_width, _hp_height, Theme.SECONDARY_BODY)
    hp_draw()
end

function snd_hp_resize_up()
    SetVariable("snd_hp_w", tostring(_hp_width))
    SetVariable("snd_hp_h", tostring(_hp_height))
    hp_draw()
    SaveState()
end
