-- rooms_popup.lua (Search & Destroy)
-- The room list window: the rooms 'go N' / 'nx' walk, so the list does not
-- have to be scrolled back to. '>' marks the room you are headed to, '+' the
-- rooms you have been in. Off until 'xset roomwin on'.
-- Dependencies: window.lua (xg_apply_fonts_to, xg_palette, xg_round_box),
-- navigation.lua (gotoList, goto_number).

require "movewindow"
require "scrollbar"

local RL_WIN      = "snd_rl"
local RL_W        = 480   -- default width
local RL_MIN_W    = 300
local RL_MIN_H    = 100
local RL_SB_W = 10
local _sb     = nil
local RL_PAD      = 6
local RL_MAX_ROWS = 18
-- Hotspots are matched in name order: this one lies under the rows.
local RL_BODY_HS  = "zz_snd_rl_body"

local _created = false
local _winfo   = nil
local _spots   = {}
local _scroll  = 0
local _shown   = 0
local _width   = nil    -- the player's size; nil height fits the list
local _height  = nil
local _drag_x, _drag_y = 0, 0
local _resized = false  -- this drag changed the size
local _mob     = ""
local _meta    = {}     -- [rmid] = { name, pct, mz }
local _visited = {}     -- [mob][rmid] = true
local _dest    = nil
local _owner   = nil    -- "cp" | "gq" | "quest": whose mob the list is for
local _ended   = false  -- that activity is over; show nothing until a search

local function owner_of(mob)
    local t = current_target
    local m = tostring(mob or ""):lower()
    -- The targeted activity, unless the list is for some other mob.
    if t and t.activity and (m == "" or m == tostring(t.name):lower()
    or m == tostring(t.keyword):lower()) then
        return t.activity
    end
    for _, e in ipairs(main_target_list or {}) do
        if tostring(e.mob):lower() == m then return current_activity end
    end
    if quest_target and tostring(quest_target.mob):lower() == m then return "quest" end
end

local function load_size()
    if _width then return end
    _width  = tonumber(GetVariable("snd_rl_w")) or RL_W
    _height = tonumber(GetVariable("snd_rl_h"))
end

