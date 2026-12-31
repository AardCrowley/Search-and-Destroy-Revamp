-- window.lua  (Search & Destroy)
-- Miniwindow: QST / CP / GQ tabs with themed chrome.
-- Dependencies: constants.lua, util.lua, db.lua, settings.lua, history.lua
-- MUSHClient packages used: aard_register_z_on_create, mw_theme_base,
--   movewindow, copytable, scrollbar, commas

require "aard_register_z_on_create"
require "mw_theme_base"
require "movewindow"
require "copytable"
require "scrollbar"
require "commas"

-- ─── WINDOW IDENTITY ─────────────────────────────────────────────────────────

-- Built here as well as in the plugin file: modules update on their own, so an
-- older plugin file may not define the same name.
local win = "snd_window_" .. GetPluginID()

-- movewindow saves the position under the window's name. Earlier names were
-- the bare plugin id (6.0) and "sd_window_<id>" (v5); carry that position over
-- once so the window stays where the player put it. All keys come from the
-- newest old name that has any, and a position under the new name always wins.
local function adopt_legacy_window_position()
    local current = "mw_" .. win .. "_"
    if tonumber(GetVariable(current .. "windowx")) then return end
    for _, old_name in ipairs{ GetPluginID(), "sd_window_" .. GetPluginID() } do
        local legacy = "mw_" .. old_name .. "_"
        if tonumber(GetVariable(legacy .. "windowx")) then
            for _, key in ipairs{ "windowx", "windowy", "windowflags" } do
                local old = tonumber(GetVariable(legacy .. key))
                if old then SetVariable(current .. key, tostring(old)) end
            end
            return
        end
    end
end

-- ─── CONSTANTS ───────────────────────────────────────────────────────────────

local DEFAULT_W    = 539
local DEFAULT_H    = 320
local DEFAULT_X    = 0
local DEFAULT_Y    = 0
local MIN_W        = 240
local MIN_H        = 140

local PAD_LEFT     = 6
local PAD_TOP      = 4
local PAD_RIGHT    = 6
local PAD_BOTTOM   = 4

local TAB_H_MIN    = 24
local INFO_H_MIN   = 24

local TNL_STEP     = 100
local FONT_ID      = "snd_font"
local FONT_B       = "snd_font_b"   -- bold: active tab, quest mob, headings
local FONT_S       = "snd_font_s"   -- small: column headings
local EDGE_W       = 2
local ROW_PAD      = 3    -- pixels of padding above and below each target-row's text
local SCROLLBAR_W  = 10

-- MUSHclient colour numbers are 0xBBGGRR, so colours are built from their
-- red, green and blue parts rather than written as hex.
local function rgb(r, g, b) return r + g * 256 + b * 65536 end

-- Difficulty color scale (1-5), indexed by entry.difficulty
-- (mob rating where set, else the area's).
-- Matches the palette used by 'xset area list' (Search_and_Destroy.xml).
local DIFF_COLS = {
    rgb(112, 128, 144),  -- 1: default/dim
    rgb( 68, 204,  68),  -- 2: green
    rgb(255, 204,   0),  -- 3: yellow
    rgb(255, 136,   0),  -- 4: orange
    rgb(255,  51,  51),  -- 5: red
}
local EXPRESS_GOLD = rgb(255, 215, 0)

-- ─── MODULE STATE ────────────────────────────────────────────────────────────

local windowinfo        = nil
local _width            = DEFAULT_W
-- Pixels claimed by the optional columns at the last draw, so a change in the
-- column set can be turned into a change in window width.
local _col_fixed_w      = nil
local _height           = DEFAULT_H
local _min_expand_h     = DEFAULT_H   -- floor for expand-mode shrink; updated on manual resize

-- 'xset win max|expand' / 'min|collapse': whether the window is rolled up
-- to just beneath the info (TNL) bar, and the height to restore on expand.
local _collapsed        = false
local _pre_collapse_h   = nil
local _screen_w         = 0
local _screen_h         = 0
-- Where the player put the window, and where it is shown instead while that
-- spot is out of view.
local _home, _rescued, _rescue_told
local _scale            = 1.0
local _resize_sx        = 0
local _resize_sy        = 0

local _cp_list          = {}
local _gq_list          = {}
local _active_tab       = "quest"
local _scroll_offset    = { cp = 0, gq = 0 }
local _scrollbar        = nil
local _drag_start_h           -- height when the resize grip was pressed
local _quest_grew             -- the quest tab sized the window for its tiles
local _drawn_day              -- the day the tiles' Today figures were drawn for
local _drawn_ago              -- the 'ago' text on screen
local _grip_restore     = nil   -- rolled-up state, until the grip is really dragged
local _list_max_off     = 0     -- furthest the list drawn last can scroll

-- Quest tab flash: set by xg_flash_quest_tab() when a quest event fires
-- while the player is looking at cp/gq (see quest_status_gmcp in targets.lua,
-- which no longer forces the tab switch mid-activity, and calls this instead
-- so the event is still noticed). _quest_flash_until is an os.time() deadline;
-- quest_flash_timer ticks _quest_flash_on between draws until that passes.
local _quest_flash_until = nil
local _quest_flash_on    = false

local _active_font_name = ""
local _active_font_size = 0

local _row_hotspot_ids  = {}

local _info_hotspot_ids = {}
local _last_reward      = nil

-- ─── TAB DEFINITIONS ─────────────────────────────────────────────────────────

local TABS = {
    { key = "quest", label = "QST", hs = "snd_tab_quest", tooltip = "Quest target"         },
    { key = "cp",    label = "CP",  hs = "snd_tab_cp",    tooltip = "Campaign targets"     },
    { key = "gq",    label = "GQ",  hs = "snd_tab_gq",    tooltip = "Global Quest targets" },
}

-- ─── FORWARD DECLARATIONS ────────────────────────────────────────────────────
-- draw_list and redraw_list_area reference each other; declare locals so both
-- function bodies can capture the variable as an upvalue.

local draw_list
local redraw_list_area

-- ─── PUBLIC INTERFACE ────────────────────────────────────────────────────────

-- Which tab is currently showing. Used by xcp (navigation.lua) to decide
-- which activity a bare 'xcp' means when the player is on both a campaign
-- and a gquest at once and current_activity (whichever was checked last)
-- does not agree with what they are actually looking at.
function xg_get_active_tab()
    return _active_tab
end

function xg_set_active_tab(tab)
    if tab == "cp" or tab == "gq" or tab == "quest" then
        _active_tab = tab
        if tab == "quest" then xg_stop_quest_flash() end
        xg_draw_window()
    end
end

-- Called when a quest event fires but the tab switch to it was suppressed
-- because the player is mid-campaign or mid-gquest (quest_status_gmcp,
-- targets.lua). A no-op if the quest tab is already showing -- there is
-- nothing to draw attention to that isn't already on screen.
function xg_flash_quest_tab()
    if _active_tab == "quest" then return end
    _quest_flash_until = os.time() + 5
    _quest_flash_on    = true
    if type(EnableTimer) == "function" then EnableTimer("quest_flash_timer", true) end
    xg_draw_window()
end

-- Called by quest_flash_timer (every second) to alternate the tab color, and
-- by xg_stop_quest_flash to cut it short (e.g. the player clicked the tab
-- themselves, or switched some other way -- see xg_set_active_tab above).
function xg_stop_quest_flash()
    _quest_flash_until = nil
    _quest_flash_on    = false
    if type(EnableTimer) == "function" then EnableTimer("quest_flash_timer", false) end
end

function quest_flash_tick()
    if not _quest_flash_until or os.time() >= _quest_flash_until then
        xg_stop_quest_flash()
    else
        _quest_flash_on = not _quest_flash_on
    end
    xg_draw_window()
end

function xg_attach_tag_marks()
    if type(attach_tag_marks) ~= "function" then return end
    attach_tag_marks(_cp_list)
    attach_tag_marks(_gq_list)
end

-- Another character: nothing of the last one's lists, reward or place is kept.
function xg_reset_character_state()
    _cp_list, _gq_list = {}, {}
    _last_reward = nil
    _scroll_offset = { cp = 0, gq = 0 }
    _active_tab = "quest"
    if type(xg_stop_quest_flash) == "function" then xg_stop_quest_flash() end
    xg_draw_window()      -- which does nothing while there is no window
end

function xg_update_target_list(activity, list)
    if activity == "cp" then
        _cp_list           = list or {}
        _scroll_offset.cp  = 0
        _active_tab        = "cp"
        _last_reward       = nil
    elseif activity == "gq" then
        _gq_list           = list or {}
        _scroll_offset.gq  = 0
        _active_tab        = "gq"
        _last_reward       = nil
    end
end

function xg_show_reward(activity, data)
    _last_reward          = data
    _last_reward.activity = activity
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- " [killed/needed]" for a gquest mob needed more than once. " xN" (still to
-- kill) when 'gq info' does not give one clear total for the name.
local function qty_suffix(entry, qty, finished)
    local total, matches = nil, 0
    if _active_tab == "gq" and type(gq_info_list) == "table" then
        for _, v in ipairs(gq_info_list) do
            if v.mob == entry.mob then
                total, matches = tonumber(v.qty), matches + 1
            end
        end
    end
    if matches == 1 and total and total > 1 and total >= qty then
        return " [" .. (finished and total or total - qty) .. "/" .. total .. "]"
    end
    return (qty > 1) and (" x" .. qty) or ""
end

-- ─── FONT SELECTION ──────────────────────────────────────────────────────────

local _fonts_in_use           -- what apply_fonts was last given

-- The chosen font, plus the bold and small versions made from it.
local function apply_fonts(name, size, bold, italic)
    _fonts_in_use = { name, size, bold, italic }
    WindowFont(win, FONT_ID, name, size, bold, italic, false, false, 0)
    WindowFont(win, FONT_B,  name, size, true, italic, false, false, 0)
    WindowFont(win, FONT_S,  name, math.max(6, size - 1), false, italic, false, false, 0)
end

-- Combine the resolution-based heuristic (large screen -> assume the user
-- wants a bigger window) with the OS's actual DPI setting (GetDeviceCaps(88),
-- horizontal logical pixels per inch; 96 = 100%), taking whichever calls for
-- more scale. A 1920x1080 display at 150% Windows scaling has a "normal"
-- pixel resolution but is still rendering everything 1.5x visually larger,
-- so resolution alone under-detects it -- title bar and button chrome sized
-- off the un-scaled font metrics then gets visually clipped.
local function compute_scale(screen_w, dpi_h, screen_h)
    local screen_ratio = (tonumber(screen_w) or 1920) / 1920
    -- An ultrawide screen is wide, not dense: the smaller ratio counts.
    if tonumber(screen_h) then
        screen_ratio = math.min(screen_ratio, screen_h / 1080)
    end
    local dpi_ratio     = (tonumber(dpi_h) or 96) / 96
    return math.min(3.0, math.max(1.0, screen_ratio, dpi_ratio))
end

local function select_font(scale)
    scale = scale or 1.0
    local saved_name = snd_get_setting("window_font", "")
    local saved_size = tonumber(snd_get_setting("window_font_size", ""))
    if saved_name ~= "" and saved_size and saved_size > 0 then
        return saved_name, saved_size
    end
    local fonts = utils.getfontfamilies()
    if not fonts.Dina then
        AddFont(GetInfo(66) .. "\\Dina.fon")
        fonts = utils.getfontfamilies()
    end
    local function scaled(base)
        return math.max(6, math.floor(base * scale + 0.5))
    end
    if fonts.Dina           then return "Dina",         scaled(8) end
    if fonts["Courier New"] then return "Courier New",  scaled(9) end
    return                           "Lucida Console",  scaled(9)
end

function snd_pick_font()
    local cur_name = _active_font_name ~= "" and _active_font_name
                     or snd_get_setting("window_font", "")
    local cur_size = _active_font_size > 0 and _active_font_size
                     or (tonumber(snd_get_setting("window_font_size", "")) or 0)
    if cur_name == "" or cur_size == 0 then
        cur_name, cur_size = select_font(_scale)
    end
    local result = utils.fontpicker(cur_name, cur_size, 0)
    if not result then return end
    snd_set_setting("window_font",        result.name,                          true)
    snd_set_setting("window_font_size",   tostring(result.size),                true)
    snd_set_setting("window_font_bold",   result.bold   == 1 and "on" or "off", true)
    snd_set_setting("window_font_italic", result.italic == 1 and "on" or "off", true)
    _active_font_name = result.name
    _active_font_size = result.size
    apply_fonts(result.name, result.size, result.bold == 1, result.italic == 1)
    xg_draw_window()
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote(string.format("SnD: Font set to %s %dpt%s.",
        result.name, result.size,
        result.style ~= "" and (" " .. result.style) or ""))
end

function snd_reset_font()
    snd_set_setting("window_font",        "", true)
    snd_set_setting("window_font_size",   "", true)
    snd_set_setting("window_font_bold",   "", true)
    snd_set_setting("window_font_italic", "", true)
    local font_name, font_size = select_font(_scale)
    _active_font_name = font_name
    _active_font_size = font_size
    apply_fonts(font_name, font_size, false, false)
    xg_draw_window()
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote(string.format("SnD: Font reset to default (%s %dpt).", font_name, font_size))
end

-- ─── PALETTE AND SHAPES ──────────────────────────────────────────────────────

local function mix(c1, c2, t)
    local out, scale = 0, 1
    for _ = 1, 3 do
        local a = math.floor(c1 / scale) % 256
        local b = math.floor(c2 / scale) % 256
        out   = out + math.floor(a + (b - a) * t) * scale
        scale = scale * 256
    end
    return out
end

local function brightness(c)
    return 0.299 * (c % 256) + 0.587 * (math.floor(c / 256) % 256)
         + 0.114 * (math.floor(c / 65536) % 256)
end

-- Colours taken from the MUSHclient theme. The list colours players choose are
-- meant for a dark window, so a light theme gets a black background.
function xg_palette()
    local theme = type(Theme) == "table" and Theme or {}
    local bg = tonumber(theme.PRIMARY_BODY) or 0
    if brightness(bg) > 110 then bg = 0 end
    local text = tonumber(theme.BODY_TEXT) or rgb(200, 200, 200)
    if brightness(text) < 128 then text = rgb(200, 200, 200) end
    text = mix(text, rgb(255, 255, 255), 0.3)
    return {
        bg     = bg,
        text   = text,
        muted  = mix(text, bg, 0.30),
        dim    = mix(text, bg, 0.55),
        stripe = mix(bg, text, 0.06),
        panel  = mix(bg, text, 0.10),
        hot    = mix(bg, text, 0.16),
        edge   = mix(bg, text, 0.26),
        sel    = mix(bg, rgb(70, 130, 230), 0.35),
        idle   = rgb(90, 150, 240),
        good   = rgb(70, 190, 105),
        warn   = rgb(235, 165, 60),
        bad    = rgb(220, 110, 100),
    }
end

-- A rounded rectangle. Brush style 1 leaves the inside as it is (outline only).
function xg_round_box(window, x1, y1, x2, y2, fill, edge, brush_style)
    if type(WindowCircleOp) ~= "function" then return end
    WindowCircleOp(window, 3, x1, y1, x2, y2, edge or fill, 0, 1,
                   fill, brush_style or 0, 8, 8)
end

-- A colour setting, or the theme's colour while the player has not chosen one.
local function setting_col(key, theme_col)
    local value = snd_get_setting(key, "")
    if value == "" then return theme_col end
    return ColourNameToRGB(value)
end

local function accent_col(tab_key)
    if tab_key then
        local per = snd_get_setting("color_tab_" .. tab_key, "")
        if per ~= "" then return ColourNameToRGB(per) end
    end
    return ColourNameToRGB(snd_get_setting("color_accent", "#00B4E0"))
end

-- ─── HELPERS ─────────────────────────────────────────────────────────────────

-- True only when the MUSHClient window really exists.
--
-- `windowinfo` on its own is not proof: it is set once by xg_create_window and
-- survives xg_destroy_window, so after a disconnect it still looks installed
-- while the underlying window is gone.  Anything that calls a Window* API on
-- `win` must check this, not just `windowinfo` -- WindowFontInfo() returns nil
-- for a deleted window and the arithmetic in font_line_h() then fails.
local function window_exists()
    return windowinfo ~= nil and WindowInfo(win, 1) ~= nil
end

local function font_line_h()
    return WindowFontInfo(win, FONT_ID, 1) - WindowFontInfo(win, FONT_ID, 4)
end

local function entry_color(entry, index)
    if type(color_for_target) == "function" and
       type(target_matches_current_target) == "function" then
        return ColourNameToRGB(
            color_for_target(entry, target_matches_current_target(entry, index))
        )
    end
    if entry.is_dead == "yes" then
        return ColourNameToRGB(snd_get_setting("color_dead",    "#484848"))
    end
    if entry.link_type == "unknown" then
        return ColourNameToRGB(snd_get_setting("color_unknown", "#FF0000"))
    end
    return ColourNameToRGB(snd_get_setting("color_normal", "#E0E0E0"))
