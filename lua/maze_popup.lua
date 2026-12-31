-- maze_popup.lua (Search & Destroy)
-- The Maze Rooms window ('snd pwhere'): the rooms of a named-room maze
-- (Partroxis) in walking order, with the mob that lives in each.  Mobs on the
-- current campaign or gquest are marked, the current target stands out, and
-- the room you are standing in is shown.  Opened only by the command.  The
-- corner grip resizes it (remembered); the wheel scrolls rows that do not fit.
-- Dependencies: maze.lua (maze_chain_rows), window.lua (xg_apply_fonts_to,
-- xg_palette, xg_round_box).

require "movewindow"
require "scrollbar"

local PW_WIN   = "snd_pw"
local PW_PAD   = 6
local PW_W     = 812   -- default width: two columns of 400
local PW_MIN_W = 300
local PW_MIN_H = 100
local PW_COL_MIN = 300 -- narrower than two of these: one column
local PW_SB_W  = 10
local PW_FOOT  = 16    -- kept clear at the bottom for the resize grip
local PW_HS_CLOSE = "snd_pw_close"
local PW_HS_ROW   = "snd_pw_row_"     -- sorts before the body hotspot, which would otherwise win every click
local PW_HS_BODY  = "zz_snd_pw_body"

local _created = false
local _winfo   = nil
local _area    = nil
local _sb      = nil
local _loaded  = false
local _width, _height         -- the player's size; nil is the default / fit
local _floor   = PW_MIN_H     -- least height, from the font in use
local _scroll, _max_scroll = 0, 0
local _drag_x, _drag_y, _resized

local function load_size()
    if _loaded then return end
    _width  = tonumber(GetVariable("snd_pw_w"))
    _height = tonumber(GetVariable("snd_pw_h"))
    _loaded = true
end

local function screen()
    return tonumber(GetInfo(281)) or 1920, tonumber(GetInfo(280)) or 1080
end

-- Within the minimum and the screen.
local function clamp(v, low, high)
    return math.max(low, math.min(v, high))
end

