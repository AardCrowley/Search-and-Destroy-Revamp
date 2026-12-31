-- navigation.lua
-- Movement, room search, xrun/goto logic, execute-in-area/room, Vidblain nav.
-- Depends on: constants.lua, util.lua, db.lua, areas.lua, targets.lua,
--             express.lua, settings.lua, hunting.lua

-- ─── STATE ────────────────────────────────────────────────────────────────────

-- Ordered list of area keys and room IDs populated by search_rooms_results().
-- Indexed by go-command numbers.
gotoList  = {}
gotoArea  = -1
gotoIndex = 1
next_room = -1

-- Snapshot of gotoList/gotoIndex/next_room saved when a non-target room search
-- overwrites navigation state mid-CP.  Cleared on restore or activity reset.
-- Fields: activity, target_id, mob_key, gotoList, gotoIndex, next_room, gotoArea
_saved_nav = nil

-- Room ID we are navigating toward (nil when idle).
going_to_room = nil

-- Room-link navigation state (set when routing through a linked room pair).
_go_link_near_roomid = nil   -- mapper-accessible link entrance room
_go_link_far_roomid  = nil   -- actual target room (behind the link)
_go_link_far_arid    = nil   -- area key of the target room

-- State tables for timer-driven execute-in-area/room/vidblain loops.
--   i = ticks spent traveling (still not at the destination)
--   j = consecutive ticks the character has been settled and ready
--   k = ticks spent AT the destination without ever settling
execute_in_area_tbl  = {i=0, j=0, k=0, arid="",  f=function() end, stat=1}
execute_in_room_tbl  = {i=0, j=0, k=0, rmid="",  f=function() end, stat=1}
vidblain_nav_tbl     = {i=0, j=0, k=0, rmid="",  arid="",          stat=1}

local function reset_area_wait()
    execute_in_area_tbl = {i=0, j=0, k=0, arid="", f=function() end, stat=1}
end
local function reset_room_wait()
    execute_in_room_tbl = {i=0, j=0, k=0, rmid="", f=function() end, stat=1}
end
local function reset_vidblain_wait()
    vidblain_nav_tbl = {i=0, j=0, k=0, rmid="", arid="", stat=1}
end

-- Give up whatever was waiting on an earlier walk. A wait left running would
-- time out and clear the new target, or run its action on the wrong trip.
function cancel_navigation_waits()
    EnableTimer("execute_in_area_timer", false)
    EnableTimer("execute_in_room_timer", false)
    EnableTimer("vidblain_nav_timer", false)
    reset_area_wait()
    reset_room_wait()
    reset_vidblain_wait()
end

-- Set while the player has been left to walk there; no travel timeout then.
local _by_hand = false

-- Tick budget for reaching the destination (0.1s timer, so ~20 seconds).
local TRAVEL_TICK_LIMIT = 200

-- Tick budget for the character to settle into "ready" AFTER arriving.
--
-- Without this the loops could poll forever: the travel counter only advances
-- while still en route, so a character that arrived but never reported state
-- "3" left the queued action pending indefinitely with no message. Combat is
-- the normal reason for the delay, and while fighting the timer is switched
-- off and back on 1.5s later, so these ticks are ~1.5s apart rather than 0.1s
-- -- generous enough that a long legitimate fight is never cut short.
local SETTLE_TICK_LIMIT = 600

-- Character state constants (from GMCP char.status.state).
local CHARACTER_STATES = {
    [1]  = "logging in",
    [2]  = "logging in",
    [3]  = "ready",
    [4]  = "AFK",
    [5]  = "writing a note",
    [6]  = "building",
    [7]  = "reading a page",
    [8]  = "fighting",
    [9]  = "sleeping",
    [10] = "in an unknown state",
    [11] = "resting",
    [12] = "running",
}

-- ─── CHARACTER STATE ─────────────────────────────────────────────────────────

function is_character_ready()
    return current_character_state == "3"
end

function character_state_string()
    local n = tonumber(current_character_state)
    return (n and CHARACTER_STATES[n]) or "in an unknown state"
end

-- ─── POST-ARRIVAL ACTION ─────────────────────────────────────────────────────

-- What 'xcp mode' asked for, queued by xcp_goto_target and run once on
-- arrival.  Only xcp ever sets it, so plain 'nx' and 'go' are unaffected.
local _xcp_arrival_fn = nil

-- Return func when it is a function; nil means "no action".  Anything else is
-- a caller's mistake: report it and treat it as no action.
local function callback_or_nil(func, caller)
    if func == nil or type(func) == "function" then return func end
    ErrorNote("SnD: " .. caller .. " expected a function, got " .. type(func) .. "; ignored.")
    return nil
end

-- Queue (fn) or clear (nil) the arrival action for the navigation now starting.
function set_xcp_arrival_action(fn)
    if type(drop_held_where) == "function" then drop_held_where() end
    _xcp_arrival_fn = callback_or_nil(fn, "set_xcp_arrival_action")
end

local function arrival_where() qw_exact() end

-- The 'xset nx' action: what to do on arriving anywhere at all. True when it
-- sent a scan or consider, which will say whether the target is here.
local function nx_arrival_action()
    local action = snd_get_setting("nx_action", "qs")
    if action == "smartscan" then
        if type(smart_scan) == "function" then return smart_scan() end
    elseif action == "con" then
        EnableTrigger("consider_end_empty", true)
        -- Not the smart-noscan variety: this one is asked for by the arrival
        -- action and should report everything it sees.
        if type(consider_begin) == "function" then consider_begin(false) end
        SendNoEcho("consider")
        return true
    elseif action == "scan" or action == "scanhere" then
        if has_activity_target()
        and mob_has_tag(current_target.name, current_target.area, "noscan") then
            InfoNote("SnD: Skipping scan — mob is tagged noscan.")
            return
        end
        local kw = action == "scan" and type(scan_target_keyword) == "function"
                   and scan_target_keyword()
        SendNoEcho(kw and ("scan " .. kw) or action == "scan" and "scan" or "scan here")
        if type(scan_sent_by_snd) == "function" then scan_sent_by_snd(kw or nil) end
        return true
    elseif action == "qs" then
        if type(quick_scan) == "function" then return quick_scan() end
    end
end

function action_on_destination_arrived()
    local looking = nx_arrival_action()

    -- Then whatever 'xcp mode' asks for.  Taken rather than read, so one
    -- navigation fires it once however the arrival is detected.
    local fn = _xcp_arrival_fn
    _xcp_arrival_fn = nil
    if fn == arrival_where and looking and type(hold_where_for_look) == "function" then
        hold_where_for_look(fn)
    elseif fn then
        fn()
    end
end

function set_going_to_room(room_id)
    if type(rooms_popup_destination) == "function" then rooms_popup_destination(room_id) end
    -- Guard nil: tostring(nil) is the string "nil", which can never equal a
    -- real room number, so the arrival action would silently never fire.
    -- Callers such as xcp_goto_target pass get_start_room(...) straight in,
    -- and that returns nil for an area with no start room configured.
    if room_id == nil or room_id == "" then
        going_to_room = nil
        return
    end
    going_to_room = tostring(room_id)
    if gmcp("room.info.num") == going_to_room then
        action_on_destination_arrived()
        going_to_room = nil
    end
end

-- ─── XRUN / GOTO ROOM ────────────────────────────────────────────────────────

-- 'xback': the room the last xrt, xcp, go or nx walk left from. The commands
-- note where they were typed; the first walk they send keeps it, so a later leg
-- of the same trip does not move it.
local _back_room, _back_pending
local _room_list_for = nil  -- the mob whose found rooms 'nx' is walking

local function mark_back()
    local here = tonumber(gmcp("room.info.num"))
    _back_pending = (here and here > 0) and here or nil
end

local function commit_back(dest)
    if _back_pending and _back_pending ~= tonumber(dest) then _back_room = _back_pending end
    _back_pending = nil
end

-- Make a list of { rmid=, arid= } rows what 'go <n>' and 'nx' walk.
function set_result_list(rows, label)
    gotoList = { [0] = rows[1] and rows[1].arid }
    for i, r in ipairs(rows) do gotoList[i] = r.rmid end
    gotoArea, gotoIndex = gotoList[0] or -1, 1
    next_room = rows[1] and tostring(rows[1].rmid) or -1
    _room_list_for = nil
    if rooms_popup_list then rooms_popup_list(label, rows) end
end

function print_go_link(i, text)
    Hyperlink("go " .. i, text, "go " .. i, "lightblue", "", false, true)
    print("")
end

-- Alias handler: 'xrt' with no argument — navigate to current quest target.
function xrt_noarg(name, line, wildcards)
    mark_back()
    if not current_target or current_target.activity ~= "quest" then
        InfoNote("\nSnD: 'xrt' — no quest target set. Use 'xrt <area>' to navigate to an area.\n")
        return
    end
    if not is_character_ready() then
        InfoNote(string.format("\nYou can't go there while you're %s!\n", character_state_string()))
        return
    end

    gotoArea  = -1
    gotoIndex = 1
    next_room = -1
    gotoList  = {}

    local arid   = current_target.area
    local roomid = current_target.roomid
    local rname  = current_target.room_name

    if roomid then
        -- Navigate to the quest's specific room first.
        set_going_to_room(roomid)
        goto_room_id(tostring(roomid), arid)
        DebugNote("SnD: xrt quest → room " .. tostring(roomid))
        -- Populate the room list for nx cycling.  search_rooms_results resets
        -- next_room to -1, so we restore it afterward.
        if rname and rname ~= "" then
            search_rooms_exact(rname, arid, current_target.name)
            next_room = tostring(roomid)
        else
            gotoList  = { [0] = arid, [1] = tostring(roomid) }
            next_room = tostring(roomid)
            if rooms_popup_list then rooms_popup_list(current_target.name) end
        end
    elseif arid and arid ~= "" then
        -- Area known but no specific room found in mapper: go to area start.
        InfoNote("SnD: Quest room not in mapper — routing to area " .. arid .. ".")
        xrun_to(arid, true)
    else
        InfoNote("SnD: Quest target has no area information.")
    end
end

-- Alias handler: 'xrt <destination>'
function xrun_to_alias(name, line, wildcards)
    mark_back()
    xrun_to(wildcards.destination, false)
end

