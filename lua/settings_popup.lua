-- settings_popup.lua
-- Standalone settings popup window.
-- Open with sp_open() / sp_toggle(), or the 'snd settings' alias / right-click menu.
-- Depends on: constants.lua, util.lua, settings.lua, window.lua (for snd_pick_font,
--   xg_draw_window, _active_font_name, _active_font_size via snd_get_setting)

require "movewindow"
require "scrollbar"

-- ─── CONSTANTS ───────────────────────────────────────────────────────────────

local SP_WIN        = "snd_sp"
local SP_FONT       = "sp_f"
local SP_FONT_B     = "sp_f_b"
local SP_MIN_W      = 300
local SP_MIN_H      = 180
local SP_DEF_W      = 410
local SP_DEF_H      = 540
local SP_PAD_LEFT   = 6
local SP_PAD_RIGHT  = 6
local SP_SB_W       = 10

-- ─── STATE ───────────────────────────────────────────────────────────────────

local _sp_created   = false
local _sp_width     = SP_DEF_W
local _sp_height    = SP_DEF_H
local _sp_hs        = {}
local _sp_scroll    = 0
local _sp_max_off   = 0
local _sp_sb        = nil
local _sp_items     = {}
local _sp_resize_sx = 0
local _sp_resize_sy = 0
local _sp_winfo     = nil   -- movewindow state

-- ─── SETTINGS DEFINITIONS ────────────────────────────────────────────────────

