-- maze_popup.lua (Search & Destroy)
-- The Maze Rooms window ('snd pwhere'): the rooms of a named-room maze
-- (Partroxis) in walking order, with the mob that lives in each.  Mobs on the
-- current campaign or gquest are marked, the current target stands out, and
-- the room you are standing in is shown.  Opened only by the command.
-- Dependencies: maze.lua (maze_chain_rows), window.lua (xg_apply_fonts_to,
-- xg_palette, xg_round_box).

require "movewindow"

local PW_WIN   = "snd_pw"
local PW_PAD   = 6
local PW_COL_W = 400
local PW_HS_CLOSE = "snd_pw_close"
local PW_HS_ROW   = "snd_pw_row_"     -- sorts before the body hotspot, which would otherwise win every click

local _created = false
local _winfo   = nil
local _area    = nil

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
    local per_col = math.max(1, math.ceil(#rows / 2))
    local width  = PW_PAD * 2 + PW_COL_W * 2
    local height = top + 4 + (per_col + 3) * row_h + 8

    WindowResize(PW_WIN, width, height, P.bg)
    WindowRectOp(PW_WIN, miniwin.rect_fill, 0, 0, width, height, P.bg)
    WindowDeleteHotspot(PW_WIN, PW_HS_CLOSE)
    for i = 1, 60 do WindowDeleteHotspot(PW_WIN, PW_HS_ROW .. i) end
    WindowDeleteHotspot(PW_WIN, "zz_snd_pw_body")
    WindowAddHotspot(PW_WIN, "zz_snd_pw_body", 0, top, width, height, "", "", "", "", "snd_pw_menu",
        "", miniwin.cursor_arrow or 0, 0)

    local y0 = top + 4
    WindowText(PW_WIN, small, "Rooms in walking order, with the mob in each. Green: on your list. " ..
        "Gold: your target. Gray: already killed. '>' marks where you are. Click a mob to go to its room.",
        PW_PAD, y0 + 2, width - PW_PAD, 0, P.dim, false)
    y0 = y0 + row_h
    local c_target = colour("#44CC44")
    local c_cur    = colour("#FFCC00")
    for i, r in ipairs(rows) do
        local col = (i > per_col) and 1 or 0
        local x = PW_PAD + col * PW_COL_W
        local y = y0 + ((i - 1) % per_col) * row_h
        local ink = P.text
        if r.target then ink = r.dead and P.dim or c_target end
        if r.current then ink = c_cur end
        if r.here then WindowRectOp(PW_WIN, miniwin.rect_fill, x - 2, y, x + PW_COL_W - 6, y + row_h, P.panel) end
        WindowText(PW_WIN, normal, r.here and ">" or " ", x, y + 2, x + 10, 0, c_cur, false)
        WindowText(PW_WIN, normal, string.format("%2d", r.order), x + 10, y + 2, x + 34, 0, P.muted, false)
        WindowText(PW_WIN, normal, r.name, x + 36, y + 2, x + 190, 0, P.dim, false)
        WindowText(PW_WIN, normal, r.mob, x + 192, y + 2, x + PW_COL_W - 8, 0, ink, false)
        WindowAddHotspot(PW_WIN, PW_HS_ROW .. i, x + 190, y, x + PW_COL_W - 6, y + row_h, "", "", "", "", "snd_pw_row_click",
            "Click to go to room " .. r.room .. " (" .. r.mob .. ")", miniwin.cursor_hand, 0)
    end
    local ly = y0 + per_col * row_h + 4
    if #rows == 0 then
        WindowText(PW_WIN, small, "No named-room maze is known for '" .. tostring(_area) .. "'.",
            PW_PAD, ly, width, 0, P.dim, false)
    else
        WindowText(PW_WIN, small, "Room numbers run " .. rows[1].room .. " to " .. rows[#rows].room ..
            ". 'mstep' guides you to your target in this maze.", PW_PAD, ly, width, 0, P.dim, false)
    end

    Theme.DressWindow(PW_WIN, normal, snd_title("SnD Maze Rooms (" .. tostring(_area) .. ")"))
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

function maze_popup_reset()
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(PW_WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
end

function maze_popup_show(area)
    _area = area or _area
    if not _created then
        local sx = tonumber(GetInfo(281)) or 1920
        _winfo = movewindow.install(PW_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_pw_menu },
            { x = math.max(0, math.floor((sx - 820) / 2)), y = 80 })
        local left = math.max(0, math.min(_winfo.window_left, sx - 200))
        local sy = tonumber(GetInfo(280)) or 1080
        local top = math.max(0, math.min(_winfo.window_top, sy - 100))
        _winfo.window_left, _winfo.window_top = left, top
        WindowCreate(PW_WIN, left, top, 820, 100,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    local was = is_shown()
    WindowShow(PW_WIN, true)
    draw()
    if not was and type(z_order_boost) == "function" then z_order_boost(PW_WIN) end
end

-- Redraw if open (the room or the list changed).
function maze_popup_refresh()
    if is_shown() then draw() end
end

function maze_popup_hide()
    if is_shown() then WindowShow(PW_WIN, false) end
end

function maze_popup_save_state()
    if _created then movewindow.save_state(PW_WIN) end
end

function maze_popup_destroy()
    if not _created then return end
    if WindowInfo(PW_WIN, 1) then WindowDelete(PW_WIN) end
    _created = false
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