-- Names and areas for rooms the list arrived without them for.
local function fill_from_mapper()
    if not mapper_db_file or not sqlite3 then return end
    local want = {}
    for _, id in ipairs(gotoList or {}) do
        local m = _meta[tonumber(id) or 0]
        if tonumber(id) and not (m and m.name and m.arid) then want[#want+1] = fixsql(id) end
    end
    if #want == 0 then return end
    local db = sqlite3.open(mapper_db_file)
    for r in db:nrows("SELECT uid, name, area FROM rooms WHERE uid IN (" ..
                      table.concat(want, ",") .. ")") do
        local id = tonumber(r.uid)
        if id then
            _meta[id] = _meta[id] or {}
            _meta[id].name = _meta[id].name or r.name
            _meta[id].arid = _meta[id].arid or r.area
        end
    end
    db:close()
end

local function enabled()
    return snd_get_setting("rooms_window", "off") == "on"
end

local function visited_set()
    local key = _mob:lower()
    _visited[key] = _visited[key] or {}
    return _visited[key]
end

-- The list in hand, in 'go N' order.
function rooms_popup_rows()
    local rows = {}
    local seen = visited_set()
    local list = not _ended and type(gotoList) == "table" and gotoList or {}
    for i = 1, #list do
        local id = tonumber(list[i])
        if id then
            local m = _meta[id] or {}
            rows[#rows + 1] = { index = i, rmid = id, name = m.name or "?", arid = m.arid, pct = m.pct,
                                mz = m.mz, current = id == _dest, visited = seen[id] == true }
        end
    end
    return rows
end

local function is_shown()
    return _created and WindowInfo(RL_WIN, 5) and true or false
end

local function clear_spots()
    for _, id in ipairs(_spots) do WindowDeleteHotspot(RL_WIN, id) end
    _spots = {}
end

local function add_spot(id, x1, y1, x2, y2, up, tip, cursor)
    _spots[#_spots + 1] = id
    WindowDeleteHotspot(RL_WIN, id)
    WindowAddHotspot(RL_WIN, id, x1, y1, x2, y2, "", "", "", "", up or "",
        tip or "", cursor or miniwin.cursor_arrow or 0, 0)
    WindowScrollwheelHandler(RL_WIN, id, "snd_rl_scroll")
end

function snd_rl_menu(flags)
    return type(snd_window_rclick) == "function" and snd_window_rclick(RL_WIN, flags)
end

function rooms_popup_reset()
    if not _created then return end
    _winfo.window_left, _winfo.window_top = 0, 0
    WindowPosition(RL_WIN, 0, 0, _winfo.window_mode, _winfo.window_flags)
end

-- manual: the player scrolled, so do not pull the view back to the marker.
local draw
function draw(manual)
    if not _created then return end
    local normal, bold, small = xg_apply_fonts_to(RL_WIN)
    local P = xg_palette()
    local lh = WindowFontInfo(RL_WIN, normal, 1) or 14
    local font_h = Theme.TextHeight(RL_WIN, normal)
    local _, top = Theme.BodyMetrics(RL_WIN, normal, font_h, 1)
    local rows = rooms_popup_rows()
    local row_h = lh + 4
    load_size()
    local width = _width
    local shown, height
    if _height then
        height = _height
        shown = math.min(#rows, math.max(1, math.floor((height - top - lh - 14) / row_h)))
    else
        shown = math.min(#rows, RL_MAX_ROWS)
        height = top + 4 + math.max(1, shown) * row_h + lh + 10
    end
    _shown = shown
    -- The area column: as wide as its longest key, within reason.
    local area_w = 0
    for _, r in ipairs(rows) do
        area_w = math.max(area_w, WindowTextWidth(RL_WIN, bold, r.arid or ""))
    end
    area_w = math.min(area_w, math.floor(width / 4))

    clear_spots()
    WindowResize(RL_WIN, width, height, Theme.SECONDARY_BODY)
    WindowRectOp(RL_WIN, 2, 0, 0, width, height, P.bg)

    -- Keep the room being headed to in view.
    for i, r in ipairs(rows) do
        if not manual and r.current and (i <= _scroll or i > _scroll + shown) then
            _scroll = i - 1
        end
    end
    _scroll = math.max(0, math.min(_scroll, #rows - shown))

    local cut = #rows > shown
    local edge = width - (cut and RL_SB_W + 4 or 0)
    add_spot(RL_BODY_HS, 0, top, edge, height, "snd_rl_menu")
    local y = top + 4
    if #rows == 0 then
        WindowText(RL_WIN, small, "No room list.", RL_PAD, y + 2, width - RL_PAD, 0, P.dim, false)
        y = y + row_h
    end
    for k = _scroll + 1, _scroll + shown do
        local r = rows[k]
        if r.current then
            xg_round_box(RL_WIN, RL_PAD - 2, y, edge - RL_PAD + 2, y + row_h, P.sel, P.edge)
        end
        local font = r.current and bold or normal
        local colour = r.current and P.text or (r.visited and P.dim or P.text)
        local mark = r.current and ">" or (r.visited and "+" or "")
        WindowText(RL_WIN, font, mark, RL_PAD + 2, y + 2, 0, 0,
                   r.visited and not r.current and P.good or colour, false)
        WindowText(RL_WIN, font, tostring(r.index), RL_PAD + 16, y + 2, 0, 0, colour, false)
        local right = edge - RL_PAD
        if r.pct and r.pct > 0 then
            local pct = string.format("%.0f%%", r.pct * 100)
            right = right - WindowTextWidth(RL_WIN, font, pct)
            WindowText(RL_WIN, font, pct, right, y + 2, 0, 0, colour, false)
            right = right - 8
        end
        local uid = "(" .. r.rmid .. ")"
        right = right - WindowTextWidth(RL_WIN, font, uid)
        WindowText(RL_WIN, font, uid, right, y + 2, 0, 0, P.muted, false)
        if area_w > 0 then
            right = right - 8 - area_w
            WindowText(RL_WIN, font, r.arid or "", right, y + 2, right + area_w, 0, P.muted, false)
        end
        local name = (r.mz and "[MZ] " or "") .. strip_colours(r.name)
        WindowText(RL_WIN, font, name, RL_PAD + 42, y + 2, right - 6, 0, colour, false)
        add_spot("snd_rl_row_" .. r.index, 0, y, edge, y + row_h, "snd_rl_row_click",
                 "go " .. r.index, miniwin.cursor_hand)
        y = y + row_h
    end

    if cut and ScrollBar then
        local x = width - RL_SB_W - 3
        -- Ending above the resize grip, which would otherwise lie under its arrow.
        if not _sb then
            _sb = ScrollBar.new(RL_WIN, "rl", x, top + 2, x + RL_SB_W, height - 17)
            _sb:addUpdateCallback(nil, function(step) _scroll = step - 1; draw(true) end)
        else
            _sb:setRect(x, top + 2, x + RL_SB_W, height - 17)
        end
        _sb:setScroll(_scroll + 1, shown, #rows, true)
        _sb:draw(true)
    elseif _sb then
        _sb.keepscrolling = ""   -- a held arrow would draw it again
        _sb:unInit()
        _sb = nil
    end

    local legend = "> headed to   + visited"
    if #rows > shown then
        legend = legend .. string.format("   %d-%d of %d", _scroll + 1, _scroll + shown, #rows)
    end
    if _height then y = height - lh - 10 end
    WindowText(RL_WIN, small, legend, RL_PAD, y + 3, width - RL_PAD, 0, P.dim, false)

    Theme.DressWindow(RL_WIN, normal, _mob ~= "" and ("Rooms: " .. _mob) or snd_title("SnD Rooms"))
    Theme.AddResizeTag(RL_WIN, 1, nil, nil,
        "snd_rl_resize_dn", "snd_rl_resize_mv", "snd_rl_resize_up")

    -- Left of Window Dock's own button when there is one.
    local right = width - 3
    if type(WindowHotspotInfo) == "function" then
        local dock_left = tonumber(WindowHotspotInfo(RL_WIN, "0mwdock_" .. RL_WIN, 1))
        if dock_left and dock_left > 0 then right = dock_left - 3 end
    end
    local x1 = right - WindowTextWidth(RL_WIN, normal, "[x]") - 6
    local ty = math.max(0, math.floor((top - lh) / 2))
    xg_round_box(RL_WIN, x1, ty - 1, right, ty + lh + 1, P.panel, P.edge)
    WindowText(RL_WIN, normal, "[x]", x1 + 3, ty, 0, 0, P.text, false)
    add_spot("snd_rl_close", x1, 0, right, top, "snd_rl_close_click",
             "Close the room list", miniwin.cursor_hand)

    Repaint()
end

local function open()
    if not _created then
        load_size()
        local sx = tonumber(GetInfo(281)) or 1920
        _winfo = movewindow.install(RL_WIN, miniwin.pos_top_left,
            miniwin.create_absolute_location, false, nil, { mouseup = snd_rl_menu },
            { x = math.max(0, sx - _width - 40), y = 80 })
        -- A place saved for a narrower window can hang off the right edge.
        local left = math.max(0, math.min(_winfo.window_left, sx - _width))
        local sy = tonumber(GetInfo(280)) or 1080
        local top = math.max(0, math.min(_winfo.window_top, sy - RL_MIN_H))
        _winfo.window_left, _winfo.window_top = left, top
        WindowCreate(RL_WIN, left, top, _width, 100,
            _winfo.window_mode, _winfo.window_flags, Theme.SECONDARY_BODY)
        _created = true
    end
    local was = is_shown()
    WindowShow(RL_WIN, true)
    draw()
    if not was and type(z_order_boost) == "function" then z_order_boost(RL_WIN) end
end

-- Redraw an open window; close it if it has been switched off in settings.
function rooms_popup_refresh()
    if not is_shown() then return end
    if not enabled() or _ended then WindowShow(RL_WIN, false); return end
    draw()
end

-- A room search has just built gotoList.
function rooms_popup_set(mob, results)
    _mob = tostring(mob or "")
    _owner, _ended = owner_of(_mob), false
    _meta = {}
    for _, v in ipairs(results) do
        local id = tonumber(v.rmid)
        if id then
            _meta[id] = { name = v.name, arid = v.arid, pct = v.percentage, mz = v.mz == "yes" }
        end
    end
    fill_from_mapper()
    _scroll = 0
    local here = tonumber((gmcp("room.info.num")))
    if here and _meta[here] then visited_set()[here] = true end
    if enabled() and #results > 0 then open() else rooms_popup_refresh() end
end

-- For a list built without a room search. rooms, when given, is in the same
-- order as gotoList and carries the names.
function rooms_popup_list(mob, rooms)
    local results = {}
    for i = 1, #(gotoList or {}) do
        local id = tonumber(gotoList[i])
        if id then
            results[#results + 1] = { rmid = id, name = rooms and rooms[i] and rooms[i].name }
        end
    end
    rooms_popup_set(mob, results)
end

function rooms_popup_destination(rmid)
    _dest = tonumber(rmid)
    rooms_popup_refresh()
end

function rooms_popup_on_room(rmid)
    local id = tonumber(rmid)
    if not id or not _meta[id] then return end
    visited_set()[id] = true
    rooms_popup_refresh()
end

-- The mob is dead: the next time it comes up, nothing has been searched.
function rooms_popup_forget(mob)
    if not mob then return end
    _visited[tostring(mob):lower()] = nil
    rooms_popup_refresh()
end

-- A campaign, gquest or quest is over: its rooms are no longer wanted.
function rooms_popup_end(kind)
    if _owner ~= kind then return end
    _owner, _ended = nil, true
    _mob, _meta, _dest, _scroll = "", {}, nil, 0
    _visited = {}
    if is_shown() then WindowShow(RL_WIN, false) end
end

function rooms_popup_save_state()
    if _created then movewindow.save_state(RL_WIN) end
end

function rooms_popup_destroy()
    if not _created then return end
    if WindowInfo(RL_WIN, 1) then WindowDelete(RL_WIN) end
    _sb = nil
    _created, _spots = false, {}
end

-- Alias handler: 'xset roomwin [on|off]'
function xset_room_window(name, line, wildcards)
    local state = wildcards and wildcards.state
    if state ~= "on" and state ~= "off" then state = enabled() and "off" or "on" end
    snd_set_setting("rooms_window", state, false)
    if state == "on" then
        open()
    elseif is_shown() then
        WindowShow(RL_WIN, false)
    end
    InfoNote("SnD: room list window " .. state:upper())
end

-- ─── HOTSPOT CALLBACKS ───────────────────────────────────────────────────────

local function right_click(flags)
    return bit.band(flags or 0, miniwin.hotspot_got_rh_mouse or 0) ~= 0
end

function snd_rl_row_click(flags, hotspot_id)
    if snd_rl_menu(flags) then return end
    if right_click(flags) then return end
    local index = tostring(hotspot_id):match("^snd_rl_row_(%d+)$")
    if index then goto_number(nil, nil, { index = index }) end
end

function snd_rl_resize_dn()
    _drag_x, _drag_y = WindowInfo(RL_WIN, 17), WindowInfo(RL_WIN, 18)
    _resized = false
end

function snd_rl_resize_mv()
    if GetPluginVariable(PLUGIN_ID_LAYOUT, "lock_down_miniwindows") == "1" then return end
    local x, y = WindowInfo(RL_WIN, 17), WindowInfo(RL_WIN, 18)
    if x == _drag_x and y == _drag_y then return end
    _resized = true
    _width  = math.max(RL_MIN_W, _width + x - _drag_x)
    _height = math.max(RL_MIN_H, (_height or WindowInfo(RL_WIN, 4)) + y - _drag_y)
    _drag_x, _drag_y = x, y
    draw(true)
end

function snd_rl_resize_up()
    if not _resized then return end
    SetVariable("snd_rl_w", tostring(_width))
    SetVariable("snd_rl_h", tostring(_height))
    draw(true)
    SaveState()
end

function snd_rl_close_click(flags)
    if snd_rl_menu(flags) then return end
    if _created then WindowShow(RL_WIN, false) end
end

function snd_rl_scroll(flags, hotspot_id)
    local step = bit.band(flags or 0, 0x100) ~= 0 and 3 or -3
    local max = math.max(0, #rooms_popup_rows() - _shown)
    local to = math.max(0, math.min(max, _scroll + step))
    if to == _scroll then return end
    _scroll = to
    if _sb then _sb.step = to + 1 end
    draw(true)
end