-- The mapped room of an area that is fewest hops from here, or nil when the
-- area has no room on the map or none can be reached.
function nearest_area_room(arid)
    if not arid or arid == "" or arid == "-1" or not mapper_db_file then return nil end
    local here = tonumber(gmcp("room.info.num"))
    if not here or type(pathing_distances) ~= "function" then return nil end
    local rooms = {}
    local mapdb = sqlite3.open(mapper_db_file)
    local ok, err = pcall(function()
        for row in mapdb:nrows("SELECT uid FROM rooms WHERE area=" .. fixsql(arid)) do
            rooms[#rooms + 1] = tonumber(row.uid)
        end
    end)
    mapdb:close()
    if not ok then DebugNote("SnD: nearest_area_room: ", tostring(err)) end
    if #rooms == 0 then return nil end

    local dist = pathing_distances(here, rooms)
    local best, hops
    for _, rid in ipairs(rooms) do
        local d = dist[tostring(rid)]
        if d and (not best or d < hops or (d == hops and rid < best)) then
            best, hops = rid, d
        end
    end
    return best
end

-- Navigate to the start room of area arid.
-- exact=true forces exact key match; false allows partial/name match.
-- Checks user-defined marks (marks table) before falling through to areas.
function xrun_to(arid, exact)
    if arid == "ft2" then arid = "ftii" end
    local s = nil
    if arid == "start" then
        arid = gmcp("room.info.zone") or ""
        s    = "walk"
    end

    -- User-defined marks take priority over area keys.
    local mark_room = get_mark_room(arid)
    if mark_room then
        InfoNote("SnD: xrt " .. arid .. " (mark) → room " .. mark_room)
        goto_room_id(tostring(mark_room), nil, s)
        return
    end

    local rmid = get_start_room(arid, exact)
    if not rmid or tostring(rmid) == "-1" then
        InfoNote("SnD: No start room defined for area '" .. arid .. "'.")
        local key = (not exact and _area_xref and _area_xref[arid:lower()]) or arid
        local closest = nearest_area_room(key)
        if not closest then
            SendNoEcho("areas 1 299 keywords " .. arid)
        elseif tostring(closest) == tostring(gmcp("room.info.num")) then
            InfoNote("SnD: You are already in " .. key .. ".")
        else
            InfoNote("SnD: going to the closest mapped room in " .. key .. ", room " .. closest)
            set_going_to_room(closest)
            goto_room_id(tostring(closest), key, s)
        end
    else
        InfoNote("SnD: xrt " .. arid .. ", room " .. rmid)
        goto_room_id(tostring(rmid), arid, s)
    end
end

-- Navigate to a specific room ID.
-- rmid: room ID (string or number)
-- arid: area key (optional; used for Vidblain check)
-- speed: "walk" (no portals: mapper walkto) | nil / "run" (mapper goto)
function goto_room_id(rmid, arid, speed, no_maze_start)
    -- A new walk: whatever was being guided is given up.
    commit_back(rmid)
    _by_hand = false
    if type(maze_stop) == "function" then maze_stop(true) end
    cancel_navigation_waits()
    -- Do NOT fall back to the global 'speed' variable here.  The mapper plugin
    -- only accepts "mapper goto <roomid>" (no speed suffix); adding " run" breaks
    -- its alias pattern.  Callers that need an explicit speed (e.g. xrt start →
    -- walk) pass it directly.
    arid = arid or ""

    -- is_vidblain_area() takes a ROOM id. It was given the area key (or "" for a
    -- mark), which never matched, so the Vidblain route was never used.
    if is_vidblain_area(rmid) then
        local here = gmcp("room.info.num")
        if not here or not is_vidblain_area(here) then
            vidblain_nav(rmid, arid, no_maze_start)
            return
        end
    end

    -- No mapper path but a learned way through a maze: maze.lua takes it.
    if type(maze_takeover) == "function" and maze_takeover(rmid, arid, no_maze_start) then
        return
    end

    do_mapper_goto(rmid, speed, arid)
end

-- Send the mapper goto command.
-- 'mapper goto' takes only a room id. Walking without portals is its own
-- command, 'mapper walkto'; "run" is what goto already does.
-- The last walk sent, so an 'nx' typed as it starts does not send it again.
-- Once the character state says 'running', 'nx' is refused anyway.
local WALK_START_SECS = 3
local _walk_sent = {}

local function walk_clock()
    return type(maze_now) == "function" and maze_now() or os.time()
end

local function walk_just_sent(room)
    if not _walk_sent.room or tonumber(room) ~= _walk_sent.room
    or walk_clock() - _walk_sent.at >= WALK_START_SECS
    or tonumber(room) == tonumber(gmcp("room.info.num")) then return false end
    InfoNote("SnD: already on the way to room ", tostring(room), ".")
    return true
end

-- True when the map graph says the mapper cannot get there. It would only print
-- its "could not find a path" search, which reads as "there is no way" even when
-- S&D knows one through links.
local function held_back(rmid)
    local here, to = tonumber(gmcp("room.info.num")), tonumber(rmid)
    if not here or here <= 0 or not to or here == to then return false end
    if type(pathing_ready) ~= "function" or not pathing_ready() then return false end
    if pathing_walkable(here, to) then return false end
    local d = pathing_linked_distances(here, { to })[tostring(to)]
    InfoNote("SnD: No path could be identified to room ", to, ".",
             d and (" A path does exist through linked rooms (" .. d .. " hops); " ..
                    "S&D has no way to walk all of it for you.") or "")
    if type(Hyperlink) == "function" then
        Hyperlink("mapper goto " .. to, "  [try the mapper anyway]", "Ask the mapper to walk there",
                  "#00B4E0", "", false, true)
        print("")
    end
    return true
end

-- No path to where the mob should be: run to the start of its area and leave
-- the rest to the player.
local _falling_back = false
local function fall_back_to_area(arid, rmid)
    _by_hand = true
    if _falling_back or not arid or arid == "" or arid == "-1" then return end
    -- The unreachable room is the area start itself: nothing else to try.
    if rmid and tonumber(rmid) == tonumber((get_start_room(arid, true))) then return end
    if gmcp("room.info.zone") == arid then
        InfoNote("SnD: You are already in ", arid, "; make your own way to the mob.")
        return
    end
    InfoNote("SnD: Running to the start of ", arid, "; make your own way to the mob from there.")
    _falling_back = true
    local ok, err = pcall(xrun_to, arid, true)
    _falling_back = false
    _by_hand = true
    if not ok then error(err, 0) end
end

-- An area target the database has never seen or killed anywhere: there is no
-- room to send you to, which is ordinary, not a failed path. Said plainly, with
-- what happens next, and with a pointer when 'xcp mode' is off since then
-- nothing will look for the mob once you are there.
local function no_room_for_area_target(t)
    InfoNote("SnD: No room is recorded yet for '", tostring(t.mob), "' in ",
             tostring(t.arid), " -- it has not been seen or killed there before.")
    if snd_get_setting("xcp_action_mode", "qw") == "off" then
        InfoNote("SnD: 'xcp mode' is off, so nothing will look for it on arrival. ",
                 "'xcp mode qw' (where) or 'xcp mode ht' (hunt) will.")
    end
    fall_back_to_area(t.arid)
end

local function no_path_to_mob(t)
    InfoNote("SnD: No path could be identified for '", tostring(t.mob), "'.")
    fall_back_to_area(t.arid)
end

-- 'xset speed walk': plain walking for every trip that does not ask for a
-- speed itself. 'run' (the default) is the mapper's usual goto.
local function chosen_speed()
    if snd_get_setting("move_speed", "run") == "walk" then return "walk" end
    return nil
end

function do_mapper_goto(rmid, speed, arid)
    speed = speed or chosen_speed()
    if held_back(rmid) then
        fall_back_to_area(arid, rmid)
        return
    end
    _walk_sent = { room = tonumber(rmid), at = walk_clock() }
    if speed == "walk" then
        Execute("mapper walkto " .. rmid)
    else
        Execute("mapper goto " .. rmid)
    end
end

-- ─── ROOM-LINK NAVIGATION ────────────────────────────────────────────────────

-- Look up any room link for a given target room ID.
-- Returns the near-side (mapper-accessible entrance) room ID, or nil if none.
local function find_room_link_near(target_roomid)
    local tid  = tonumber(target_roomid)
    local near = nil
    if not tid then return nil end
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT room1, room2 FROM room_links WHERE room1=" .. tid ..
            " OR room2=" .. tid .. " LIMIT 1"
        ) do
            near = (row.room1 == tid) and row.room2 or row.room1
        end
        db_close(db)
    end)
    return near
end

-- Alias handler: 'xback'
function xback(name, line, wildcards)
    _back_pending = nil
    if not _back_room then
        InfoNote("SnD: nowhere to go back to yet. 'xback' follows an xrt, xcp, go or nx walk.")
        return
    end
    if not is_character_ready() then
        InfoNote(string.format("\nYou can't go there while you're %s!\n", character_state_string()))
        return
    end
    if tonumber(gmcp("room.info.num")) == _back_room then
        InfoNote("SnD: you are already in room ", tostring(_back_room), ".")
        return
    end
    InfoNote("SnD: going back to room ", tostring(_back_room), ".")
    set_xcp_arrival_action(nil)
    set_going_to_room(nil)
    local near = find_room_link_near(_back_room)
    if near then
        _go_link_near_roomid, _go_link_far_roomid, _go_link_far_arid = near, _back_room, nil
        goto_room_id(tostring(near), nil, nil, true)
        execute_in_room(near, go_link_arrived_at_near_side)
    else
        goto_room_id(tostring(_back_room))
    end
end

-- Called by execute_in_room when the player arrives at the near (entrance) side
-- of a room link.  Forgets the link and sends mapper goto for the far room.
-- action_on_destination_arrived() fires automatically from the XML layer via
-- going_to_room when the far room is entered.
function go_link_arrived_at_near_side()
    local far  = _go_link_far_roomid
    local arid = _go_link_far_arid
    if not far then return end
    InfoNote(string.format(
        "SnD: Arrived at link entrance — attempting to continue to room %d.", far
    ))
    _go_link_near_roomid, _go_link_far_roomid, _go_link_far_arid = nil, nil, nil
    -- Attempt mapper path to the far room.  Inside a maze this will fail, in
    -- which case the player navigates manually.
    goto_room_id(tostring(far), arid, nil, true)
end

-- Navigate to the current CP, GQ, or quest target.
-- Room-link-aware: if the target room has a configured link, navigates to the
-- near (entrance) side first and auto-continues on arrival.
-- Called by 'go' with no argument.
function go_to_current_target()
    mark_back()
    if not current_target then
        InfoNote("\nSnD: 'go' — no target set.\n")
        return
    end
    if not is_character_ready() then
        InfoNote(string.format(
            "\nYou can't go there while you're %s!\n", character_state_string()
        ))
        return
    end

    local act = current_target.activity

    -- ── Quest ──────────────────────────────────────────────────────────────
    if act == "quest" then
        local roomid = current_target.roomid
        local arid   = current_target.area
        -- Check whether the goto list is already built for this exact room.
        -- If it is, skip the reset and re-search — just navigate.
        local list_ready = roomid
                        and tostring(roomid) == tostring(next_room)
                        and next_room ~= -1
                        and next_room ~= "-1"
        if not list_ready then
            gotoArea  = -1
            gotoIndex = 1
            next_room = -1
            gotoList  = {}
        end
        if roomid then
            local near = find_room_link_near(roomid)
            if near then
                -- Room link: navigate to the entrance first.
                _go_link_near_roomid = near
                _go_link_far_roomid  = roomid
                _go_link_far_arid    = arid
                set_going_to_room(roomid)   -- triggers action_on_destination_arrived at far room
                InfoNote(string.format(
                    "SnD: Quest room %d is behind a link — navigating to entrance %d first.",
                    roomid, near
                ))
                goto_room_id(tostring(near), arid, nil, true)
                execute_in_room(near, go_link_arrived_at_near_side)
            else
                -- Navigate directly; build nx list only if not already done.
                set_going_to_room(roomid)
                goto_room_id(tostring(roomid), arid)
                if not list_ready then
                    local rname = current_target.room_name
                    if rname and rname ~= "" then
                        search_rooms_exact(rname, arid, current_target.name)
                        next_room = tostring(roomid)  -- search_rooms_exact resets this; restore
                    else
                        gotoList  = { [0] = arid, [1] = tostring(roomid) }
                        next_room = tostring(roomid)
                        if rooms_popup_list then rooms_popup_list(current_target.name) end
                    end
                end
            end
        elseif arid and arid ~= "" then
            InfoNote("SnD: Quest room not in mapper — routing to area " .. arid .. ".")
            xrun_to(arid, true)
        else
            InfoNote("SnD: Quest target has no location information.")
        end

    -- ── CP / GQ ────────────────────────────────────────────────────────────
    elseif act == "cp" or act == "gq" then
        -- Check whether the current target's specific room has a room link.
        local idx    = current_target.index
        local t      = idx and main_target_list[idx]
        local roomid = t and t.roomid
        if roomid and tonumber(roomid) and tonumber(roomid) ~= 0 then
            local near = find_room_link_near(roomid)
            if near then
                set_target_from_main_target_list(idx)
                gotoArea  = -1
                gotoIndex = 1
                next_room = -1
                gotoList  = {}
                _go_link_near_roomid = near
                _go_link_far_roomid  = roomid
                _go_link_far_arid    = t.arid
                set_going_to_room(roomid)
                InfoNote(string.format(
                    "SnD: Target room %d is behind a link — navigating to entrance %d first.",
                    roomid, near
                ))
                goto_room_id(tostring(near), t.arid, nil, true)
                execute_in_room(near, go_link_arrived_at_near_side)
                if type(xg_draw_window) == "function" then xg_draw_window() end
                return
            end
        end
        -- No room link (or area-type target): the current target by number,
        -- which also works when it is shown dead. Bare xcp would skip it.
        if t and t.mob == current_target.name then
            xcp_goto_target(idx)
        else
            xcp_noarg()
        end

    else
        InfoNote("\nSnD: 'go' — not on a CP, GQ, or quest.\n")
    end
end

-- ─── GO / NX / NX- ───────────────────────────────────────────────────────────

-- Outer Space (sohtwo) is a field of rooms that are all called "Outer Space".
-- A target there is "somewhere in Outer Space", and a player already standing
-- in one of them is where the search begins: running back to the start of the
-- zone first only wastes the walk.  Other areas are left alone, because a name
-- repeated in an ordinary area can mean a different room.
function already_in_target_space(arid, room_name)
    if arid ~= "sohtwo" and arid ~= "soh" then return false end
    if tostring(room_name or ""):lower() ~= "outer space" then return false end
    if gmcp("room.info.zone") ~= "sohtwo" then return false end
    local here = strip_colours(gmcp("room.info.name") or ""):lower()
    return here == "outer space"
end

-- Alias handler: 'go [<index>]'
-- With no index: navigate to gotoList[1] if the list is populated; otherwise
--   navigate to the current CP/GQ/quest target (room-link-aware).
-- With an index:  navigate to gotoList[index] (room-link-aware).
function goto_number(name, line, wildcards)
    if not is_character_ready() then
        InfoNote(string.format("\nYou can't use 'go' while you're %s!", character_state_string()))
        return
    end
    mark_back()
    local idx = tonumber(wildcards.index)
    if idx == nil then
        if gotoList and gotoList[1] then
            idx = 1
        else
            go_to_current_target()
            return
        end
    end
    gotoIndex = idx
    local dest = gotoList[gotoIndex]
    -- A bare 'go' while already in the target's Outer Space stays put.
    if dest and not tonumber(wildcards.index) and type(current_target) == "table"
    and already_in_target_space(current_target.area or gotoArea, current_target.room_name) then
        InfoNote("SnD: You are already in Outer Space (sohtwo); not going back to the zone start. 'go <n>' or 'nx' still move you.")
        return
    end
    if dest then
        if type(doorkeys_warn) == "function" then
            local area = dest
            if tonumber(dest) then
                -- A room search leaves no gotoArea, and the current target
                -- may be somewhere else entirely: ask which area the room is in.
                area = type(snd_zone_of_room) == "function" and snd_zone_of_room(dest)
                       or (tostring(gotoArea) ~= "-1" and gotoArea)
            end
            if type(area) == "string" then pcall(doorkeys_warn, area) end
        end
        if not tonumber(dest) then
            set_going_to_room(get_start_room(dest, true))
            xrun_to(dest, true)
        else
            -- 'go <N>' walked straight to gotoList[N] with no link check --
            -- the room-link awareness above only ever covers the empty-
            -- gotoList fallback to go_to_current_target(), and in normal
            -- play (xcp -> arrival search populates gotoList -> go) that
            -- list is always already populated by the time 'go' runs, so
            -- this branch is what every real 'go'/'go <N>' actually takes.
            next_room = dest
            local link_near = find_room_link_near(dest)
            if link_near then
                _go_link_near_roomid = link_near
                _go_link_far_roomid  = tonumber(dest)
                _go_link_far_arid    = gotoArea
                set_going_to_room(tonumber(dest))
                InfoNote(string.format(
                    "SnD: Target room %d is behind a link — navigating to entrance %d first.",
                    tonumber(dest), link_near))
                goto_room_id(tostring(link_near), gotoArea, nil, true)
                execute_in_room(link_near, go_link_arrived_at_near_side)
            else
                set_going_to_room(next_room)
                goto_room_id(next_room)
            end
        end
    elseif next(gotoList) == nil then
        -- gotoList was cleared (e.g., area-type target navigation or stale hyperlink);
        -- fall back to routing to the current target rather than aborting.
        go_to_current_target()
    else
        InfoNote("SnD: 'go' aborted — no destination at index " .. gotoIndex)
    end