local function wrap(font, text, room)
    local out, line = {}, ""
    for word in text:gmatch("%S+") do
        local try = line == "" and word or (line .. " " .. word)
        if line ~= "" and WindowTextWidth(PW_WIN, font, try) > room then
            out[#out + 1], line = line, word
        else
            line = try
        end
    end
    if line ~= "" then out[#out + 1] = line end
    return out
end

local function is_shown()
    return _created and WindowInfo(PW_WIN, 5) and true or false
end

local function colour(name)
    local n = ColourNameToRGB(name)
    return n
end

-- Which listed mobs are on the campaign / gquest now: [mob_lc] = { dead = bool }.
local function on_list(area)
    local out = {}
    if type(main_target_list) == "table" then
        for _, e in ipairs(main_target_list) do
            if e.arid == area and e.mob then
                out[tostring(e.mob):lower()] = { dead = e.is_dead == "yes" }
            end
        end
    end
    return out
end

-- One row per room, in order, with what S&D knows about it right now.
function maze_rooms_rows(area)
    local rows = maze_chain_rows(area)
    if not rows then return nil end
    local list = on_list(area)
    local here = tonumber(gmcp("room.info.num"))
    local cur = type(current_target) == "table" and tostring(current_target.name or ""):lower() or ""
    for _, r in ipairs(rows) do
        local k = r.mob:lower()
        local hit = list[k]
        if not hit then
            -- the campaign names it with or without an article
            local bare = k:gsub("^the ", ""):gsub("^an? ", "")
            for name, v in pairs(list) do
                if (name:gsub("^the ", ""):gsub("^an? ", "")) == bare and maze_mob_room(area, name) == r.room then hit = v end
            end
        end
        r.target  = hit ~= nil
        r.dead    = hit ~= nil and hit.dead
        r.current = r.target and cur ~= "" and (cur == k or maze_mob_room(area, cur) == r.room)
        r.here    = here == r.room
    end
    return rows
end

local draw
function draw()
    local rows = maze_rooms_rows(_area)
    local normal, bold, small = xg_apply_fonts_to(PW_WIN)
    local P = xg_palette()
    local lh = Theme.TextHeight(PW_WIN, normal)
    local row_h = lh + 4
    local _, top = Theme.BodyMetrics(PW_WIN, normal, lh, 1)
    rows = rows or {}
    load_size()
    local sx, sy = screen()
    local width = clamp(_width or PW_W, PW_MIN_W, sx)
    local cols = (width - PW_PAD * 2 - PW_SB_W >= PW_COL_MIN * 2) and 2 or 1
    local per_col = math.max(1, math.ceil(#rows / cols))

    local hint = wrap(small, "Rooms in walking order, with the mob in each. Green: on your list. " ..
        "Gold: your target. Gray: already killed. '>' marks where you are. Click a mob to go to its room.",
        width - PW_PAD * 2)
    local foot = wrap(small, #rows == 0
        and ("No named-room maze is known for '" .. tostring(_area) .. "'.")
        or ("Room numbers run " .. rows[1].room .. " to " .. rows[#rows].room ..
            ". 'mstep' guides you to your target in this maze."), width - PW_PAD * 2)

    local y0 = top + 4
    _floor = math.max(PW_MIN_H, y0 + 3 * row_h + PW_FOOT)
    local height = _height or (y0 + (#hint + per_col + #foot) * row_h + PW_FOOT)
    height = clamp(height, _floor, sy)

    -- Short of room, the notes give way to the rows.
    local lines = math.floor((height - y0 - PW_FOOT) / row_h)
    local least = math.min(3, per_col)
    if lines - #hint - #foot < least then hint = {} end
    if lines - #hint - #foot < least then foot = {} end
    local shown = math.min(per_col, math.max(1, lines - #hint - #foot))
    _max_scroll = per_col - shown
    _scroll = clamp(_scroll, 0, _max_scroll)
    local cut = _max_scroll > 0
    local col_w = math.floor((width - PW_PAD * 2 - (cut and PW_SB_W + 4 or 0)) / cols)
    local name_w = math.floor((col_w - 44) * 0.43)

    WindowResize(PW_WIN, width, height, P.bg)
    WindowRectOp(PW_WIN, miniwin.rect_fill, 0, 0, width, height, P.bg)
    WindowDeleteHotspot(PW_WIN, PW_HS_CLOSE)
    for i = 1, math.max(60, #rows) do WindowDeleteHotspot(PW_WIN, PW_HS_ROW .. i) end
    WindowDeleteHotspot(PW_WIN, PW_HS_BODY)
    WindowAddHotspot(PW_WIN, PW_HS_BODY, 0, top, width, height, "", "", "", "", "snd_pw_menu",
        "", miniwin.cursor_arrow or 0, 0)
    local function wheel(id)
        if WindowScrollwheelHandler then WindowScrollwheelHandler(PW_WIN, id, "snd_pw_scroll") end
    end
    wheel(PW_HS_BODY)

    for _, line in ipairs(hint) do
        WindowText(PW_WIN, small, line, PW_PAD, y0 + 2, width - PW_PAD, 0, P.dim, false)
        y0 = y0 + row_h
    end
    local c_target = colour("#44CC44")
    local c_cur    = colour("#FFCC00")
    for i, r in ipairs(rows) do
        local col = math.floor((i - 1) / per_col)
        local line = (i - 1) % per_col - _scroll
        if line >= 0 and line < shown then
            local x = PW_PAD + col * col_w
            local y = y0 + line * row_h
            local mob_x = x + 38 + name_w
            local ink = P.text
            if r.target then ink = r.dead and P.dim or c_target end
            if r.current then ink = c_cur end
            if r.here then WindowRectOp(PW_WIN, miniwin.rect_fill, x - 2, y, x + col_w - 6, y + row_h, P.panel) end
            WindowText(PW_WIN, normal, r.here and ">" or " ", x, y + 2, x + 10, 0, c_cur, false)
            WindowText(PW_WIN, normal, string.format("%2d", r.order), x + 10, y + 2, x + 34, 0, P.muted, false)
            WindowText(PW_WIN, normal, r.name, x + 36, y + 2, mob_x - 2, 0, P.dim, false)
            WindowText(PW_WIN, normal, r.mob, mob_x, y + 2, x + col_w - 8, 0, ink, false)
            WindowAddHotspot(PW_WIN, PW_HS_ROW .. i, mob_x - 2, y, x + col_w - 6, y + row_h, "", "", "", "", "snd_pw_row_click",
                "Click to go to room " .. r.room .. " (" .. r.mob .. ")", miniwin.cursor_hand, 0)
            wheel(PW_HS_ROW .. i)
        end
    end
    local ly = y0 + (#rows == 0 and 0 or shown) * row_h + 4
    for _, line in ipairs(foot) do
        WindowText(PW_WIN, small, line, PW_PAD, ly, width - PW_PAD, 0, P.dim, false)
        ly = ly + row_h
    end

    if cut and ScrollBar then
        local x = width - PW_SB_W - 3
        -- Ending above the resize grip, which would otherwise lie under its arrow.
        if not _sb then
            _sb = ScrollBar.new(PW_WIN, "pw", x, top + 2, x + PW_SB_W, height - 17)
            _sb:addUpdateCallback(nil, function(step) _scroll = step - 1; draw() end)
        else
            _sb:setRect(x, top + 2, x + PW_SB_W, height - 17)
        end
        _sb:setScroll(_scroll + 1, shown, per_col, true)
        _sb:draw(true)
    elseif _sb then
        _sb.keepscrolling = ""   -- a held arrow would draw it again
        _sb:unInit()
        _sb = nil
    end

    Theme.DressWindow(PW_WIN, normal, snd_title("SnD Maze Rooms (" .. tostring(_area) .. ")"))
    if Theme.AddResizeTag then
        Theme.AddResizeTag(PW_WIN, 1, nil, nil,
            "snd_pw_resize_dn", "snd_pw_resize_mv", "snd_pw_resize_up")
    end
    local right = width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(PW_WIN, "0mwdock_" .. PW_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(PW_WIN, normal, "[x]") - 6
    local ty = math.max(0, math.floor((top - lh) / 2))
    xg_round_box(PW_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(PW_WIN, normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    WindowAddHotspot(PW_WIN, PW_HS_CLOSE, x1, 0, right, top, "", "", "", "", "snd_pw_close_click",
        "Close the maze window", miniwin.cursor_hand, 0)
    Repaint()
end

function snd_pw_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(PW_WIN, flags)
end

-- A click on a mob's name: walk to its room (through the maze when need be).
function snd_pw_row_click(flags, hotspot_id)
    if snd_pw_menu(flags) then return end
    local i = tonumber(tostring(hotspot_id or ""):match("(%d+)$"))
    local rows = maze_chain_rows(_area)
    local r = i and rows and rows[i]
    if not r then return end
    if type(is_character_ready) == "function" and not is_character_ready() then
        InfoNote("SnD: you can't go there while you're ", type(character_state_string) == "function"
                 and character_state_string() or "busy", ".")
        return
    end
    InfoNote("SnD: going to ", r.mob, " in ", r.name, " (", r.room, ").")
    if type(set_going_to_room) == "function" then set_going_to_room(r.room) end
    if type(goto_room_id) == "function" then goto_room_id(tostring(r.room), _area) end
end

function snd_pw_close_click(flags)
    if snd_pw_menu(flags) then return end
    maze_popup_hide()
end

function snd_pw_scroll(flags)
    local step = bit.band(flags or 0, 0x100) ~= 0 and 3 or -3
    local to = clamp(_scroll + step, 0, _max_scroll)
    if to == _scroll then return end
    _scroll = to
    if _sb then _sb.step = to + 1 end
    draw()
end

function snd_pw_resize_dn()
    _drag_x, _drag_y = WindowInfo(PW_WIN, 17), WindowInfo(PW_WIN, 18)
    _resized = false
end

function snd_pw_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local x, y = WindowInfo(PW_WIN, 17), WindowInfo(PW_WIN, 18)
    if x == _drag_x and y == _drag_y then return end
    _resized = true
    local sx, sy = screen()
    -- From the size on screen; a direction not dragged keeps its default.
    if x ~= _drag_x then _width = clamp(WindowInfo(PW_WIN, 3) + x - _drag_x, PW_MIN_W, sx) end
    if y ~= _drag_y then _height = clamp(WindowInfo(PW_WIN, 4) + y - _drag_y, _floor, sy) end
    _drag_x, _drag_y = x, y
    draw()
end

function snd_pw_resize_up(flags)
    if not _resized then return snd_pw_menu(flags) end
    _resized = false
    if _width then SetVariable("snd_pw_w", tostring(_width)) end
    if _height then SetVariable("snd_pw_h", tostring(_height)) end
    draw()
    SaveState()
end

-- 'xset winreset': the default size, in the corner.
function maze_popup_reset()
    DeleteVariable("snd_pw_w")
    DeleteVariable("snd_pw_h")
    _width, _height, _scroll = nil, nil, 0
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(PW_WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
    if is_shown() then draw() end
end

-- A place saved for a smaller window, or a larger screen, can hang off it.
local function keep_on_screen()
    local sx, sy = screen()
    local x, y = WindowInfo(PW_WIN, 10), WindowInfo(PW_WIN, 11)
    local left = clamp(x, 0, math.max(0, sx - WindowInfo(PW_WIN, 3)))
    local top = clamp(y, 0, math.max(0, sy - WindowInfo(PW_WIN, 4)))
    if left == x and top == y then return end
    _winfo.window_left, _winfo.window_top = left, top
    WindowPosition(PW_WIN, left, top, _winfo.window_mode, _winfo.window_flags)
end

function maze_popup_show(area)
    if area and area ~= _area then _scroll = 0 end
    _area = area or _area
    if not _created then
        local sx = screen()
        _winfo = movewindow.install(PW_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_pw_menu },
            { x = math.max(0, math.floor((sx - PW_W) / 2)), y = 80 })
        WindowCreate(PW_WIN, _winfo.window_left, _winfo.window_top, PW_W, PW_MIN_H,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    local was = is_shown()
    WindowShow(PW_WIN, true)
    draw()
    if not was then
        keep_on_screen()
        if type(z_order_boost) == "function" then z_order_boost(PW_WIN) end
    end
end

-- Redraw if open (the room or the list changed).
function maze_popup_refresh()
    if is_shown() then draw() end
end

function maze_popup_hide()
    if _sb then _sb.keepscrolling = "" end
    if is_shown() then WindowShow(PW_WIN, false) end
end

function maze_popup_save_state()
    if _created then movewindow.save_state(PW_WIN) end
end

function maze_popup_destroy()
    if not _created then return end
    if WindowInfo(PW_WIN, 1) then WindowDelete(PW_WIN) end
    _created, _sb = false, nil
end

-- 'snd pwhere [area]': open the window for the maze you are in, or Partroxis.
function snd_pwhere_cmd(name, line, wildcards)
    local want = Trim(tostring(wildcards and wildcards.area or "")):lower()
    local area = want
    if area == "" then
        local zone = gmcp("room.info.zone")
        area = (zone and maze_chain_rows(zone)) and zone or "partroxis"
    end
    if not maze_chain_rows(area) then
        InfoNote("SnD: pwhere: no named-room maze is listed for '", area, "'. Try: snd pwhere partroxis")
        return
    end
    maze_popup_show(area)
end
