-- stats_popup.lua (Search & Destroy)
-- The Statistics window: 'snd pace' and 'snd grind' in a small tabbed window.
-- Current: tiles for the area you are in.  Top: the best three areas by exp or
-- gold per hour, plus the one you are in (click one to look at it).  Pace: the
-- time between targets.  Goals: progress bars for 'snd goal'.  Reset starts the figures again; Fit sizes the window
-- to what it shows; the corner grip resizes it and the wheel scrolls.
-- Dependencies: window.lua (xg_apply_fonts_to, xg_palette, xg_round_box),
-- history.lua (pace_report), grind.lua (grind_report).

require "movewindow"

local WIN   = "snd_stats"
local PAD   = 6
local CELL  = 5                 -- padding inside a table cell
local MIN_W, MIN_H = 340, 110
local TOP_N = 3

local _created, _winfo = false, nil
local _width, _height = 0, 0
local _sized  = false           -- the user has dragged the grip: stop fitting to content
local _scroll, _max_scroll = 0, 0
local _spots, _row_keys = {}, {}
local _drag_x, _drag_y = 0, 0

local _tab   = "now"            -- "now" | "top" | "best" | "pace" | "goals"
local _tnl           -- TNL as last drawn
local _pace  = ""               -- "" | "cp" | "gq"
local _bests = false            -- the Pace tab lists personal bests by level
local _mode  = ""               -- "" (exp/hour) | "gold"
local _all   = false            -- the list shows every area, not the top three
local _area  = nil              -- an area looked at instead of the one you are in

local function is_shown() return _created and WindowInfo(WIN, 5) and true or false end