end

local function edge_color(entry, index)
    if type(target_matches_current_target) == "function" and
       target_matches_current_target(entry, index) then
        return ColourNameToRGB(snd_get_setting("color_targeted", "#FF4000"))
    end
    if entry.is_dead == "yes" then return xg_palette().edge end
    if entry.link_type == "unknown" then
        return ColourNameToRGB(snd_get_setting("color_unknown", "#FF0000"))
    end
    return mix(xg_palette().bg, rgb(70, 190, 105), 0.55)
end

local function fmt_n(n)
    n = tonumber(n) or 0
    if n >= 1000000 then return string.format("%.1fM", n / 1000000)
    elseif n >= 1000 then return string.format("%.1fk", n / 1000)
    else return tostring(math.floor(n)) end
end

-- ─── WHICH TILES ─────────────────────────────────────────────────────────────

-- Room left under the tiles for the resize grip.
local GRIP_H = 12

-- The statistics this tab shows as tiles, as data and "quest" | "cp" | "gq".
-- A campaign or gquest tab only has them while there is nothing under way.
-- history.lua updates on its own, so an older one may not have these.
local function tab_panel()
    if _active_tab == "quest" then
        if type(history_quest_panel) ~= "function" then return nil end
        return history_quest_panel(), "quest"
    end
    if type(history_activity_panel) ~= "function" then return nil end
    local list, on, htype
    if _active_tab == "cp" then
        list, on, htype = _cp_list, player_on_cp == "yes", HISTORY_TYPE_CP
    elseif _active_tab == "gq" then
        list, on, htype = _gq_list, player_on_gq == "yes" or gq_join_pending, HISTORY_TYPE_GQ
    else
        return nil
    end
    if on or (list and #list > 0) then return nil end
    -- After a reload nothing says it is under way until a check, but history
    -- does. A row left open longer than an activity can last is ignored.
    local open_for = type(history_elapsed) == "function" and history_elapsed(htype)
    if open_for and open_for < (_active_tab == "cp" and 7 * 86400 or 2 * 3600) then
        return nil
    end
    return history_activity_panel(htype), _active_tab
end

-- ─── COMMAND BUTTONS ─────────────────────────────────────────────────────────
-- The row of buttons the old window had: label, left-click command,
-- right-click command, tooltip.
local COMMAND_BUTTONS = {
    { "xcp", "xcp", "xcp 0", "Left-click: next target\nRight-click: clear the target" },
    { "go",  "go",  "go 0",  "Left-click: go to the first room\nRight-click: go to the area start" },
    { "kk",  "kk",  "kk",    "Click: quick kill the target" },
    { "nx",  "nx",  "nx-",   "Left-click: next room\nRight-click: previous room" },
    { "qs",  "qs",  "qs",    "Click: quick scan for the target" },
    { "qw",  "qw",  "qwx",   "Left-click: quick where\nRight-click: quick where, exact name" },
    { "ht",  "ht",  "hta",   "Left-click: hunt trick\nRight-click: stop the hunt trick" },
    { "ref", "xgui ref", "xgui rel", "Left-click: cp or gq check\nRight-click: cp or gq info" },
    { "hist", "snd stats win", "snd stats win", "Click: open or close the statistics window" },
}
local _button_ids = {}

local function button_bar_h(lh)
    if snd_get_setting("window_buttons", "on") ~= "on" then return 0 end
    return lh + 10
end

-- ─── GEOMETRY ────────────────────────────────────────────────────────────────

local function geometry()
    local lh     = font_line_h()
    local font_h = Theme.TextHeight(win, FONT_ID)
    local _, body_top = Theme.BodyMetrics(win, FONT_ID, font_h, 1)

    local tab_h    = math.max(TAB_H_MIN,    lh + 8)
    local info_h   = math.max(INFO_H_MIN,   lh + 14)
    -- Nothing is shown along the bottom: only room for the resize grip.
    local status_h = GRIP_H

    -- The command buttons sit between the title bar and the tabs.
    local bar_h    = button_bar_h(lh)
    local tab_top  = body_top + bar_h
    local tab_bot  = tab_top + tab_h
    local info_top = tab_bot + 1
    local info_bot = info_top + info_h
    local list_top = info_bot + PAD_TOP
    local list_bot = _height - PAD_BOTTOM - status_h - 2
    local status_y = _height - PAD_BOTTOM - status_h

    -- status_h is the 9th value; used by the expand-mode chrome height calc.
    return body_top, tab_top, tab_bot, info_top, info_bot, list_top, list_bot, status_y, status_h
end

-- The shortest the window may be: with the buttons on there must still be room
-- for a level line, a column header and one row, or rows draw over them.
local function min_height()
    local lh = font_line_h()
    if button_bar_h(lh) == 0 then return MIN_H end
    local _, _, _, _, info_bot, _, _, _, under = geometry()
    return math.max(MIN_H, info_bot + PAD_TOP + (lh + 2) + 2 * (lh + ROW_PAD * 2)
                           + under + PAD_BOTTOM + 4)
end

-- ─── TAB VISIBILITY ──────────────────────────────────────────────────────────

-- Single-tab mode ('xset win tabs single'): one tab, following whichever of
-- quest/CP/GQ is currently active, instead of three clickable ones. Reusing
-- visible_tabs/ensure_active_tab_visible for this rather than a parallel
-- mechanism -- they already do exactly "show only what is_tab_visible allows,
-- fall back to _active_tab's first visible choice" -- means every caller of
-- either keeps working unchanged; only the definition of "visible" needs to
-- change; only the currently active tab is a tab at all.
local function is_tab_visible(key)
    if snd_get_setting("tab_mode", "multi") == "single" then
        return key == _active_tab
    end
    if key == "quest" then return true end
    return snd_get_setting("tab_show_" .. key, "on") == "on"
end

local function visible_tabs()
    local t = {}
    for _, tab in ipairs(TABS) do
        if is_tab_visible(tab.key) then t[#t + 1] = tab end
    end
    return t
end

local function ensure_active_tab_visible()
    if is_tab_visible(_active_tab) then return end
    local vt = visible_tabs()
    _active_tab = vt[1] and vt[1].key or "quest"
end

-- ─── DRAW: REWARD SUMMARY ────────────────────────────────────────────────────

local function draw_reward_summary(data, list_top, list_bot)
    local lh  = font_line_h()
    local x   = PAD_LEFT + EDGE_W + 3
    local y   = list_top + 2

    local act_label = (data.activity == "cp")    and "Campaign"
                   or (data.activity == "gq")    and "Global Quest"
                   or (data.activity == "quest") and "Quest"
                   or "Activity"
    local dur_str = (data.duration_secs and data.duration_secs > 0)
                    and ("  " .. format_duration(data.duration_secs)) or ""
    local P = xg_palette()
    if y < list_bot then
        WindowText(win, FONT_B, act_label .. " Complete" .. dur_str,
                   x, y, _width - PAD_RIGHT, 0, P.good, false)
    end
    y = y + lh + 2
    if y < list_bot then
        WindowLine(win, PAD_LEFT, y, _width - PAD_RIGHT, y, P.edge, miniwin.pen_solid, 1)
    end
    y = y + 4

    local function reward_row(label, value, col)
        if not value or value == 0 then return end
        if y >= list_bot then return end
        local lw = WindowText(win, FONT_ID, label, x, y, 0, 0, P.muted, false)
        WindowText(win, FONT_ID, commas(value), x + lw + 4, y, 0, 0, col, false)
        y = y + lh + 1
    end

    local qp_total = (data.qp or 0) + (data.qp_bonus or 0)
    if qp_total > 0 and y < list_bot then
        local qp_str = commas(qp_total)
        if (data.qp_bonus or 0) > 0 then
            local from = data.activity == "gq" and " from mobs)" or " daily bonus)"
            qp_str = qp_str .. "  (+" .. commas(data.qp_bonus) .. from
        end
        local lw = WindowText(win, FONT_ID, "QP:     ", x, y, 0, 0, P.muted, false)
        WindowText(win, FONT_ID, qp_str, x + lw + 4, y, 0, 0, rgb(255, 204, 68), false)
        y = y + lh + 1
    end
    reward_row("Gold:   ", data.gold,   EXPRESS_GOLD)
    reward_row("TP:     ", data.tp,     rgb(68, 170, 255))
    reward_row("Trains: ", data.trains, rgb(136, 255, 136))
    reward_row("Pracs:  ", data.pracs,  rgb(255, 170, 170))
end

-- The campaign level to show: none once that campaign's time is up.
local function shown_cp_level()
    if type(cp_shown_level) == "function" then return cp_shown_level() end
    return tonumber(type(cp_info_level) ~= "nil" and cp_info_level or 0) or 0
end

-- ─── DRAW: TAB BAR ───────────────────────────────────────────────────────────

local function count_alive(list)
    if not list or #list == 0 then return 0 end
    local n = 0
    for _, e in ipairs(list) do
        if e.is_dead ~= "yes" then n = n + 1 end
    end
    return n
end

local function tab_label(tab)
    local key = tab.key
    if key == "cp" then
        local parts = { "CP" }
        local lv = shown_cp_level()
        if lv and lv > 0 then parts[#parts + 1] = "Lv" .. lv end
        local alive = count_alive(_cp_list)
        if alive > 0 then parts[#parts + 1] = tostring(alive) end
        return table.concat(parts, " ")

    elseif key == "gq" then
        local parts = { "GQ" }
        local gqid = (type(gqid_joined) == "string" and gqid_joined ~= "-1") and gqid_joined or nil
        if gqid then parts[#parts + 1] = "#" .. gqid end
        local mn = tonumber(type(gq_info_minlvl) ~= "nil" and gq_info_minlvl or 0)
        local mx = tonumber(type(gq_info_maxlvl) ~= "nil" and gq_info_maxlvl or 0)
        if mn and mx and mn > 0 then parts[#parts + 1] = mn .. "-" .. mx end
        local alive = count_alive(_gq_list)
        if alive > 0 then parts[#parts + 1] = tostring(alive) end
        return table.concat(parts, " ")

    else
        local qt    = (type(quest_target) == "table") and quest_target or nil
        local qstat = qt and tostring(qt.qstat or "1") or "1"
        if     qstat == "0" then return "QST ready"
        elseif qstat == "2" then return "QST"
        elseif qstat == "3" then
            local nqt = type(next_quest_time) == "number" and next_quest_time or nil
            local mins = nqt and math.ceil((nqt - os.time()) / 60) or 0
            local left = mins > 0 and (" " .. mins .. "m") or ""
            -- Longest first; draw_tab_bar takes the first that fits.
            return "Turn in quest!" .. left, "Turn in!" .. left, "Turn in!"
        else
            local nqt = type(next_quest_time) == "number" and next_quest_time or nil
            if nqt then
                local remaining = math.max(0, math.ceil((nqt - os.time()) / 60))
                if remaining > 0 then return "QST " .. remaining .. "m" end
                return "QST ready"
            end
            return "QST"
        end
    end
end

-- A share t (0 to 1) of the way from one color to another.
local function blend(from, to, t)
    local out, place = 0, 1
    for _ = 1, 3 do
        local a = math.floor(from / place) % 256
        local b = math.floor(to / place) % 256
        out, place = out + math.floor(a + (b - a) * t + 0.5) * place, place * 256
    end
    return out
end

-- The quest tab's highlight, or nil for a plain tab whose color is 'base'.
-- A quest to turn in is highlighted; with the time gradient on, the tab also
-- fades toward the urgent color over the last so many minutes of the quest.
local function quest_tab_fill(base)
    local qt = type(quest_target) == "table" and quest_target or nil
    local qstat = qt and tostring(qt.qstat)
    if qstat ~= "2" and qstat ~= "3" then return nil end
    local fill
    if qstat == "3" then
        fill = ColourNameToRGB(snd_get_setting("color_quest_turnin", "#FFD700"))
    end
    local span = tonumber(snd_get_setting("quest_tab_gradient", "")) or 0
    if span <= 0 or type(next_quest_time) ~= "number" then return fill end
    local t = 1 - (next_quest_time - os.time()) / (span * 60)
    if t <= 0 then return fill end
    return blend(fill or base,
        ColourNameToRGB(snd_get_setting("color_quest_urgent", "#D00000")),
        math.min(1, t))
end

-- Can the player take what this tab is about? "ready", "blocked", or nil when
-- they are already on it or S&D cannot tell.
local function tab_status(key)
    if key == "quest" then
        local qstat = type(quest_target) == "table" and tostring(quest_target.qstat)
        if qstat == "0" then return "ready" end
        if qstat ~= "1" then return nil end
        if type(next_quest_time) == "number" and next_quest_time <= os.time() then
            return "ready"
        end
        return "blocked"
    elseif key == "cp" then
        if player_on_cp == "yes" or not anex_cp_known then return nil end
        return can_get_new_cp == "yes" and "ready" or "blocked"
    end
    if player_on_gq == "yes" or gq_join_pending then return nil end
    -- An older plugin file records no gquests: that is not "cannot join".
    if type(gqmsg_closed) ~= "function" then return nil end
    local level = type(gmcp) == "function" and tonumber(gmcp("char.status.level"))
    if not level or type(gq_open_in_range) ~= "function" then return nil end
    return gq_open_in_range(level) and "ready" or "blocked"
end

local function status_fill(key)
    if snd_get_setting("tab_status", "on") ~= "on" then return nil end
    local status = tab_status(key)
    if status == "ready" then
        return ColourNameToRGB(snd_get_setting("color_tabstate_ready", "#2E8B57"))
    elseif status == "blocked" then
        return ColourNameToRGB(snd_get_setting("color_tabstate_blocked", "#4A3030"))
    end
end

local function draw_tab_bar(tab_top, tab_bot)
    for _, tab in ipairs(TABS) do WindowDeleteHotspot(win, tab.hs) end
    ensure_active_tab_visible()

    local vtabs    = visible_tabs()
    local P        = xg_palette()
    local usable_w = _width - PAD_LEFT - PAD_RIGHT
    local tab_w    = math.floor(usable_w / math.max(1, #vtabs))
    local lh       = font_line_h()

    for i, tab in ipairs(vtabs) do
        local tx1   = PAD_LEFT + (i - 1) * tab_w
        local tx2   = (i == #vtabs) and (_width - PAD_RIGHT) or (tx1 + tab_w - 4)
        local y1    = tab_top + 3
        local y2    = tab_bot - 2
        local active = (_active_tab == tab.key)
        -- In single-tab mode the one tab there is counts as "active"
        -- trivially (it's the only visible entry, by construction), but it
        -- can still be showing cp/gq while a quest event fires -- with no
        -- separate quest tab to flash instead. So there, flash it regardless
        -- of the active check, whenever it isn't already showing quest.
        local flashing
        if snd_get_setting("tab_mode", "multi") == "single" then
            flashing = (tab.key ~= "quest") and _quest_flash_on
        else
            flashing = (tab.key == "quest") and (not active) and _quest_flash_on
        end

        local edge = active and accent_col(tab.key)
                             or setting_col("color_accent2", P.edge)
        -- A tab filled with a highlight: flashing, or a quest to turn in.
        local fill
        if flashing then
            fill = ColourNameToRGB(snd_get_setting("color_tab_flash", "#FFA500"))
        else
            if tab.key == "quest" then
                fill = quest_tab_fill(active and P.sel or P.panel)
            end
            fill = fill or status_fill(tab.key)
        end
        if fill then
            WindowRectOp(win, 2, tx1 + 2, y1 + 1, tx2 - 2, y2 - 1, fill)
            xg_round_box(win, tx1, y1, tx2, y2, P.bg, edge, 1)
        else
            xg_round_box(win, tx1, y1, tx2, y2, active and P.sel or P.panel, edge)
        end

        local font  = active and FONT_B or FONT_ID
        local label, shorter, shortest = tab_label(tab)
        local tw    = WindowTextWidth(win, font, label)
        for _, s in ipairs({ shorter, shortest }) do
            if tw <= tx2 - tx1 - 7 then break end
            label, tw = s, WindowTextWidth(win, font, s)
        end
        local tx    = tx1 + math.max(4, math.floor((tx2 - tx1 - tw) / 2))
        local ty    = y1 + math.max(0, math.floor((y2 - y1 - lh) / 2))
        local fg    = active and P.text or P.muted
        if fill then
            fg = (brightness(tonumber(fill) or 0xFFFFFF) > 110) and rgb(0, 0, 0) or rgb(255, 255, 255)
        end
        WindowText(win, font, label, tx, ty, tx2 - 3, 0, fg, false)

        WindowAddHotspot(win, tab.hs,
            tx1, y1, tx2, y2,
            "", "", "", "", "snd_tab_click",
            tab.tooltip .. "\nLeft-click: switch  Right-click: options",
            miniwin.cursor_hand, 0)
    end

    WindowLine(win, 2, tab_bot, _width - 2, tab_bot, P.edge, miniwin.pen_solid, 1)
end

-- ─── DRAW: INFO BAR ──────────────────────────────────────────────────────────

local function clear_info_hotspots()
    for _, id in ipairs(_info_hotspot_ids) do WindowDeleteHotspot(win, id) end
    _info_hotspot_ids = {}
end

local function draw_info_bar(info_top, info_bot)
    clear_info_hotspots()
    local P = xg_palette()
    WindowRectOp(win, 2, 2, info_top, _width - 2, info_bot, setting_col("color_info_bg", P.panel))

    local col_tnl       = ColourNameToRGB(snd_get_setting("color_info_tnl",          "#C0C0C0"))
    local col_nx        = ColourNameToRGB(snd_get_setting("color_info_nx",            "#00DD44"))
    local col_today_lbl = setting_col("color_info_today_label", P.muted)
    local col_today_val = ColourNameToRGB(snd_get_setting("color_info_today_val",     "#87CEFA"))

    local lh     = font_line_h()
    local info_h = info_bot - info_top
    local ty     = info_top + math.max(0, math.floor((info_h - lh) / 2))
    local x      = PAD_LEFT + 2

    local tnl = tonumber(gmcp("char.status.tnl")) or 0
    x = x + WindowText(win, FONT_ID, "TNL: " .. fmt_n(tnl), x, ty, 0, 0, col_tnl, false) + 6

    local cutoff = tonumber(anex_tnl_cutoff) or 0
    do
        -- [-] value [+] [Off], rising left to right.
        local function button(id, label, w, text_col, callback, tip)
            xg_round_box(win, x, info_top + 4, x + w, info_bot - 4, P.sel, P.edge)
            local tw = WindowTextWidth(win, FONT_ID, label)
            WindowText(win, FONT_ID, label, x + math.floor((w - tw) / 2), ty, 0, 0, text_col, false)
            table.insert(_info_hotspot_ids, id)
            WindowDeleteHotspot(win, id)
            WindowAddHotspot(win, id, x, info_top + 4, x + w, info_bot - 4,
                "", "", "", "", callback, tip, miniwin.cursor_hand, 0)
            x = x + w + 3
        end
        local step_w = math.max(WindowTextWidth(win, FONT_ID, "+"),
                                WindowTextWidth(win, FONT_ID, "-")) + 10

        button("snd_tnl_down", "-", step_w, accent_col(), "snd_tnl_down_click",
            "Decrease TNL cutoff by " .. TNL_STEP .. " (current: " .. cutoff .. ")")

        -- A fixed-width slot, so the buttons stay put while being clicked.
        local cut_str = cutoff > 0 and fmt_n(cutoff) or "off"
        local cut_w   = WindowTextWidth(win, FONT_ID, cut_str)
        local slot_w  = math.max(cut_w, WindowTextWidth(win, FONT_ID, "9,999"))
        WindowText(win, FONT_ID, cut_str, x + math.floor((slot_w - cut_w) / 2), ty, 0, 0,
            cutoff > 0 and col_today_val or P.dim, false)
        x = x + slot_w + 3

        button("snd_tnl_up", "+", step_w, accent_col(), "snd_tnl_up_click",
            "Increase TNL cutoff by " .. TNL_STEP .. " (current: " .. cutoff .. ")\nxset noexp N to set precisely")
        button("snd_tnl_off", "Off", WindowTextWidth(win, FONT_ID, "Off") + 10,
            cutoff > 0 and P.text or P.dim, "snd_tnl_off_click",
            "Turn the TNL cutoff off")
    end

    -- A flag, not a button: it only says the game's noexp is on.
    if noexp_onoff == "on" then
        x = x + 3
        local flag_w = WindowTextWidth(win, FONT_ID, "NoExp") + 8
        xg_round_box(win, x, info_top + 4, x + flag_w, info_bot - 4,
            setting_col("color_info_bg", P.panel), col_nx)
        WindowText(win, FONT_ID, "NoExp", x + 4, ty, 0, 0, col_nx, false)
        x = x + flag_w
    end

    local cp_tot = type(today_cp_total)     == "number" and today_cp_total     or nil
    local cp_sh  = type(today_cp_superhero) == "number" and today_cp_superhero or nil
    if cp_tot or cp_sh then
        x = x + 6
        x = x + WindowText(win, FONT_ID, "Today:", x, ty, 0, 0, col_today_lbl, false) + 2
        x = x + WindowText(win, FONT_ID,
            tostring(cp_tot or 0) .. "/" .. tostring(cp_sh or 0),
            x, ty, 0, 0, col_today_val, false)
    end


    WindowLine(win, 2, info_bot, _width - 2, info_bot, P.edge, miniwin.pen_solid, 1)
end

-- A room destination in 'max' characters. The room name is what gets cut: the
-- area is what says where you are going.
-- Cut text to a width in pixels. A count of characters worked out from the
-- width of a "W" gives a font with narrow letters less than half its column,
-- so the text is measured as it will actually be drawn.
function fit_text(win, font, text, avail_px)
    text = tostring(text)
    if WindowTextWidth(win, font, text) <= avail_px then return text end
    local lo, hi = 0, #text            -- longest prefix that still fits with "..."
    while lo < hi do
        local mid = math.floor((lo + hi + 1) / 2)
        if WindowTextWidth(win, font, text:sub(1, mid) .. "...") <= avail_px then
            lo = mid
        else
            hi = mid - 1
        end
    end
    return text:sub(1, lo) .. "..."
end

-- A room name cut to the width given, keeping " (area)" after it so the area
-- is never the part that is lost.
function xg_room_dest_px(win, font, room, area, avail_px)
    local tail   = " (" .. tostring(area) .. ")"
    local tail_w = WindowTextWidth(win, font, tail)
    local whole  = tostring(room) .. tail
    if WindowTextWidth(win, font, whole) <= avail_px then return whole end
    -- No space even for that: cut the whole thing to fit.
    if avail_px - tail_w < WindowTextWidth(win, font, "WWW...") then
        return fit_text(win, font, whole, avail_px)
    end
    return fit_text(win, font, tostring(room), avail_px - tail_w) .. tail
end

function xg_room_dest(room, area, max)
    local tail = " (" .. tostring(area) .. ")"
    -- No space even for that: cut the whole thing to fit.
    if max - #tail < 4 then return ellipsify(tostring(room) .. tail, max) end
    return ellipsify(tostring(room), max - #tail) .. tail
end

-- ─── DRAW: TARGET ROW ────────────────────────────────────────────────────────

-- ─── COLUMN VISIBILITY ───────────────────────────────────────────────────────
--
-- The index, mob and destination columns are fixed: without them a row cannot
-- be clicked, read, or acted on. Everything else is the player's to turn off,
-- because what is worth screen width depends entirely on how they play -- a
-- narrow window with route optimization off wastes a column on hop counts that
-- are never populated.
--
-- "kw" is off by default and is the exception in kind: it shows the keyword
-- that would actually be sent for a target. It exists so a wrong keyword can
-- be seen rather than deduced from a command that quietly does nothing.
LIST_COLUMNS = {
    { key = "hops", setting = "col_show_hops", label = "Hops", default = "on",
      desc = "hops from the previous stop, * through links (needs route optimization)" },
    { key = "diff", setting = "col_show_diff", label = "Diff", default = "on",
      desc = "difficulty of reaching the mob, 1-5" },
    { key = "kw",   setting = "col_show_kw",   label = "Kw",   default = "off",
      desc = "the keyword that would be sent for this target",
      -- Sized in characters rather than as a share of the row: a keyword is
      -- short and its useful width does not scale with the window. Most fit
      -- in fifteen; the ones that do not are worth widening for rather than
      -- taking space from the mob name on every other row.
      width_setting = "col_kw_width", width_default = 15,
      width_min = 4, width_max = 40 },
    { key = "type", setting = "col_show_type", label = "Type", default = "on",
      desc = "whether 'go' routes to the mob's room or the area entrance" },
}

function list_column_def(key)
    for _, c in ipairs(LIST_COLUMNS) do
        if c.key == key then return c end
    end
    return nil
end

function list_column_width(key)
    local def = list_column_def(key)
    if not def or not def.width_setting then return nil end
    local n = tonumber(snd_get_setting(def.width_setting,
                                       tostring(def.width_default)))
    if not n then n = def.width_default end
    return math.max(def.width_min, math.min(def.width_max, math.floor(n)))
end

function list_column_shown(key)
    local def = list_column_def(key)
    if not def then return true end
    return snd_get_setting(def.setting, def.default) ~= "off"
end

-- The pixels the optional columns claim outright, before anything is shared
-- out. Hops and Diff are fixed labels; the keyword column is a character count.
-- The mob and destination columns divide whatever is left, so this is exactly
-- the amount the window has to gain or lose for them to keep the room they had.
-- Only ever reached from the redraw, which has already established that the
-- window exists; checking again here would be noise, and it made the measure
-- untestable on its own.
local function fixed_columns_width()
    local w = 0
    if list_column_shown("hops") then
        w = w + WindowTextWidth(win, FONT_ID, "9999 ")
    end
    if list_column_shown("diff") then
        w = w + WindowTextWidth(win, FONT_ID, "Diff ")
    end
    if list_column_shown("kw") then
        w = w + WindowTextWidth(win, FONT_ID,
                                string.rep("W", list_column_width("kw"))) + 4
    end
    return w
end

-- Grow or shrink the window by whatever the column set just cost or freed.
--
-- Adjusting by the DIFFERENCE rather than recomputing an ideal width is the
-- point: the window's width is the player's, set by dragging, and the mob and
-- destination columns should keep the room they had. Turning the keyword
-- column on widens the window by a keyword's worth instead of taking it out of
-- the mob name; turning it off gives the same pixels back.
--
-- Driven from the redraw rather than the command, so it covers the settings
-- window and anything else that changes a column without going through
-- 'xset cols'.
local function fit_window_to_columns()
    local want = fixed_columns_width()
    if _col_fixed_w == nil then
        -- First draw: adopt the current layout without moving anything. The
        -- saved width already accounts for whatever columns were on.
        _col_fixed_w = want
        return
    end
    local delta = want - _col_fixed_w
    _col_fixed_w = want
    if delta == 0 then return end

    -- Never off the edge of the screen, and never below the minimum: a window
    -- that grew past either would be worse than a cramped column.
    local max_w = (_screen_w > 0) and math.floor(_screen_w * 0.95) or nil
    local new_w = _width + delta
    if max_w then new_w = math.min(new_w, max_w) end
    new_w = math.max(MIN_W, new_w)
    if new_w == _width then return end

    _width = new_w
    WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
    SetVariable("snd_win_width", tostring(_width))
end

-- The mob name's share of the room it splits with the destination.
local MOB_PCT_MIN, MOB_PCT_MAX = 25, 75
function xg_mob_col_share()
    local pct = tonumber(snd_get_setting("col_mob_pct", "54")) or 54
    return math.max(MOB_PCT_MIN, math.min(MOB_PCT_MAX, pct)) / 100
end

-- Pixel x positions for the table layout.
--
-- Returns a table rather than a fixed tuple: with columns coming and going,
-- positional returns silently shift meaning when one is hidden, which is
-- exactly the kind of mistake that draws a row on top of itself.
local function list_col_pos(row_x, row_right)
    local tx     = row_x + EDGE_W + 3
    local rx     = row_right or (_width - PAD_RIGHT)
    local idx_w  = WindowTextWidth(win, FONT_ID, "88) ")
    local hops_w = list_column_shown("hops") and WindowTextWidth(win, FONT_ID, "9999 ") or 0
    local diff_w = list_column_shown("diff") and WindowTextWidth(win, FONT_ID, "Diff ") or 0

    local rest    = rx - tx - idx_w - hops_w - diff_w
    local show_kw = list_column_shown("kw")

    -- The keyword takes a fixed number of characters, not a share of the row,
    -- and the mob name keeps its share of whatever is left. A proportional
    -- keyword column grew with the window without ever needing to and shrank
    -- below usefulness on a narrow one.
    local kw_w = 0
    if show_kw then
        kw_w = WindowTextWidth(win, FONT_ID,
                               string.rep("W", list_column_width("kw"))) + 4
        -- Never at the mob name's expense past the point of legibility: the
        -- row exists to name a mob.
        kw_w = math.min(kw_w, math.floor(rest * 0.40))
    end
    local mob_w = math.floor((rest - kw_w) * xg_mob_col_share())

    local pos = { tx = tx, rx = rx, idx = tx }
    local x = tx + idx_w
    if hops_w > 0 then pos.hops = x; x = x + hops_w end
    if diff_w > 0 then pos.diff = x; x = x + diff_w end
    pos.mob = x; x = x + mob_w
    if show_kw then pos.kw = x; x = x + kw_w end
    pos.dest = x
    -- Where the mob column has to stop, which is no longer always the
    -- destination column.
    pos.after_mob = pos.kw or pos.dest
    return pos
end

local function draw_list_header(y, lh, row_right)
    local c   = list_col_pos(PAD_LEFT, row_right)
    local ty  = y + ROW_PAD
    local P   = xg_palette()
    local col = P.muted
    WindowText(win, FONT_S, "#",   c.tx,  ty, 0, 0, col, false)
    if c.hops then WindowText(win, FONT_S, "Hops", c.hops, ty, 0, 0, col, false) end
    if c.diff then WindowText(win, FONT_S, "Diff", c.diff, ty, 0, 0, col, false) end
    WindowText(win, FONT_S, "Mob", c.mob, ty, 0, 0, col, false)
    if c.kw then WindowText(win, FONT_S, "Kw", c.kw, ty, 0, 0, col, false) end
    WindowText(win, FONT_S,
        list_column_shown("type") and "Type  Dest" or "Dest",
        c.dest, ty, 0, 0, col, false)
    WindowLine(win, PAD_LEFT, y + lh - 1, row_right or (_width - PAD_RIGHT), y + lh - 1,
               P.edge, miniwin.pen_solid, 1)
end

local function draw_target_row(entry, index, row_x, row_y, row_h, row_right)
    local P    = xg_palette()
    local band_right = row_right or (_width - PAD_RIGHT)
    if type(target_matches_current_target) == "function" and
       target_matches_current_target(entry, index) then
        -- The current target stands out as a whole row, tinted in its colour.
        WindowRectOp(win, 2, row_x, row_y, band_right, row_y + row_h,
            mix(P.bg, ColourNameToRGB(snd_get_setting("color_targeted", "#FF4000")), 0.20))
    elseif (index % 2) == 0 then
        local alt = setting_col("color_alternating_row", P.stripe)
        if alt ~= 0 then WindowRectOp(win, 2, row_x, row_y, band_right, row_y + row_h, alt) end
    end

    local ec = edge_color(entry, index)
    WindowRectOp(win, 2, row_x, row_y + 1, row_x + EDGE_W, row_y + row_h - 1, ec)

    local c   = list_col_pos(row_x, row_right)
    local rx  = c.rx
    local ty  = row_y + ROW_PAD
    local clr = entry_color(entry, index)

    -- ── Index column ──────────────────────────────────────────────────────────
    WindowText(win, FONT_ID, string.format("%2d) ", index), c.tx, ty, 0, 0, P.muted, false)

    -- ── Hops column ───────────────────────────────────────────────────────────
    -- Hop count from the previous stop (or from current room for the first entry).
    -- Populated by optimize_target_order; nil when pathing did not run.
    local hops = entry.path_hops
    if c.hops and hops and hops < 99999 then
        WindowText(win, FONT_ID, tostring(hops) .. (entry.path_linked and "*" or ""), c.hops, ty, 0, 0, P.idle, false)
    elseif c.hops and hops then
        WindowText(win, FONT_ID, "?", c.hops, ty, 0, 0, P.dim, false)
    end

    -- ── Diff column ───────────────────────────────────────────────────────────
    -- Difficulty rating (1-5), populated by attach_difficulty in targets.lua:
    -- the mob's own rating when it has one, otherwise its area's. Left blank
    -- when the area is unknown and the mob is unrated.
    local diff = entry.difficulty
    if c.diff and diff then
        WindowText(win, FONT_ID, tostring(diff), c.diff, ty, 0, 0,
            DIFF_COLS[diff] or DIFF_COLS[1], false)
    end

    -- ── Mob column ────────────────────────────────────────────────────────────
    local is_dead       = entry.is_dead == "yes"
    local player_killed = entry.player_killed == true
    local qty           = tonumber(entry.qty) or 1

    -- Computed here rather than beside the destination column, which is where
    -- it used to be: the mob column is drawn first, so an asterisk decided
    -- later could never appear. The text list marks express targets this way
    -- and the window did not, which is the half that gets looked at.
    local express = type(is_express_target) == "function"
                    and is_express_target(entry)

    local cx = c.mob
    if type(favorite_star_for) == "function" and favorite_star_for(entry.arid) then
        cx = cx + WindowText(win, FONT_ID, "\226\152\133 ", cx, ty, 0, 0, EXPRESS_GOLD, true)
    end
    if entry.unlikely then
        cx = cx + WindowText(win, FONT_ID, "(U) ", cx, ty, 0, 0, P.muted, false)
    end
    if is_dead and not player_killed then
        cx = cx + WindowText(win, FONT_ID, entry.repop and "[repop] " or "[D] ",
                             cx, ty, 0, 0, P.warn, false)
    end
    if express then
        -- Same asterisk as the printed list, and the same gold as the "Mob "
        -- destination type it corresponds to.
        cx = cx + WindowText(win, FONT_ID, "*", cx, ty, 0, 0, EXPRESS_GOLD, false)
    end

    -- Tag marks. The unique one stands out: it is the mob to go for first.
    local marks = type(target_tag_marks) == "function" and target_tag_marks(entry) or {}
    -- A mark is left off before the name is squeezed: the tooltip lists them all.
    local name_room = WindowTextWidth(win, FONT_ID, string.sub(entry.mob or "?", 1, 8)) + 4
    for _, m in ipairs(marks) do
        local unique = m.flag == "unique_mob"
        if not unique and cx + WindowTextWidth(win, FONT_ID, m.code .. " ") + name_room
                          > c.after_mob then
            break
        end
        cx = cx + WindowText(win, unique and FONT_B or FONT_ID, m.code .. " ", cx, ty, 0, 0,
            unique and ColourNameToRGB(snd_get_setting("color_unique_tag", "#FF66FF"))
                    or P.muted, false)
    end

    local qty_sfx    = qty_suffix(entry, qty, player_killed)
    local sfx_w      = WindowTextWidth(win, FONT_ID, qty_sfx)
    local mob_avail  = c.after_mob - cx - sfx_w - 4
    local mob_str    = fit_text(win, FONT_ID, entry.mob or "?", math.max(0, mob_avail))

    local mob_x0 = cx
    cx = cx + WindowText(win, FONT_ID, mob_str, cx, ty, 0, 0, clr, false)
    local mob_x1 = cx

    if qty_sfx ~= "" then
        WindowText(win, FONT_ID, qty_sfx, cx, ty, 0, 0, P.muted, false)
    end

    if player_killed then
        local sy = ty + math.floor(font_line_h() / 2)
        WindowLine(win, mob_x0, sy, mob_x1, sy, clr, miniwin.pen_solid, 1)
    end

    -- ── Keyword column ────────────────────────────────────────────────────────
    -- What would actually be sent for this target. Shown so a keyword that
    -- does not work can be seen and corrected with 'xset kw', rather than
    -- inferred from a scan or hunt that quietly finds nothing.
    if c.kw then
        local kw_avail  = c.dest - c.kw - 4
        kw_avail = math.max(0, kw_avail)
        local kw_str    = entry.kw
        if type(kw_str) ~= "string" or kw_str == "" then
            -- Distinct from a keyword that is merely odd: there is none, and
            -- commands needing one will refuse rather than misfire.
            WindowText(win, FONT_ID, fit_text(win, FONT_ID, "(none)", kw_avail),
                       c.kw, ty, 0, 0, P.bad, false)
        else
            WindowText(win, FONT_ID, fit_text(win, FONT_ID, kw_str, kw_avail),
                       c.kw, ty, 0, 0, rgb(185, 165, 225), false)
        end
    end

    -- ── Dest column ───────────────────────────────────────────────────────────
    local dest_str, dest_clr, room_row
    -- An express target goes to a room, so the room is what it shows.
    local rlabel = (entry.link_type == "room" or (express and entry.link_type == "area"))
                   and type(target_room_label) == "function" and target_room_label(entry)
                   or entry.roomName
    if entry.link_type == "area" and not (express and rlabel) then
        dest_str = tostring(entry.arid or "?")
        dest_clr = P.muted
    elseif entry.link_type == "room" or entry.link_type == "area" then
        dest_str = (rlabel or "?") .. " (" .. (entry.arid or "?") .. ")"
        room_row = true
        dest_clr = rgb(125, 195, 140)
    else
        dest_str = entry.location or "unknown"
        dest_clr = P.bad
    end

    -- Destination type prefix: "Mob " (gold) = go routes to mob's kill room,
    --                          "Area" (grey) = go routes to area start room only.
    local ax = c.dest
    if entry.link_type ~= "unknown" and list_column_shown("type") then
        local dt_str = express and "Mob " or "Area"
        local dt_clr = express and EXPRESS_GOLD or P.muted
        ax = ax + WindowText(win, FONT_ID, dt_str, ax, ty, 0, 0, dt_clr, false)
        ax = ax + WindowText(win, FONT_ID, "  ", ax, ty, 0, 0, 0, false)
    end

    -- A row with other areas starts its destination with [+] (or [-] once
    -- open). It takes room from that row's own name only: no other row moves.
    local alt_label
    if entry.alts and #entry.alts > 0 then
        local open = target_alts_open and target_alts_open[(entry.mob or ""):lower()]
        alt_label = open and "[-]" or "[+]"
    end
    local alt_x = ax
    if alt_label then
        ax = ax + WindowTextWidth(win, FONT_ID, alt_label .. " ")
    end
    local dest_avail  = rx - ax - 4
    dest_avail = math.max(0, dest_avail)
    local dest_shown = room_row
        and xg_room_dest_px(win, FONT_ID, rlabel or "?", entry.arid or "?", dest_avail)
        or fit_text(win, FONT_ID, dest_str, dest_avail)
    ax = ax + WindowText(win, FONT_ID, dest_shown,
                         ax, ty, 0, 0, dest_clr, false)

    if entry.rlink_note then
        WindowText(win, FONT_ID, " {" .. entry.rlink_note .. "}",
                   ax, ty, 0, 0, rgb(204, 100, 100), false)
    end

    -- ── Other areas this mob could be in ─────────────────────────────────────
    -- [+] opens the list under the row, [-] closes it (xset mobarea).
    if alt_label then
        local open  = target_alts_open and target_alts_open[(entry.mob or ""):lower()]
        local label = alt_label
        local lw    = WindowTextWidth(win, FONT_ID, label)
        local lx    = alt_x
        WindowText(win, FONT_ID, label, lx, ty, 0, 0, P.accent or P.warn, false)
        local hs = "snd_alt_toggle_" .. index
        table.insert(_row_hotspot_ids, hs)
        WindowDeleteHotspot(win, hs)
        WindowAddHotspot(win, hs, lx - 1, row_y + 1, lx + lw + 2, row_y + row_h,
            "", "", "", "", "snd_alt_toggle_click",
            (open and "Hide" or "Show") .. " the " .. #entry.alts ..
                " other area" .. (#entry.alts == 1 and "" or "s") .. " this mob could be in",
            miniwin.cursor_hand, 0)
    end

    -- ── Hotspot ───────────────────────────────────────────────────────────────
    if entry.link_type ~= "unknown" then
        local hs_id = "snd_row_" .. index
        table.insert(_row_hotspot_ids, hs_id)
        WindowDeleteHotspot(win, hs_id)
        local tip = "Click: xcp " .. index
        for _, m in ipairs(marks) do tip = tip .. "\n" .. m.code .. "  " .. m.text end
        WindowAddHotspot(win, hs_id,
            row_x - 1, row_y + 1,
            rx, row_y + row_h,
            "", "", "", "", "snd_row_click",
            tip, miniwin.cursor_hand, 0)
        WindowScrollwheelHandler(win, hs_id, "snd_list_scroll")
    end
end

-- One of the other areas a mob could be in, under its row when that is open.
local function draw_alt_row(entry, k, alt, index, row_x, row_y, row_h, row_right)
    local P = xg_palette()
    local c = list_col_pos(row_x, row_right)
    local ty = row_y + ROW_PAD
    local ec = P.muted
    WindowRectOp(win, 2, row_x + EDGE_W + 6, row_y + 1, row_x + EDGE_W + 8, row_y + row_h - 1, ec)
    local text = string.format("%s  %s  - %s", tostring(alt.arid or "?"),
                               tostring(alt.roomName or ""), tostring(alt.ev_text or ""))
    local avail = c.rx - c.mob - 14
    WindowText(win, FONT_ID, "-> ", c.mob, ty, 0, 0, P.muted, false)
    WindowText(win, FONT_ID, fit_text(win, FONT_ID, text, math.max(0, avail)),
               c.mob + WindowTextWidth(win, FONT_ID, "-> "), ty, 0, 0, P.idle, false)
    local hs = "snd_alt_" .. index .. "_" .. k
    table.insert(_row_hotspot_ids, hs)
    WindowDeleteHotspot(win, hs)
    WindowAddHotspot(win, hs, row_x - 1, row_y + 1, c.rx, row_y + row_h,
        "", "", "", "", "snd_alt_click",
        "Click: go to " .. tostring(alt.arid) .. "    Right-click: not this area (never)",
        miniwin.cursor_hand, 0)
    WindowScrollwheelHandler(win, hs, "snd_list_scroll")
end

function snd_alt_toggle_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    local idx = tonumber(tostring(hotspot_id):match("^snd_alt_toggle_(%d+)$"))
    if idx then Execute("xset mobarea toggle " .. idx) end
end

function snd_alt_click(flags, hotspot_id)
    local idx, k = tostring(hotspot_id):match("^snd_alt_(%d+)_(%d+)$")
    if not idx then return end
    if bit.band(flags, miniwin.hotspot_got_rh_mouse) ~= 0 then
        snd_window_rclick(win, flags, { { "Not this area (never)", function()
            Execute("xset mobarea strike " .. idx .. " " .. k)
        end } })
    else
        Execute("xset mobarea use " .. idx .. " " .. k)
    end
end

-- The rows on screen: each target, then its other areas when that list is open.
local function display_rows(list)
    local rows = {}
    for i, e in ipairs(list) do
        rows[#rows + 1] = { entry = e, index = i }
        if e.alts and #e.alts > 0 and target_alts_open
        and target_alts_open[(e.mob or ""):lower()] then
            for k, a in ipairs(e.alts) do
                rows[#rows + 1] = { entry = e, index = i, alt = a, k = k }
            end
        end
    end
    return rows
end

-- ─── SCROLLBAR ───────────────────────────────────────────────────────────────
-- Wraps the stock ScrollBar class.  Called from draw_list.
-- The update callback (drag / arrow buttons) fires redraw_list_area() so only
-- the list pixels change — no chrome flicker.

local function update_scrollbar(total_rows, visible_rows, offset, sb_x, sb_top, sb_bot)
    if not _scrollbar then
        _scrollbar = ScrollBar.new(win, "snd", sb_x, sb_top, sb_x + SCROLLBAR_W, sb_bot)
        _scrollbar:addUpdateCallback(nil, function(step)
            local tab = _active_tab
            if tab == "cp" or tab == "gq" then
                _scroll_offset[tab] = step - 1
                redraw_list_area()
            end
        end)
    else
        _scrollbar:setRect(sb_x, sb_top, sb_x + SCROLLBAR_W, sb_bot)
    end
    _scrollbar:setScroll(offset + 1, visible_rows, total_rows, true)
    _scrollbar:draw(true)
end

local function remove_scrollbar()
    if _scrollbar then
        _scrollbar.keepscrolling = ""   -- a held arrow would go on redrawing it
        _scrollbar:unInit()
        _scrollbar = nil
    end
end

-- The finish estimate and the personal best of the CP or GQ tab, a line each.
local function run_lines(tab)
    local out = {}
    if tab ~= "cp" and tab ~= "gq" then return out end
    local eta = type(eta_text) == "function" and eta_text(tab)
    if eta then out[1] = (tab == "cp" and "Campaign: " or "Global quest: ") .. eta end
    out[#out + 1] = type(pb_line) == "function" and pb_line(tab) or nil
    return out
end

local function clear_row_hotspots()
    for _, id in ipairs(_row_hotspot_ids) do WindowDeleteHotspot(win, id) end
    _row_hotspot_ids = {}
end

-- ─── DRAW: CP / GQ LIST ──────────────────────────────────────────────────────

draw_list = function(list, list_top, list_bot)
    clear_row_hotspots()
    _list_max_off = 0
    local P = xg_palette()

    local sub_y = list_top
    if _active_tab == "cp" then
        local lv = shown_cp_level()
        if lv and lv > 0 then
            local lh2 = font_line_h()
            WindowText(win, FONT_S, "Campaign taken at level " .. lv,
                PAD_LEFT + EDGE_W + 3, sub_y, _width - PAD_RIGHT, 0, P.idle, false)
            sub_y = sub_y + lh2
            WindowLine(win, PAD_LEFT, sub_y, _width - PAD_RIGHT, sub_y,
                P.edge, miniwin.pen_solid, 1)
            sub_y = sub_y + 2
        end
    end

    if list and #list > 0 then
        for _, text in ipairs(run_lines(_active_tab)) do
            WindowText(win, FONT_S, text,
                PAD_LEFT + EDGE_W + 3, sub_y, _width - PAD_RIGHT, 0, P.idle, false)
            sub_y = sub_y + font_line_h() + 2
        end
    end

    if not list or #list == 0 then
        remove_scrollbar()
        if _last_reward and _last_reward.activity == _active_tab then
            draw_reward_summary(_last_reward, sub_y, list_bot)
            return
        end
        local hint = "Run  cp info  or  gq info  to load targets."
        local tw   = WindowTextWidth(win, FONT_ID, hint)
        local cx   = math.max(PAD_LEFT, math.floor((_width - tw) / 2))
        local cy   = sub_y + math.floor((list_bot - sub_y - font_line_h()) / 2)
        WindowText(win, FONT_ID, hint, cx, cy, _width - PAD_RIGHT, 0, P.muted, false)
        return
    end

    local lh   = font_line_h() + ROW_PAD * 2
    local mode = snd_get_setting("list_display_mode", "expand")
    local rows = display_rows(list)

    -- An expanded list that cannot fit (the window stops at the screen) scrolls.
    if mode == "expand" and sub_y + lh * (#rows + 1) <= list_bot then
        remove_scrollbar()
        draw_list_header(sub_y, lh, nil)
        local y = sub_y + lh
        for _, r in ipairs(rows) do
            if r.alt then draw_alt_row(r.entry, r.k, r.alt, r.index, PAD_LEFT, y, lh)
            else draw_target_row(r.entry, r.index, PAD_LEFT, y, lh) end
            y = y + lh
        end
    else
        local row_right = _width - PAD_RIGHT - SCROLLBAR_W - 2
        draw_list_header(sub_y, lh, row_right)
        local rows_top = sub_y + lh

        local avail   = list_bot - rows_top
        local visible = math.max(1, math.floor(avail / lh))
        local max_off = math.max(0, #rows - visible)
        local offset  = math.min(_scroll_offset[_active_tab] or 0, max_off)
        _scroll_offset[_active_tab] = offset
        _list_max_off = max_off

        local y = rows_top
        for i = offset + 1, math.min(#rows, offset + visible) do
            local r = rows[i]
            if r.alt then draw_alt_row(r.entry, r.k, r.alt, r.index, PAD_LEFT, y, lh, row_right)
            else draw_target_row(r.entry, r.index, PAD_LEFT, y, lh, row_right) end
            y = y + lh
        end

        -- Where hotspots overlap, MUSHclient picks the name that sorts first,
        -- so this one has to sort after every "snd_row_N".
        local hs_bg = "snd_zz_list_bg"
        table.insert(_row_hotspot_ids, hs_bg)
        WindowDeleteHotspot(win, hs_bg)
        WindowAddHotspot(win, hs_bg,
            PAD_LEFT, rows_top, _width - PAD_RIGHT - SCROLLBAR_W, list_bot,
            "", "", "", "", "", "", miniwin.cursor_arrow, 0)
        WindowScrollwheelHandler(win, hs_bg, "snd_list_scroll")

        local sb_x = _width - PAD_RIGHT - SCROLLBAR_W
        update_scrollbar(#rows, visible, offset, sb_x, rows_top, list_bot)
    end
end

-- ─── QUEST STATISTICS TILES ──────────────────────────────────────────────────
--
-- The last quest and the running totals, as flat rounded tiles under the quest
-- card or message. Only Reset is clickable, so only it has an outline.

local TILE_GAP = 4
local RULE_H   = 6   -- the rule above each section, and the room around it

-- Which sections are rolled up is remembered for each tab.
local function section_setting(kind, section)
    return "panel_hide_" .. kind .. "_" .. section
end
local function section_hidden(kind, section)
    return snd_get_setting(section_setting(kind, section), "off") == "on"
end

-- Whole numbers with thousands separators.
local function grouped(n)
    local str = string.format("%.0f", tonumber(n) or 0)
    local out, count = str:reverse():gsub("(%d%d%d)", "%1,")
    return (out:reverse():gsub("^,", ""))
end

-- How long ago, in the largest unit only.
local function ago_text(secs)
    if secs < 60    then return math.floor(secs) .. "s ago" end
    if secs < 3600  then return math.floor(secs / 60) .. "m ago" end
    if secs < 86400 then return math.floor(secs / 3600) .. "h ago" end
    return math.floor(secs / 86400) .. "d ago"
end

local function short_secs(secs)
    secs = math.floor((secs or 0) + 0.5)
    if secs < 60    then return secs .. "s" end
    if secs < 3600  then return string.format("%dm %ds", math.floor(secs / 60), secs % 60) end
    if secs < 86400 then
        return string.format("%dh %dm", math.floor(secs / 3600), math.floor(secs % 3600 / 60))
    end
    return string.format("%dd %dh", math.floor(secs / 86400), math.floor(secs % 86400 / 3600))
end

local function short_gold(n)
    if n >= 1000000 then return string.format("%.2fm", n / 1000000) end
    if n >= 100000  then return string.format("%dk", math.floor(n / 1000)) end
    return grouped(n)
end

local function short_date(ts)
    local year = os.date("%Y", ts) ~= os.date("%Y") and ", %Y" or ""
    return os.date("%b %d" .. year, ts)
end

local function last_quest_note(last)
    return (last.duration > 0 and ("took " .. short_secs(last.duration) .. ", ") or "")
        .. ago_text(math.max(0, os.time() - last.end_time))
end

-- The panel as a list of blocks, top to bottom. A block is drawn whole or not
-- at all.
-- Which figures the main window shows: each tile belongs to one of these, and
-- each has a switch in the settings window.
local TILE_KIND = {
    ["Done"] = "results", ["Won"] = "results", ["Failed"] = "results", ["Not won"] = "results",
    ["Success"] = "results", ["Win rate"] = "results",
    ["All remorts"] = "results", ["This superhero"] = "results",
    ["QP"] = "qp", ["Total QP"] = "qp", ["Average QP"] = "qp", ["Lucky QP"] = "qp",
    ["Bonus QP"] = "qp", ["Daily bonus QP"] = "qp",
    ["Gold"] = "rewards", ["Trains"] = "rewards", ["Pracs"] = "rewards", ["Trivia"] = "rewards",
    ["Total time"] = "times", ["Average time"] = "times", ["Best time"] = "times",
}
local function shows(what)
    return snd_get_setting("panel_show_" .. what, "on") ~= "off"
end

-- 'view' draws into another window and shows everything: { win, width, spots,
-- reset = callback name }. Without it this is the main window.
local function panel_blocks(data, kind, view)
    local main_win, main_width, main_spots = win, _width, _row_hotspot_ids
    local win              = view and view.win or main_win
    local _width           = view and view.width or main_width
    local _row_hotspot_ids = view and view.spots or main_spots
    local P      = xg_palette()
    -- Measured on the window drawn into: the main one may not exist.
    local lh     = view and (WindowFontInfo(win, FONT_ID, 1) - WindowFontInfo(win, FONT_ID, 4))
                   or font_line_h()
    local gold_c = EXPRESS_GOLD
    local qp_c   = rgb(255, 204, 68)
    local left, right = PAD_LEFT, _width - PAD_RIGHT
    local blocks = {}

    local function text(font, str, x1, x2, y, col)
        WindowText(win, font, str, x1, y, x2, 0, col, false)
    end

    -- A section name under a rule; clicking it rolls the section up or down.
    -- Returns true while the section is open.
    local function heading(section, title, note, reset)
        if not view and not shows(section) then return false end
        local hidden = not view and section_hidden(kind, section)
        local reset_id = view and "snd_hp_reset" or "snd_quest_reset"
        blocks[#blocks + 1] = { h = RULE_H + lh + 6, section = true, draw = function(y)
            WindowLine(win, left, y + 1, right, y + 1, P.edge, miniwin.pen_solid, 1)
            y = y + RULE_H
            local ty, edge, click_right = y + 3, right, right
            if reset then
                local w = WindowTextWidth(win, FONT_S, "Reset") + 12
                local x1 = right - w
                xg_round_box(win, x1, y + 1, right, y + lh + 5, P.sel, P.edge)
                text(FONT_S, "Reset", x1 + 6, right, ty, P.text)
                table.insert(_row_hotspot_ids, reset_id)
                WindowDeleteHotspot(win, reset_id)
                WindowAddHotspot(win, reset_id, x1, y + 1, right, y + lh + 5,
                    "", "", "", "", view and view.reset or "snd_quest_reset_click",
                    "Count these totals from now. No history is deleted.",
                    miniwin.cursor_hand, 0)
                edge = x1 - 6
                click_right = edge
            end
            if not view then
                local id = "snd_panel_head_" .. section
                table.insert(_row_hotspot_ids, id)
                WindowDeleteHotspot(win, id)
                WindowAddHotspot(win, id, left, y, click_right, y + lh + 6,
                    "", "", "", "", "snd_panel_head_click",
                    "Click to " .. (hidden and "show" or "hide") .. " this section",
                    miniwin.cursor_hand, 0)
            end
            -- The name comes first: a note with no room beside it is left out.
            if note and left + 14 + WindowTextWidth(win, FONT_B, title) + 8
                        + WindowTextWidth(win, FONT_S, note) <= edge then
                local nx = math.max(left, edge - WindowTextWidth(win, FONT_S, note) - 2)
                text(FONT_S, note, nx, edge, ty, P.muted)
                edge = nx - 6
            end
            if not view then text(FONT_S, hidden and "+" or "-", left + 2, edge, ty, P.muted) end
            text(FONT_B, title, left + (view and 2 or 14), edge, ty, P.text)
        end }
        return not hidden
    end

    -- A row of equal tiles, each { label, value, colour, tooltip }.
    local function tiles(all, whole)
        local cells = {}
        for _, c in ipairs(all) do
            if view or whole or not TILE_KIND[c[1]] or shows(TILE_KIND[c[1]]) then
                cells[#cells + 1] = c
            end
        end
        if #cells == 0 then return end
        blocks[#blocks + 1] = { h = lh * 2 + 4 + TILE_GAP, draw = function(y)
            local w = (right - left - TILE_GAP * (#cells - 1)) / #cells
            for i, c in ipairs(cells) do
                local x1 = math.floor(left + (i - 1) * (w + TILE_GAP))
                local x2 = math.floor(left + (i - 1) * (w + TILE_GAP) + w)
                local bottom = y + lh * 2 + 4
                xg_round_box(win, x1, y, x2, bottom, P.stripe, P.stripe)
                local function centred(font, str, ty, col)
                    local tw = WindowTextWidth(win, font, str)
                    text(font, str, x1 + math.max(2, math.floor((x2 - x1 - tw) / 2)),
                         x2 - 2, ty, col)
                end
                centred(FONT_S, c[1], y + 2, P.muted)
                centred(FONT_B, c[2], y + 2 + lh, c[3] or P.text)
                if c[4] then
                    local id = "snd_quest_tile_" .. c[1]:gsub("%A", "_")
                    table.insert(_row_hotspot_ids, id)
                    WindowDeleteHotspot(win, id)
                    WindowAddHotspot(win, id, x1, y, x2, bottom,
                        "", "", "", "", "", c[4], miniwin.cursor_arrow or 0, 0)
                end
            end
        end }
    end

    local function card(first, second)
        local h = (second and lh * 2 or lh) + 6
        blocks[#blocks + 1] = { h = h + TILE_GAP, draw = function(y)
            xg_round_box(win, left, y, right, y + h, P.stripe, P.edge)
            text(FONT_ID, first, left + 8, right - 6, y + 3, P.text)
            if second then
                text(FONT_S, second, left + 8, right - 6, y + 3 + lh, P.muted)
            end
        end }
    end

    local function secs(n) return n and n > 0 and short_secs(n) or "-" end
    local function counts(t)
        local finished = t.done + t.failed
        tiles({ { kind == "gq" and "Won" or "Done", grouped(t.done) },
                { kind == "gq" and "Not won" or "Failed", grouped(t.failed) },
                { kind == "gq" and "Win rate" or "Success", finished > 0
                    and (math.floor(100 * t.done / finished + 0.5) .. "%") or "-", P.good } })
    end
    local function currencies(t)
        tiles({ { "Trains", grouped(t.trains) }, { "Pracs", grouped(t.pracs) },
                { "Trivia", grouped(t.tp) } })
    end

    local last = data.last
    local title = kind == "cp" and "Last campaign"
        or kind == "gq" and "Last global quest won" or "Last quest"
    local ago = last and last_quest_note(last) or nil
    if not view then _drawn_ago = ago end
    if heading("last", title, ago) then
        if last then
            local place = {}
            if (last.room or "") ~= "" then place[#place + 1] = last.room end
            if (last.area or "") ~= "" then place[#place + 1] = last.area end
            if kind ~= "quest" then
                card("Level " .. (last.level_taken or "?"))
            elseif (last.target or "") ~= "" then
                card(last.target, #place > 0 and table.concat(place, " - ") or nil)
            else
                card("Target not recorded")
            end
            tiles({ { "QP", grouped(last.qp), qp_c }, { "Gold", short_gold(last.gold), gold_c },
                    { "Trains", grouped(last.trains) }, { "Pracs", grouped(last.pracs) },
                    { "Trivia", grouped(last.tp) } }, true)
        else
            card(kind == "cp" and "No campaign recorded yet."
                or kind == "gq" and "No global quest won yet." or "No quest recorded yet.")
        end
    end

    -- An older history.lua has no figures for today.
    local day = data.today
    if not view then _drawn_day = data.day end
    if day and heading("today", "Today") then
        counts(day)
        tiles({ { "QP", grouped(day.qp), qp_c }, { "Gold", short_gold(day.gold), gold_c },
                { "Average time", day.avg_secs and short_secs(day.avg_secs) or "-" } })
        currencies(day)
        if kind == "quest" then
            tiles({ { "Lucky QP", day.lucky and grouped(day.lucky) or "-" },
                    { "Bonus QP", day.bonus and grouped(day.bonus) or "-" } })
        elseif kind == "cp" then
            -- The game's own counts, as last reported by 'cp check'.
            local current = today_cp_seen == os.date("%Y-%m-%d")
            local function game(n) return current and type(n) == "number" and tostring(n) or "-" end
            local from = "The game's count, from the last 'cp check' that showed it"
            tiles({ { "Daily bonus QP", grouped(day.day_bonus), qp_c },
                    { "All remorts", game(today_cp_total), nil, from },
                    { "This superhero", game(today_cp_superhero), nil, from } })
            -- Superheroes, when the setting is on: the wait for the next campaign.
            local next_cp = type(cp_sh_timer_text) == "function" and cp_sh_timer_text() or nil
            if next_cp then
                tiles({ { "Next CP", next_cp, nil,
                          "Superhero: after the 10th campaign of a day, the next can be requested two hours after the last" } })
            end
        end
    end

    local t = data.totals
    if heading("since", data.since and ("Since " .. short_date(data.since)) or "All time",
               nil, true) then
        counts(t)
        tiles({ { "Total QP", grouped(t.qp), qp_c },
                { "Average QP", t.avg_qp and string.format("%.1f", t.avg_qp) or "-", qp_c } })
        if kind == "quest" then
            local tracked = t.detail_since
                and ("Recorded since " .. short_date(t.detail_since))
                or  "Recorded from your next completed quest"
            tiles({ { "Lucky QP", t.lucky and grouped(t.lucky) or "-", nil, tracked },
                    { "Bonus QP", t.bonus and grouped(t.bonus) or "-", nil, tracked },
                    { "Gold", short_gold(t.gold), gold_c } })
        elseif kind == "cp" then
            tiles({ { "Daily bonus QP", grouped(t.day_bonus), qp_c },
                    { "Gold", short_gold(t.gold), gold_c } })
        else
            tiles({ { "Gold", short_gold(t.gold), gold_c }, { "Best time", secs(t.best_secs) } })
        end
        currencies(t)
        local times = { { "Total time", secs(t.total_secs) },
                        { "Average time", t.avg_secs and short_secs(t.avg_secs) or "-" } }
        if kind == "cp" then times[#times + 1] = { "Best time", secs(t.best_secs) } end
        tiles(times)
    end
    return blocks
end

-- Called from the quest timer, which otherwise only redraws when the quest
-- countdown changes and would leave 'ago' stale on an idle character.
function xg_quest_ago_tick()
    -- First: the history window is current whatever this window is doing.
    if type(hp_tick) == "function" then hp_tick() end
    if _collapsed then return end
    local data = tab_panel()
    if not data then return end
    -- A section heading carries the 'ago' text; Today empties at midnight.
    if (data.last and last_quest_note(data.last) ~= _drawn_ago) or data.day ~= _drawn_day then
        xg_draw_window()
    end
end

local function draw_panel(data, kind, top, bottom)
    local blocks = panel_blocks(data, kind)
    -- Room kept for the section names still to come, so that each can always
    -- be seen and clicked (and Reset reached) in a short window.
    local later, reserve = {}, 0
    for i = #blocks, 1, -1 do
        later[i] = reserve
        if blocks[i].section then reserve = reserve + blocks[i].h end
    end
    local y, full = top, false
    for i, b in ipairs(blocks) do
        if b.section then full = false end
        if not full then
            -- The trailing gap is not drawn on, so it may run past the bottom.
            local slack = b.section and 0 or TILE_GAP
            if y + b.h - slack + (b.section and 0 or later[i]) <= bottom then
                b.draw(y)
                y = y + b.h
            else
                full = true   -- the rest of this section does not fit
            end
        end
    end
end

-- For the history window: every section and figure, drawn into 'view'.
function xg_stat_blocks(data, kind, view)
    return panel_blocks(data, kind, view)
end

-- The 'ago' text a Last heading carries, for the history window's own check.
function xg_ago_text(data)
    return data and data.last and last_quest_note(data.last) or nil
end

-- Gives another window the main window's fonts. Returns their ids.
function xg_apply_fonts_to(other)
    local f = _fonts_in_use or { "Courier New", 9, false, false }
    WindowFont(other, FONT_ID, f[1], f[2], f[3], f[4], false, false, 0)
    WindowFont(other, FONT_B,  f[1], f[2], true, f[4], false, false, 0)
    WindowFont(other, FONT_S,  f[1], math.max(6, f[2] - 1), false, f[4], false, false, 0)
    return FONT_ID, FONT_B, FONT_S
end

-- Height of what sits above the tiles: the quest card, or a message line.
local function panel_head_h(kind)
    local qt = type(quest_target) == "table" and quest_target or nil
    local lh = font_line_h()
    if kind == "quest" and qt and tostring(qt.qstat) == "2" then return lh * 3 + 9 + 4 end
    return lh + 6
end

-- Height the current tab's tiles want, or nil when it shows none.
local function tiles_tab_height()
    local data, kind = tab_panel()
    if not data then return nil end
    local h = panel_head_h(kind)
    for _, b in ipairs(panel_blocks(data, kind)) do h = h + b.h end
    return h
end

function snd_panel_head_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    local section = tostring(hotspot_id):match("^snd_panel_head_(%a+)$")
    if not section then return end
    snd_set_setting(section_setting(_active_tab, section),
        section_hidden(_active_tab, section) and "off" or "on", true)
    xg_draw_window()
end

function snd_quest_reset_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    if utils.msgbox("Start these totals again from now?\n\nNo history is deleted.",
                    "Search & Destroy", "yesno", "?", 2) ~= "yes" then
        return
    end
    local htype = _active_tab == "cp" and HISTORY_TYPE_CP
               or _active_tab == "gq" and HISTORY_TYPE_GQ
    if htype then
        if type(history_stats_reset) == "function" then history_stats_reset(htype) end
    elseif type(history_quest_stats_reset) == "function" then
        history_quest_stats_reset()
    end
    xg_draw_window()
end

-- ─── DRAW: QUEST TAB ─────────────────────────────────────────────────────────

local function draw_quest_tab(list_top, list_bot)
    clear_row_hotspots()
    remove_scrollbar()

    local P     = xg_palette()
    local x     = PAD_LEFT + EDGE_W + 3
    local right = _width - PAD_RIGHT
    local lh    = font_line_h()
    local function line(font, str, lx, y, col)
        return WindowText(win, font, str, lx, y, right - 4, 0, col, false)
    end

    local qt = (type(quest_target) == "table") and quest_target or nil
    if not qt then
        line(FONT_ID, "Quest data unavailable.", x, list_top + 2, P.muted)
        return
    end

    local qstat = tostring(qt.qstat or "1")

    if qstat == "2" then
        local targeted = type(is_quest_mob_targeted) == "function" and is_quest_mob_targeted()
        local marked   = ColourNameToRGB(snd_get_setting("color_targeted", "#FF4000"))
        local fg_mob   = targeted and marked
                         or ColourNameToRGB(snd_get_setting("color_normal", "#E0E0E0"))
        local y        = list_top + 5
        local card_bot = math.min(list_bot, y + lh * 3 + 9)

        xg_round_box(win, PAD_LEFT, list_top, right, card_bot, P.stripe, P.edge)
        WindowRectOp(win, 2, PAD_LEFT + 4, y, PAD_LEFT + 4 + EDGE_W + 1, card_bot - 5,
            targeted and marked or P.good)
        local tx = PAD_LEFT + 14
        line(FONT_B, "Q) " .. (qt.mob or "Unknown"), tx, y, fg_mob)

        local hs_q = "snd_row_q"
        table.insert(_row_hotspot_ids, hs_q)
        WindowDeleteHotspot(win, hs_q)
        WindowAddHotspot(win, hs_q, PAD_LEFT, y, right, y + lh,
            "", "", "", "", "snd_row_click", "Click: target quest mob and go there", miniwin.cursor_hand, 0)

        local rows = {
            { "Room:  ", qt.room or "Unknown" },
            { "Area:  ", qt.areaName or qt.arid or "Unknown" },
        }
        for _, row in ipairs(rows) do
            y = y + lh + 2
            if y + lh <= list_bot then
                local w = line(FONT_ID, row[1], tx, y, P.muted)
                line(FONT_ID, row[2], tx + w, y, P.text)
            end
        end
        local data = tab_panel()
        if data then
            draw_panel(data, "quest", list_top + panel_head_h("quest"), list_bot)
        end
        return
    end

    local message, colour = "Quest not ready.", P.muted
    if qstat == "0" then
        message = "You may quest again."
        colour  = ColourNameToRGB(snd_get_setting("color_quest_available", "#1E90FF"))
    elseif qstat == "3" then
        message = "Quest complete - turn it in!"
        colour  = ColourNameToRGB(snd_get_setting("color_quest_complete", "#7CFC00"))
    end
    line(FONT_B, message, x, list_top + 2, colour)
    local data = tab_panel()
    if data then
        draw_panel(data, "quest", list_top + panel_head_h("quest"), list_bot)
    elseif qstat ~= "3" and _last_reward and _last_reward.activity == "quest" then
        draw_reward_summary(_last_reward, list_top + lh + 6, list_bot)
    end
end

-- ─── DRAW: COMMAND BUTTONS ───────────────────────────────────────────────────

local function clear_button_bar()
    for _, id in ipairs(_button_ids) do WindowDeleteHotspot(win, id) end
    _button_ids = {}
end

-- Under the title bar.
-- 'hist' needs history_popup.lua, which an older plugin file does not load.
local function command_buttons()
    local out = {}
    for _, b in ipairs(COMMAND_BUTTONS) do
        if b[1] ~= "hist" or type(hp_toggle) == "function" then out[#out + 1] = b end
    end
    return out
end

local function draw_button_bar(top, bottom)
    local P     = xg_palette()
    local lh    = font_line_h()
    local gap   = 3
    local buttons = command_buttons()
    local left  = PAD_LEFT
    -- Each is as wide as its label plus an equal share of what is left over.
    local room, text_w = _width - PAD_RIGHT - left - gap * (#buttons - 1), 0
    for _, b in ipairs(buttons) do text_w = text_w + WindowTextWidth(win, FONT_ID, b[1]) end
    local extra = math.max(0, (room - text_w) / #buttons)
    -- Too wide even so (a large font): shrink them all to stay in the window.
    local scale = text_w > room and room / text_w or 1
    local at    = left
    local ty    = top + math.max(0, math.floor((bottom - top - lh) / 2))
    for i, b in ipairs(buttons) do
        local w  = WindowTextWidth(win, FONT_ID, b[1]) * scale + extra
        local x1 = math.floor(at)
        local x2 = math.floor(at + w)
        at = at + w + gap
        xg_round_box(win, x1, top, x2, bottom, P.sel, P.edge)
        local tw = WindowTextWidth(win, FONT_ID, b[1])
        WindowText(win, FONT_ID, b[1], x1 + math.max(0, math.floor((x2 - x1 - tw) / 2)), ty,
                   x2, 0, P.text, false)
        local id = "snd_btn_" .. b[1]
        _button_ids[#_button_ids + 1] = id
        WindowDeleteHotspot(win, id)
        WindowAddHotspot(win, id, x1, top, x2, bottom,
            "", "", "", "", "snd_command_button_click", b[4], miniwin.cursor_hand, 0)
    end
end

function snd_command_button_click(flags, hotspot_id)
    local right = bit.band(flags or 0, miniwin.hotspot_got_rh_mouse or 0) ~= 0
    for _, b in ipairs(COMMAND_BUTTONS) do
        if "snd_btn_" .. b[1] == hotspot_id then
            if b[1] == "hist" and type(hp_toggle) == "function" then
                hp_toggle()
                return
            end
            Execute(right and b[3] or b[2])
            return
        end
    end
end

function xset_window_buttons(name, line, wildcards)
    local state = Trim(tostring(wildcards and wildcards.state or "")):lower()
    if state == "" then
        state = snd_get_setting("window_buttons", "on") == "on" and "off" or "on"
    end
    snd_set_setting("window_buttons", state, true)
    InfoNote("SnD: window buttons are ", state:upper(), ".")
    xg_draw_window()
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
end

-- ─── DRAW: PARTIAL REDRAW ────────────────────────────────────────────────────
-- Called by scroll events.  Redraws only the list area so chrome is untouched.

redraw_list_area = function()
    if not window_exists() or _collapsed then return end
    local _, _, _, _, _, list_top, list_bot = geometry()
    WindowRectOp(win, 2, 2, list_top, _width - 2, list_bot, xg_palette().bg)
    if     _active_tab == "cp" then draw_list(_cp_list, list_top, list_bot)
    elseif _active_tab == "gq" then draw_list(_gq_list, list_top, list_bot)
    end
    Repaint()
end

-- ─── DRAW: CONTENT DISPATCH ──────────────────────────────────────────────────

local function draw_content()
    local body_top, tab_top, tab_bot, info_top, info_bot, list_top, list_bot = geometry()
    draw_tab_bar(tab_top, tab_bot)
    draw_info_bar(info_top, info_bot)
    clear_button_bar()
    if tab_top > body_top then draw_button_bar(body_top + 3, tab_top - 1) end
    if _collapsed then
        clear_row_hotspots()
        remove_scrollbar()
        return
    end
    local data, kind = tab_panel()
    if data and kind ~= "quest" then
        clear_row_hotspots()
        remove_scrollbar()
        _list_max_off = 0
        WindowText(win, FONT_ID,
            kind == "cp" and "No campaign active  -  'cp info' loads one."
                          or "No global quest active  -  'gq info' loads one.",
            PAD_LEFT + EDGE_W + 3, list_top + 2, _width - PAD_RIGHT, 0,
            xg_palette().muted, false)
        draw_panel(data, kind, list_top + panel_head_h(kind), list_bot)
    elseif _active_tab == "cp"    then draw_list(_cp_list, list_top, list_bot)
    elseif _active_tab == "gq"    then draw_list(_gq_list, list_top, list_bot)
    elseif _active_tab == "quest" then draw_quest_tab(list_top, list_bot)
    end
end

-- ─── TITLE BAR BUTTONS ────────────────────────────────────────────────────────

-- [x] close, and [R] info-reset, painted on top of the title bar chrome.
--
-- [R] re-fetches CP/GQ info from the game. v5 had a button for this; v6 only
-- had the typed commands ('xg reload' / 'xgui reload'). Reported missing by
-- Selitos -- particularly useful on a room GQ, where stale info is easy to
-- end up looking at. Acts on whichever tab is active, the same way the typed
-- commands already split on cp/gq; nothing to reset on the quest tab, which
-- stays current on its own via GMCP, so the button is hidden there.
local function draw_title_bar_buttons()
    local body_top = geometry()
    local lh        = font_line_h()
    local btn_y     = math.max(0, math.floor((body_top - lh) / 2))

    -- Window Dock puts its own button at the right end of the title bar.
    local right = _width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(win, "0mwdock_" .. win, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end

    local P = xg_palette()
    local function button(id, str, x2, callback, tip)
        local x1 = x2 - WindowTextWidth(win, FONT_ID, str) - 6
        xg_round_box(win, x1, btn_y - 1, x2, btn_y + lh + 1, P.panel, P.edge)
        WindowText(win, FONT_ID, str, x1 + 3, btn_y, 0, 0, P.text, false)
        WindowDeleteHotspot(win, id)
        WindowAddHotspot(win, id, x1, 0, x2, body_top,
            "", "", "", "", callback, tip, miniwin.cursor_hand, 0)
        return x1
    end

    -- A star at the left end of the title bar opens the settings window.
    local star_w = WindowTextWidth(win, FONT_ID, "*") + 8
    xg_round_box(win, 3, btn_y - 1, 3 + star_w, btn_y + lh + 1, P.panel, P.edge)
    WindowText(win, FONT_ID, "*", 3 + 4, btn_y, 0, 0, P.text, false)
    WindowDeleteHotspot(win, "snd_settings_btn")
    WindowAddHotspot(win, "snd_settings_btn", 3, 0, 3 + star_w, body_top,
        "", "", "", "", "snd_settings_click", "Open the settings window",
        miniwin.cursor_hand, 0)

    local close_x = button("snd_close_btn", "[x]", right, "xg_hide_window",
        "Hide window  (right-click title bar or tabs to restore)")

    if _active_tab == "cp" or _active_tab == "gq" then
        button("snd_info_reset_btn", "[R]", close_x - 4, "snd_info_reset_click",
            "Re-fetch " .. (_active_tab == "cp" and "campaign" or "global quest") ..
                " info from the game")
    else
        WindowDeleteHotspot(win, "snd_info_reset_btn")
    end
end

-- ─── MAIN DRAW ───────────────────────────────────────────────────────────────

function xg_draw_window()
    if not window_exists() then return end
    fit_window_to_columns()

    -- Expand mode: resize the window height to fit the full CP/GQ list.
    -- Only applies to the event tabs; settings is never expanded. Skipped
    -- entirely while rolled up (xg_collapse_window) -- otherwise this would
    -- resize straight back open on the very next draw.
    if not _collapsed and snd_get_setting("list_display_mode", "expand") == "expand" then
        local list = (_active_tab == "cp") and _cp_list
                  or (_active_tab == "gq") and _gq_list or nil
        if list and #list > 0 then
            local lh       = font_line_h() + ROW_PAD * 2
            local _, _, _, _, info_bot, _, _, _, status_h = geometry()
            local chrome_h = info_bot + status_h + PAD_BOTTOM + 4
            local lv       = _active_tab == "cp"
                and shown_cp_level() or 0
            local sub_h    = (lv and lv > 0) and (font_line_h() + 2) or 0
            sub_h = sub_h + #run_lines(_active_tab) * (font_line_h() + 2)
            local needed   = math.max(_min_expand_h,
                math.min(chrome_h + 2 + sub_h + (1 + #display_rows(list)) * lh,
                         math.floor((_screen_h or 1080) * 0.9)))
            if needed ~= _height then
                _height = needed
                WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
            end
        end
    end

    -- Tiles taller than the floor do not stay behind on an empty list.
    if not _collapsed and _quest_grew and not tab_panel() then
        _quest_grew = false
        if _height ~= _min_expand_h then
            local list = (_active_tab == "cp") and _cp_list
                      or (_active_tab == "gq") and _gq_list or nil
            if not (list and #list > 0) then
                _height = _min_expand_h
                WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
            end
        end
    end

    -- Never while the grip is held: that would undo the drag.
    if not _collapsed and not _drag_start_h
    and snd_get_setting("list_display_mode", "expand") == "expand" then
        local content = tiles_tab_height()
        if content then
            local _, _, _, _, info_bot, _, _, _, status_h = geometry()
            local needed = math.max(_min_expand_h,
                math.min(info_bot + status_h + PAD_BOTTOM + 6 + content,
                         math.floor((_screen_h or 1080) * 0.9)))
            _quest_grew = needed > _min_expand_h
            if needed ~= _height then
                _height = needed
                WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
            end
        end
    end

    -- Rolled up, the height follows what is above the list, buttons included.
    if _collapsed then
        local _, _, _, _, info_bot = geometry()
        if _height ~= info_bot + PAD_BOTTOM then
            _height = info_bot + PAD_BOTTOM
            WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
        end
    end

    if not _collapsed and _height < min_height() then
        _height = min_height()
        WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
    end

    WindowRectOp(win, 2, 0, 0, 0, 0, xg_palette().bg)
    draw_content()

    Theme.DressWindow(win, FONT_ID, snd_title("Search & Destroy"))
    Theme.AddResizeTag(win, 1, nil, nil,
        "snd_win_resize_down",
        "snd_win_resize_move",
        "snd_win_resize_up")

    draw_title_bar_buttons()

    Repaint()
    -- The history window shows the same figures.
    if type(hp_draw_if_open) == "function" then hp_draw_if_open() end
end

-- ─── HOTSPOT CALLBACKS ───────────────────────────────────────────────────────

function snd_tab_click(flags, hotspot_id)
    local key = hotspot_id:match("^snd_tab_(.+)$")
    if not (key == "cp" or key == "gq" or key == "quest") then return end
    if bit.band(flags, miniwin.hotspot_got_rh_mouse) ~= 0 then
        snd_tab_right_click_menu(key); return
    end
    if key ~= _active_tab then _scroll_offset[key] = _scroll_offset[key] or 0 end
    _active_tab = key
    if key == "quest" then xg_stop_quest_flash() end
    xg_draw_window()
end

-- The [R] title-bar button: re-fetch info for whichever tab is active.
-- xg_draw_window() only shows the button at all on the cp/gq tabs, so
-- reaching here with anything else would mean a stale hotspot; do nothing.
function snd_settings_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    if type(sp_toggle) == "function" then sp_toggle() else Execute("snd settings") end
end

function snd_info_reset_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    if _active_tab == "cp" and type(do_cp_info) == "function" then
        do_cp_info()
    elseif _active_tab == "gq" and type(do_gq_info) == "function" then
        do_gq_info()
    end
end

function snd_row_click(flags, hotspot_id)
    local right_click = bit.band(flags, miniwin.hotspot_got_rh_mouse) ~= 0
    if hotspot_id == "snd_row_q" then
        if right_click then
            snd_row_right_click_menu(nil)
        else
            -- Target and go, as a campaign row's 'xcp' does.
            Execute("xqt")
            Execute("xrt")
        end
        return
    end
    local idx = hotspot_id:match("^snd_row_(%d+)$")
    if not idx then return end
    if right_click then
        snd_row_right_click_menu(tonumber(idx))
    else
        Execute("xcp " .. idx)
    end
end

local function set_tnl_cutoff(value)
    anex_tnl_cutoff = math.max(0, value)
    snd_set_setting("anex_tnl_cutoff", tostring(anex_tnl_cutoff), false)
    -- As 'xset noexp': kills are only watched while there is a cutoff.
    EnableTrigger("trg_anex_mobdeath_xp1", anex_tnl_cutoff > 0)
    -- Not in manual mode (the game's noexp is the player's), not at 200+, and
    -- not before the game has sent TNL, which the check compares against.
    if anex_automatic_onoff ~= "off"
    and tonumber(gmcp("char.status.tnl"))
    and (tonumber(gmcp("char.status.level")) or 0) < 200
    and type(anex_check_tnl_silent) == "function" then
        anex_check_tnl_silent()
    end
    xg_draw_window()
end

-- Tells the player what a click on the cutoff buttons will actually do.
local function announce_tnl_cutoff()
    local n = anex_tnl_cutoff
    local msg
    if n <= 0 then
        msg = "Automatic noexp is now off."
    elseif anex_automatic_onoff == "off" then
        msg = "TNL cutoff saved as " .. n .. ". Automatic noexp is paused in " ..
              "manual mode; type 'noexp' to resume it."
    elseif (tonumber(gmcp("char.status.level")) or 0) >= 200 then
        msg = "TNL cutoff saved as " .. n .. ". Automatic noexp does not " ..
              "apply at level 200 and above."
    else
        msg = "Automatic noexp turns on when your TNL drops below " .. n .. "."
        if can_get_new_cp == "no" then
            msg = msg .. " It stays off until you can take a campaign this level."
        end
    end
    InfoNote("SnD: " .. msg)
end

function snd_tnl_up_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    set_tnl_cutoff((tonumber(anex_tnl_cutoff) or 0) + TNL_STEP)
    announce_tnl_cutoff()
end

function snd_tnl_down_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    set_tnl_cutoff((tonumber(anex_tnl_cutoff) or 0) - TNL_STEP)
    announce_tnl_cutoff()
end

function snd_tnl_off_click(flags, hotspot_id)
    if snd_win_rclick(flags) then return end
    set_tnl_cutoff(0)
    announce_tnl_cutoff()
end

-- ─── COLLAPSE / EXPAND ────────────────────────────────────────────────────────
--
-- 'xset win max|expand' / 'min|collapse' used to just flip list_display_mode
-- (whether the target list auto-grows to fit its content or scrolls at a
-- fixed height) -- a real, useful setting, but a different one, already
-- exposed on its own via the right-click menu's "Auto-Expand List" entry.
-- Neither form ever touched the window's own height, so despite the help
-- text promising a collapse to "its normal and minimized state", nothing
-- actually minimized.
--
-- This is that: collapse rolls the window up to just past the info (TNL)
-- bar -- tabs and TNL/NX status still visible, target list and status bar
-- hidden -- remembering the height it was at; expand restores it. Bypasses
-- the MIN_H floor deliberately: that guards against dragging the window
-- too small to use, not against a deliberate, code-computed roll-up.

-- Both return true when they actually changed anything, so the alias handler
-- (xg_window_command) can tell "just collapsed it" from "already was".
function xg_collapse_window()
    if _collapsed or not window_exists() then return false end
    local _, _, _, _, info_bot = geometry()
    _pre_collapse_h = _height
    _collapsed      = true
    _height         = info_bot + PAD_BOTTOM
    WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
    xg_draw_window()
    xg_save_window_state()
    return true
end

function xg_expand_window()
    if not _collapsed or not window_exists() then return false end
    _collapsed      = false
    _height         = _pre_collapse_h or DEFAULT_H
    _pre_collapse_h = nil
    WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
    xg_draw_window()
    xg_save_window_state()
    return true
end

-- ─── RESIZE ──────────────────────────────────────────────────────────────────

function snd_win_resize_down()
    -- A manual drag takes the window out of collapsed state: the height
    -- about to result from it is the user's, not xg_expand_window's saved one.
    _grip_restore   = _collapsed and { pre = _pre_collapse_h, h = _height } or nil
    _collapsed      = false
    _pre_collapse_h = nil
    _drag_start_h = _height
    _resize_sx = WindowInfo(win, 17)
    _resize_sy = WindowInfo(win, 18)
end

function snd_win_resize_move()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local cx = WindowInfo(win, 17)
    local cy = WindowInfo(win, 18)
    _width    = math.max(MIN_W, _width  + cx - _resize_sx)
    _height   = math.max(min_height(), _height + cy - _resize_sy)
    _resize_sx, _resize_sy = cx, cy
    WindowResize(win, _width, _height, Theme.SECONDARY_BODY)
    xg_draw_window()
end

function snd_win_resize_up()
    local dragged = _height ~= _drag_start_h
    _drag_start_h = nil
    local was = _grip_restore
    _grip_restore = nil
    if was and _height == was.h then   -- a click, not a drag: stay rolled up
        _collapsed, _pre_collapse_h = true, was.pre
        xg_draw_window()
        return
    end
    if dragged then
        _min_expand_h = _height   -- user explicitly set this height; honor as expand-mode floor
    end
    xg_draw_window()
    SaveState()
end

-- ─── RIGHT-CLICK MENUS ───────────────────────────────────────────────────────

-- Normalizes the quest row into the shape of a main_target_list entry. The quest
-- row's own record (quest_target) has no resolved room id of its own; one
-- is only available when current_target currently reflects the quest.
local function row_menu_entry()
    local qt = quest_target
    if type(qt) ~= "table" or not qt.mob then return nil end
    local roomid = nil
    if type(current_target) == "table" and current_target.activity == "quest" then
        roomid = current_target.roomid
    end
    return { mob = qt.mob, arid = qt.arid, roomid = roomid, link_type = "room" }
end

-- Right-click menu for one target list row (mob or quest). All actions
-- operate on the row's own entry.mob/entry.arid -- never current_room --
-- since a right-click can happen from anywhere, not just while standing in
-- the target's own zone. No 'checked' markers: see the comment above
-- snd_right_click_menu for why (WindowMenu's checked-item marker renders
-- as disabled/unclickable for at least one player).
-- The clicked row as the menu must see it. With a campaign and a gquest at once
-- the tab on screen may not be the activity main_target_list holds, so switch
-- to it first (as 'xcp' does) and find the same target again, since the
-- rebuilt list may be in a different order. Returns the entry and its number.
local function clicked_row(idx)
    local drawn = (_active_tab == "cp" and _cp_list) or (_active_tab == "gq" and _gq_list)
    local shown = drawn and drawn[idx]
    if type(reconcile_activity_with_focused_tab) == "function" then
        reconcile_activity_with_focused_tab()
    end
    local function same(e)
        return e and e.mob == shown.mob and e.arid == shown.arid and e.roomid == shown.roomid
    end
    if not shown or same(main_target_list[idx]) then return main_target_list[idx], idx end
    for i, e in ipairs(main_target_list) do
        if same(e) then return e, i end
    end
end

function snd_row_right_click_menu(idx)
    local entry
    if idx then
        entry, idx = clicked_row(idx)
    else
        entry = row_menu_entry()
    end
    if not entry or not entry.mob or not entry.arid then return end

    local has_nohunt  = mob_has_tag(entry.mob, entry.arid, "nohunt")
    local has_nowhere = mob_has_tag(entry.mob, entry.arid, "nowhere")
    local has_noscan  = mob_has_tag(entry.mob, entry.arid, "noscan")
    local has_levelok = mob_has_tag(entry.mob, entry.arid, "levelok")
    local has_express = mob_has_tag(entry.mob, entry.arid, "express")
    local has_unique  = mob_has_tag(entry.mob, entry.arid, "unique_mob")

    local items = {
        { action = "unique_mob",
          label  = (has_unique and "Unmark Unique" or "Mark Unique") },
        { action = "nohunt",
          label  = (has_nohunt  and "Allow Hunt" or "Nohunt") },
        { action = "nowhere",
          label  = (has_nowhere and "Allow Where" or "Nowhere") },
        { action = "noscan",
          label  = (has_noscan  and "Allow Scan" or "Noscan") },
        { action = "levelok",
          label  = (has_levelok and "Unset Levelok" or "Set Levelok") },
        { action = "sep" },
        { action = "difficulty", label = "Set Difficulty..." },
    }

    if entry.roomid and tonumber(entry.roomid) and tonumber(entry.roomid) > 0 then
        items[#items + 1] = { action = "express",
            label = has_express and "Remove Express" or "Set Express" }
    end

    if entry.link_type == "area" then
        items[#items + 1] = { action = "area_difficulty", label = "Set Area Difficulty..." }
    end

    if idx and entry.arid and entry.arid ~= "-1" and entry.link_type ~= "unknown" then
        items[#items + 1] = { action = "sep" }
        items[#items + 1] = { action = "strike_area", label = "Not this area (never)" }
    end

    if idx and current_activity == "cp" then
        items[#items + 1] = { action = "sep" }
        items[#items + 1] = { action = "reroll", label = "Reroll This Target (Premonition)" }
    end

    items[#items + 1] = { action = "sep" }
    items[#items + 1] = { action = "bring_front", label = "Bring To Front" }
    items[#items + 1] = { action = "send_back",   label = "Send To Back" }

    local parts, label_map = {}, {}
    for _, it in ipairs(items) do
        if it.action == "sep" then parts[#parts + 1] = "-"
        else parts[#parts + 1] = it.label; label_map[it.label] = it.action end
    end

    local result = WindowMenu(win, WindowInfo(win, 14), WindowInfo(win, 15),
                              table.concat(parts, "|"))
    if not result or result == "" then return end
    local action = label_map[result]
    if action == "bring_front" then snd_window_to_front(win) return end
    if action == "send_back" then snd_window_to_back(win) return end

    if     action == "unique_mob" then
        -- Only a mark: the list is neither rebuilt nor re-routed.
        local on = mob_toggle_tag(entry.mob, entry.arid, "unique_mob")
        -- The quest card shows no marks, so say what happened.
        if on ~= nil and not idx then
            InfoNote("SnD: '", entry.mob, "' unique tag: ", on and "ON" or "OFF")
        end
        return
    elseif action == "nohunt"  then mob_toggle_tag(entry.mob, entry.arid, "nohunt")
    elseif action == "nowhere" then mob_toggle_tag(entry.mob, entry.arid, "nowhere")
    elseif action == "noscan"  then mob_toggle_tag(entry.mob, entry.arid, "noscan")
    elseif action == "levelok" then mob_toggle_tag(entry.mob, entry.arid, "levelok")
    elseif action == "difficulty" then
        local cur = mob_get_difficulty(entry.mob, entry.arid)
        local raw = utils.inputbox(
            "Set difficulty for '" .. entry.mob .. "' (0-5, 0 clears it).",
            "Mob Difficulty", tostring(cur), nil, 0,
            { validate = function(s) return tonumber(s) ~= nil end })
        if raw then
            local n = math.floor(tonumber(raw))
            n = math.max(0, math.min(5, n))
            mob_set_difficulty(entry.mob, entry.arid, n)
        end
    elseif action == "express" then
        if has_express then
            mob_set_tags(entry.mob, entry.arid, { express = false })
            mob_set_priority_room(entry.mob, entry.arid, nil)
        else
            mob_toggle_tag(entry.mob, entry.arid, "express")
            mob_set_priority_room(entry.mob, entry.arid, tonumber(entry.roomid))
        end
    elseif action == "area_difficulty" then
        local raw = utils.inputbox(
            "Set difficulty for area '" .. entry.arid .. "' (1-5).",
            "Area Difficulty", "1", nil, 0,
            { validate = function(s) return tonumber(s) ~= nil end })
        if raw then
            local n = math.floor(tonumber(raw))
            n = math.max(1, math.min(5, n))
            area_edit(entry.arid, "difficulty", n)
        end
    elseif action == "reroll" then
        send_cp_reroll(idx, entry)
    elseif action == "strike_area" then
        Execute("xset mobarea strike " .. idx)   -- rebuilds the list itself
        return
    end

    if type(snd_route_dirty) == "function" then snd_route_dirty() end
    if type(build_main_target_list) == "function"
    and type(current_activity) == "string"
    and (current_activity == "cp" or current_activity == "gq") then
        build_main_target_list(current_activity, area_room_type)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

function snd_tab_right_click_menu(key)
    local tab_names = { cp = "Campaign", gq = "Global Quest", quest = "Quest" }
    local name      = tab_names[key] or key

    local items = {}
    if key ~= "quest" then
        local vis = is_tab_visible(key)
        items[#items + 1] = { action = "toggle_tab",
            label = (vis and "Hide " or "Show ") .. name .. " Tab" }
        items[#items + 1] = { action = "sep" }
    end
    -- No 'checked' field: see the comment above snd_right_click_menu's own
    -- item list for why (WindowMenu's checked marker rendered as a grayed-
    -- out, unclickable item for at least one player, trapping single-tab
    -- mode with no way back). The label names the action instead.
    items[#items + 1] = { action = "tab_mode",
        label = (snd_get_setting("tab_mode", "multi") == "single")
            and "Show All Tabs" or "Show Single Tab Only" }
    items[#items + 1] = { action = "sep" }
    if type(hp_open) == "function" then
        items[#items + 1] = { action = "open_history",  label = "History..."    }
    end
    items[#items + 1] = { action = "open_settings", label = "Settings..."   }
    items[#items + 1] = { action = "sep" }
    items[#items + 1] = { action = "font_pick",     label = "Change Font..." }
    items[#items + 1] = { action = "font_reset",    label = "Reset Font"     }

    items[#items + 1] = { action = "sep" }
    items[#items + 1] = { action = "bring_front", label = "Bring To Front" }
    items[#items + 1] = { action = "send_back",   label = "Send To Back" }

    local parts     = {}
    local label_map = {}
    for _, it in ipairs(items) do
        if it.action == "sep" then
            parts[#parts + 1] = "-"
        else
            parts[#parts + 1] = it.label
            label_map[it.label] = it.action
        end
    end

    local result = WindowMenu(win, WindowInfo(win, 14), WindowInfo(win, 15),
                              table.concat(parts, "|"))
    if not result or result == "" then return end

    local action = label_map[result]
    if action == "bring_front" then snd_window_to_front(win) return end
    if action == "send_back" then snd_window_to_back(win) return end
    if action == "toggle_tab" then
        snd_set_setting("tab_show_" .. key, is_tab_visible(key) and "off" or "on", false)
        ensure_active_tab_visible(); xg_draw_window()
    elseif action == "tab_mode" then
        local cur = snd_get_setting("tab_mode", "multi")
        snd_set_setting("tab_mode", cur == "single" and "multi" or "single", true)
        xg_draw_window()
    elseif action == "open_history"  then if type(hp_open) == "function" then hp_open() end
    elseif action == "open_settings" then sp_open()
    elseif action == "font_pick"     then snd_pick_font()
    elseif action == "font_reset"    then snd_reset_font()
    end
end

local function snd_right_click_menu()
    local win_visible = snd_get_setting("xgui_window_onoff", "on") == "on"
    local list_expand = snd_get_setting("list_display_mode", "expand") == "expand"
    local single_tab  = snd_get_setting("tab_mode", "multi") == "single"

    -- Deliberately no 'checked' field on any of these: WindowMenu's checked-
    -- item marker rendered as a grayed-out, unclickable entry for at least
    -- one player, not a checkmark, so a setting that started checked could
    -- never be un-set again from this menu -- reported as "I can't add
    -- CP/GQ tabs, nothing" after switching to a single tab. Every item here
    -- instead names the action a click performs, the same way
    -- toggle_window/toggle_tab already safely did.
    local items = {
        { action = "open_settings",  label = "Settings..."                                            },
        { action = "sep" },
        { action = "font_pick",      label = "Change Font..."                                         },
        { action = "font_reset",     label = "Reset Font"                                             },
        { action = "sep" },
        { action = "tab_mode",       label = single_tab and "Show All Tabs" or "Show Single Tab Only"  },
        { action = "tab_cp",         label = (is_tab_visible("cp") and "Hide " or "Show ") .. "Campaign Tab" },
        { action = "tab_gq",         label = (is_tab_visible("gq") and "Hide " or "Show ") .. "Global Quest Tab" },
        { action = "sep" },
        { action = "list_mode",      label = (list_expand and "Disable" or "Enable") .. " Auto-Expand List (CP/GQ)" },
        { action = "sep" },
        { action = "toggle_window",  label = win_visible and "Hide Window" or "Show Window"            },
        { action = "bring_front",    label = "Bring To Front"                                          },
        { action = "send_back",      label = "Send To Back"                                            },
    }
    if type(hp_open) == "function" then
        table.insert(items, 1, { action = "open_history", label = "History..." })
    end

    local parts     = {}
    local label_map = {}
    for _, it in ipairs(items) do
        if it.action == "sep" then
            parts[#parts + 1] = "-"
        else
            parts[#parts + 1] = it.label
            label_map[it.label] = it.action
        end
    end

    local result = WindowMenu(win, WindowInfo(win, 14), WindowInfo(win, 15),
                              table.concat(parts, "|"))
    if not result or result == "" then return end

    local action = label_map[result]
    if     action == "open_history"  then if type(hp_open) == "function" then hp_open() end
    elseif action == "open_settings" then sp_open()
    elseif action == "font_pick"      then snd_pick_font()
    elseif action == "font_reset"     then snd_reset_font()
    elseif action == "list_mode"      then
        local cur = snd_get_setting("list_display_mode", "expand")
        snd_set_setting("list_display_mode", cur == "expand" and "scroll" or "expand", true)
        xg_draw_window()
    elseif action == "tab_mode"       then
        local cur = snd_get_setting("tab_mode", "multi")
        snd_set_setting("tab_mode", cur == "single" and "multi" or "single", true)
        xg_draw_window()
    elseif action == "tab_cp"         then
        snd_set_setting("tab_show_cp", is_tab_visible("cp") and "off" or "on", false)
        ensure_active_tab_visible(); xg_draw_window()
    elseif action == "tab_gq"         then
        snd_set_setting("tab_show_gq", is_tab_visible("gq") and "off" or "on", false)
        ensure_active_tab_visible(); xg_draw_window()
    elseif action == "toggle_window"  then xg_toggle_window()
    elseif action == "bring_front"    then snd_window_to_front(win)
    elseif action == "send_back"      then snd_window_to_back(win)
    end
end

function snd_win_mouse_up(flags, hotspot_id)
    if bit.band(flags, miniwin.hotspot_got_rh_mouse) ~= 0 then
        snd_right_click_menu()
    end
    return true
end

-- For hotspots with a job of their own: a right click opens the window's menu.
function snd_win_rclick(flags)
    if type(flags) ~= "number" or not miniwin.hotspot_got_rh_mouse
    or bit.band(flags, miniwin.hotspot_got_rh_mouse) == 0 then return false end
    snd_win_mouse_up(flags)
    return true
end

local function to_front()
    if type(z_order_boost) == "function" then z_order_boost(win) end
end

-- 'xset winreset': the main window anew, and the other windows to the corner.
function xset_winreset()
    xg_create_window()
    if scan_popup_reset then scan_popup_reset() end
    if reroll_popup_reset then reroll_popup_reset() end
    if maze_popup_reset then maze_popup_reset() end
    if stats_popup_reset then stats_popup_reset() end
    if rooms_popup_reset then rooms_popup_reset() end
    if hp_reset_position then hp_reset_position() end
    if sp_reset_position then sp_reset_position() end
    if snd_window_z_reset then snd_window_z_reset() end
end

-- ─── SHOW / HIDE ─────────────────────────────────────────────────────────────

function xg_show_window()
    -- WindowShow does nothing to a window that no longer exists, which is how
    -- the window could vanish and refuse to come back: 'xset win on' called
    -- WindowShow on a deleted handle, silently, and only 'xset winreset'
    -- (which recreates it) had any effect. Rebuild it first if it is gone.
    if not window_exists() then
        xg_create_window()
    end
    WindowShow(win, true)
    to_front()
    snd_set_setting("xgui_window_onoff", "on", false)
end

function xg_hide_window(flags)
    if snd_win_rclick(flags) then return end
    -- No existence guard: WindowShow on a deleted handle is already a no-op,
    -- and a guard here would only make "hide" depend on module-local state
    -- that nothing outside can observe.
    WindowShow(win, false)
    snd_set_setting("xgui_window_onoff", "off", false)
end

function xg_toggle_window()
    -- A window that has been destroyed while the setting still says "on" must
    -- come back, not toggle off.
    if window_exists() and snd_get_setting("xgui_window_onoff", "on") == "on" then
        xg_hide_window()
    else
        xg_show_window()
    end
end

-- Alias handler: 'xset win <on|off|show|hide|max|expand|min|collapse>'.
--
-- The alias captures that word, but it used to run xg_toggle_window(), which
-- takes no arguments -- so every form simply flipped visibility. 'xset win on'
-- could turn the window OFF, and the expand/collapse forms did nothing they
-- claimed to.
-- Alias handler: 'xset cols [column] [on|off|<width>]', in any order.
--
-- The two arguments are unordered on purpose. "xset cols off hops" and
-- "xset cols hops off" are the same sentence to anyone typing quickly, and
-- refusing one of them teaches nothing.
--
--   xset cols                 list every column and its state
--   xset cols hops            flip one
--   xset cols off hops        set one, either word order
--   xset cols off             every optional column off
--   xset cols on              every optional column back on
--   xset cols 20              20 characters of keyword
--   xset cols on 20           show the keyword column, 20 characters wide
--
-- A bare number means the keyword column because it is the only one with a
-- width; if another ever gains one, a number will have to name its column.
function xset_cols(name, line, wildcards)
    local w  = (type(wildcards) == "table" and wildcards) or {}
    local t1 = tostring(w.col   or w[1] or ""):lower()
    local t2 = tostring(w.state or w[2] or ""):lower()

    -- 'xset cols mob 60': widen the mob name at the destination's expense.
    if t1 == "mob" or t2 == "mob" then
        local pct = tonumber(t1 == "mob" and t2 or t1)
        if not pct then
            InfoNote("SnD: the mob name gets ", math.floor(xg_mob_col_share() * 100 + 0.5),
                     "% of the space it shares with the destination. 'xset cols mob <25-75>' changes it.")
            return
        end
        pct = math.max(MOB_PCT_MIN, math.min(MOB_PCT_MAX, math.floor(pct)))
        snd_set_setting("col_mob_pct", tostring(pct), true)
        InfoNote("SnD: mob column set to ", pct, "%.")
        if type(xg_draw_window) == "function" then xg_draw_window() end
        return
    end

    local col, state, width
    local function classify(tok)
        if tok == "" then return end
        if tok == "on" or tok == "off" then
            state = tok
        elseif tonumber(tok) then
            width = tonumber(tok)
        elseif list_column_def(tok) then
            col = tok
        else
            return tok            -- unrecognised, reported by the caller
        end
    end
    local bad = classify(t1) or classify(t2)

    if bad then
        local names = {}
        for _, c in ipairs(LIST_COLUMNS) do names[#names + 1] = c.key end
        UsageNote("SnD: xset cols: '", bad, "' is not a column, on, off, or a ",
                  "width. Columns: ", table.concat(names, ", "), ".")
        return
    end

    -- Nothing at all: show what there is.
    if not col and not state and not width then
        InfoNote("SnD: List columns -- 'xset cols <column> [on|off]' to change.")
        for _, c in ipairs(LIST_COLUMNS) do
            local ws = c.width_setting
                       and string.format("  (%d chars)", list_column_width(c.key))
                       or ""
            InfoNote(string.format("  %-5s %-3s  %s%s",
                c.key, list_column_shown(c.key) and "on" or "off", c.desc, ws))
        end
        InfoNote("  The number, mob and destination columns are always shown.")
        InfoNote("  'xset cols off' hides them all; 'xset cols 20' sets the ",
                 "keyword width.")
        return
    end

    -- A width with no column named can only mean the one column that has one.
    if width and not col then col = "kw" end

    -- A bare on/off with no column is the sweeping form.
    if not col then
        for _, c in ipairs(LIST_COLUMNS) do
            snd_set_setting(c.setting, state, true)
        end
        InfoNote("SnD: every optional column is now ", state,
                 " (number, mob and destination always show).")
        if type(xg_draw_window) == "function" then xg_draw_window() end
        return
    end

    local def = list_column_def(col)

    if width then
        if not def.width_setting then
            UsageNote("SnD: xset cols: the ", def.label,
                      " column has no adjustable width.")
            return
        end
        local clamped = math.max(def.width_min,
                                 math.min(def.width_max, math.floor(width)))
        snd_set_setting(def.width_setting, tostring(clamped), true)
        if clamped ~= math.floor(width) then
            InfoNote("SnD: ", def.label, " width must be between ",
                     tostring(def.width_min), " and ", tostring(def.width_max),
                     " characters; set to ", tostring(clamped), ".")
        else
            InfoNote("SnD: ", def.label, " column is ", tostring(clamped),
                     " characters wide.")
        end
    end

    -- A width given with no on/off implies you want to see it; asking for 20
    -- characters of a hidden column and being shown nothing is not an answer.
    if not state and width and not list_column_shown(col) then
        state = "on"
    end

    if state then
        snd_set_setting(def.setting, state, true)
        InfoNote("SnD: ", def.label, " column is ", state, " (", def.desc, ").")
    elseif not width then
        local flipped = list_column_shown(col) and "off" or "on"
        snd_set_setting(def.setting, flipped, true)
        InfoNote("SnD: ", def.label, " column is ", flipped, " (", def.desc, ").")
    end

    if type(xg_draw_window) == "function" then xg_draw_window() end
end

function xg_window_command(name, line, wildcards)
    local w = (type(wildcards) == "table" and wildcards) or {}
    local opt = tostring(w.onoff or w[1] or ""):lower()

    if opt == "on" or opt == "show" or opt == "1" or opt == "true" then
        xg_show_window()
    elseif opt == "off" or opt == "hide" or opt == "0" or opt == "false" then
        xg_hide_window()
    elseif opt == "max" or opt == "maximize" or opt == "expand" then
        if xg_expand_window() then
            InfoNote("SnD: window expanded to its previous height.")
        else
            InfoNote("SnD: window is already at its normal height.")
        end
    elseif opt == "min" or opt == "minimize" or opt == "collapse" then
        if xg_collapse_window() then
            InfoNote("SnD: window rolled up to the tab and TNL bar.")
        else
            InfoNote("SnD: window is already rolled up.")
        end
    else
        xg_toggle_window()
    end
end

-- Alias handler: 'xset win tabs [single|multi]'.
--
-- 'single' collapses quest/CP/GQ down to one tab that always shows whichever
-- is currently active -- current_activity for CP/GQ, quest as the fallback
-- when neither is running -- instead of three you click between. Reuses
-- is_tab_visible/visible_tabs (see the comment above is_tab_visible) rather
-- than a parallel single-tab code path, so drawing, scrolling, and the
-- title-bar buttons all keep working exactly as they already do for
-- whichever one tab is showing.
function xg_window_tabs_command(name, line, wildcards)
    local w    = (type(wildcards) == "table" and wildcards) or {}
    local mode = tostring(w.mode or w[1] or ""):lower()

    if mode == "single" or mode == "multi" then
        snd_set_setting("tab_mode", mode, true)
        InfoNote("SnD: Tabs: " .. mode .. (mode == "single"
            and " -- one tab, following whichever of quest/CP/GQ is active."
            or " -- quest, CP, and GQ each get their own tab again."))
        if window_exists() then xg_draw_window() end
    else
        local cur = snd_get_setting("tab_mode", "multi")
        InfoNote("SnD: Tabs: " .. cur .. ".  'xset win tabs single' for one " ..
            "tab that follows whichever activity is current; " ..
            "'xset win tabs multi' for the usual three.")
    end
end

-- ─── SCROLL HANDLER ──────────────────────────────────────────────────────────
-- Wired to every hotspot in the scrollable area via WindowScrollwheelHandler.
-- Wheel delta: bit 0x100 set = backward (down), clear = forward (up).

function snd_list_scroll(flags, hotspot_id)
    flags = flags or 0
    local tab = _active_tab
    if tab ~= "cp" and tab ~= "gq" then return end

    local max_off = _list_max_off
    local off     = math.min(_scroll_offset[tab] or 0, max_off)

    if bit.band(flags, 0x100) ~= 0 then
        off = math.min(max_off, off + 3)
    else
        off = math.max(0, off - 3)
    end

    _scroll_offset[tab] = off
    if _scrollbar then _scrollbar.step = off + 1 end
    redraw_list_area()
end

-- ─── THEME ───────────────────────────────────────────────────────────────────

function OnPluginThemeChange()
    xg_create_window()
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    return true
end

-- ─── STATE PERSISTENCE ───────────────────────────────────────────────────────

function xg_save_window_state()
    -- Safe to call even after xg_destroy_window: movewindow.save_state guards
    -- its own WindowInfo() calls and falls back to the last known position, so
    -- a destroyed window keeps its saved coordinates rather than losing them.
    movewindow.save_state(win)
    -- A window nudged into view keeps the player's own position on file.
    if _rescued and windowinfo and windowinfo.window_left == _rescued.x
    and windowinfo.window_top == _rescued.y then
        SetVariable("mw_" .. win .. "_windowx", _home.x)
        SetVariable("mw_" .. win .. "_windowy", _home.y)
    end
    SetVariable("snd_win_width",  tostring(_width))
    SetVariable("snd_win_height", tostring(_height))
    SetVariable("snd_win_min_h",  tostring(_min_expand_h))
    SetVariable("snd_win_collapsed",      _collapsed and "1" or "")
    SetVariable("snd_win_pre_collapse_h", _pre_collapse_h and tostring(_pre_collapse_h) or "")
    if type(sp_save_state) == "function" then sp_save_state() end
    if type(hp_save_state) == "function" then hp_save_state() end
end

-- Miniwindow positions are measured from MUSHclient's output area, so that
-- (GetInfo 281 and 280), not the monitor, decides what is in view. Run shortly
-- after the window is created and whenever the output area is resized. A window
-- out of view is nudged to the nearest visible spot, and goes back when there
-- is room again.
function xg_check_window_position(quiet)
    if not windowinfo or not WindowInfo(win, 1) then return end
    local out_w, out_h = tonumber(GetInfo(281)), tonumber(GetInfo(280))
    if not out_w or not out_h or out_w < 100 or out_h < 100 then return end

    local x = tonumber(windowinfo.window_left) or DEFAULT_X
    local y = tonumber(windowinfo.window_top)  or DEFAULT_Y
    -- Anywhere but where we put it means the player has moved it since.
    if not _rescued or x ~= _rescued.x or y ~= _rescued.y then
        _home, _rescued = { x = x, y = y }, nil
    end

    local EDGE = 20            -- the margin dragging allows (movewindow)
    local width = _width or MIN_W
    local new_x = math.max(EDGE - width, math.min(_home.x, out_w - EDGE))
    local new_y = math.max(0, math.min(_home.y, out_h - EDGE))
    if new_x == _home.x and new_y == _home.y then
        _rescued = nil
    else
        _rescued = { x = new_x, y = new_y }
        if not quiet and not _rescue_told and type(InfoNote) == "function" then
            _rescue_told = true
            InfoNote("SnD: the window's position (", tostring(_home.x), ",", tostring(_home.y),
                     ") is outside the ", tostring(out_w), "x", tostring(out_h),
                     " output area, so it is shown at the edge. Drag it to keep a new place.")
        end
    end

    if new_x ~= x or new_y ~= y then
        windowinfo.window_left, windowinfo.window_top = new_x, new_y
        WindowPosition(win, new_x, new_y, windowinfo.window_mode, windowinfo.window_flags)
    end
end

function xg_destroy_window()
    if WindowInfo(win, 1) then WindowDelete(win) end
    -- movewindow keeps this table, and later saves write from it. Give it back
    -- the player's position if the window was only nudged into view.
    if _rescued and windowinfo and windowinfo.window_left == _rescued.x
    and windowinfo.window_top == _rescued.y then
        windowinfo.window_left, windowinfo.window_top = _home.x, _home.y
    end
    _rescued = nil
    -- Clear the movewindow handle too.  Leaving it set is what made the cheap
    -- `if not windowinfo` guards pass against a window that no longer exists;
    -- xg_create_window reinstalls it, and nothing reads it in between.
    windowinfo = nil
    if type(sp_destroy) == "function" then sp_destroy() end
    if type(hp_destroy) == "function" then hp_destroy() end
end

-- ─── CREATE / INIT ───────────────────────────────────────────────────────────

function xg_create_window()
    -- Forget the column footprint: the font is chosen below, and a different
    -- font changes every column's pixel width without any column having
    -- changed. Re-adopting on the next draw stops a font change being read as
    -- a column change and resizing the window for it.
    _col_fixed_w = nil
    _screen_w = tonumber(GetInfo(281)) or 1920
    _screen_h = tonumber(GetInfo(280)) or 1080
    local dpi_h = (type(GetDeviceCaps) == "function") and GetDeviceCaps(88) or nil
    -- Font scale follows the monitor (GetSystemMetrics 0 and 1: its width and
    -- height in pixels), not the size of MUSHclient's output area.
    local mon_w, mon_h
    if type(GetSystemMetrics) == "function" then
        mon_w, mon_h = GetSystemMetrics(0), GetSystemMetrics(1)
    end
    if not (tonumber(mon_w) and mon_w > 0 and tonumber(mon_h) and mon_h > 0) then
        mon_w, mon_h = _screen_w, nil
    end
    _scale    = compute_scale(mon_w, dpi_h, mon_h)

    local saved_w   = tonumber(GetVariable("snd_win_width"))
    local saved_h   = tonumber(GetVariable("snd_win_height"))
    local saved_min = tonumber(GetVariable("snd_win_min_h"))
    -- A damaged state file must not leave a window nobody can grab.
    _width        = math.max(MIN_W, saved_w or math.floor(_screen_w * 0.28))
    _height       = math.max(MIN_H, saved_h or DEFAULT_H)
    _min_expand_h = saved_min or DEFAULT_H
    -- _height above may itself be the collapsed height (that is what was
    -- saved) -- restoring _collapsed alongside it is what makes 'xset win
    -- expand' able to do anything after a reload, instead of finding
    -- _collapsed reset to false with no saved height to distrust it against.
    _collapsed      = GetVariable("snd_win_collapsed") == "1"
    _pre_collapse_h = tonumber(GetVariable("snd_win_pre_collapse_h"))

    local font_name, font_size = select_font(_scale)
    _active_font_name = font_name
    _active_font_size = font_size
    local font_bold   = snd_get_setting("window_font_bold",   "off") == "on"
    local font_italic = snd_get_setting("window_font_italic", "off") == "on"

    adopt_legacy_window_position()

    windowinfo = movewindow.install(
        win,
        miniwin.pos_top_right,
        miniwin.create_absolute_location,
        false,
        nil,
        { mouseup = snd_win_mouse_up },
        { x = DEFAULT_X, y = DEFAULT_Y }
    )

    -- The saved position is used as it is. Whether it is in view is checked
    -- later (see xg_check_window_position): the output area may not have its
    -- final size yet.
    _home, _rescued, _rescue_told = nil, nil, nil

    WindowCreate(
        win,
        windowinfo.window_left,
        windowinfo.window_top,
        _width,
        _height,
        windowinfo.window_mode,
        windowinfo.window_flags,
        0x000000
    )

    apply_fonts(font_name, font_size, font_bold, font_italic)

    if _scrollbar then
        _scrollbar:unInit()
        _scrollbar = nil
    end

    WindowShow(win, snd_get_setting("xgui_window_onoff", "on") == "on")
    xg_draw_window()
    if snd_get_setting("xgui_window_onoff", "on") == "on" and type(z_order_boost) == "function" then
        z_order_boost(win)
    end
    -- Now (quietly) so 'xset winreset' acts at once, and again after the
    -- output area has had time to reach its size.
    xg_check_window_position(true)
    DoAfterSpecial(5, 'if xg_check_window_position then xg_check_window_position() end',
                   sendto and sendto.script or 12)
    DoAfterSpecial(5, 'if snd_window_z_restore then snd_window_z_restore() end',
                   sendto and sendto.script or 12)
end