local SP_DEFS = {
    { cat = "Font",
      key = "__font",                label = "Font",                      type = "font",   is_global = true },
    { cat = "Colors -- Window",
      key = "color_accent",          label = "Active Tab Line",            type = "color",  is_global = true, default = "#00B4E0" },
    { cat = "Colors -- Window",
      key = "color_accent2",         label = "Tab Border",                 type = "color",  is_global = true, default = "", theme = true },
    { cat = "Colors -- Window",
      key = "color_info_bg",         label = "Info Bar BG",                type = "color",  is_global = true, default = "", theme = true },
    { cat = "Colors -- Window",
      key = "color_info_tnl",        label = "Info Bar TNL Text",          type = "color",  is_global = true, default = "#C0C0C0" },
    { cat = "Colors -- Window",
      key = "color_info_nx",         label = "Info Bar NoExp Flag",        type = "color",  is_global = true, default = "#00DD44" },
    { cat = "Colors -- Window",
      key = "color_info_today_label",label = "Info Bar Today Label",       type = "color",  is_global = true, default = "", theme = true },
    { cat = "Colors -- Window",
      key = "color_info_today_val",  label = "Info Bar Cutoff & Today",       type = "color",  is_global = true, default = "#87CEFA" },
    { cat = "Colors -- Tabs",
      key = "color_tab_quest",       label = "Quest Tab Line",             type = "color",  is_global = true, default = "" },
    { cat = "Colors -- Tabs",
      key = "color_tab_cp",          label = "CP Tab Line",                type = "color",  is_global = true, default = "" },
    { cat = "Colors -- Tabs",
      key = "color_tab_gq",          label = "GQ Tab Line",                type = "color",  is_global = true, default = "" },
    { cat = "Colors -- Tabs",
      key = "color_tab_flash",       label = "Quest Ready Flash",          type = "color",  is_global = true, default = "#FFA500" },
    { cat = "Status",
      help = "tab status",
      key = "tab_status",            label = "Tab Status Colors",          type = "toggle", is_global = true, default = "on" },
    { cat = "Status",
      key = "color_tabstate_ready",    label = "Can Take Quest / CP / GQ",   type = "color",  is_global = true, default = "#2E8B57" },
    { cat = "Status",
      key = "color_tabstate_blocked",  label = "Cannot Take",                type = "color",  is_global = true, default = "#4A3030" },
    { cat = "Colors -- Targets",
      key = "color_unique_tag",      label = "Unique Mob Mark",            type = "color",  is_global = true, default = "#FF66FF" },
    { cat = "Colors -- Targets",
      key = "color_normal",          label = "Normal",                     type = "color",  is_global = true, default = "#E0E0E0" },
    { cat = "Colors -- Targets",
      key = "color_targeted",        label = "Current Target",             type = "color",  is_global = true, default = "#FF4000" },
    { cat = "Colors -- Targets",
      key = "color_dead",            label = "Server-Dead",                type = "color",  is_global = true, default = "#484848" },
    { cat = "Colors -- Targets",
      key = "color_unknown",         label = "Unknown Location",           type = "color",  is_global = true, default = "#FF0000" },
    { cat = "Colors -- Targets",
      key = "color_alternating_row", label = "Alternating Row",            type = "color",  is_global = true, default = "", theme = true },
    { cat = "Colors -- Quest",
      key = "color_quest_available", label = "Quest Ready",                type = "color",  is_global = true, default = "#1E90FF" },
    { cat = "Colors -- Quest",
      key = "color_quest_complete",  label = "Quest Complete",             type = "color",  is_global = true, default = "#7CFC00" },
    { cat = "Colors -- Quest",
      key = "color_quest_turnin",    label = "Turn In Quest Tab",          type = "color",  is_global = true, default = "#FFD700" },
    { cat = "Colors -- Quest",
      key = "color_quest_urgent",    label = "Quest Time Running Out",     type = "color",  is_global = true, default = "#D00000" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_mob",          label = "Mob Name",                   type = "color",  is_global = true, default = "#FFFFFF" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_room",         label = "Room Name",                  type = "color",  is_global = true, default = "#90EE90" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_zone",         label = "Zone",                       type = "color",  is_global = true, default = "#FFD700" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_lvl",          label = "Level Range",                type = "color",  is_global = true, default = "#FFA07A" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_kills",        label = "Kill Count",                 type = "color",  is_global = true, default = "#87CEEB" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_row_bg",       label = "Alternating Row BG",         type = "color",  is_global = true, default = "#191970" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_col_header",   label = "Column Headers",             type = "color",  is_global = true, default = "#606060" },
    { cat = "Colors -- Mob Search",
      key = "color_ms_title",        label = "Search Term",                type = "color",  is_global = true, default = "#00D4FF" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_0",       label = "Unrated",                     type = "color",  is_global = true, default = "#708090" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_1",       label = "Difficulty 1 (easy)",         type = "color",  is_global = true, default = "#708090" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_2",       label = "Difficulty 2",                type = "color",  is_global = true, default = "#44CC44" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_3",       label = "Difficulty 3",                type = "color",  is_global = true, default = "#FFCC00" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_4",       label = "Difficulty 4",                type = "color",  is_global = true, default = "#FF8800" },
    { cat = "Colors -- Campaign Reroll",
      key = "color_reroll_5",       label = "Difficulty 5 (hard)",         type = "color",  is_global = true, default = "#FF3333" },
    { cat = "Colors -- Consider",
      key = "color_con_1",           label = "-20 and below",              type = "color",  is_global = true, default = "cornflowerblue" },
    { cat = "Colors -- Consider",
      key = "color_con_2",           label = "-19 to -10",                 type = "color",  is_global = true, default = "deepskyblue" },
    { cat = "Colors -- Consider",
      key = "color_con_3",           label = "-9 to -5",                   type = "color",  is_global = true, default = "turquoise" },
    { cat = "Colors -- Consider",
      key = "color_con_4",           label = "-4 to -2",                   type = "color",  is_global = true, default = "mediumspringgreen" },
    { cat = "Colors -- Consider",
      key = "color_con_5",           label = "-1 to +1",                   type = "color",  is_global = true, default = "lime" },
    { cat = "Colors -- Consider",
      key = "color_con_6",           label = "+2 to +4",                   type = "color",  is_global = true, default = "lawngreen" },
    { cat = "Colors -- Consider",
      key = "color_con_7",           label = "+5 to +9",                   type = "color",  is_global = true, default = "limegreen" },
    { cat = "Colors -- Consider",
      key = "color_con_8",           label = "+10 to +15",                 type = "color",  is_global = true, default = "greenyellow" },
    { cat = "Colors -- Consider",
      key = "color_con_9",           label = "+16 to +20",                 type = "color",  is_global = true, default = "#EFF22D" },
    { cat = "Colors -- Consider",
      key = "color_con_10",          label = "+21 to +30",                 type = "color",  is_global = true, default = "gold" },
    { cat = "Colors -- Consider",
      key = "color_con_11",          label = "+31 to +40",                 type = "color",  is_global = true, default = "darkorange" },
    { cat = "Colors -- Consider",
      key = "color_con_12",          label = "+41 to +50",                 type = "color",  is_global = true, default = "orangered" },
    { cat = "Colors -- Consider",
      key = "color_con_13",          label = "+51 and above",              type = "color",  is_global = true, default = "red" },
    { cat = "Display",
      help = "autoexpand",
      key = "list_display_mode",     label = "Auto-Expand List (CP/GQ)",   type = "toggle", is_global = true,
      values = { "expand", "scroll" }, default = "expand" },
    { cat = "Display",
      help = "cp timer",
      key = "cp_timer",              label = "Next CP Timer (Superhero)",  type = "toggle", is_global = false, default = "off" },
    { cat = "Display",
      help = "cp timer",
      key = "cp_login_check",        label = "Check CP on Login",          type = "toggle", is_global = false, default = "off" },
    { cat = "Display",
      help = "window buttons",
      key = "window_buttons",        label = "Command Buttons",            type = "toggle", is_global = true,  default = "on" },
    { cat = "Display",
      help = "show tabs",
      key = "tab_show_cp",           label = "Show CP Tab",                type = "toggle", is_global = false, default = "on" },
    { cat = "Display",
      help = "show tabs",
      key = "tab_show_gq",           label = "Show GQ Tab",                type = "toggle", is_global = false, default = "on" },
    { cat = "Display",
      help = "cols",
      key = "col_show_hops",         label = "Column: Hops",               type = "toggle", is_global = true,  default = "on" },
    { cat = "Display",
      help = "cols",
      key = "col_show_diff",         label = "Column: Diff",               type = "toggle", is_global = true,  default = "on" },
    { cat = "Display",
      help = "cols",
      key = "col_show_kw",           label = "Column: Keyword",            type = "toggle", is_global = true,  default = "off" },
    { cat = "Display",
      help = "cols",
      key = "col_show_type",         label = "Column: Type",               type = "toggle", is_global = true,  default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_last", label = "Show Last Section", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_today", label = "Show Today Section", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_since", label = "Show Since Section", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_results", label = "Show Wins and Failures", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_qp", label = "Show Quest Points", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_rewards", label = "Show Gold and Rewards", type = "toggle", is_global = true, default = "on" },
    { cat = "Main Window Statistics",
      help = "window stats",
      key = "panel_show_times", label = "Show Times", type = "toggle", is_global = true, default = "on" },
    { cat = "Behavior",
      help = "xset roomwin",
      key = "rooms_window",          label = "Room List Window",           type = "toggle", is_global = false, default = "off" },
    { cat = "Behavior",
      help = "xset smartscan",
      key = "scan_mode",             label = "Smartscan",                  type = "cycle",  is_global = false, default = "highlight",
      values = { "highlight", "target", "none" } },
    { cat = "Behavior",
      help = "xset scanwin",
      key = "scan_window",           label = "Scan Window",                type = "toggle", is_global = false, default = "off" },
    { cat = "Behavior",
      help = "xset feedback",
      key = "feedback",              label = "Explain What xcp Skips",     type = "toggle", is_global = false, default = "on" },
    { cat = "Behavior",
      help = "xset rerollwin",
      key = "reroll_window",         label = "Campaign Reroll Window",     type = "toggle", is_global = false, default = "on" },
    { cat = "Behavior",
      help = "xset scanhide",
      key = "scan_hide",             label = "Hide Scan In Main Window",   type = "toggle", is_global = false, default = "off" },
    { cat = "Behavior",
      help = "xset scanremember",
      key = "scan_remember",         label = "Remember Scan Target",       type = "toggle", is_global = false, default = "off" },
    { cat = "Behavior",
      key = "color_scan_target",     label = "Scan Highlight Color",      type = "color",  is_global = true,  default = "#5C4A00" },
    { cat = "Behavior",
      help = "xset scanplayers",
      key = "scan_players",          label = "Show Players on Scan",       type = "toggle", is_global = false, default = "on" },
    { cat = "Behavior",
      help = "xset killcheck",
      key = "kill_check",            label = "Check After Each Kill",      type = "toggle", is_global = false, default = "on" },
    { cat = "Behavior",
      help = "xset qwnotes",
      key = "qw_notes",              label = "Room Notes After qw",        type = "toggle", is_global = true,  default = "off" },
    { cat = "Behavior",
      help = "maze guide",
      key = "maze_guide",            label = "Maze Guidance",              type = "toggle", is_global = true,  default = "on" },
    { cat = "Behavior",
      help = "maze guide",
      key = "mstep_auto",            label = "Automatic mstep",            type = "toggle", is_global = true,  default = "off" },
    { cat = "Behavior",
      help = "xkey",
      key = "door_keys",             label = "Key Lookup At Locked Doors",  type = "toggle", is_global = true,  default = "on" },
    { cat = "Behavior",
      help = "xcp override",
      key = "xcp_override",          label = "xcp Override (Go To Dead Targets)", type = "toggle", is_global = false, default = "off" },
    { cat = "Behavior",
      help = "xset debug",
      key = "debug_mode",            label = "Debug Mode",                 type = "toggle", is_global = true,  default = "off" },
    { cat = "Quest Warning",
      key = "quest_warn_minutes",    label = "Warn At Minutes Left",       type = "minutes", is_global = true, default = "" },
    { cat = "Quest Warning",
      key = "quest_warn_sound",      label = "Warning Sound (.wav)",       type = "sound",   is_global = true, default = "" },
    { cat = "Quest Warning",
      key = "quest_tab_gradient",    label = "Tab Fade Over Last Minutes", type = "span",    is_global = true, default = "" },
    { cat = "Campaign Warning",
      help = "xset cpwarn",
      key = "cp_warn",               label = "Campaign Time-Left Warning", type = "toggle", is_global = true,  default = "on" },
    { cat = "Campaign Warning",
      key = "cp_warn_minutes",       label = "Warn At Minutes Left",       type = "minutes", is_global = true, default = "60,15",
      prompt = "Warn when the campaign has this many minutes left.\nSeparate several with commas, such as 60,15. Leave empty for none." },
    { cat = "Notices",
      help = "xset herenote",
      key = "here_note",             label = "Targets-Here Note",          type = "toggle", is_global = true,  default = "off" },
    { cat = "Notices",
      help = "xset eta",
      key = "eta",                   label = "Finish Time Estimate",       type = "toggle", is_global = true,  default = "on" },
    { cat = "Notices",
      help = "xset pb",
      key = "personal_best",         label = "Personal Best Times",        type = "toggle", is_global = true,  default = "on" },
    { cat = "Notices",
      help = "xset doorwarn",
      key = "door_warn",             label = "Locked Door Warning",        type = "toggle", is_global = true,  default = "on" },
    { cat = "Database Backup",
      help = "snd backup",
      key = "db_backup_auto",        label = "Daily Automatic Backup",     type = "toggle", is_global = true,  default = "on" },
    { cat = "Database Backup",
      key = "db_backup_keep",        label = "Backups Kept",               type = "number", is_global = true,  default = "5" },
    { cat = "Database Backup",
      key = "db_backup_days",        label = "Days Kept",                  type = "number", is_global = true,  default = "30" },
    { cat = "Global Quest",
      help = "xset gqnearest",
      key = "gq_nearest",            label = "GQ: Run to Nearest Room",    type = "toggle", is_global = false, default = "off" },
    { cat = "Pathing",
      help = "xset favorites",
      key = "favorites_first",       label = "Favorite Areas First",       type = "toggle", is_global = false, default = "off" },
    { cat = "Pathing",
      help = "xset favstar",
      key = "favorite_star",         label = "Star Favorite Areas",        type = "toggle", is_global = false, default = "on" },
    { cat = "Pathing",
      help = "pathing",
      key = "pathing_enabled",       label = "Route Optimization",         type = "toggle", is_global = true,  default = "on" },
    { cat = "Pathing",
      help = "pathing",
      key = "pathing_express_group", label = "Express Mob Grouping",       type = "cycle",  is_global = true,  default = "off",
      values = { "off", "first", "last" } },
}

-- Categories folded shut, remembered between sessions: names joined by "|".
local function sp_collapsed()
    local set = {}
    for name in (snd_get_setting("sp_collapsed", "") .. "|"):gmatch("(.-)|") do
        if name ~= "" then set[name] = true end
    end
    return set
end

local function sp_save_collapsed(set)
    local names = {}
    for name in pairs(set) do names[#names + 1] = name end
    table.sort(names)
    snd_set_setting("sp_collapsed", table.concat(names, "|"), true)
end

local function sp_build_items()
    local items    = {}
    local last_cat = nil
    local shut     = sp_collapsed()
    for _, def in ipairs(SP_DEFS) do
        if def.cat ~= last_cat then
            items[#items + 1] = { is_header = true, label = def.cat, shut = shut[def.cat] == true }
            last_cat = def.cat
        end
        if not shut[def.cat] then items[#items + 1] = def end
    end
    return items
end

-- Fold one category shut or open (name given), or all of them (true / false).
local function sp_fold(which, state)
    local set = {}
    if which == "all" then
        if state then for _, def in ipairs(SP_DEFS) do set[def.cat] = true end end
    else
        set = sp_collapsed()
        if set[which] then set[which] = nil else set[which] = true end
    end
    sp_save_collapsed(set)
    sp_draw()
end

-- ─── FONT ────────────────────────────────────────────────────────────────────

local function sp_font_lh()
    return WindowFontInfo(SP_WIN, SP_FONT, 1)
end

local function sp_setup_font()
    local name = snd_get_setting("window_font", "")
    local size = tonumber(snd_get_setting("window_font_size", "")) or 0
    if name == "" or size == 0 then
        name = "Courier New"; size = 9
    end
    local bold   = snd_get_setting("window_font_bold",   "off") == "on"
    local italic = snd_get_setting("window_font_italic", "off") == "on"
    WindowFont(SP_WIN, SP_FONT, name, size, bold, italic, false, false, 0)
    WindowFont(SP_WIN, SP_FONT_B, name, size, true, italic, false, false, 0)
end

-- ─── COLOR HELPERS ───────────────────────────────────────────────────────────

local function sp_colorref_to_rgb(cref)
    local r = bit.band(cref,                 0xFF)
    local g = bit.band(bit.rshift(cref,  8), 0xFF)
    local b = bit.band(bit.rshift(cref, 16), 0xFF)
    return bit.lshift(r, 16) + bit.lshift(g, 8) + b
end

-- ─── DISPLAY HELPER ──────────────────────────────────────────────────────────

local function sp_display(def)
    if def.key == "__font" then
        local fn = snd_get_setting("window_font", "")
        local fs = snd_get_setting("window_font_size", "")
        if fn == "" then fn = "Courier New"; fs = "9" end
        return fn .. (fs ~= "" and (" " .. fs .. "pt") or "")
    elseif def.type == "toggle" then
        local cur = snd_get_setting(def.key, def.default or "off")
        if def.values then
            return cur == def.values[1] and "On" or "Off"
        end
        return cur == "on" and "On" or "Off"
    elseif def.type == "cycle" then
        local cur = snd_get_setting(def.key, def.default or "")
        return cur:sub(1,1):upper() .. cur:sub(2)
    elseif def.type == "color" then
        local v = snd_get_setting(def.key, def.default or "")
        return v ~= "" and v or (def.theme and "(theme)" or "(default)")
    elseif def.type == "minutes" then
        local v = snd_get_setting(def.key, def.default or "")
        return v ~= "" and v or "Off"
    elseif def.type == "span" then
        local v = snd_get_setting(def.key, "")
        return v ~= "" and v or "Off"
    elseif def.type == "sound" then
        local v = snd_get_setting(def.key, "")
        return v ~= "" and (v:match("[^/\\]+$") or v) or "(default)"
    end
    return snd_get_setting(def.key, def.default or "")
end

-- ─── EDIT ────────────────────────────────────────────────────────────────────

local function sp_edit(def)
    if def.key == "__font" then
        snd_pick_font()   -- window.lua; calls xg_draw_window() + sp_draw_if_open()
        return
    end

    if def.type == "minutes" then
        if type(quest_warn_list) ~= "function" then
            InfoNote("SnD: update the plugin's modules to set quest warnings.")
            return
        end
        local typed = utils.inputbox(def.prompt or
            ("Warn when the quest has this many minutes left.\n" ..
             "Separate several with commas, such as 10,5. Leave empty for none."),
            "Search & Destroy", snd_get_setting(def.key, def.default or ""))
        if typed == nil then return end   -- cancelled
        local list = quest_warn_list(typed)
        snd_set_setting(def.key, list, true)
        if list ~= "" and snd_get_setting("sound_onoff", "off") ~= "on" then
            InfoNote("SnD: sounds are off, so the warning is text only. ",
                     "Type 'xset sound' to turn them on.")
        end
        sp_draw()

    elseif def.type == "number" then
        local typed = utils.inputbox(def.label .. " (1 or more):", "Search & Destroy",
            snd_get_setting(def.key, def.default))
        local n = typed and tonumber(typed:match("^%s*(%d+)%s*$"))
        if not n or n < 1 then return end
        snd_set_setting(def.key, tostring(n), true)
        sp_draw()

    elseif def.type == "span" then
        local typed = utils.inputbox(
            "The quest tab fades toward the 'Quest Time Running Out' color\n" ..
            "over this many minutes at the end of a quest, such as 20.\n" ..
            "Leave empty for no fade.",
            "Search & Destroy", snd_get_setting(def.key, ""))
        if typed == nil then return end
        local n = tonumber(typed:match("%d+")) or 0
        snd_set_setting(def.key, n > 0 and tostring(n) or "", true)
        xg_draw_window()
        sp_draw()

    elseif def.type == "sound" then
        -- Cancel keeps the current file; right-click goes back to the default.
        local path = utils.filepicker("Quest warning sound", nil, "wav",
            { wav = "Sound files" }, false)
        if not path then return end
        snd_set_setting(def.key, path, true)
        PlaySound(0, path)   -- so the choice can be heard
        sp_draw()

    elseif def.type == "color" then
        local cur = snd_get_setting(def.key, def.default or "")
        if cur == "" or cur == "off" then cur = "#FFFFFF" end
        -- ColourNameToRGB already answers in the order PickColour wants.
        local result = PickColour(ColourNameToRGB(cur))
        if result and result >= 0 then
            snd_set_setting(def.key,
                string.format("#%06X", sp_colorref_to_rgb(result)),
                def.is_global ~= false)
            xg_draw_window()
            sp_draw()
        end

    elseif def.type == "toggle" and def.key == "mstep_auto" and type(xset_mstep_auto) == "function" then
        -- Turning it on goes through the notice; it stays off until 'agree' is typed.
        local cur = snd_get_setting(def.key, def.default or "off")
        xset_mstep_auto("", "", { state = (cur == "on") and "off" or "on" })
        xg_draw_window()
        sp_draw()

    elseif def.type == "toggle" then
        local cur = snd_get_setting(def.key, def.default or "off")
        local new_val
        if def.values then
            new_val = (cur == def.values[1]) and def.values[2] or def.values[1]
        else
            new_val = (cur == "on") and "off" or "on"
        end
        snd_set_setting(def.key, new_val, def.is_global ~= false)
        if def.key == "debug_mode" then
            if new_val == "on" then
                debug_log_open(); debug_log_write("INFO", "Debug mode enabled.")
            else
                debug_log_write("INFO", "Debug mode disabled."); debug_log_close()
            end
        end
        if def.key == "rooms_window" and type(rooms_popup_refresh) == "function" then
            rooms_popup_refresh()
        end
        if def.key == "scan_window" and new_val == "off"
        and type(scan_popup_hide) == "function" then
            scan_popup_hide()
        end
        if def.key == "reroll_window" and new_val == "off"
        and type(reroll_popup_hide) == "function" then
            reroll_popup_hide()
        end
        xg_draw_window()
        sp_draw()

    elseif def.type == "cycle" then
        local cur = snd_get_setting(def.key, def.default or "")
        local vals = def.values
        local next_val = vals[1]
        for i, v in ipairs(vals) do
            if v == cur then
                next_val = vals[(i % #vals) + 1]
                break
            end
        end
        snd_set_setting(def.key, next_val, def.is_global ~= false)
        xg_draw_window()
        sp_draw()
    end
end

-- ─── DRAW ────────────────────────────────────────────────────────────────────

-- The main window's colours and shapes. Modules update one at a time, so an
-- older window.lua may not have them.
local function sp_palette()
    if type(xg_palette) == "function" then return xg_palette() end
    return { bg = 0x000000, text = 0xE0E0E0, muted = 0xA0A0A0, dim = 0x707070,
             stripe = 0x101010, panel = 0x1C1C1C, edge = 0x404040,
             idle = 0xF0965A, good = 0x69BE46 }
end

local function sp_round(...)
    if type(xg_round_box) == "function" then xg_round_box(...) end
end

local function sp_clear_hs()
    for _, id in ipairs(_sp_hs) do WindowDeleteHotspot(SP_WIN, id) end
    _sp_hs = {}
end

local function sp_add_hs(id, x1, y1, x2, y2, up, tip, cur)
    table.insert(_sp_hs, id)
    WindowDeleteHotspot(SP_WIN, id)
    WindowAddHotspot(SP_WIN, id, x1, y1, x2, y2,
        "", "", "", "", up or "",
        tip or "", cur or miniwin.cursor_arrow, 0)
end

function sp_draw()
    if not _sp_created then return end

    sp_setup_font()
    sp_clear_hs()

    local P        = sp_palette()
    local text_h   = sp_font_lh()
    local lh       = text_h + 6          -- row height, text centred in it
    local font_h   = Theme.TextHeight(SP_WIN, SP_FONT)
    local _, body_top = Theme.BodyMetrics(SP_WIN, SP_FONT, font_h, 1)

    WindowRectOp(SP_WIN, 2, 0, body_top, _sp_width, _sp_height, P.bg)

    _sp_items = sp_build_items()

    local content_top = body_top + 2
    local content_bot = _sp_height - 3

    local visible  = math.max(1, math.floor((content_bot - content_top) / lh))
    local need_sb  = #_sp_items > visible
    local sb_res   = need_sb and SP_SB_W or 0
    local max_off  = math.max(0, #_sp_items - visible)
    _sp_scroll     = math.min(_sp_scroll, max_off)
    _sp_max_off    = max_off
    local offset   = _sp_scroll

    local row_right = _sp_width - SP_PAD_RIGHT - sb_res
    local usable_w  = _sp_width - SP_PAD_LEFT - SP_PAD_RIGHT - sb_res
    local val_right = row_right - 4
    local val_left  = val_right - math.min(220, math.floor(usable_w * 0.45))
    local help_w    = WindowTextWidth(SP_WIN, SP_FONT, "help") + 6

    local y = content_top
    for i = offset + 1, math.min(#_sp_items, offset + visible) do
        local item = _sp_items[i]
        local hs   = "sp_r" .. i
        local ty   = y + 3
        if item.is_header then
            sp_round(SP_WIN, SP_PAD_LEFT, y + 1, row_right, y + lh - 1, P.panel, P.edge)
            WindowText(SP_WIN, SP_FONT_B, (item.shut and "[+] " or "[-] ") .. item.label,
                SP_PAD_LEFT + 6, ty, row_right - 4, 0, P.idle, false)
            sp_add_hs(hs, 0, y, row_right, y + lh, "snd_sp_row_click",
                (item.shut and "Click to open " or "Click to fold shut ") .. item.label ..
                "\nRight-click: open or fold all", miniwin.cursor_hand)
            WindowScrollwheelHandler(SP_WIN, hs, "snd_sp_scroll")
        else
            if (i % 2) == 0 then
                WindowRectOp(SP_WIN, 2, SP_PAD_LEFT, y, row_right, y + lh, P.stripe)
            end
            WindowText(SP_WIN, SP_FONT, item.label,
                SP_PAD_LEFT + 10, ty, val_left - 6, 0, P.text, false)
            if item.type == "color" then
                local hex = snd_get_setting(item.key, item.default or "")
                if hex ~= "" then
                    local rgb = ColourNameToRGB(hex)
                    local sw  = lh - 6
                    sp_round(SP_WIN, val_left, y + 3, val_left + sw, y + lh - 3, rgb, P.muted)
                    WindowText(SP_WIN, SP_FONT, hex, val_left + sw + 6, ty, val_right, 0, P.muted, false)
                else
                    WindowText(SP_WIN, SP_FONT, sp_display(item), val_left, ty, val_right, 0, P.dim, false)
                end
            elseif item.type == "toggle" or item.type == "cycle" then
                local shown = sp_display(item)
                local lit   = shown ~= "Off"
                local pw    = WindowTextWidth(SP_WIN, SP_FONT, shown) + 16
                local room  = val_right - (item.help and help_w + 4 or 0)
                sp_round(SP_WIN, val_left, y + 2, math.min(room, val_left + pw), y + lh - 2,
                    P.panel, lit and P.good or P.edge)
                WindowText(SP_WIN, SP_FONT, shown, val_left + 8, ty, room, 0,
                    lit and P.good or P.muted, false)
            else
                WindowText(SP_WIN, SP_FONT, sp_display(item),
                    val_left, ty, val_right, 0, P.idle, false)
            end
            -- A "help" link at the right; the row's own click stops short of it.
            local click_right = row_right
            if item.help then
                local hx = val_right - help_w
                WindowText(SP_WIN, SP_FONT, "help", hx + 3, ty, val_right, 0, P.idle, false)
                WindowLine(SP_WIN, hx + 3, ty + text_h, val_right - 3, ty + text_h, P.idle,
                    miniwin.pen_solid, 1)
                local hid = "sp_h" .. i
                sp_add_hs(hid, hx, y, row_right, y + lh, "snd_sp_help_click",
                    "Show the help for this setting (xhelp " .. item.help .. ")",
                    miniwin.cursor_hand)
                WindowScrollwheelHandler(SP_WIN, hid, "snd_sp_scroll")
                click_right = hx
            end
            sp_add_hs(hs, SP_PAD_LEFT, y, click_right, y + lh,
                "snd_sp_row_click", "Click to edit: " .. item.label ..
                ((item.type == "color" or item.type == "minutes" or item.type == "sound"
                    or item.type == "span")
                    and "\nRight-click: back to the default" or ""),
                miniwin.cursor_hand)
            WindowScrollwheelHandler(SP_WIN, hs, "snd_sp_scroll")
        end
        y = y + lh
    end

    -- Tail: covers empty space below last row for scroll continuity.
    if y < content_bot then
        local hs = "sp_tail"
        sp_add_hs(hs, 0, y, _sp_width, content_bot, "snd_sp_menu", "", miniwin.cursor_arrow)
        WindowScrollwheelHandler(SP_WIN, hs, "snd_sp_scroll")
    end

    -- Scrollbar
    if need_sb then
        local sb_x = _sp_width - SP_PAD_RIGHT - SP_SB_W
        -- Ending above the resize grip, which would otherwise lie under its arrow.
        local sb_bottom = content_bot - 17
        if not _sp_sb then
            _sp_sb = ScrollBar.new(SP_WIN, "sp", sb_x, content_top, sb_x + SP_SB_W, sb_bottom)
            _sp_sb:addUpdateCallback(nil, function(step)
                _sp_scroll = step - 1
                sp_draw()
            end)
        else
            _sp_sb:setRect(sb_x, content_top, sb_x + SP_SB_W, sb_bottom)
        end
        _sp_sb:setScroll(offset + 1, visible, #_sp_items, true)
        _sp_sb:draw(true)
    elseif _sp_sb then
        _sp_sb.keepscrolling = ""
        _sp_sb:unInit()
        _sp_sb = nil
    end

    -- Chrome: title bar, border, resize handle.
    Theme.DressWindow(SP_WIN, SP_FONT, snd_title("SnD Settings"))
    Theme.AddResizeTag(SP_WIN, 1, nil, nil,
        "snd_sp_resize_dn", "snd_sp_resize_mv", "snd_sp_resize_up")

    -- [x] painted over the right side of the title bar, left of Window Dock's
    -- own button when that is there.
    local right = _sp_width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(SP_WIN, "0mwdock_" .. SP_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local btn    = "[x]"
    local btn_x  = right - WindowTextWidth(SP_WIN, SP_FONT, btn) - 6
    local btn_ty = math.max(0, math.floor((body_top - text_h) / 2))
    sp_round(SP_WIN, btn_x, btn_ty - 1, right, btn_ty + text_h + 1, P.panel, P.edge)
    WindowText(SP_WIN, SP_FONT, btn, btn_x + 3, btn_ty, 0, 0, P.text, false)
    local hs_x = "sp_closex"
    table.insert(_sp_hs, hs_x)
    WindowDeleteHotspot(SP_WIN, hs_x)
    WindowAddHotspot(SP_WIN, hs_x, btn_x, 0, right, body_top,
        "", "", "", "", "snd_sp_close_btn",
        "Close Settings", miniwin.cursor_hand, 0)

    Repaint()
end

-- ─── PUBLIC API ──────────────────────────────────────────────────────────────

function sp_draw_if_open()
    if _sp_created and WindowInfo(SP_WIN, 5) then
        sp_draw()
    end
end

function sp_open()
    -- Converts the old 'window' smartscan mode before its rows are read.
    if type(scan_mode) == "function" then scan_mode() end
    if not _sp_created then
        local sx = tonumber(GetInfo(281)) or 1920
        local sy = tonumber(GetInfo(280)) or 1080

        _sp_width  = math.max(SP_MIN_W, tonumber(GetVariable("snd_sp_w")) or SP_DEF_W)
        _sp_height = math.max(SP_MIN_H, tonumber(GetVariable("snd_sp_h")) or SP_DEF_H)

        _sp_winfo = movewindow.install(
            SP_WIN,
            miniwin.pos_top_left,
            miniwin.create_absolute_location,
            false, nil, { mouseup = snd_sp_menu },
            { x = math.max(0, math.floor((sx - _sp_width)  / 2)),
              y = math.max(0, math.floor((sy - _sp_height) / 2)) }
        )

        WindowCreate(SP_WIN,
            _sp_winfo.window_left, _sp_winfo.window_top,
            _sp_width, _sp_height,
            _sp_winfo.window_mode, _sp_winfo.window_flags,
            Theme.SECONDARY_BODY)

        _sp_created = true
    end

    _sp_scroll = 0
    WindowShow(SP_WIN, true)
    sp_draw()
    if type(z_order_boost) == "function" then z_order_boost(SP_WIN) end
end

function sp_close()
    if not _sp_created then return end
    WindowShow(SP_WIN, false)
end

-- Settings that are not at their default, for 'snd doctor':
-- { { label=, key=, value=, default= }, ... }. Only plain on/off, cycle and
-- number rows; colors, fonts and lists have no single default worth comparing.
function snd_settings_changed()
    local out = {}
    for _, def in ipairs(SP_DEFS) do
        if def.key and def.default ~= nil and (def.type == "toggle" or def.type == "cycle") then
            local cur = snd_get_setting(def.key, def.default)
            if tostring(cur) ~= tostring(def.default) then
                out[#out + 1] = { label = def.label or def.key, key = def.key,
                                  value = tostring(cur), default = tostring(def.default) }
            end
        end
    end
    return out
end

function sp_toggle()
    if not _sp_created or not WindowInfo(SP_WIN, 5) then
        sp_open()
    else
        sp_close()
    end
end

function sp_save_state()
    if not _sp_created then return end
    movewindow.save_state(SP_WIN)
    SetVariable("snd_sp_w", tostring(_sp_width))
    SetVariable("snd_sp_h", tostring(_sp_height))
end

function sp_destroy()
    if not _sp_created then return end
    if WindowInfo(SP_WIN, 1) then WindowDelete(SP_WIN) end
    _sp_created = false
    _sp_sb      = nil
    _sp_hs      = {}
    _sp_items   = {}
end

function sp_reset_position()
    if not _sp_created then return end
    _sp_winfo.window_left, _sp_winfo.window_top = 0, 0
    WindowPosition(SP_WIN, 0, 0, _sp_winfo.window_mode, _sp_winfo.window_flags)
end

function snd_sp_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(SP_WIN, flags)
end

-- ─── HOTSPOT CALLBACKS ───────────────────────────────────────────────────────

function snd_sp_row_click(flags, hotspot_id)
    local right = bit.band(flags, miniwin.hotspot_got_rh_mouse) ~= 0
    local idx = tonumber(hotspot_id:match("^sp_r(%d+)$"))
    if not idx then return end
    local item = _sp_items[idx]
    if item and item.is_header then
        if right then
            snd_window_rclick(SP_WIN, flags, {
                { "Fold all categories shut", function() sp_fold("all", true) end },
                { "Open all categories",      function() sp_fold("all", false) end },
            })
        else
            sp_fold(item.label)
        end
        return
    end
    if right and (not item or (item.type ~= "color" and item.type ~= "minutes"
                              and item.type ~= "span"
                              and item.type ~= "sound")) then
        snd_window_rclick(SP_WIN, flags)
        return
    end
    if not item or item.is_header then return end
    if right then
        snd_window_rclick(SP_WIN, flags, { { "Back to default", function()
            snd_set_setting(item.key, item.default or "", item.is_global ~= false)
            xg_draw_window()
            sp_draw()
        end } })
        return
    end
    sp_edit(item)
end

function snd_sp_help_click(flags, hotspot_id)
    if snd_sp_menu(flags) then return end
    local item = _sp_items[tonumber(hotspot_id:match("^sp_h(%d+)$")) or 0]
    if item and item.help and type(onHelp) == "function" then
        onHelp(nil, nil, { search = item.help })
    end
end

function snd_sp_close_btn(flags, hotspot_id)
    if snd_sp_menu(flags) then return end
    sp_close()
end

function snd_sp_scroll(flags, hotspot_id)
    flags = flags or 0
    if #_sp_items == 0 then return end
    local max_off = _sp_max_off   -- from the last draw, which knows the row height
    if max_off == 0 then return end
    if bit.band(flags, 0x100) ~= 0 then
        _sp_scroll = math.min(max_off, _sp_scroll + 3)
    else
        _sp_scroll = math.max(0, _sp_scroll - 3)
    end
    if _sp_sb then _sp_sb.step = _sp_scroll + 1 end
    sp_draw()
end

function snd_sp_resize_dn()
    _sp_resize_sx = WindowInfo(SP_WIN, 17)
    _sp_resize_sy = WindowInfo(SP_WIN, 18)
end

function snd_sp_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local cx = WindowInfo(SP_WIN, 17)
    local cy = WindowInfo(SP_WIN, 18)
    _sp_width  = math.max(SP_MIN_W, _sp_width  + cx - _sp_resize_sx)
    _sp_height = math.max(SP_MIN_H, _sp_height + cy - _sp_resize_sy)
    _sp_resize_sx, _sp_resize_sy = cx, cy
    WindowResize(SP_WIN, _sp_width, _sp_height, Theme.SECONDARY_BODY)
    sp_draw()
end

function snd_sp_resize_up()
    SetVariable("snd_sp_w", tostring(_sp_width))
    SetVariable("snd_sp_h", tostring(_sp_height))
    sp_draw()
    SaveState()
end
