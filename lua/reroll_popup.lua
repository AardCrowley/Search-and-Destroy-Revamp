-- reroll_popup.lua (Search & Destroy)
-- The Campaign Reroll window.  An Oracle can reroll one campaign target, and
-- the game numbers the targets in the order its premonition listed them, which
-- is not the order S&D's own window shows them in.  This lists them in the
-- game's order, coloured by how hard each is, so the worst can be picked out.
--
-- The list comes from cp_reroll_positions (targets.lua), captured from the
-- premonition.  A row is chosen with a click and rerolled with the button, so
-- one stray click never spends the reroll.
-- Dependencies: window.lua (xg_apply_fonts_to, xg_palette, xg_round_box).

require "movewindow"

local RR_WIN     = "snd_rr"
local RR_W       = 470
local RR_PAD     = 6
local RR_MAX_ROWS = 30
local RR_HS_ROW  = "snd_rr_row_"      -- sorts before the body hotspot, which would otherwise win every click

local _created = false
local _winfo   = nil
local _rows    = {}
local _sel     = nil     -- the game's number of the chosen row
local _pending = nil     -- when a reroll was sent and the game has not answered

-- The scale S&D's own window uses: 0 is a target nobody has rated.
local DEFAULT_COLOURS = {
    [0] = "#708090",
    [1] = "#708090",
    [2] = "#44CC44",
    [3] = "#FFCC00",
    [4] = "#FF8800",
    [5] = "#FF3333",
}

function reroll_default_colour(level)
    return DEFAULT_COLOURS[level] or DEFAULT_COLOURS[0]
end

-- A BBGGRR colour for a rating, from the player's choice or the default.
function reroll_colour(level)
    level = tonumber(level) or 0
    if level < 0 or level > 5 then level = 0 end
    local want = snd_get_setting("color_reroll_" .. level, "")
    local c = (want ~= "" and want) or DEFAULT_COLOURS[level]
    local n = ColourNameToRGB(c)
    if n == -1 then n = ColourNameToRGB(DEFAULT_COLOURS[level]) end
    return n
end

function reroll_window_on()
    return snd_get_setting("reroll_window", "on") == "on"
end

local function is_shown()
    return _created and WindowInfo(RR_WIN, 5) and true or false
end