end

-- Toggle autonav on/off.
-- Alias handler: 'xset autonav [on|off]'
-- When on, search_rooms_results() auto-navigates (as if 'go 1' were typed)
-- whenever an xcp/qw search resolves to exactly one mapper room. Default off.
function xset_autonav(name, line, wildcards)
    local opt = Trim(wildcards.state or "")

    if opt == "on" or opt == "off" then
        snd_set_setting("autonav_onoff", opt, true)
        InfoNote("SnD: Autonav is now " .. string.upper(opt) .. ".")
    elseif opt == "" then
        local cur = snd_get_setting("autonav_onoff", "off")
        InfoNote("SnD: Autonav: " .. string.upper(cur) ..
                 " -- auto-navigates when xcp/qw resolves to exactly one room.")
        InfoNote("SnD: Usage: xset autonav [on|off]")
    else
        UsageNote("SnD: xset autonav: invalid option '" .. opt .. "'. Use on or off.")
    end
end

-- 'nx' and 'nx-': the mapper, unless the room is through a maze. Starting
-- either way gives up whatever was being guided.
local function walk_or_guide(room)
    commit_back(room)
    _by_hand = false
    if type(maze_stop) == "function" then maze_stop(true) end
    cancel_navigation_waits()
    local before = _walk_sent
    if type(maze_takeover) == "function" and maze_takeover(room) then
        -- It may have walked to a maze entrance: that is still the walk to 'room'.
        if _walk_sent ~= before then _walk_sent.room = tonumber(room) end
        return
    end
    do_mapper_goto(room)
end