local function commas(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local k
    repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end

local function clock(secs)
    secs = math.floor((secs or 0) + 0.5)
    return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

local function add_spot(id, x1, y1, x2, y2, up, tip, cursor)
    _spots[#_spots + 1] = id
    WindowDeleteHotspot(WIN, id)
    WindowAddHotspot(WIN, id, x1, y1, x2, y2, "", "", "", "", up or "",
        tip or "", cursor or miniwin.cursor_arrow or 0, 0)
end

local function clear_spots()
    for _, id in ipairs(_spots) do WindowDeleteHotspot(WIN, id) end
    _spots = {}
end

local function here_zone()
    return type(grind_current_zone) == "function" and grind_current_zone() or nil
end

-- A button: returns its right edge.
local function button(fonts, P, x, y, h, label, on, id, tip)
    local w = WindowTextWidth(WIN, on and fonts.bold or fonts.normal, label) + 12
    xg_round_box(WIN, x, y, x + w, y + h, on and P.sel or P.panel, P.edge)
    WindowText(WIN, on and fonts.bold or fonts.normal, label, x + 6, y + 3, x + w - 2, 0,
               on and P.text or P.muted, false)
    add_spot("snd_st_btn_" .. id, x, y, x + w, y + h, "snd_st_click", tip, miniwin.cursor_hand)
    return x + w + 3
end

local function button_w(fonts, label)
    return WindowTextWidth(WIN, fonts.normal, label) + 12
end

-- Text broken into lines no wider than maxw.
local function wrap(font, text, maxw)
    local out, line = {}, ""
    for word in tostring(text):gmatch("%S+") do
        local try = (line == "") and word or (line .. " " .. word)
        if line ~= "" and WindowTextWidth(WIN, font, try) > maxw then
            out[#out + 1], line = line, word
        else
            line = try
        end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end

-- ─── What each tab shows ─────────────────────────────────────────────────────

-- Rows of tiles { label, value, tip } for one area's figures.
local function now_tiles(s)
    return {
        { { "Kills", commas(s.kills) }, { "Exp/kill", commas(s.exp_base_avg), "Normal exp only: rare, double and blessing exp are counted apart below" },
          { "Gold/kill", commas(s.gold_avg) }, { "Fight", clock(s.secs_avg) } },
        { { "Exp/hour", commas(s.exp_hr), "Normal exp only, leaving out waits over ten minutes" },
          { "Gold/hour", commas(s.gold_hr) }, { "Shortest", clock(s.secs_min) }, { "Longest", clock(s.secs_max) } },
        { { "Normal", commas(s.base), "Exp from the mobs themselves" },
          { "Rare (" .. s.rare_n .. ")", commas(s.rare), "Rare-kill bonus: only when an area has been left alone for a while" },
          { "Double (" .. s.dbl_n .. ")", commas(s.dbl), "Double exp: only while it is on" },
          { "Blessing (" .. s.blessing_n .. ")", commas(s.blessing), "Daily blessing bonus: only while blessing kills remain" } },
    }
end

local function tiles_width(rows, fonts)
    local w = 0
    for _, row in ipairs(rows) do
        local tw = 0
        for _, c in ipairs(row) do
            tw = math.max(tw, WindowTextWidth(WIN, fonts.small, c[1]) + 14, WindowTextWidth(WIN, fonts.bold, c[2]) + 14)
        end
        w = math.max(w, tw * #row + 4 * (#row - 1))
    end
    return w + PAD * 2
end

-- The report's table sections as drawable lines.
local function layout_lines(sections, fonts)
    local lines, content_w = {}, 0
    local notes = {}
    for _, sec in ipairs(sections) do
      if sec.note then notes[#notes + 1] = sec.note else
        local cw = {}
        local function take(cells, font)
            for i, c in ipairs(cells or {}) do
                cw[i] = math.max(cw[i] or 0, WindowTextWidth(WIN, font, tostring(c)) + CELL * 2)
            end
        end
        take(sec.head, fonts.bold)
        for _, r in ipairs(sec.rows or {}) do take(r, fonts.normal) end
        local total = 0
        for _, v in ipairs(cw) do total = total + v end
        content_w = math.max(content_w, total + PAD * 2)
        if sec.heading and sec.heading ~= "" then lines[#lines + 1] = { kind = "heading", text = sec.heading } end
        if sec.head then lines[#lines + 1] = { kind = "head", cells = sec.head, cw = cw, sec = sec } end
        for n, r in ipairs(sec.rows or {}) do
            lines[#lines + 1] = { kind = "row", cells = r, cw = cw, sec = sec, n = n,
                                  key = _tab == "top" and sec.keys and sec.keys[n] or nil,
                                  here = sec.here and sec.here[n] or false }
        end
        lines[#lines + 1] = { kind = "gap" }
      end
    end
    -- Notes are plain text, wrapped to the window (or to the tables when it is fitted).
    if #notes > 0 then
        local wrap_w = _sized and (_width - PAD * 2) or math.max(content_w - PAD * 2, 320)
        for _, n in ipairs(notes) do
            for _, t in ipairs(wrap(fonts.normal, n, wrap_w)) do lines[#lines + 1] = { kind = "text", text = t } end
            lines[#lines + 1] = { kind = "gap" }
        end
        content_w = math.max(content_w, wrap_w + PAD * 2)
    end
    return lines, content_w
end

-- A label and a bar for each goal.
local function goal_lines(fonts)
    local list = type(goals_progress) == "function" and goals_progress() or {}
    if #list == 0 then return nil, 0 end
    local lines, w = {}, 0
    for _, g in ipairs(list) do
        local text = goal_text(g)
        w = math.max(w, WindowTextWidth(WIN, fonts.normal, text) + PAD * 2)
        lines[#lines + 1] = { kind = "text", text = text }
        lines[#lines + 1] = { kind = "bar", part = math.min(1, g.have / g.target) }
        lines[#lines + 1] = { kind = "gap" }
    end
    return lines, w
end

-- The sections this tab shows, or nil and a message.
local function tab_sections()
    if _tab == "best" then
        if type(grind_fit_report) ~= "function" then return nil, "grind statistics are not available" end
        local rep, why = grind_fit_report(_area or here_zone())
        if not rep then return nil, why end
        local out = {}
        for _, sec in ipairs(rep.sections) do out[#out + 1] = sec end
        for _, n in ipairs(rep.notes or {}) do out[#out + 1] = { note = n } end
        return out
    end
    if _tab == "top" then
        if type(grind_report) ~= "function" then return nil, "grind statistics are not available" end
        local rep, why = grind_report(_mode, { limit = TOP_N, full = _all, current = here_zone() })
        if not rep then return nil, why end
        local out = {}
        for _, sec in ipairs(rep.sections) do if sec.keys then out[#out + 1] = sec end end
        if #out == 0 then return nil, rep.footer or "no areas yet" end
        return out
    end
    if type(pace_report) ~= "function" then return nil, "pace is not available" end
    if _bests and type(pb_report) == "function" then
        local bests, none = pb_report(_pace)
        if not bests then return nil, none end
        return bests.sections
    end
    local rep, why = pace_report(_pace, { limit = TOP_N, full = _all, current = here_zone() })
    if not rep then return nil, why end
    return rep.sections
end

-- ─── Drawing ─────────────────────────────────────────────────────────────────

local draw
function draw()
    if not _created then return end
    local f1, f2, f3 = xg_apply_fonts_to(WIN)
    local fonts = { normal = f1, bold = f2 or f1, small = f3 or f1 }
    local P = xg_palette()
    local lh = Theme.TextHeight(WIN, fonts.normal)
    local row_h = lh + 3
    local bh = lh + 6
    local _, body_top = Theme.BodyMetrics(WIN, fonts.normal, lh, 1)
    clear_spots()
    _row_keys = {}

    -- What to show.
    local zone = _area or here_zone()
    local tiles, lines, content_w, message = nil, {}, 0, nil
    local level_line
    _tnl = gmcp and gmcp("char.status.tnl")
    if _tab == "goals" then
        local found, w = goal_lines(fonts)
        if found then lines, content_w = found, w
        else message = "No goals set. For example: snd goal daily qp 200" end
    elseif _tab == "now" then
        local s
        if zone and type(grind_area_stats) == "function" then s = grind_area_stats(zone) end
        if s then
            tiles = now_tiles(s)
            content_w = tiles_width(tiles, fonts)
            if type(grind_time_to_level) == "function" then level_line = grind_time_to_level(s) end
            if level_line then
                content_w = math.max(content_w, WindowTextWidth(WIN, fonts.normal, level_line) + PAD * 2)
            end
        else
            message = zone and ("No kills in " .. zone .. " yet.") or "Not in an area yet."
        end
    else
        local sections, why = tab_sections()
        if sections then lines, content_w = layout_lines(sections, fonts)
        else message = why end
    end

    local tile_h = lh * 2 + 6
    local content_h = 0
    if tiles then content_h = #tiles * (tile_h + 4) end
    if level_line then content_h = content_h + row_h end
    for _, l in ipairs(lines) do content_h = content_h + ((l.kind == "gap") and 4 or row_h) end
    if message then content_h = lh * 2 end
    local head_h = bh * 2 + 12

    if not _sized then
        local sx = tonumber(GetInfo(281)) or 1920
        local sy = tonumber(GetInfo(280)) or 1080
        -- Never narrower than the row of tabs and buttons.
        local tabs_w = PAD * 2
        for _, label in ipairs({ "Current", "Top", "Best", "Pace", "Goals", "Reset", "Fit" }) do
            tabs_w = tabs_w + button_w(fonts, label) + 3
        end
        _width  = math.max(MIN_W, math.min(sx - 40, math.max(content_w + 2, tabs_w)))
        _height = math.max(MIN_H, math.min(sy - 120, body_top + head_h + content_h + 10))
    end
    WindowResize(WIN, _width, _height, P.bg)
    WindowRectOp(WIN, miniwin.rect_fill, 0, 0, _width, _height, P.bg)

    -- Row 1: tabs on the left, Reset and Fit on the right.
    local y1 = body_top + 3
    local x = PAD
    x = button(fonts, P, x, y1, bh, "Current", _tab == "now", "tab_now", "The area you are in")
    x = button(fonts, P, x, y1, bh, "Top", _tab == "top", "tab_top", "The best areas")
    x = button(fonts, P, x, y1, bh, "Best", _tab == "best", "tab_best", "The best level and alignment for the area")
    x = button(fonts, P, x, y1, bh, "Pace", _tab == "pace", "tab_pace", "Time between finished targets")
    x = button(fonts, P, x, y1, bh, "Goals", _tab == "goals", "tab_goals", "Daily and weekly goals")
    local rx = _width - PAD
    local rw = button_w(fonts, "Reset")
    if _tab ~= "goals" then
        button(fonts, P, rx - rw, y1, bh, "Reset", false, "reset", "Count these figures from now. Nothing is deleted.")
    end
    rx = rx - rw - 3
    local fw = button_w(fonts, "Fit")
    button(fonts, P, rx - fw, y1, bh, "Fit", false, "fit", "Size the window to what it shows")

    -- Row 2: the options of the tab.
    local y2 = y1 + bh + 4
    x = PAD
    if _tab == "goals" then
        WindowText(WIN, fonts.bold, "Today and this week", x + 3, y2 + 3, _width - PAD, 0, P.text, false)
    elseif _tab == "now" or _tab == "best" then
        if _area then x = button(fonts, P, x, y2, bh, "< Here", false, "here", "Back to the area you are in") end
        WindowText(WIN, fonts.bold, zone or "-", x + 3, y2 + 3, _width - PAD, 0, P.text, false)
    elseif _tab == "top" then
        x = button(fonts, P, x, y2, bh, "Exp/hour", _mode == "", "mode_", "Rank by normal exp per hour")
        x = button(fonts, P, x, y2, bh, "Gold/hour", _mode == "gold", "mode_gold", "Rank by gold per hour")
        x = button(fonts, P, x, y2, bh, _all and "Top 3" or "All areas", false, "all", "Show every area or only the best three")
    else
        x = button(fonts, P, x, y2, bh, "All", _pace == "", "pace_", "Campaigns and global quests")
        x = button(fonts, P, x, y2, bh, "CP", _pace == "cp", "pace_cp", "Campaigns only")
        x = button(fonts, P, x, y2, bh, "GQ", _pace == "gq", "pace_gq", "Global quests only")
        x = button(fonts, P, x, y2, bh, _all and "Slowest 3" or "All areas", false, "all", "Show every area or only the slowest three")
        x = button(fonts, P, x, y2, bh, "Bests", _bests, "bests", "Your fastest time at each level")
    end

    local top = y2 + bh + 5
    local bottom = _height - 6
    local y = top

    if message then
        local n = 0
        for _, t in ipairs(wrap(fonts.small, message, _width - PAD * 2)) do
            WindowText(WIN, fonts.small, t, PAD, y + n * lh, _width - PAD, 0, P.dim, false)
            n = n + 1
        end
    elseif tiles then
        for _, row in ipairs(tiles) do
            local w = (_width - PAD * 2 - 4 * (#row - 1)) / #row
            for i, c in ipairs(row) do
                local x1 = math.floor(PAD + (i - 1) * (w + 4))
                local x2 = math.floor(PAD + (i - 1) * (w + 4) + w)
                xg_round_box(WIN, x1, y, x2, y + tile_h, P.stripe or P.panel, P.stripe or P.panel)
                local lw = WindowTextWidth(WIN, fonts.small, c[1])
                WindowText(WIN, fonts.small, c[1], x1 + math.max(2, math.floor((x2 - x1 - lw) / 2)), y + 2, x2, 0, P.muted, false)
                local vw = WindowTextWidth(WIN, fonts.bold, c[2])
                WindowText(WIN, fonts.bold, c[2], x1 + math.max(2, math.floor((x2 - x1 - vw) / 2)), y + 2 + lh, x2, 0, P.text, false)
                if c[3] then add_spot("snd_st_tile_" .. #_spots, x1, y, x2, y + tile_h, "", c[3], miniwin.cursor_arrow) end
            end
            y = y + tile_h + 4
        end
        if level_line then
            WindowText(WIN, fonts.normal, level_line, PAD, y + 1, _width - PAD, 0, P.text, false)
        end
    else
        local avail = math.max(1, math.floor((bottom - top) / row_h))
        local total = #lines
        _max_scroll = math.max(0, total - avail)
        _scroll = math.max(0, math.min(_scroll, _max_scroll))
        local i = _scroll + 1
        while i <= total and y + row_h <= bottom + 2 do
            local l = lines[i]
            if l.kind == "gap" then
                y = y + 4
            elseif l.kind == "bar" then
                local x2 = _width - PAD
                WindowRectOp(WIN, miniwin.rect_fill, PAD, y + 2, x2, y + row_h - 2, P.panel)
                if l.part > 0 then
                    WindowRectOp(WIN, miniwin.rect_fill, PAD, y + 2,
                                 PAD + math.floor((x2 - PAD) * l.part), y + row_h - 2, P.sel)
                end
                WindowLine(WIN, PAD, y + 2, x2, y + 2, P.edge, 0, 1)
                WindowLine(WIN, PAD, y + row_h - 2, x2, y + row_h - 2, P.edge, 0, 1)
                WindowLine(WIN, PAD, y + 2, PAD, y + row_h - 2, P.edge, 0, 1)
                WindowLine(WIN, x2, y + 2, x2, y + row_h - 1, P.edge, 0, 1)
                y = y + row_h
            elseif l.kind == "text" then
                WindowText(WIN, fonts.normal, l.text, PAD, y + 1, _width - PAD, 0, P.text, false)
                y = y + row_h
            elseif l.kind == "heading" then
                WindowText(WIN, fonts.bold, l.text, PAD, y + 1, _width - PAD, 0, P.text, false)
                y = y + row_h
            else
                local sec = l.sec
                local xx = PAD
                local total_w = 0
                for _, v in ipairs(l.cw) do total_w = total_w + v end
                if l.kind == "head" then
                    WindowRectOp(WIN, miniwin.rect_fill, PAD, y, PAD + total_w, y + row_h, P.sel)
                elseif l.here then
                    WindowRectOp(WIN, miniwin.rect_fill, PAD, y, PAD + total_w, y + row_h, P.panel)
                elseif l.n % 2 == 0 then
                    WindowRectOp(WIN, miniwin.rect_fill, PAD, y, PAD + total_w, y + row_h, P.stripe or P.panel)
                end
                local font = (l.kind == "head" or l.here) and fonts.bold or fonts.normal
                for c, cell in ipairs(l.cells) do
                    local text = tostring(cell)
                    local tx = xx + CELL
                    if (sec.align or {})[c] == "r" then tx = xx + l.cw[c] - CELL - WindowTextWidth(WIN, font, text) end
                    WindowText(WIN, font, text, tx, y + 1, xx + l.cw[c], 0, P.text, false)
                    if c > 1 then WindowLine(WIN, xx, y, xx, y + row_h, P.edge, 0, 1) end
                    if l.kind == "head" and (sec.tips or {})[c] then
                        add_spot("snd_st_hd_" .. i .. "_" .. c, xx, y, xx + l.cw[c], y + row_h, "snd_st_menu",
                                 sec.tips[c], miniwin.cursor_arrow)
                    end
                    xx = xx + l.cw[c]
                end
                WindowLine(WIN, PAD, y + row_h, PAD + total_w, y + row_h, P.edge, 0, 1)
                if l.kind == "head" then WindowLine(WIN, PAD, y, PAD + total_w, y, P.edge, 0, 1) end
                WindowLine(WIN, PAD, y, PAD, y + row_h, P.edge, 0, 1)
                WindowLine(WIN, PAD + total_w, y, PAD + total_w, y + row_h, P.edge, 0, 1)
                if l.key then
                    local id = "snd_st_row_" .. i
                    add_spot(id, PAD, y, PAD + total_w, y + row_h, "snd_st_row_click",
                             "Look at " .. tostring(l.key), miniwin.cursor_hand)
                    _row_keys[id] = l.key
                end
                y = y + row_h
            end
            i = i + 1
        end
        if _max_scroll > 0 then
            local more = string.format("%d/%d", math.min(total, _scroll + avail), total)
            WindowText(WIN, fonts.small, more, _width - PAD - WindowTextWidth(WIN, fonts.small, more) - 12,
                       _height - lh - 4, _width, 0, P.dim, false)
        end
    end

    -- The body takes the menu and the wheel; it sorts after the rows so they win clicks.
    add_spot("zz_snd_st_body", 0, body_top, _width, _height, "snd_st_menu")
    for _, id in ipairs(_spots) do WindowScrollwheelHandler(WIN, id, "snd_st_scroll") end

    local title = snd_title(_tab == "pace" and "SnD Pace" or _tab == "goals" and "SnD Goals" or "SnD Grind Stats")
    Theme.DressWindow(WIN, fonts.normal, title)
    Theme.AddResizeTag(WIN, 1, nil, nil, "snd_st_resize_dn", "snd_st_resize_mv", "snd_st_resize_up")
    local right = _width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(WIN, "0mwdock_" .. WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local cx1 = right - WindowTextWidth(WIN, fonts.normal, "[x]") - 6
    local ty = math.max(0, math.floor((body_top - lh) / 2))
    xg_round_box(WIN, cx1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(WIN, fonts.normal, "[x]", cx1 + 3, ty, 0, 0, P.text, false)
    add_spot("snd_st_close", cx1, 0, right, body_top, "snd_st_close_click", "Close", miniwin.cursor_hand)
    Repaint()
end

-- ─── CALLBACKS ───────────────────────────────────────────────────────────────

function snd_st_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(WIN, flags)
end

function snd_st_close_click(flags)
    if snd_st_menu(flags) then return end
    stats_popup_hide()
end

function snd_st_click(flags, hotspot_id)
    if snd_st_menu(flags) then return end
    local id = tostring(hotspot_id):match("^snd_st_btn_(.*)$")
    if id == "tab_now" then _tab = "now"
    elseif id == "tab_top" then _tab = "top"
    elseif id == "tab_best" then _tab = "best"
    elseif id == "tab_pace" then _tab = "pace"
    elseif id == "tab_goals" then _tab = "goals"
    elseif id == "mode_" then _mode = ""
    elseif id == "mode_gold" then _mode = "gold"
    elseif id == "pace_" then _pace = ""
    elseif id == "pace_cp" then _pace = "cp"
    elseif id == "pace_gq" then _pace = "gq"
    elseif id == "all" then _all, _bests = not _all, false
    elseif id == "bests" then _bests = not _bests
    elseif id == "here" then _area = nil
    elseif id == "fit" then
        _sized = false
        SetVariable("snd_st_sized", "0")
        SaveState()
    elseif id == "reset" then
        if utils.msgbox("Start these figures again from now?\n\nNothing is deleted.",
                        "Search & Destroy", "yesno", "?", 2) ~= "yes" then
            return
        end
        if _tab == "pace" then
            if type(pace_reset) == "function" then pace_reset() end
        elseif type(grind_reset) == "function" then
            grind_reset()
        end
    else return end
    _scroll = 0
    draw()
end

-- A click on an area in the Top list: look at it on the Current tab.
function snd_st_row_click(flags, hotspot_id)
    if snd_st_menu(flags) then return end
    local key = _row_keys[tostring(hotspot_id)]
    if key then
        _area = (key ~= here_zone()) and key or nil
        _tab, _scroll = "now", 0
        draw()
    end
end

function snd_st_scroll(flags)
    local step = bit.band(flags or 0, 0x100) ~= 0 and 3 or -3
    local to = math.max(0, math.min(_max_scroll, _scroll + step))
    if to == _scroll then return end
    _scroll = to
    draw()
end

function snd_st_resize_dn()
    _drag_x, _drag_y = WindowInfo(WIN, 17), WindowInfo(WIN, 18)
end

function snd_st_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local x, y = WindowInfo(WIN, 17), WindowInfo(WIN, 18)
    _sized = true
    _width  = math.max(MIN_W, _width  + x - _drag_x)
    _height = math.max(MIN_H, _height + y - _drag_y)
    _drag_x, _drag_y = x, y
    draw()
end

function snd_st_resize_up()
    SetVariable("snd_st_w", tostring(_width))
    SetVariable("snd_st_h", tostring(_height))
    SetVariable("snd_st_sized", _sized and "1" or "0")
    draw()
    SaveState()
end

-- ─── PUBLIC API ──────────────────────────────────────────────────────────────

-- view: "goals", "pace" or "grind"; arg: "", "cp", "gq" (pace) or "", "gold", "areas", an area key (grind).
function stats_popup_show(view, arg)
    arg = tostring(arg or ""):lower()
    if view == "goals" then
        _tab = "goals"
    elseif view == "grind" then
        if arg == "" then _tab, _area = "now", nil
        elseif arg == "gold" then _tab, _mode, _area = "top", "gold", nil
        elseif arg == "areas" then _tab, _mode, _all, _area = "top", "", true, nil
        elseif arg:match("^fit") or arg:match("^best") then
            _tab, _area = "best", Trim((arg:gsub("^%a+", ""))); if _area == "" then _area = nil end
        else _tab, _area = "now", arg end
    else
        _tab = "pace"
        _pace = (arg == "cp" or arg == "gq") and arg or ""
        _bests = false
        if arg == "areas" then _all = true end
    end
    _scroll = 0
    if not _created then
        local sx = tonumber(GetInfo(281)) or 1920
        local sy = tonumber(GetInfo(280)) or 1080
        _sized = GetVariable("snd_st_sized") == "1"
        _width  = math.max(MIN_W, tonumber(GetVariable("snd_st_w")) or 420)
        _height = math.max(MIN_H, tonumber(GetVariable("snd_st_h")) or 200)
        _winfo = movewindow.install(WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_st_menu },
            { x = math.max(0, math.floor((sx - 420) / 2)), y = 100 })
        _winfo.window_left = math.max(0, math.min(_winfo.window_left, sx - 200))
        _winfo.window_top  = math.max(0, math.min(_winfo.window_top, sy - 100))
        WindowCreate(WIN, _winfo.window_left, _winfo.window_top, _width, _height,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    WindowShow(WIN, true)
    draw()
    -- Always: it is only ever shown because it was asked for, and it may be
    -- sitting under another window.
    if type(z_order_boost) == "function" then z_order_boost(WIN) end
end

function stats_popup_is_open() return is_shown() end

-- Fresh figures if open (a kill was made, a target finished).
-- A kill asks several times over (exp, gold, bonus lines, TNL) and a redraw
-- reads the database, so they are gathered into one, half a second later.
local _refresh_pending = false

function stats_popup_refresh()
    if not is_shown() or _refresh_pending then return end
    if EnableTimer("stats_refresh_timer", true) == (error_code and error_code.eOK) then
        ResetTimer("stats_refresh_timer")
        _refresh_pending = true
    else
        draw()      -- no timer to wait on
    end
end

function stats_popup_flush()
    EnableTimer("stats_refresh_timer", false)
    _refresh_pending = false
    if is_shown() then draw() end
end

-- char.status arrived: the time to level follows TNL.
function stats_popup_status()
    if is_shown() and _tab == "now" and gmcp and gmcp("char.status.tnl") ~= _tnl then draw() end
end

function stats_popup_hide()
    if is_shown() then WindowShow(WIN, false) end
end

function stats_popup_save_state()
    if _created then movewindow.save_state(WIN) end
end

function stats_popup_reset()
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
end

function stats_popup_destroy()
    if _created then
        if WindowInfo(WIN, 1) then WindowDelete(WIN) end
        _created, _spots = false, {}
    end
end