-- One entry per premonition line, in the game's order, with what S&D knows.
function reroll_rows()
    local list = cp_reroll_positions or {}
    local out = {}
    for _, p in ipairs(list) do
        out[#out + 1] = { num = p.num, mob = tostring(p.mob or ""), loc = tostring(p.loc or ""),
                          zone = type(area_key_from_name) == "function" and area_key_from_name(tostring(p.loc or "")) or nil }
    end
    -- A room campaign names a room, not an area: find the area from where the
    -- mob has been seen, then from the mapper's rooms of that name.
    pcall(function()
        local need = false
        for _, r in ipairs(out) do if not r.zone then need = true end end
        if not need then return end
        local db = db_open()
        local mapdb = rawget(_G, "mapper_db_file") and sqlite3 and sqlite3.open(mapper_db_file, sqlite3.OPEN_READONLY) or nil
        for _, r in ipairs(out) do
            if not r.zone then
                for z in db:nrows("SELECT zone FROM mob_sightings WHERE mob = " .. fixsql(r.mob:lower()) ..
                                  " AND room_name = " .. fixsql(r.loc) .. " ORDER BY seen_count DESC LIMIT 1") do
                    r.zone = z.zone
                end
                if not r.zone and mapdb then
                    for z in mapdb:nrows("SELECT area, COUNT(*) AS n FROM rooms WHERE name = " .. fixsql(r.loc) ..
                                         " COLLATE NOCASE GROUP BY area ORDER BY n DESC LIMIT 1") do
                        r.zone = tostring(z.area)
                    end
                end
            end
        end
        if mapdb then mapdb:close() end
        db_close(db)
    end)
    local zones, seen = {}, {}
    for _, r in ipairs(out) do
        if r.zone and not seen[r.zone] then seen[r.zone] = true; zones[#zones + 1] = fixsql(r.zone) end
    end
    if #zones == 0 then return out end
    local area_diff, mob_diff, pace = {}, {}, {}
    pcall(function()
        local db = db_open()
        local list_sql = table.concat(zones, ",")
        for r in db:nrows("SELECT key, difficulty FROM areas WHERE key IN (" .. list_sql .. ")") do
            local d = tonumber(r.difficulty)
            if d and d > 0 then area_diff[r.key] = d end
        end
        pcall(function()
            for r in db:nrows("SELECT zone, mob, difficulty FROM mob_tags WHERE difficulty > 0 AND zone IN (" ..
                              list_sql .. ")") do
                mob_diff[tostring(r.zone) .. "|" .. tostring(r.mob):lower()] = tonumber(r.difficulty)
            end
        end)
        pcall(function()
            local cid = type(get_current_char_id) == "function" and get_current_char_id() or nil
            for r in db:nrows("SELECT zone, COUNT(*) AS n, AVG(secs) AS avg FROM target_pace WHERE kind = 'cp'" ..
                              (cid and (" AND char_id = " .. tonumber(cid)) or "") ..
                              " AND zone IN (" .. list_sql .. ") GROUP BY zone HAVING n >= 3") do
                pace[r.zone] = tonumber(r.avg)
            end
        end)
        db_close(db)
    end)
    for _, r in ipairs(out) do
        if r.zone then
            r.mob_rated  = mob_diff[r.zone .. "|" .. r.mob:lower()]
            r.difficulty = r.mob_rated or area_diff[r.zone]
            r.pace       = pace[r.zone]
        end
    end
    return out
end

local draw
function draw()
    local normal, bold, small = xg_apply_fonts_to(RR_WIN)
    local P = xg_palette()
    local lh = Theme.TextHeight(RR_WIN, normal)
    local row_h = lh + 4
    local _, top = Theme.BodyMetrics(RR_WIN, normal, lh, 1)

    _rows = reroll_rows()
    local shown = math.min(#_rows, RR_MAX_ROWS)
    local width = RR_W
    local lines = shown + 3                -- hint, legend, button row
    local height = top + 4 + lines * row_h + 8

    WindowResize(RR_WIN, width, height, P.bg)
    WindowRectOp(RR_WIN, miniwin.rect_fill, 0, 0, width, height, P.bg)
    for i = 1, RR_MAX_ROWS do WindowDeleteHotspot(RR_WIN, RR_HS_ROW .. i) end
    WindowDeleteHotspot(RR_WIN, "zz_snd_rr_body")
    WindowDeleteHotspot(RR_WIN, "snd_rr_go")
    WindowDeleteHotspot(RR_WIN, "snd_rr_close")
    WindowAddHotspot(RR_WIN, "zz_snd_rr_body", 0, top, width, height, "", "", "", "", "snd_rr_menu",
        "", miniwin.cursor_arrow or 0, 0)

    local y = top + 4
    local x_num, x_mob, x_area, x_diff, x_pace = RR_PAD, RR_PAD + 30, RR_PAD + 200, width - 92, width - 56
    if #_rows == 0 then
        WindowText(RR_WIN, small, "No premonition list yet. It appears when an Oracle takes a campaign.",
            RR_PAD, y + 2, width - RR_PAD, 0, P.dim, false)
        y = y + row_h
    else
        WindowText(RR_WIN, small, "In the game's own order. Click a row, then Reroll.",
            RR_PAD, y + 2, width - RR_PAD, 0, P.dim, false)
        y = y + row_h
    end
    for i = 1, shown do
        local r = _rows[i]
        if _sel == r.num then
            WindowRectOp(RR_WIN, miniwin.rect_fill, 2, y, width - 2, y + row_h, P.panel)
        end
        local ink = reroll_colour(r.difficulty or 0)
        WindowText(RR_WIN, normal, string.format("%2d", r.num), x_num, y + 2, x_mob - 4, 0, P.muted, false)
        WindowText(RR_WIN, normal, r.mob, x_mob, y + 2, x_area - 6, 0, ink, false)
        WindowText(RR_WIN, normal, r.zone or r.loc, x_area, y + 2, x_diff - 6, 0, ink, false)
        WindowText(RR_WIN, normal, r.difficulty and tostring(r.difficulty) or "-", x_diff, y + 2, x_pace - 4, 0, ink, false)
        if r.pace and type(pace_clock) == "function" then
            WindowText(RR_WIN, small, pace_clock(r.pace), x_pace, y + 3, width - 2, 0, P.dim, false)
        end
        WindowAddHotspot(RR_WIN, RR_HS_ROW .. i, 0, y, width, y + row_h, "", "", "", "", "snd_rr_row_click",
            "Click to choose this target", miniwin.cursor_hand, 0)
        y = y + row_h
    end

    -- A key to the colours, as the player has them set.
    local lx = RR_PAD
    WindowText(RR_WIN, small, "Difficulty:", lx, y + 3, width, 0, P.dim, false)
    lx = lx + WindowTextWidth(RR_WIN, small, "Difficulty: ")
    for level = 1, 5 do
        WindowText(RR_WIN, normal, tostring(level), lx, y + 2, width, 0, reroll_colour(level), false)
        lx = lx + WindowTextWidth(RR_WIN, normal, "0  ")
    end
    WindowText(RR_WIN, small, "- unrated", lx, y + 3, width, 0, reroll_colour(0), false)
    if #_rows > shown then
        WindowText(RR_WIN, small, (#_rows - shown) .. " more not shown", width - 130, y + 3, width, 0, P.dim, false)
    end
    y = y + row_h

    local waiting = _pending and os.time() - _pending < 15
    local label = waiting and "[Waiting for the game...]" or (_sel and ("[Reroll " .. _sel .. "]") or "[Reroll]")
    local bw = WindowTextWidth(RR_WIN, normal, label) + 10
    xg_round_box(RR_WIN, RR_PAD, y, RR_PAD + bw, y + row_h, _sel and P.panel or P.bg, P.edge)
    WindowText(RR_WIN, normal, label, RR_PAD + 5, y + 2, 0, 0, _sel and P.text or P.dim, false)
    WindowAddHotspot(RR_WIN, "snd_rr_go", RR_PAD, y, RR_PAD + bw, y + row_h, "", "", "", "", "snd_rr_go_click",
        "Reroll the chosen target", miniwin.cursor_hand, 0)

    Theme.DressWindow(RR_WIN, normal, snd_title("SnD Campaign Reroll"))
    local right = width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(RR_WIN, "0mwdock_" .. RR_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(RR_WIN, normal, "[x]") - 6
    local ty = math.max(0, math.floor((top - lh) / 2))
    xg_round_box(RR_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(RR_WIN, normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    WindowAddHotspot(RR_WIN, "snd_rr_close", x1, 0, right, top, "", "", "", "", "snd_rr_close_click",
        "Close the reroll window", miniwin.cursor_hand, 0)
    Repaint()
end

function snd_rr_row_click(flags, hotspot_id)
    if snd_rr_menu(flags) then return end
    local i = tonumber(tostring(hotspot_id or ""):match("(%d+)$"))
    local r = i and _rows[i]
    if not r then return end
    if _sel == r.num then _sel = nil else _sel = r.num end
    draw()
end

function snd_rr_go_click(flags)
    if snd_rr_menu(flags) then return end
    if _pending and os.time() - _pending < 15 then
        InfoNote("SnD: waiting for the game to answer the reroll.")
        return
    end
    if not _sel then
        InfoNote("SnD: click a row first, then Reroll.")
        return
    end
    local num = _sel
    local r
    for _, x in ipairs(_rows) do if x.num == num then r = x end end
    _sel, _pending = nil, os.time()
    Send("cp reroll " .. num)
    InfoNote("SnD: Rerolling campaign slot " .. num .. (r and (" (" .. r.mob .. ")") or "") .. ".")
    draw()
end

function snd_rr_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(RR_WIN, flags)
end

function snd_rr_close_click(flags)
    if snd_rr_menu(flags) then return end
    reroll_popup_hide()
end

function reroll_popup_reset()
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(RR_WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
end

-- Opens the window with the premonition list.  Says so when there is none.
function reroll_popup_show()
    if not _created then
        local sx = tonumber(GetInfo(281)) or 1920
        _winfo = movewindow.install(RR_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_rr_menu },
            { x = math.max(0, sx - RR_W - 40), y = 120 })
        local left = math.max(0, math.min(_winfo.window_left, sx - RR_W))
        local sy = tonumber(GetInfo(280)) or 1080
        local top = math.max(0, math.min(_winfo.window_top, sy - 100))
        _winfo.window_left, _winfo.window_top = left, top
        WindowCreate(RR_WIN, left, top, RR_W, 100,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    local was = is_shown()
    _sel, _pending = nil, nil
    WindowShow(RR_WIN, true)
    draw()
    if not was and type(z_order_boost) == "function" then z_order_boost(RR_WIN) end
end

-- After a reroll, or any change to the list: redraw if the window is open.
function reroll_popup_refresh()
    _pending = nil
    if is_shown() then _sel = nil; draw() end
end

function reroll_popup_hide()
    _sel = nil
    if is_shown() then WindowShow(RR_WIN, false) end
end

function reroll_popup_save_state()
    if _created then movewindow.save_state(RR_WIN) end
end

function reroll_popup_destroy()
    if not _created then return end
    if WindowInfo(RR_WIN, 1) then WindowDelete(RR_WIN) end
    _created = false
end

-- ─── COMMANDS ────────────────────────────────────────────────────────────────

-- 'xreroll': open the window (again).
function xreroll_cmd()
    if cp_rerolled then
        InfoNote("SnD: this campaign has already been rerolled; the game allows one.")
        return
    end
    if #(cp_reroll_positions or {}) == 0 then
        InfoNote("SnD: no premonition list to show. An Oracle gets one when taking a campaign.")
        return
    end
    reroll_popup_show()
end

-- 'xset rerollwin [on|off]'
function xset_reroll_window(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state ~= "on" and state ~= "off" then
        state = reroll_window_on() and "off" or "on"
    end
    snd_set_setting("reroll_window", state, false)
    if state == "off" then reroll_popup_hide() end
    InfoNote("SnD: campaign reroll window " .. state:upper())
end

-- 'xset rerollcolor <1-5|unrated> <colour|default>'
function xset_reroll_color(name, line, wildcards)
    local which = tostring(wildcards and wildcards.level or ""):lower()
    local c = Trim(tostring(wildcards and wildcards.colour or "")):lower()
    local level = which == "unrated" and 0 or tonumber(which)
    if not level or level < 0 or level > 5 or c == "" then
        for lv = 1, 5 do
            InfoNote(string.format("SnD: reroll difficulty %d: %s", lv,
                snd_get_setting("color_reroll_" .. lv, "") ~= "" and snd_get_setting("color_reroll_" .. lv, "")
                or (DEFAULT_COLOURS[lv] .. " (default)")))
        end
        InfoNote("SnD: usage: xset rerollcolor <1-5|unrated> <name|#RRGGBB|default>")
        return
    end
    if c == "default" then
        snd_set_setting("color_reroll_" .. level, "", true)
        InfoNote("SnD: reroll color " .. which .. " is back to its default.")
    elseif ColourNameToRGB(c) == -1 then
        UsageNote("SnD: '" .. c .. "' is not a color. Use a name or #RRGGBB.")
        return
    else
        snd_set_setting("color_reroll_" .. level, c, true)
        InfoNote("SnD: reroll color " .. which .. " set to " .. c .. ".")
    end
    reroll_popup_refresh()
end