-- Alias handler: 'nx'
function goto_next(name, line, wildcards)
    if not is_character_ready() then
        InfoNote(string.format("\nYou can't use 'nx' while you're %s!", character_state_string()))
        return
    end
    if not next_room or next_room == "" or not tonumber(next_room) then
        InfoNote("SnD: 'nx' aborted — no destination yet.")
        return
    end
    if tonumber(next_room) == tonumber(gmcp("room.info.num"))
    and gotoIndex < #gotoList then
        gotoIndex = gotoIndex + 1
    end
    gotoIndex = math.max(1, gotoIndex)
    local dest = gotoList[gotoIndex]
    if dest then
        if walk_just_sent(dest) then return end
        mark_back()
        InfoNote("SnD: nx — " .. gotoIndex .. " of " .. #gotoList)
        next_room = dest
        nx_arrival_xcp_action()
        set_going_to_room(next_room)
        walk_or_guide(next_room)
    else
        InfoNote("SnD: 'nx' aborted — no more rooms.")
    end
end

-- Alias handler: 'nx-'
function goto_previous(name, line, wildcards)
    if not is_character_ready() then
        InfoNote(string.format("\nYou can't use 'nx-' while you're %s!", character_state_string()))
        return
    end
    if not next_room or not tonumber(next_room) then
        InfoNote("SnD: 'nx-' aborted — no destination yet.")
        return
    end
    if tonumber(next_room) == tonumber(gmcp("room.info.num")) and gotoIndex > 1 then
        gotoIndex = gotoIndex - 1
    end
    local dest = gotoList[gotoIndex]
    if dest then
        if walk_just_sent(dest) then return end
        mark_back()
        InfoNote("SnD: nx- — " .. gotoIndex .. " of " .. #gotoList)
        next_room = dest
        nx_arrival_xcp_action()
        set_going_to_room(next_room)
        walk_or_guide(next_room)
    else
        InfoNote("SnD: 'nx-' aborted — no more rooms.")
    end
end

-- ─── XCP NAVIGATION ──────────────────────────────────────────────────────────

xcp_retry_stat    = 0
xcp_index_attempt = 0

-- What 'xcp mode' asks for once we get where we are going: hunt the mob down
-- (ht), ask the game where it is (qw), or nothing (off).  Returns a function
-- to run on arrival, or nil.
--
-- 'ht' is campaign-only.  Hunt does not answer for gquest mobs, so a gquest
-- falls back to 'where' -- which is what the area route has always done.
-- Said once per gquest rather than once per target: the substitution is the
-- same every time, and repeating it on every xcp would be noise.
local _ht_on_gq_explained = false
function reset_ht_on_gq_notice() _ht_on_gq_explained = false end

local function xcp_arrival_action(t)
    local action = snd_get_setting("xcp_action_mode", "qw")
    if action == "ht" and current_activity == "cp" then
        return function() do_hunt_trick(1, t.kw) end
    elseif action == "qw" or (action == "ht" and current_activity ~= "cp") then
        -- 'ht' quietly became 'qw' on anything that is not a campaign, and had
        -- since 2021. The substitution is right -- hunt only answers for
        -- campaign targets -- but saying nothing makes a correctly-set mode
        -- look broken, which is exactly the report that led here.
        if action == "ht" and not _ht_on_gq_explained then
            _ht_on_gq_explained = true
            InfoNote("SnD: 'xcp mode ht' uses 'where' on a gquest -- hunt " ..
                     "only answers for campaign targets. The mode itself is " ..
                     "unchanged.")
        end
        return arrival_where
    end
    return nil
end

-- Runs the 'xcp mode' action now, for the next of a mob needed more than once.
function xcp_run_mode_action(keyword)
    local fn = xcp_arrival_action({ kw = keyword })
    if fn then fn() end
end

-- An express target's room is already known, so nothing should auto-hunt or
-- auto-'where' the moment 'xcp' arrives there -- only a manual 'ht'/'qw', or
-- 'nx' cycling to a fallback room once the mob turns out not to be there,
-- should trigger the 'xcp mode' action for an express target.
local function xcp_arrival_action_unless_express(t)
    if is_express_target(t) then return nil end
    return xcp_arrival_action(t)
end

-- Queues the 'xcp mode' action for the arrival an 'nx'/'nx-' step is about to
-- cause, but only when the target being cycled through is express -- that is
-- the "the mob was not in the expected room" moment express itself never
-- auto-fires for. Non-express nx/room-CP arrivals already queue their action
-- from xcp_goto_target, so this only ever adds the express case.
function nx_arrival_xcp_action()
    local idx = current_target and current_target.index
    local t   = idx and main_target_list[idx]
    if t and is_express_target(t) then
        set_xcp_arrival_action(xcp_arrival_action(t))
    end
end

-- ─── GLOBAL QUEST: NEAREST KNOWN ROOM, DEAD MOBS, REPOPS ─────────────────────
-- 'xset gqnearest' sends xcp to the closest room the mob has been recorded in.
-- 'xset gqdead' does that for dead mobs too. A mob 'where' cannot find is
-- flagged 'repop' and asked for once more when its area repops under you.

local _repop = nil        -- the target a repop wait may be started for

-- 'dead' and 'killed' are different things. A DEAD mob is still a target: the
-- list shows it dead (someone else got it, or it has not repopped) but the
-- campaign still wants it. A KILLED one is a target you finished off yourself
-- (player_killed), and is never gone after again.
--
-- 'xcp' is lazy: it only ever goes after targets that are still alive. The
-- one exception is 'xcp <n>' with 'xcp override on', which goes to row n even
-- when it is dead. A killed target is never gone after again, override or not.
-- ('xset gqdead' is the same switch.)
function xcp_override_on()
    local v = snd_get_setting("xcp_override", "")
    if v == "on" or v == "off" then return v == "on" end
    return snd_get_setting("gq_dead", "off") == "on"
end

local function gq_dead_on()
    return xcp_override_on()
end

-- A dead target that 'xcp <n>' may go to: dead, not killed, override on.
function xcp_hunts_dead(e)
    return e.is_dead == "yes" and not e.player_killed and xcp_override_on()
end

local function gq_hunts_dead(e)
    return current_activity == "gq" and xcp_hunts_dead(e)
end

-- Rooms in the target's area where its mob has been seen or killed, nearest
-- first. A target that names a room only matches rooms of that name.
function gq_found_rooms(t)
    local out = {}
    if not t.arid or t.arid == "-1" or not t.mob or not mapper_db_file then return out end

    local weight, ids = {}, {}
    local where = " WHERE mob=" .. fixsql(t.mob:lower()) .. " AND zone=" .. fixsql(t.arid)
    local db = db_open()
    local ok, err = pcall(function()
        for row in db:nrows(
            "SELECT roomid, SUM(n) AS n FROM (" ..
            "SELECT roomid, seen_count AS n FROM mob_sightings" .. where ..
            " UNION ALL SELECT roomid, kill_count AS n FROM mob_kills" .. where ..
            ") GROUP BY roomid"
        ) do
            local rid = tonumber(row.roomid)
            if rid and rid > 0 then
                weight[rid] = tonumber(row.n) or 0
                ids[#ids + 1] = rid
            end
        end
    end)
    db_close(db)
    if not ok then DebugNote("SnD: gq_found_rooms: ", tostring(err)) end
    if #ids == 0 then return out end

    local mapdb = sqlite3.open(mapper_db_file)
    pcall(function()
        for row in mapdb:nrows(
            "SELECT uid, name FROM rooms WHERE area=" .. fixsql(t.arid) ..
            " AND CAST(uid AS INTEGER) IN (" .. table.concat(ids, ",") .. ")"
        ) do
            local rid = tonumber(row.uid)
            if rid and (not t.roomName or t.roomName == "" or row.name == t.roomName) then
                out[#out + 1] = { rmid = rid, name = row.name }
            end
        end
    end)
    mapdb:close()

    local wanted = {}
    for _, r in ipairs(out) do wanted[#wanted + 1] = r.rmid end
    local dist = (type(pathing_distances) == "function" and #wanted > 0)
        and pathing_distances(gmcp("room.info.num"), wanted) or {}
    for _, r in ipairs(out) do
        r.dist, r.weight = dist[tostring(r.rmid)] or math.huge, weight[r.rmid]
    end
    table.sort(out, function(a, b)
        if a.dist ~= b.dist then return a.dist < b.dist end
        if weight[a.rmid] ~= weight[b.rmid] then return weight[a.rmid] > weight[b.rmid] end
        return a.rmid < b.rmid
    end)
    return out
end

local function goto_found_room(t, rooms, arrival, lead)
    local rid = rooms[1].rmid
    gotoList = { [0] = t.arid }
    for i, r in ipairs(rooms) do gotoList[i] = r.rmid end
    gotoArea, gotoIndex, next_room = t.arid, 1, tostring(rid)
    _room_list_for = t.mob
    if rooms_popup_list then rooms_popup_list(t.mob, rooms) end

    InfoNote(string.format("SnD: %s room '%s' has been in is %s (%d). %s",
        lead or "closest", t.mob, tostring(rooms[1].name), rid,
        #rooms > 1 and ("'nx' tries the other " .. (#rooms - 1) .. ".") or ""))

    -- Nothing "arrives" when you are already there.
    if tostring(gmcp("room.info.num")) == tostring(rid) then
        if arrival then arrival() end
        return
    end

    set_xcp_arrival_action(arrival)
    set_going_to_room(rid)
    local link_near = find_room_link_near(rid)
    if link_near then
        _go_link_near_roomid = link_near
        _go_link_far_roomid  = rid
        _go_link_far_arid    = t.arid
        goto_room_id(tostring(link_near), t.arid, nil, true)
        execute_in_room(link_near, go_link_arrived_at_near_side)
    else
        goto_room_id(tostring(rid), t.arid)
    end
end

-- Run to area arid and do fn there. The wait is queued after the walk, which
-- cancels whatever was queued before it; already there, fn runs first.
local function run_to_area(arid, fn)
    local there = gmcp("room.info.zone") == arid
    if fn and there then execute_in_area(arid, fn) end
    xrun_to(arid, true)
    if fn and not there then execute_in_area(arid, fn) end
end

-- Handles an xcp the gq options apply to. False leaves it to the usual routes.
local function gq_goto_target(t, arrival)
    if current_activity ~= "gq" or is_express_target(t) then return false end
    local dead = t.is_dead == "yes"
    local hunt_dead = gq_dead_on()
    if hunt_dead and not t.player_killed then
        _repop = { name = t.mob, arid = t.arid, tries = 0 }
    end
    if dead and not gq_hunts_dead(t) then return false end
    if not dead and snd_get_setting("gq_nearest", "off") ~= "on" then return false end

    -- A dead mob is waited for with 'where', whatever 'xcp mode' says.
    if dead then arrival = arrival_where end

    local rooms = gq_found_rooms(t)
    if #rooms > 0 then
        goto_found_room(t, rooms, arrival)
        return true
    end
    if not dead or not t.arid or t.arid == "-1" then return false end

    InfoNote("SnD: '", t.mob, "' has no recorded room -- going to ", t.arid, " to look.")
    gotoList = { [0] = t.arid }
    if rooms_popup_list then rooms_popup_list(t.mob) end
    local there = gmcp("room.info.zone") == t.arid
    if not there then xrun_to(t.arid, true) end
    execute_in_area(t.arid, arrival)
    return true
end

local function repop_target_current()
    return _repop and current_target and current_target.activity == "gq"
        and current_target.name == _repop.name
end

-- 'where' did not find the target. Returns true when it is now waited for, and
-- how many times it had already been asked again.
function gq_repop_wait_start()
    if not gq_dead_on() or not repop_target_current() then return false end
    -- A miss from outside the area says nothing about the mob.
    if gmcp("room.info.zone") ~= _repop.arid then return false end
    _repop.waiting, _repop.due = true, false
    if type(gq_flag_repop) == "function" then gq_flag_repop(_repop.name, _repop.arid) end
    InfoNote("SnD: '", _repop.name, "' is not here, flagged repop. Stay in the area and ",
             "'where' is asked again when it repops.")
    return true, _repop.tries
end

local function ask_after_repop()
    -- Repops land just after the message.
    DoAfterSpecial(1.0, "gq_repop_wait_run()", sendto.script)
end

-- Called when the game says an area has repopped.
function gq_repop_wait_zone(zone)
    if _repop and _repop.waiting and zone == _repop.arid
    and gmcp("room.info.zone") == _repop.arid then
        _repop.due = true
        ask_after_repop()
    end
end

-- Called on each game tick: tries again an ask the repop found you too busy for.
-- Out of the area there is nothing to wait for; the tick revives the mob.
function gq_repop_wait_tick()
    if not (_repop and _repop.waiting) then return end
    if gmcp("room.info.zone") ~= _repop.arid then
        _repop.waiting, _repop.due = false, false
    elseif _repop.due then
        ask_after_repop()
    end
end

function gq_repop_wait_run()
    if not (_repop and _repop.waiting and _repop.due) then return end
    if not repop_target_current() then _repop = nil return end
    -- Not while fighting or walking: the next tick tries again.
    if current_character_state ~= "3" or gmcp("room.info.zone") ~= _repop.arid then return end
    _repop.tries, _repop.waiting, _repop.due = _repop.tries + 1, false, false
    qw_exact()
end

function gq_repop_waiting_for(name)
    return _repop ~= nil and _repop.waiting == true and _repop.name == name
end

-- 'where' found the target: nothing left to wait for.
function gq_repop_found()
    if repop_target_current() then _repop.tries, _repop.waiting, _repop.due = 0, false, false end
end

function gq_repop_cancel()
    _repop, _room_list_for = nil, nil
end

-- True while 'nx' is walking the found rooms of the current target, so a missed
-- 'where' must not replace that list with its suggestions.
function gq_keeps_room_list()
    return _room_list_for ~= nil and current_target ~= nil
        and current_target.activity == "gq" and current_target.name == _room_list_for
end

local function toggle_setting(key, wildcards, label)
    local state = Trim(tostring(wildcards and wildcards.state or "")):lower()
    if state == "" then
        state = snd_get_setting(key, "off") == "on" and "off" or "on"
    end
    if state ~= "on" and state ~= "off" then
        UsageNote("SnD: ", label, " takes on or off.")
        return false
    end
    snd_set_setting(key, state, false)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    return state
end

-- 'xset qwnotes': after a qw, the notes of the rooms it lists, in full. The
-- table only has room for a few characters of each.
function print_full_room_notes(results, from_qw)
    if not from_qw or snd_get_setting("qw_notes", "off") ~= "on" then return end
    for _, v in ipairs(results) do
        if v.notes then
            InfoNote("SnD: note for room ", tostring(v.rmid), ": ", (strip_colours(v.notes)))
        end
    end
end

function xset_qw_notes(name, line, wildcards)
    local state = Trim(tostring(wildcards and wildcards.state or "")):lower()
    if state == "" then state = snd_get_setting("qw_notes", "off") == "on" and "off" or "on" end
    snd_set_setting("qw_notes", state, true)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote("SnD: room notes after qw are ", state:upper(), ".")
end

function xset_kill_check(name, line, wildcards)
    local state = Trim(tostring(wildcards and wildcards.state or "")):lower()
    if state == "" then state = snd_get_setting("kill_check", "on") == "on" and "off" or "on" end
    if state ~= "on" and state ~= "off" then
        UsageNote("SnD: xset killcheck takes on or off.")
        return
    end
    snd_set_setting("kill_check", state, false)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote(state == "on"
        and "SnD: killcheck ON -- 'campaign check' / 'gquest check' runs after every kill."
        or  "SnD: killcheck OFF -- no check after a kill. Type 'cp check' / 'gq check' (or click ref) when you want one.")
end

function xset_gq_nearest(name, line, wildcards)
    local state = toggle_setting("gq_nearest", wildcards, "xset gqnearest")
    if not state then return end
    InfoNote(state == "on"
        and "SnD: gqnearest ON -- on a global quest, xcp runs to the closest room the mob has been recorded in (express mobs as before)."
        or  "SnD: gqnearest OFF -- xcp picks rooms as usual.")
end

-- 'xcp override [on|off]'.
function xcp_override_command(name, line, wildcards)
    local state = Trim(tostring(wildcards and wildcards.state or "")):lower()
    if state == "" then
        InfoNote("SnD: xcp override is ", xcp_override_on() and "ON" or "OFF", ".")
        return
    end
    if state == "1" then state = "on" elseif state == "0" then state = "off" end
    if state ~= "on" and state ~= "off" then
        UsageNote("SnD: 'xcp override' takes on or off.")
        return
    end
    snd_set_setting("xcp_override", state, false)
    snd_set_setting("gq_dead", state, false)
    if state == "off" then _repop = nil end
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote(state == "on"
        and "SnD: xcp override ON -- 'xcp <n>' goes to row n even when it is dead (never one you killed)."
        or  "SnD: xcp override OFF -- 'xcp <n>' on a dead row goes to the first live target after it.")
end

function xset_gq_dead(name, line, wildcards)
    -- The switch is xcp_override (the settings window writes only that), so a
    -- bare 'xset gqdead' flips from its state, not from the old key's.
    local given = Trim(tostring(wildcards and wildcards.state or "")):lower()
    local w = { state = given == "" and (xcp_override_on() and "off" or "on") or given }
    local state = toggle_setting("gq_dead", w, "xset gqdead")
    if not state then return end
    snd_set_setting("xcp_override", state, false)
    if state == "off" then _repop = nil end
    InfoNote(state == "on"
        and "SnD: gqdead ON (xcp override) -- 'xcp <n>' goes to dead mobs too. One 'where'; if missed, again when the area repops."
        or  "SnD: gqdead OFF (xcp override) -- 'xcp <n>' on a dead mob goes to the next live one.")
end

-- Navigate to target at index in main_target_list.
function xcp_goto_target(index)
    mark_back()
    local t = main_target_list[index]
    if not t then
        InfoNote("SnD: xcp: no target at index " .. tostring(index))
        return
    end

    -- Reported by Spoke: xcp already retargets to the next CP/GQ mob on its
    -- own after a kill, but the miniwindow tab did not follow -- it stayed
    -- wherever it was (often 'quest', if a quest event had switched it away
    -- in the meantime). Every xcp navigation, however it got here below, is
    -- unambiguously "working the CP or GQ list", so the tab should say so.
    if type(xg_set_active_tab) == "function"
    and (current_activity == "cp" or current_activity == "gq") then
        xg_set_active_tab(current_activity)
    end

    -- The list is about to be replaced: walking it now can lead back to the
    -- mob just killed, and the number may mean another mob a second later.
    if xcp_refresh_pending() then
        xcp_queue({ index = index, row = t })
        return
    end

    if type(doorkeys_warn) == "function" and is_character_ready() then
        pcall(doorkeys_warn, t.arid)
    end

    -- Restore saved nav state if the player is returning to the same target
    -- after a detour (e.g. fetching a key mob via ms/xwhere).
    if _saved_nav and _saved_nav.target_id == index then
        local sn = _saved_nav
        local saved_t = main_target_list[index]
        -- Verify the target is still the same mob and still alive.
        if saved_t
        and saved_t.is_dead == "no"
        and (saved_t.mob or "") == sn.mob_key then
            _saved_nav = nil
            set_target_from_main_target_list(index)
            if not is_character_ready() then
                InfoNote(string.format(
                    "\nYou can't go there while you're %s!\n",
                    character_state_string()
                ))
                return
            end
            gotoList  = sn.gotoList
            gotoIndex = sn.gotoIndex
            next_room = sn.next_room
            gotoArea  = sn.gotoArea
            local dest = gotoList[gotoIndex]
            if dest and tonumber(dest) then
                ColourNote("#00FF00", "", string.format(
                    "SnD: Resumed [%s] — room %d of %d.",
                    sn.mob_key, gotoIndex, #gotoList
                ))
                set_xcp_arrival_action(xcp_arrival_action_unless_express(t))
                set_going_to_room(tonumber(dest))
                goto_room_id(tostring(dest), t.arid)
            elseif dest then
                ColourNote("#00FF00", "", string.format(
                    "SnD: Resumed [%s] — routing to area %s.",
                    sn.mob_key, tostring(dest)
                ))
                local fn = xcp_arrival_action_unless_express(t)
                run_to_area(tostring(dest), fn)
            end
            if type(xg_draw_window) == "function" then xg_draw_window() end
            if type(rooms_popup_refresh) == "function" then rooms_popup_refresh() end
            return
        else
            -- Stale save (mob dead or CP changed) — discard it.
            _saved_nav = nil
        end
    elseif _saved_nav and _saved_nav.target_id ~= index then
        -- Player explicitly navigated to a different target — discard the save.
        _saved_nav = nil
    end

    gotoArea  = -1
    gotoIndex = 1
    next_room = -1
    gotoList  = {}
    if type(rooms_popup_refresh) == "function" then rooms_popup_refresh() end

    local same_target = type(target_matches_current_target) == "function"
        and target_matches_current_target(t, index)
    set_target_from_main_target_list(index)

    -- A refused command leaves the walk under way alone; only an arrival
    -- action meant for a different target is dropped.
    if not is_character_ready() then
        if not same_target then set_xcp_arrival_action(nil) end
        InfoNote(string.format("\nYou can't go there while you're %s!\n", character_state_string()))
        return
    end
    cancel_navigation_waits()

    local express = is_express_target(t)
    local arrival = xcp_arrival_action_unless_express(t)

    -- Nothing is queued yet for this navigation, and a previous one may have
    -- been abandoned part-way.
    set_xcp_arrival_action(nil)
    _repop, _room_list_for = nil, nil
    if gq_goto_target(t, arrival) then return end

    -- Which route this target takes decides almost everything that follows,
    -- and none of it was recoverable from a report afterwards.  One line, so
    -- that "it went somewhere else" can be read rather than reconstructed.
    DebugNote(string.format(
        "SnD: xcp #%s '%s': link=%s arid=%s roomid=%s room='%s'%s%s, mode=%s",
        tostring(index), tostring(t.mob), tostring(t.link_type),
        tostring(t.arid), tostring(t.roomid), tostring(t.roomName or ""),
        express and ", express" or "",
        t.pinned_room and ", pinned" or "",
        snd_get_setting("xcp_action_mode", "qw")))

    if express then
        -- Express: go directly to the highest-kill room. When that room is
        -- inside a maze with a marked start, goto_room_id runs to the start
        -- (maze_takeover). The area fallback is only for a target with no
        -- recorded room.
        -- A maze room does not have to mean the marked start: 'xset rlink'
        -- exists precisely for a room the mapper cannot reach directly but
        -- CAN reach via a known entrance -- go_to_current_target ('go') has
        -- honored a configured link this way for a while; xcp_goto_target
        -- never did, so 'xcp' fell back to the area entrance even when the
        -- player had already solved the maze with cexits and a link, and
        -- 'go'/'qw' could already get there. Reported by a player with
        -- exactly that setup on coral's entrance maze.
        --
        -- The rlink check itself used to be gated behind is_maze_room(),
        -- which meant a genuinely configured link for a room that is
        -- unreachable for some OTHER reason (a locked door, a portal-only
        -- room) was still ignored. A configured link is a deliberate,
        -- opt-in answer from the player, so it is checked first and
        -- unconditionally now -- go's own check never had this
        -- restriction either.
        local use_area_fallback = false
        local link_near = nil
        if not t.roomid or tonumber(t.roomid) == nil or tonumber(t.roomid) == 0 then
            use_area_fallback = true
        else
            link_near = find_room_link_near(t.roomid)
        end

        if link_near then
            -- Same two-hop pattern as go_to_current_target: mapper to the
            -- link's near side, then attempt the far (actual target) room --
            -- which succeeds when cexits give the mapper a real path through
            -- what would otherwise be an untrustworthy maze.
            set_xcp_arrival_action(arrival)
            _go_link_near_roomid = link_near
            _go_link_far_roomid  = t.roomid
            _go_link_far_arid    = t.arid
            set_going_to_room(t.roomid)
            InfoNote(string.format(
                "SnD: Express target room %d is behind a link — navigating to entrance %d first.",
                tonumber(t.roomid), link_near))
            goto_room_id(tostring(link_near), t.arid, nil, true)
            execute_in_room(link_near, go_link_arrived_at_near_side)
        elseif use_area_fallback then
            InfoNote("SnD: Express target has no recorded room — routing to the area.")
            gotoList[0] = t.arid
            run_to_area(t.arid, arrival)
            DebugNote("SnD: xcp express target → area " .. tostring(t.arid))
        else
            -- Navigate immediately to the express (highest-kill) room.
            -- The express room is a guess from history: the mob was killed
            -- there before, not necessarily today.  So queue the 'xcp mode'
            -- action for arrival -- without it, landing in the wrong room
            -- ends the attempt with nothing looking for the mob.
            set_xcp_arrival_action(arrival)
            set_going_to_room(t.roomid)
            -- Said out loud, not just to the debug log. An express target
            -- walks straight to one room instead of the area entrance, which
            -- looks like ordinary routing gone wrong unless you are told --
            -- and it is the first thing to know when reporting one.
            if t.activity_pinned then
                InfoNote("SnD: Going straight to room ", tostring(t.roomid),
                         ", the room you marked with 'xset mob ", t.activity_pinned, "'. ",
                         "'nx' cycles the other rooms of that name.")
            elseif t.level_pinned then
                InfoNote("SnD: Going straight to room ", tostring(t.roomid),
                         ", the room you set for this level ('xset mob levelroom'). ",
                         "'nx' cycles the other rooms of that name.")
            else
                InfoNote("SnD: Express target — going straight to room ",
                         tostring(t.roomid), ", where you have killed it before. ",
                         "'nx' cycles the other rooms of that name.")
            end
            goto_room_id(tostring(t.roomid), t.arid)

            -- Also find and display all similarly-named rooms so the player
            -- can use nx to cycle through them if the mob isn't in the express
            -- room on this run.  The express room is the most likely spot; the
            -- list gives fallbacks.
            --
            -- For room-type targets, t.roomName is set directly.
            -- For area-type express targets, look up the name from the mapper DB.
            local express_room_name = (t.roomName and t.roomName ~= "")
                and t.roomName or nil
            if not express_room_name and mapper_db_file then
                pcall(function()
                    local mapdb = sqlite3.open(mapper_db_file)
                    for row in mapdb:nrows(
                        "SELECT name FROM rooms WHERE uid=" ..
                        tostring(t.roomid) .. " LIMIT 1"
                    ) do
                        express_room_name = row.name
                    end
                    mapdb:close()
                end)
            end

            if express_room_name and express_room_name ~= "" then
                -- search_rooms_exact populates gotoList with all matching rooms
                -- and prints the list.  Restore next_room afterward because
                -- search_rooms_results resets it to -1.
                search_rooms_exact(express_room_name, t.arid, t.mob, true)
                next_room = tostring(t.roomid)
            else
                -- Fallback if room name is unavailable.
                gotoList    = { [0] = t.arid, [1] = t.roomid }
                next_room   = t.roomid
                if rooms_popup_list then rooms_popup_list(t.mob) end
            end
        end

    elseif t.link_type == "area" then
        -- Area CP: go to area, then hunt/qw on arrival.  There is no room to
        -- arrive at, so this one waits on the zone instead.
        -- The database may still know a room: the one it was met in most, among
        -- those there is a way to.
        local rooms = gq_found_rooms(t)
        if #rooms > 0 then
            -- 'dist' is the plain mapper path; a linked one is a path too.
            local far = {}
            for _, r in ipairs(rooms) do
                if r.dist == math.huge then far[#far + 1] = r.rmid end
            end
            if #far > 0 and type(pathing_linked_distances) == "function" then
                local d = pathing_linked_distances(gmcp("room.info.num"), far)
                for _, r in ipairs(rooms) do
                    if d[tostring(r.rmid)] then r.dist = d[tostring(r.rmid)] end
                end
            end
            table.sort(rooms, function(a, b)
                local ar, br = a.dist ~= math.huge, b.dist ~= math.huge
                if ar ~= br then return ar end
                if (a.weight or 0) ~= (b.weight or 0) then return (a.weight or 0) > (b.weight or 0) end
                return a.rmid < b.rmid
            end)
            goto_found_room(t, rooms, arrival, "most likely")
            return
        end
        no_room_for_area_target(t)
        if arrival then execute_in_area(t.arid, arrival) end

    else
        -- Room CP: find all matching rooms, display list, and navigate to the
        -- best one.  The room the campaign named is where the mob was, not
        -- where it necessarily is, so the 'xcp mode' action is queued here too.
        search_rooms_exact(t.roomName, t.arid, t.mob, true)

        -- A pinned room (set by 'xset mob express') is a deliberate answer to
        -- which of the same-named rooms this mob is in, so it outranks the
        -- sighting ranking.  Otherwise gotoList[1] is the best room after
        -- search_rooms_results has sorted by sightings.
        local rid = nil
        if t.pinned_room and tonumber(t.roomid) then
            rid = tostring(t.roomid)
        elseif gotoList[1] then
            rid = tostring(gotoList[1])
        end

        -- Already in Outer Space: start from here, not from the zone's entrance.
        local here = tostring(gmcp("room.info.num"))
        if already_in_target_space(t.arid, t.roomName)
        and not (t.pinned_room and rid and rid ~= here) then
            next_room = here
            InfoNote("SnD: You are already in Outer Space (sohtwo); searching from here instead of the zone start.")
            if arrival then arrival() end
            return
        end

        if rid then
            -- A room-CP target can have a configured 'xset rlink' too, the
            -- same way an express target can (see above) -- go_to_current_target
            -- ('go') already honors one unconditionally for a CP/GQ room;
            -- this branch never checked at all, so 'xcp' walked straight to
            -- the named room even when the mapper could not actually path
            -- there directly and a link had been solved for it.
            local link_near = find_room_link_near(tonumber(rid))
            if link_near then
                set_xcp_arrival_action(arrival)
                _go_link_near_roomid = link_near
                _go_link_far_roomid  = tonumber(rid)
                _go_link_far_arid    = t.arid
                set_going_to_room(tonumber(rid))
                InfoNote(string.format(
                    "SnD: Target room %s is behind a link — navigating to entrance %d first.",
                    rid, link_near))
                goto_room_id(tostring(link_near), t.arid, nil, true)
                execute_in_room(link_near, go_link_arrived_at_near_side)
            else
                set_xcp_arrival_action(arrival)
                set_going_to_room(tonumber(rid))
                goto_room_id(rid, t.arid)
            end
            next_room = rid
        else
            no_path_to_mob(t)
            if arrival then execute_in_area(t.arid, arrival) end
        end
    end
end

-- xcp with no argument: go to first alive, known-location target.
function xcp_noarg()
    if xcp_refresh_pending() then
        xcp_queue({ next = true })
        return
    end

    if snd_get_setting("xcp_targets_quest_onoff", "off") == "on" and has_active_quest() then
        target_quest_mob(true)
        if type(xg_draw_window) == "function" then xg_draw_window() end
        return
    end

    -- On both a campaign and a gquest: act on whichever the player is
    -- actually looking at, not whichever was checked last (targets.lua).
    if type(reconcile_activity_with_focused_tab) == "function" then
        reconcile_activity_with_focused_tab()
    end

    if current_activity == "none" then
        -- "not on a CP or GQ" is true but unhelpful when the player IS on a
        -- quest: quest targeting is opt-in, and nothing said so. Point at the
        -- switch rather than leaving them to guess why nothing works.
        if type(has_active_quest) == "function" and has_active_quest() then
            InfoNote("\nSnD: 'xcp' only handles quest targets when quest " ..
                     "targeting is on. Use 'xcp q' to enable it, or 'xqt' to " ..
                     "target the quest mob directly.\n")
        else
            InfoNote("\nSnD: 'xcp' aborted — not on a CP or GQ.\n")
        end
        return
    end
    if #main_target_list == 0 then
        InfoNote("\nSnD: 'xcp' aborted — target list is empty.\n")
        return
    end

    for i, mob in ipairs(main_target_list) do
        if mob.is_dead == "no" and not mob.player_killed
        and (mob.link_type == "area" or mob.link_type == "room") then
            if i > 1 and feedback_on() then
                local d, k, u = 0, 0, 0
                for j = 1, i - 1 do
                    local e = main_target_list[j]
                    if e.player_killed then k = k + 1
                    elseif e.is_dead == "yes" then d = d + 1
                    else u = u + 1 end
                end
                local parts = {}
                if d > 0 then parts[#parts + 1] = d .. " dead" end
                if k > 0 then parts[#parts + 1] = k .. " killed" end
                if u > 0 then parts[#parts + 1] = u .. " with no known location" end
                InfoNote("SnD: xcp skipped " .. table.concat(parts, ", ") ..
                         " -- going to '" .. tostring(mob.mob) .. "' (row " .. i .. ").")
            end
            xcp_goto_target(i)
            if type(xg_draw_window) == "function" then xg_draw_window() end
            return
        end
    end
    InfoNote("\nSnD: 'xcp' aborted — no reachable targets (all dead or location unknown).\n")
end

-- 'xset feedback': the short notes that say why S&D did something other than
-- what was typed (which targets xcp skipped). On by default. Failures and
-- anything that needs an answer are always said.
function feedback_on()
    return snd_get_setting("feedback", "on") == "on"
end

function xset_feedback(name, line, wildcards)
    local state = toggle_with_default("feedback", "on", wildcards, "xset feedback")
    if not state then return end
    InfoNote(state == "on"
        and "SnD: feedback ON -- S&D says when xcp skips a target and why."
        or  "SnD: feedback OFF -- those notes are not shown. Failures still are.")
end

-- 'xcp <n>' on the list. A live row is gone to. A dead row is too when
-- 'xcp override' is on; otherwise, and for a row you killed yourself, it is the
-- first live row after it that is gone to.
function xcp_go_index(index)
    local row = main_target_list[index]
    if not row then return end
    -- The list is about to be replaced: what is dead or killed on it now says
    -- nothing about the new one, so the request waits for it.
    if xcp_refresh_pending() then
        xcp_queue({ index = index, row = row })
        return
    end
    local killed = row.player_killed
    DebugNote(string.format("SnD: xcp %d '%s': dead=%s killed=%s override=%s",
        index, tostring(row.mob), tostring(row.is_dead), tostring(killed == true),
        xcp_override_on() and "on" or "off"))
    if not killed and (row.is_dead ~= "yes" or xcp_hunts_dead(row)) then
        if row.link_type == "unknown" then
            -- 'go' and 'nx' must not carry on with the last mob's rooms.
            xcp_clear_target(true)
            no_path_to_mob(row)
        else
            xcp_goto_target(index)
            if type(xg_draw_window) == "function" then xg_draw_window() end
        end
        return
    end
    for j = index + 1, #main_target_list do
        local e = main_target_list[j]
        -- The same rows bare 'xcp' would pick: alive, killed by no one, and
        -- somewhere S&D can go.
        if e.is_dead == "no" and not e.player_killed
        and (e.link_type == "area" or e.link_type == "room") then
            if feedback_on() then
                InfoNote("\nSnD: '" .. tostring(row.mob) .. "' is " ..
                         (killed and "already killed" or "dead") ..
                         " -- going to '" .. tostring(e.mob) .. "' instead.\n")
            end
            xcp_goto_target(j)
            if type(xg_draw_window) == "function" then xg_draw_window() end
            return
        end
    end
    InfoNote("\nSnD: '" .. tostring(row.mob) .. "' is " ..
             (killed and "already killed" or "dead") ..
             " and no reachable live target follows it.\n")
end

-- xcp <index> alias handler.
function xcp_arg(name, line, wildcards)
    local index = tonumber(wildcards.index)

    -- Clearing works whatever the target came from: a quest, qw or ht too.
    if index == 0 then
        xcp_clear_target(true)
        InfoNote("\nSnD: Target cleared.\n")
        return
    end

    -- On both a campaign and a gquest: act on whichever the player is
    -- actually looking at, not whichever was checked last (targets.lua).
    -- Row clicks route through this alias too (snd_row_click, window.lua),
    -- so this also covers clicking a row on the tab that current_activity
    -- doesn't currently agree with.
    if type(reconcile_activity_with_focused_tab) == "function" then
        reconcile_activity_with_focused_tab()
    end

    if current_activity == "none" then
        if type(has_active_quest) == "function" and has_active_quest() then
            InfoNote("\nSnD: 'xcp' only handles quest targets when quest " ..
                     "targeting is on. Use 'xcp q' to enable it, or 'xqt' to " ..
                     "target the quest mob directly.\n")
        else
            InfoNote("\nSnD: 'xcp' aborted — not on a CP or GQ.\n")
        end
    elseif #main_target_list == 0 then
        InfoNote("\nSnD: 'xcp' aborted — target list is empty.\n")
    elseif not index or index < 0 or index > #main_target_list then
        InfoNote("\nSnD: 'xcp' aborted — index " .. tostring(index) .. " out of range.\n")
    else
        xcp_go_index(index)
    end
end

function xcp_clear_target(redraw)
    if type(maze_stop) == "function" then maze_stop(true) end
    cancel_navigation_waits()
    if type(clear_target) == "function" then clear_target() end
    _saved_nav = nil
    gq_repop_cancel()
    -- There is no target left to hunt for, so a queued arrival action would
    -- fire against a stale one the next time any navigation finishes.
    set_xcp_arrival_action(nil)
    gotoArea  = -1
    gotoIndex = 0
    gotoList  = {}
    if redraw and type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Retry handler called after cp/gq check completes.
-- ─── XCP DURING A REFRESH ────────────────────────────────────────────────────
-- A kill is followed by a check that rebuilds the list. An xcp typed in between
-- is held and run on the new list. It expires, so a check whose reply never
-- comes cannot swallow every later xcp.
local REFRESH_WAIT_SECS = 5
local _refresh_since, _refresh_for, _queued = nil, nil, nil

-- activity: only this one's refresh is cleared; nil clears whatever is held.
function xcp_refresh_done(activity)
    if activity and _refresh_for and activity ~= _refresh_for then return end
    _refresh_since, _refresh_for, _queued = nil, nil, nil
end

function xcp_refresh_pending()
    if _refresh_since and os.time() - _refresh_since >= REFRESH_WAIT_SECS then
        xcp_refresh_done()
    end
    return _refresh_since ~= nil
end

function xcp_mark_refresh_pending(activity)
    -- A kill on the other activity leaves the list xcp reads as it is.
    if current_activity and current_activity ~= "none"
    and current_activity ~= activity then return end
    xcp_refresh_pending()          -- drops an expired request
    _refresh_since, _refresh_for = os.time(), activity
end

function xcp_queue(request)
    _queued = request
    InfoNote("SnD: updating the list -- 'xcp' will go when it arrives.")
end

-- Called after a check has rebuilt the list.
function xcp_retry(activity)
    if not xcp_refresh_pending() then return end      -- includes expired
    if activity and _refresh_for and activity ~= _refresh_for then return end
    local request = _queued
    xcp_refresh_done()
    if not request then return end
    if request.next then
        xcp_noarg()
        return
    end
    -- 1 means "the next one" on the new list. Any other number meant a mob.
    if request.index == 1 and main_target_list[1] then
        xcp_go_index(1)
        return
    end
    local was = request.row
    for i, e in ipairs(main_target_list) do
        if was and e.mob == was.mob and e.arid == was.arid
        and e.roomName == was.roomName then
            xcp_go_index(i)
            return
        end
    end
    InfoNote("SnD: '", tostring(was and was.mob), "' is no longer on the list.")
end

-- ─── EXECUTE-IN-AREA ─────────────────────────────────────────────────────────

-- Run func() once we arrive in area arid.
-- If already there, runs immediately; otherwise enables the EIA timer.
function execute_in_area(arid, func)
    local fn = callback_or_nil(func, "execute_in_area") or function() end
    if gmcp("room.info.zone") == arid then
        -- Reset first: fn may queue the next wait.
        EnableTimer("execute_in_area_timer", false)
        reset_area_wait()
        fn()
        return
    end
    -- Still on the way into Vidblain: vidblain_nav_tick starts this wait.
    if vidblain_nav_tbl.rmid ~= "" then
        vidblain_nav_tbl.wait = { arid = arid, f = fn }
        return
    end
    execute_in_area_tbl = {
        i=0, j=0, k=0, arid=arid, f=fn,
        stat=current_character_state
    }
    EnableTimer("execute_in_area_timer", true)
end

-- Called every 0.1s by execute_in_area_timer.
function execute_in_area_tick()
    local eiat   = execute_in_area_tbl
    local cur_zone = gmcp("room.info.zone")
    local ch_state = current_character_state

    if not cur_zone or not ch_state then return end

    -- Walking a maze by hand takes as long as it takes.
    if type(maze_trip_active) == "function" and maze_trip_active() then eiat.i = 0 end
    if _by_hand then eiat.i = 0 end

    if cur_zone ~= eiat.arid then
        eiat.i = eiat.i + 1
        if eiat.i > TRAVEL_TICK_LIMIT then
            EnableTimer("execute_in_area_timer", false)
            xcp_clear_target(true)
            InfoNote("SnD: execute-in-area timed out.")
            reset_area_wait()
        end
    else
        if ch_state == "3" and eiat.stat == "3" then
            eiat.k = 0
            eiat.j = eiat.j + 1
            if eiat.j > 3 then
                EnableTimer("execute_in_area_timer", false)
                reset_area_wait()
                eiat.f()
            end
        else
            -- Arrived, but the character never settled. Bounded so the queued
            -- action cannot stay pending forever with no feedback.
            eiat.k = (eiat.k or 0) + 1
            if eiat.k > SETTLE_TICK_LIMIT then
                EnableTimer("execute_in_area_timer", false)
                xcp_clear_target(true)
                InfoNote("SnD: execute-in-area gave up — still " ..
                         character_state_string() .. " after arriving.")
                reset_area_wait()
                return
            end
            eiat.stat = ch_state
            eiat.j    = 0
            if ch_state == "8" then
                EnableTimer("execute_in_area_timer", false)
                DoAfterSpecial(1.5, [[ EnableTimer("execute_in_area_timer", true) ]], 12)
            end
        end
    end
end

-- ─── EXECUTE-IN-ROOM ─────────────────────────────────────────────────────────

function execute_in_room(rmid, func)
    local fn = callback_or_nil(func, "execute_in_room") or function() end
    if gmcp("room.info.num") == tostring(rmid) then
        EnableTimer("execute_in_room_timer", false)
        reset_room_wait()
        fn()
        return
    end
    execute_in_room_tbl = {
        i=0, j=0, k=0, rmid=tostring(rmid), f=fn,
        stat=current_character_state
    }
    EnableTimer("execute_in_room_timer", true)
end

function execute_in_room_tick()
    local eirt   = execute_in_room_tbl
    local cur_rm = gmcp("room.info.num")
    local ch_state = current_character_state

    if not cur_rm or not ch_state then return end

    -- Walking a maze by hand takes as long as it takes.
    if type(maze_trip_active) == "function" and maze_trip_active() then eirt.i = 0 end
    if _by_hand then eirt.i = 0 end

    if cur_rm ~= eirt.rmid then
        eirt.i = eirt.i + 1
        if eirt.i > TRAVEL_TICK_LIMIT then
            EnableTimer("execute_in_room_timer", false)
            xcp_clear_target(true)
            InfoNote("SnD: execute-in-room timed out.")
            reset_room_wait()
        end
    else
        if ch_state == "3" and eirt.stat == "3" then
            eirt.k = 0
            eirt.j = eirt.j + 1
            if eirt.j > 3 then
                EnableTimer("execute_in_room_timer", false)
                reset_room_wait()
                eirt.f()
            end
        else
            eirt.k = (eirt.k or 0) + 1
            if eirt.k > SETTLE_TICK_LIMIT then
                EnableTimer("execute_in_room_timer", false)
                xcp_clear_target(true)
                InfoNote("SnD: execute-in-room gave up — still " ..
                         character_state_string() .. " after arriving.")
                reset_room_wait()
                return
            end
            eirt.stat = ch_state
            eirt.j    = 0
            if ch_state == "8" then
                EnableTimer("execute_in_room_timer", false)
                DoAfterSpecial(1.5, [[ EnableTimer("execute_in_room_timer", true) ]], 12)
            end
        end
    end
end

-- ─── VIDBLAIN NAVIGATION ─────────────────────────────────────────────────────

function vidblain_nav(rmid, arid, no_maze_start)
    if type(alink_drop_capture) == "function" then alink_drop_capture() end
    vidblain_nav_tbl = {i=0, j=0, k=0, rmid=rmid, arid=arid, stat=current_character_state,
                        no_maze_start=no_maze_start}
    EnableTimer("execute_in_area_timer",  false)
    EnableTimer("vidblain_nav_timer",     true)
    Execute("mapper goto 11910")
    Execute("enter hole")
end

function vidblain_nav_tick()
    local vnt      = vidblain_nav_tbl
    local cur_zone = gmcp("room.info.zone")
    local ch_state = current_character_state

    if not cur_zone or not ch_state then return end

    if cur_zone ~= "vidblain" then
        vnt.i = vnt.i + 1
        if vnt.i > TRAVEL_TICK_LIMIT then
            EnableTimer("vidblain_nav_timer", false)
            xcp_clear_target(true)
            InfoNote("SnD: Vidblain nav timed out.")
            reset_vidblain_wait()
        end
    else
        if ch_state == "3" and ch_state == vnt.stat then
            vnt.k = 0
            vnt.j = vnt.j + 1
            if vnt.j > 3 then
                EnableTimer("vidblain_nav_timer", false)
                reset_vidblain_wait()
                if not (type(maze_takeover) == "function"
                        and maze_takeover(vnt.rmid, vnt.arid, vnt.no_maze_start)) then
                    do_mapper_goto(vnt.rmid, "walk", vnt.arid)
                end
                if vnt.wait then execute_in_area(vnt.wait.arid, vnt.wait.f) end
            end
        else
            -- j must be reset here, as the other two loops do: without it the
            -- settled-tick count survived a state change, so a character that
            -- flapped in and out of "ready" could satisfy the 4-consecutive
            -- check without ever having been ready for four ticks running.
            vnt.k = (vnt.k or 0) + 1
            if vnt.k > SETTLE_TICK_LIMIT then
                EnableTimer("vidblain_nav_timer", false)
                xcp_clear_target(true)
                InfoNote("SnD: Vidblain nav gave up — still " ..
                         character_state_string() .. " after arriving.")
                reset_vidblain_wait()
                return
            end
            vnt.stat = ch_state
            vnt.j    = 0
        end
    end
end

-- ─── ROOM SEARCH ─────────────────────────────────────────────────────────────

-- Exact match: find rooms named room in area arid.
-- If soh/sohtwo, also searches the paired area.
-- no_autonav: the caller is going to navigate itself the moment this
-- returns, and is only running the search to populate the 'nx' list. Without
-- it, a search that resolves to exactly one room walks there under autonav and
-- the caller then walks there again -- two run-tos to the same room.
function search_rooms_exact(room, arid, mob_name, no_autonav)
    local q
    if arid == "soh" or arid == "sohtwo" then
        q = string.format(
            "SELECT uid, name, area FROM rooms " ..
            "WHERE name=%s AND (area=%s OR area=%s) ORDER BY area",
            fixsql(room), fixsql("soh"), fixsql("sohtwo"))
    else
        q = string.format(
            "SELECT uid, name, area FROM rooms " ..
            "WHERE name=%s AND area=%s ORDER BY area",
            fixsql(room), fixsql(arid))
    end
    _search_rooms(q, mob_name, no_autonav)
end

-- Fuzzy match: exact name first, then LIKE.
function search_rooms_fuzzy(room, arid, mob_name)
    arid = arid or "all"
    local like_room = "%" .. room .. "%"
    local q = string.format([[
        SELECT uid, name, area, 1 AS ord FROM rooms
        WHERE name=%s AND (%s='all' OR area=%s)
        UNION
        SELECT uid, name, area, 0 AS ord FROM rooms
        WHERE name<>%s AND name LIKE %s AND (%s='all' OR area=%s)
        ORDER BY area, ord DESC
    ]], fixsql(room), fixsql(arid), fixsql(arid),
        fixsql(room), fixsql(like_room), fixsql(arid), fixsql(arid))
    _search_rooms(q, (mob_name ~= "") and mob_name or nil)
end

-- Order same-named rooms: most often seen first, and among equally likely
-- ones the nearest next, so walking the list covers them with little
-- backtracking. old_order ({ [rmid] = position }) keeps a list that is already
-- being walked from reshuffling when the search runs again from elsewhere.
function order_rooms(results, from, old_order)
    local function seen(v) return v.seen_count or 0 end
    table.sort(results, function(a, b)
        if seen(a) ~= seen(b) then return seen(a) > seen(b) end
        if old_order and old_order[a.rmid] and old_order[b.rmid] then
            return old_order[a.rmid] < old_order[b.rmid]
        end
        return a.rmid < b.rmid
    end)
    local cur = tonumber(from)
    -- A path search per room: not worth it for very long lists.
    if old_order or not cur or #results < 2 or #results > 60
    or type(pathing_distances) ~= "function" then
        return results
    end

    local out, i = {}, 1
    while results[i] do
        local group = {}
        local n = seen(results[i])
        while results[i] and seen(results[i]) == n do
            group[#group + 1] = results[i]
            i = i + 1
        end
        -- A search that cannot find a room walks the whole map before saying
        -- so, long enough to hold up typing: never ask about it twice.
        local stranded = {}
        while #group > 0 do
            local ids = {}
            for _, v in ipairs(group) do ids[#ids + 1] = v.rmid end
            local dist = pathing_distances(cur, ids)
            local best, best_d
            for k = #group, 1, -1 do
                if not dist[tostring(group[k].rmid)] then
                    table.insert(stranded, 1, table.remove(group, k))
                end
            end
            for k, v in ipairs(group) do
                local d = dist[tostring(v.rmid)]
                if not best_d or d < best_d then best, best_d = k, d end
            end
            if best then
                cur = group[best].rmid
                out[#out + 1] = table.remove(group, best)
            end
        end
        table.sort(stranded, function(a, b) return a.rmid < b.rmid end)
        for _, v in ipairs(stranded) do out[#out + 1] = v end
    end
    for k, v in ipairs(out) do results[k] = v end
    return results
end

-- The positions of the list in hand, when it holds exactly these rooms.
local function walked_order(results)
    local pos, count = {}, 0
    for i = 1, #(gotoList or {}) do
        local id = tonumber(gotoList[i])
        if id and not pos[id] then pos[id] = i; count = count + 1 end
    end
    if count == 0 or count ~= #results then return nil end
    for _, v in ipairs(results) do
        if not pos[v.rmid] then return nil end
    end
    return pos
end

-- Internal: execute room search query and display results.
function _search_rooms(query, mob_name, no_autonav)
    if not mapper_db_file then search_rooms_results({}, no_autonav, mob_name); return end
    local mapdb   = sqlite3.open(mapper_db_file)
    local results = {}
    local rmid_list = {}

    for row in mapdb:nrows(query) do
        local id = tonumber(row.uid) or -1
        results[#results+1] = {rmid=id, name=row.name, arid=row.area}
        if id > 0 then rmid_list[#rmid_list+1] = fixsql(row.uid) end
    end

    -- Attach mapper bookmarks/notes.
    if #rmid_list > 0 then
        for row in mapdb:nrows(
            "SELECT uid, notes FROM bookmarks WHERE uid IN (" ..
            table.concat(rmid_list, ",") .. ")"
        ) do
            for _, r in ipairs(results) do
                if tostring(r.rmid) == row.uid then
                    r.notes = row.notes; break
                end
            end
        end
    end
    mapdb:close()

    -- Attach seen_count from mob_sightings.
    if #results > 0 and mob_name and #rmid_list > 0 then
        local snddb = db_open()
        local total = 0
        local by_room = {}
        for row in snddb:nrows(
            "SELECT roomid, seen_count FROM mob_sightings " ..
            "WHERE mob=" .. fixsql(mob_name) ..
            " AND roomid IN (" .. table.concat(rmid_list, ",") .. ")"
        ) do
            by_room[row.roomid] = row.seen_count
            total = total + row.seen_count
        end
        snddb:close()

        for _, r in ipairs(results) do
            r.seen_count = by_room[r.rmid] or 0
            r.percentage = total > 0 and (r.seen_count / total) or 0
        end
    end

    local one_area = true
    for _, v in ipairs(results) do
        if v.arid ~= results[1].arid then one_area = false; break end
    end
    if mob_name or one_area then
        order_rooms(results, tonumber((gmcp("room.info.num"))), walked_order(results))

        -- Promote maze start rooms to top.
        if type(mazeStartRooms) == "table" then
            for k = #results, 1, -1 do
                if mazeStartRooms[results[k].rmid] then
                    local entry = table.remove(results, k)
                    entry.mz = "yes"
                    table.insert(results, 1, entry)
                end
            end
        end
    end

    search_rooms_results(results, no_autonav, mob_name)
end

-- Display a list of 'go N' hyperlinks from search_rooms results.
-- mob_name: the mob this search was run for, if known. Used to tell a
-- detour (searching some OTHER mob, e.g. 'ms'/'xwhere' for a key mob) apart
-- from the active cp/gq target re-searching its OWN mob (the automatic
-- quick-where that fires after 'nx'/'xcp' arrival, or a plain 'qw') -- only
-- the former is a detour worth snapshotting nav state for.
function search_rooms_results(results, no_autonav, mob_name)
    local nr = tostring(next_room or "")
    local had_active_list = nr ~= "" and nr ~= "-1" and #gotoList > 0
    local is_cp_gq_target = current_target
        and (current_target.activity == "cp" or current_target.activity == "gq")
        and current_target.index

    local target_name = is_cp_gq_target and current_target.name or nil
    local is_self_search = mob_name ~= nil
        and target_name ~= nil
        and tostring(target_name):lower() == tostring(mob_name):lower()

    -- Reported by Obyron (as a loop of 'nx' bouncing between the first two
    -- rooms of an 11-room list) and Cephrael (as a spurious "Nav saved" and
    -- a hunt/where cycle that never progressed): a self-search re-running
    -- while cycling through same-named rooms used to be indistinguishable
    -- from a genuine detour, so it always reset gotoIndex/next_room to
    -- 1/-1 -- discarding 'nx' progress every time the target's own mob was
    -- re-queried. When the new result set names the exact same rooms as the
    -- one already active, keep the existing position instead.
    local keep_position = false
    if is_self_search and had_active_list then
        local old_ids, old_count = {}, 0
        for i = 1, #gotoList do
            local k = tostring(gotoList[i])
            if not old_ids[k] then old_count = old_count + 1 end
            old_ids[k] = true
        end
        local new_ids, new_count = {}, 0
        for _, v in ipairs(results) do
            local k = tostring(v.rmid)
            if not new_ids[k] then new_count = new_count + 1 end
            new_ids[k] = true
        end
        if old_count > 0 and old_count == new_count then
            local same_set = true
            for k in pairs(new_ids) do
                if not old_ids[k] then same_set = false; break end
            end
            -- Same room-id set is not enough on its own: results are re-sorted
            -- by seen_count (a scan/con arrival action can bump a room's count
            -- between the old list and this one), which can shift which room
            -- sits at gotoIndex. Only keep the position when the room actually
            -- at gotoIndex in the new list is still the one 'nx' was pointed
            -- at -- otherwise a stale index would walk to the wrong room, the
            -- exact bug this self-search handling exists to fix.
            if same_set then
                local at_index = results[gotoIndex]
                keep_position = at_index ~= nil and tostring(at_index.rmid) == nr
            end
        end
    end

    -- If we are mid-navigation for a CP/GQ target and something is overwriting
    -- the room list (e.g. the player searched for a key mob), snapshot the
    -- current nav state so xcp can restore it afterward. A self-search never
    -- counts as the detour this exists for -- it is the same target's own
    -- room list being refreshed, not something else overwriting it.
    if is_cp_gq_target and not is_self_search and had_active_list then
        local snap = {
            activity  = current_target.activity,
            target_id = current_target.index,
            mob_key   = current_target.name or "",
            -- With mob_key, identifies the row, so the position can be
            -- found again after the list is rebuilt.
            arid      = current_target.area,
            room_name = current_target.room_name,
            gotoIndex = gotoIndex,
            next_room = next_room,
            gotoArea  = gotoArea,
            gotoList  = {},
        }
        for k, v in pairs(gotoList) do snap.gotoList[k] = v end
        _saved_nav = snap
        ColourNote("#FF8C00", "", string.format(
            "SnD: Nav saved for [%s] — type 'xcp' to resume after your detour.",
            snap.mob_key
        ))
    end

    gotoArea  = -1
    if not keep_position then
        gotoIndex = 1
        next_room = -1
    end
    gotoList  = {}

    local table_width    = tonumber(snd_get_setting("table_width", "80")) or 80
    local show_notes     = snd_get_setting("table_notes", "off") == "on"
    local alt_bg         = snd_get_setting("color_alternating_row", "#0C0C1A")
    local note_width     = table_width - 62
    local has_pct        = #results > 0 and results[1].percentage ~= nil
    local last_area      = ""
    local line_num       = 0
    local idx            = 0   -- go-index counter
    local room_go_idx    = nil -- go-index of the single room result, if there is exactly one

    ColourTell("#808080", "", string.format("\nXCP  %-38s  %-7s  %-6s", "Location", "(uid)", ""))
    if has_pct then
        note_width = note_width - 11
        ColourTell("#808080", "", string.format("  %-9s", "(chance)"))
    end
    ColourTell("#808080", "", "  Notes")
    print("")
    ColourNote("#808080", "", string.rep("-", table_width))

    for _, v in ipairs(results) do
        line_num = line_num + 1
        local bg = (line_num % 2 == 0) and alt_bg or ""

        local arid_str = v.arid or "?"
        if last_area ~= arid_str then
            local pad = math.max(0, table_width - 5 - #arid_str)
            if idx == 0 then
                local line = string.format("%3d  %s%s", idx, arid_str,
                    string.rep(" ", pad))
                Hyperlink("go " .. idx, line, "go to area " .. arid_str, "silver", bg, 0, 1)
                gotoList[idx] = arid_str
                gotoArea      = arid_str
                idx           = idx + 1
            else
                local line = string.format("     %s%s", arid_str,
                    string.rep(" ", pad))
                Hyperlink("xrt " .. arid_str, line, "go to area " .. arid_str, "silver", bg, 0, 1)
            end
            print("")
            line_num = line_num + 1
            last_area = arid_str
        end

        bg = (line_num % 2 == 0) and alt_bg or ""
        local clean_name = ellipsify(strip_colours(v.name), 38)
        local sw_tip = "speedwalk to room " .. v.rmid
        local sw_cmd = "mapper where " .. v.rmid

        if v.mz == "yes" then
            clean_name = ellipsify(strip_colours(v.name), 34)
            local txt = string.format("%3d  %-34s  %-7s ", idx, clean_name,
                string.format("(%s)", v.rmid))
            Hyperlink("go " .. idx, txt:sub(1,4), "go "..idx, "lightblue", bg, 0, 1)
            ColourTell("ghostwhite", bg, "[")
            ColourTell("magenta",    bg, "MZ")
            ColourTell("ghostwhite", bg, "]")
            Hyperlink("go " .. idx, txt:sub(5), "go "..idx, "lightblue", bg, 0, 1)
        else
            local txt = string.format("%3d  %-38s  %-7s ", idx, clean_name,
                string.format("(%s)", v.rmid))
            Hyperlink("go " .. idx, txt, "go "..idx, "lightblue", bg, 0, 1)
        end

        Hyperlink(sw_cmd, "   {sw}", sw_tip, "#FF5000", bg, 0, 1)
        gotoList[idx] = v.rmid
        room_go_idx = idx
        idx = idx + 1

        if has_pct and v.percentage then
            local pct_str = string.format("%6.2f%%", v.percentage * 100)
            Hyperlink(sw_cmd, "  (", sw_tip, "silver", bg, 0, 1)
            Hyperlink(sw_cmd, pct_str, sw_tip, mob_room_percentage_color(v.percentage), bg, 0, 1)
            Hyperlink(sw_cmd, ")", sw_tip, "silver", bg, 0, 1)
        end

        if v.notes then
            local note_txt = show_notes
                and ellipsify(strip_colours(v.notes), note_width)
                or "[notes]"
            note_txt = string.format("  %-" .. note_width .. "s", note_txt)
            Hyperlink(string.format("roomnote %i", v.rmid), note_txt,
                v.notes, "lightgreen", bg, 0, 1)
        end

        print("")
    end

    if #results == 0 then
        InfoNote("SnD: No rooms found.")
    end
    print_full_room_notes(results, qw_room_notes)
    qw_room_notes = nil
    if type(rooms_popup_set) == "function" then rooms_popup_set(mob_name, results) end

    -- Autonav (xset autonav on): when the search resolved to exactly one
    -- mapper room, navigate to it immediately instead of waiting for the
    -- user to click/type 'go N'. Quest retargeting is excluded on purpose --
    -- it can fire on GMCP events (reconnect/login), so auto-walking there
    -- would move the player unexpectedly.
    if #results == 1 and room_go_idx and not no_autonav
    and current_target and current_target.activity ~= "quest"
    and snd_get_setting("autonav_onoff", "off") == "on" then
        goto_number(nil, nil, {index = tostring(room_go_idx)})
    end
end

-- ─── XSET NX ACTION ──────────────────────────────────────────────────────────

local NX_OPTIONS = {
    smartscan = "smartscan — smart scan on arrival",
    scan      = "scan — scan on arrival",
    scanhere  = "scanhere — scan here on arrival",
    con       = "con — consider on arrival",
    qs        = "qs — quick scan on arrival",
    none      = "none — take no action on arrival",
}

local NX_ORDER = { "smartscan", "scan", "scanhere", "con", "qs", "none" }

-- What each option actually does, for the bare 'xset nx'.
local NX_DESC = {
    smartscan = "You will scan every room on arrival after nx or go, filtered " ..
                "down to campaign, gquest and quest targets. If a potential " ..
                "noscan mob turns up, a filtered consider follows to check " ..
                "whether it is here.",
    scan      = "You will scan the surrounding rooms on arrival after nx or go.",
    scanhere  = "You will scan the current room on arrival after nx or go.",
    con       = "You will consider every room on arrival after nx or go.",
    qs        = "You will quick-scan on arrival after nx or go.",
    none      = "You will take no action on arrival after nx or go.",
}

-- Alias handler: 'xset nx [<action>]'.
--
-- This used to be two commands that disagreed with each other. The bare form
-- lived in the plugin file and printed a global that nothing ever assigned, so
-- it always showed blank; this one reads the wildcard by the wrong name --
-- the alias captures `action`, not `option` -- so setting an action fell
-- through to the "show current" branch and silently did nothing. Between them
-- the arrival action could not be inspected or changed, and stayed on its
-- default forever.
function xset_nx(name, line, wildcards)
    local w   = (type(wildcards) == "table" and wildcards) or {}
    local opt = Trim(tostring(w.action or w[1] or "")):lower()

    if NX_OPTIONS[opt] then
        snd_set_setting("nx_action", opt, false)
        InfoNote("SnD: nx action set to: " .. NX_OPTIONS[opt])
        if NX_DESC[opt] then InfoNote("SnD: " .. NX_DESC[opt]) end
    elseif opt == "" then
        local cur = snd_get_setting("nx_action", "qs")
        InfoNote("SnD: Current nx action: " .. (NX_OPTIONS[cur] or cur))
        if NX_DESC[cur] then InfoNote("SnD: " .. NX_DESC[cur]) end
        InfoNote("SnD: Options: " .. table.concat(NX_ORDER, ", "))
    else
        UsageNote("SnD: Unknown nx action '" .. opt .. "'.")
        InfoNote("SnD: Options: " .. table.concat(NX_ORDER, ", "))
    end
end

-- Alias handler: 'xset ascii [on|off]'.
--
-- Help, the changelog and messages use a few characters that not every font
-- has: box-drawing rules, long dashes, arrows. A font without them shows
-- boxes. On, S&D prints plain ASCII instead.
function xset_ascii(name, line, wildcards)
    local w   = (type(wildcards) == "table" and wildcards) or {}
    local opt = Trim(tostring(w.state or w[1] or "")):lower()
    if opt == "on" or opt == "off" then
        snd_set_setting("ascii_text", opt, true)
        InfoNote("SnD: plain ASCII text is now ", opt:upper(), ".")
    else
        InfoNote("SnD: plain ASCII text is ", snd_get_setting("ascii_text", "off"):upper(),
                 ". Use 'xset ascii on' if rules and dashes show as boxes.")
    end
end

-- Alias handler: 'xset autoreload [on|off]'.
--
-- Whether a module update reloads the plugin by itself. On by default: the
-- plugin file update already reloads unasked, and updates that sit unapplied
-- are worse than a reload -- the modules on disk no longer match the ones
-- running. It waits for a quiet moment either way; see _snd_reload_or_prompt.
function xset_autoreload(name, line, wildcards)
    local w   = (type(wildcards) == "table" and wildcards) or {}
    local opt = Trim(tostring(w.state or w[1] or "")):lower()

    if opt == "on" or opt == "off" then
        snd_set_setting("auto_reload", opt, true)
        InfoNote("SnD: auto-reload after updates is now ", opt:upper(), ".")
        if opt == "on" then
            InfoNote("SnD: it waits until you are not mid-campaign or mid-route.")
        end
    elseif opt == "" then
        local cur = snd_get_setting("auto_reload", "on")
        InfoNote("SnD: auto-reload after updates: ", cur:upper(), ".")
        InfoNote("SnD: when on, a module update reloads once nothing is in ",
                 "progress; otherwise it tells you to type 'snd reload'.")
        InfoNote("SnD: Usage: xset autoreload [on|off]")
    else
        UsageNote("SnD: xset autoreload: use 'on' or 'off'.")
    end
end

-- ─── XSET LEVEL BUFFER ────────────────────────────────────────────────────────

-- Alias handler: 'xset level buffer [<n>]'
-- The level buffer is added to a room CP area's maxlvl when deciding whether
-- a matching room is in-range for the current campaign or GQ.  Default = 25.
function xset_level_buffer(name, line, wildcards)
    local n = tonumber(wildcards.value)
    if not n then
        local cur = tonumber(snd_get_setting("level_buffer", "25")) or 25
        InfoNote("SnD: Level buffer is currently " .. cur .. ".")
        InfoNote("SnD: Use 'xset level buffer <n>' to change (default 25).")
        -- Also list any per-area overrides.
        local s = snd_get_setting("area_level_overrides", "") or ""
        if s ~= "" then
            InfoNote("SnD: Per-area level overrides:")
            for entry in s:gmatch("[^,]+") do
                local arid, mn, mx = entry:match("^([^:]+):(%d+):(%d+)$")
                if arid then
                    InfoNote(string.format("      %-12s  %s–%s", arid, mn, mx))
                end
            end
        end
        return
    end
    if n < 0 or n > 200 then
        UsageNote("SnD: Level buffer must be between 0 and 200.")
        return
    end
    snd_set_setting("level_buffer", tostring(n), true)
    InfoNote("SnD: Level buffer set to " .. n .. ".")
end

-- ─── XSET LEVEL AREA OVERRIDE ────────────────────────────────────────────────

-- The stored 'key:min:max,...' list without arid's own entry. Compared key by
-- key: a pattern for 'vale' also matched inside 'carnivale'.
local function without_level_override(s, arid)
    local kept = {}
    for entry in s:gmatch("[^,]+") do
        if entry:match("^([^:]*)") ~= arid then kept[#kept + 1] = entry end
    end
    return table.concat(kept, ",")
end

-- Alias handler: 'xset level <areaid> <min> <max>'
-- Sets a per-area level range override used when matching room CP/GQ targets.
-- Useful for areas like sohtwo (Outer Space) whose stored range is too narrow.
function xset_level_area(name, line, wildcards)
    local arid   = (wildcards[1] or ""):lower()
    local minlvl = tonumber(wildcards[2])
    local maxlvl = tonumber(wildcards[3])
    if arid == "" or arid == "buffer" then
        InfoNote("SnD: Usage: xset level <areaid> <min> <max>")
        InfoNote("SnD:        xset level <areaid> reset  — remove override")
        return
    end
    if not minlvl or not maxlvl or minlvl > maxlvl then
        UsageNote("SnD: Invalid range — min must be ≤ max.")
        return
    end
    -- Update the stored comma-separated list.
    local s = without_level_override(snd_get_setting("area_level_overrides", "") or "", arid)
    s = (s ~= "" and (s .. ",") or "") .. arid .. ":" .. minlvl .. ":" .. maxlvl
    snd_set_setting("area_level_overrides", s, true)
    InfoNote(string.format(
        "SnD: Level override set for '%s': %d–%d  (buffer still adds %d to max).",
        arid, minlvl, maxlvl,
        tonumber(snd_get_setting("level_buffer", "25")) or 25
    ))
end

-- Alias handler: 'xset level <areaid> reset'
-- Removes the per-area level override for the given area key.
function xset_level_area_reset(name, line, wildcards)
    local arid = (wildcards[1] or ""):lower()
    if arid == "" or arid == "buffer" then
        InfoNote("SnD: Usage: xset level <areaid> reset")
        return
    end
    local s   = snd_get_setting("area_level_overrides", "") or ""
    local new = without_level_override(s, arid)
    if new == s then
        InfoNote(string.format("SnD: No level override found for '%s'.", arid))
    else
        snd_set_setting("area_level_overrides", new, true)
        InfoNote(string.format("SnD: Level override for '%s' cleared.", arid))
    end
end

-- ─── ROUTE PREVIEW ───────────────────────────────────────────────────────────
--
-- 'xpreview [n]': says how S&D would get you to a target, and moves nothing.
-- With no number it is the current target; with one, row n of the list.

local function preview_room_facts(rooms)
    local info = {}
    if not mapper_db_file or mapper_db_file == "" or #rooms == 0 then return info end
    pcall(function()
        local mapdb = sqlite3.open(mapper_db_file)
        if not mapdb then return end
        local ids = {}
        for _, r in ipairs(rooms) do
            if tonumber(r) then ids[#ids + 1] = fixsql(tostring(tonumber(r))) end
        end
        if #ids > 0 then
            for row in mapdb:nrows("SELECT uid, name, area, info FROM rooms WHERE uid IN (" ..
                                   table.concat(ids, ",") .. ")") do
                info[tostring(row.uid)] = { name = row.name, area = row.area, info = row.info }
            end
        end
        mapdb:close()
    end)
    return info
end

-- The room a trip to this row or target would head for, and what it is.
local function preview_destination(t, from_current)
    local rid, kind
    if from_current then
        rid = tonumber(t.roomid)
        if (not rid or rid <= 0) and gotoList and tonumber(gotoList[gotoIndex or 1]) then
            rid = tonumber(gotoList[gotoIndex or 1])
        end
        kind = "its room"
        if not rid or rid <= 0 then rid = get_start_room(t.area, false); kind = "the start of its area"
            if not rid or rid <= 0 then rid = nearest_area_room(t.area); kind = "the closest room of its area" end
        end
    else
        rid = (t.link_type == "room") and tonumber(t.roomid) or nil
        kind = "its room"
        if not rid or rid <= 0 then rid = get_start_room(t.arid, false); kind = "the start of its area"
            if not rid or rid <= 0 then rid = nearest_area_room(t.arid); kind = "the closest room of its area" end
        end
    end
    return rid, kind
end

function xpreview(name, line, wildcards)
    local n = tonumber(wildcards and wildcards.which)
    local t, label, rid, kind
    if n then
        t = main_target_list[n]
        if not t then
            InfoNote("SnD: xpreview: there is no row " .. n .. ".")
            return
        end
        label = tostring(t.mob)
        rid, kind = preview_destination(t, false)
    else
        if not current_target then
            InfoNote("SnD: xpreview: no target. Give a row number, or pick a target first.")
            return
        end
        t, label = current_target, tostring(current_target.name or "the target")
        rid, kind = preview_destination(t, true)
    end
    if not rid then
        InfoNote("SnD: xpreview: no room is known for '" .. label .. "', so there is no route to show.")
        return
    end

    local here = tonumber(gmcp("room.info.num"))
    if not here then
        InfoNote("SnD: xpreview: your location is not known yet.")
        return
    end

    InfoNote("\nSnD: route preview to '" .. label .. "' (nothing is moved)")
    local near = find_room_link_near(rid)
    local aim = rid
    if near then
        aim = tonumber(near) or rid
        InfoNote("  a room link is set for room " .. rid .. ": the trip goes to its near side, room " ..
                 aim .. ", first.")
    end
    local here_facts = preview_room_facts({ rid })[tostring(rid)] or {}
    local function in_maze(r, f)
        return type(maze_is_room) == "function" and maze_is_room(r, f.area, f.info)
    end
    -- is_maze_room() is true only for the start rooms marked with 'xset maze'.
    if type(is_maze_room) == "function" and is_maze_room(rid) then
        InfoNote("  room " .. rid .. " is a marked maze start.")
    elseif in_maze(rid, here_facts) then
        InfoNote("  room " .. rid .. " is in a maze" ..
                 (snd_get_setting("maze_guide", "on") == "on"
                  and "; S&D guides you through it ('mstep', 'maze guide')." or "."))
    end
    if type(is_vidblain_area) == "function" and is_vidblain_area(rid) then
        InfoNote("  the destination is in Vidblain: S&D uses its Vidblain route.")
    end
    if here == aim then
        InfoNote("  you are already in room " .. aim .. ".")
        return
    end

    local steps = type(snd_bfs_path) == "function" and snd_bfs_path(here, aim) or nil
    if not steps then
        InfoNote("  no route from room " .. here .. " to room " .. aim ..
                 " is known to the mapper (level limits, a closed area, or a maze in between).")
        InfoNote("  'go' would still try; S&D would fall back to the area start or a maze takeover.")
        return
    end

    local rooms = { here, aim }
    local uses_portal, uses_recall, mazes = false, false, {}
    for _, s in ipairs(steps) do
        rooms[#rooms + 1] = s.room
        local via = tostring(s.via or "")
        if via:find("portal", 1, true) then uses_portal = true end
        if via:find("recall", 1, true) then uses_recall = true end
    end
    local facts = preview_room_facts(rooms)
    for _, s in ipairs(steps) do
        if in_maze(s.room, facts[tostring(s.room)] or {}) then mazes[#mazes + 1] = s.room end
    end
    local function describe(r)
        local f = facts[tostring(r)]
        return f and string.format("%s (%s, %s)", tostring(r), tostring(f.name or "?"), tostring(f.area or "?"))
                  or tostring(r)
    end
    local seen, areas = {}, {}
    for _, s in ipairs(steps) do
        local f = facts[tostring(s.room)]
        if f and f.area and not seen[f.area] then seen[f.area] = true; areas[#areas + 1] = f.area end
    end

    InfoNote(string.format("  from room %s", describe(here)))
    InfoNote(string.format("  to   room %s -- %s", describe(aim), kind))
    InfoNote(string.format("  %d step(s)%s%s", #steps,
        uses_portal and ", starts with a portal" or "", uses_recall and ", starts with a recall" or ""))
    if #areas > 1 then InfoNote("  crosses areas: " .. table.concat(areas, " -> ")) end
    if #mazes > 0 then
        InfoNote("  passes through " .. #mazes .. " maze room(s); their exits change when the area repops.")
    end
    if snd_get_setting("move_speed", "run") == "walk" then
        InfoNote("  speed is 'walk' ('xset speed'): the trip uses walkto, so no portal or recall.")
    end
end

-- Another character logged in: the walks, waits and lists were the last one's.
function reset_navigation_state()
    cancel_navigation_waits()
    set_going_to_room(nil)
    set_xcp_arrival_action(nil)
    _back_room, _back_pending, _room_list_for, _saved_nav = nil, nil, nil, nil
    _go_link_near_roomid, _go_link_far_roomid, _go_link_far_arid = nil, nil, nil
    gotoList, gotoIndex, gotoArea, next_room = {}, 1, -1, -1
end
