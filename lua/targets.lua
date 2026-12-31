-- targets.lua
-- Target state, target list building (CP/GQ), target display, and parse logic.
-- Depends on: constants.lua, util.lua, db.lua, areas.lua, mobs.lua,
--             keywords.lua, express.lua, settings.lua, characters.lua

-- ─── MODULE STATE ─────────────────────────────────────────────────────────────

-- Current activity: "cp", "gq", "quest", or "none"
current_activity    = "none"

-- "area" | "room" | "none" — determined from the first cp/gq check list
area_room_type      = "none"

-- Guards the one automatic 'cp info' / 'gq info' that a check may trigger when
-- the campaign type is unknown. Without it the two would call each other
-- indefinitely, because info always finishes by running the check.
_type_recovery_tried = false

-- Ordered list of target entries built by build_main_target_list().
-- Each entry is a table with keys: mob, arid, roomid, roomName, qty, is_dead,
-- link_type, kw, results, kills, unlikely, duplicates, index, etc.
main_target_list    = {}

-- Targets from build_room_targets() that were filtered out by level range.
room_targets_ignored = {}

-- Current navigation target: {name, keyword, room_name, area, activity, index}
-- nil when no target is selected.
current_target      = nil

-- Current quest target from GMCP: {mob, areaName, arid, room, qstat}
quest_target        = {qstat = "0"}

-- Accumulated cp check list (filled by on_cp_check_captured).
cp_check_list       = {}

-- Accumulated cp info list (filled by on_cp_info_captured).
cp_info_list        = {}

-- Level taken for the current campaign (parsed from cp info output).
cp_info_level       = 0

-- Accumulated gq check list (filled by on_gq_check_captured).
gq_check_list       = {}

-- GQ target list from gq info; used for area/room type detection.
gq_info_list        = {}

-- Effective level for the current global quest.
gq_info_efflvl      = 0

-- Level range for the current global quest (set by on_gq_info_parsed).
gq_info_minlvl      = 0
gq_info_maxlvl      = 0

-- Timestamp guard to prevent double cp checks.
last_cp_check       = 0

-- Today's campaign completion counts (session-only; parsed from cp check output).
-- nil = not yet seen this session.  Updated whenever cp check returns the
-- "You have completed N campaign(s) today" lines.
today_cp_total      = nil   -- all remorts combined
today_cp_superhero  = nil   -- at this superhero tier only
today_cp_seen       = nil   -- local date those were reported

-- Records one of the game's counts. A count from an earlier day is dropped.
function note_cp_today(name, value)
    local day = os.date("%Y-%m-%d")
    if today_cp_seen ~= day then
        today_cp_total, today_cp_superhero, today_cp_seen = nil, nil, day
    end
    if name == "today_cp_total" then today_cp_total = value
    else today_cp_superhero = value end
end

-- ─── SUPERHERO CAMPAIGN TIMER ────────────────────────────────────────────────
-- At level 201 the first 10 campaigns of a day have no wait. From the 10th
-- request on, the next campaign can be requested two hours after the last one.
-- Kept per character in settings: the day, how many were requested, and when.
local CP_SH_FREE, CP_SH_WAIT, CP_SH_LEVEL = 10, 2 * 3600, 201

-- A campaign has just been requested.
function cp_sh_note_request(level)
    if (tonumber(level) or 0) < CP_SH_LEVEL then return end
    local day = os.date("%Y-%m-%d")
    local n = snd_get_setting("cp_sh_day", "") == day and tonumber(snd_get_setting("cp_sh_n", "0")) or 0
    -- The game's own count of completed ones covers requests made before S&D saw them.
    local done = today_cp_seen == day and tonumber(today_cp_superhero) or 0
    snd_set_setting("cp_sh_day", day, false)
    snd_set_setting("cp_sh_n", tostring(math.max(n, done) + 1), false)
    snd_set_setting("cp_sh_last", tostring(os.time()), false)
end

-- "--m", "2h 00m", "0h 59m", "Ready", or nil when it is not to be shown.
function cp_sh_timer_text()
    if snd_get_setting("cp_timer", "off") ~= "on" then return nil end
    if (tonumber(gmcp("char.status.level")) or 0) < CP_SH_LEVEL then return nil end
    local day = os.date("%Y-%m-%d")
    local n, last = 0, 0
    if snd_get_setting("cp_sh_day", "") == day then
        n = tonumber(snd_get_setting("cp_sh_n", "0")) or 0
        last = tonumber(snd_get_setting("cp_sh_last", "0")) or 0
    end
    local done = today_cp_seen == day and tonumber(today_cp_superhero) or 0
    if math.max(n, done) < CP_SH_FREE then return "-h --m" end
    if last <= 0 then return "?h ??m" end
    local left = last + CP_SH_WAIT - os.time()
    if left <= 0 then return "Ready" end
    if left < 60 then return string.format("%ds", left) end      -- the last minute counts seconds
    return string.format("%dh %02dm", math.floor(left / 3600), math.floor((left % 3600) / 60))
end

-- "1 hour, 59 minutes and 27 seconds", "2 hours", "1 hour, 30 seconds",
-- "2 hours, 00 minutes, 0 seconds" -> seconds, or nil.
function cp_wait_seconds(text)
    local total, found = 0, false
    for n, unit in tostring(text or ""):gmatch("(%d+)%s*(%a+)") do
        local mult = ({ hour = 3600, hours = 3600, minute = 60, minutes = 60, second = 1, seconds = 1 })[unit:lower()]
        if mult then total, found = total + tonumber(n) * mult, true end
    end
    return found and total or nil
end

-- 'cp check' says how long until the next campaign (or that it may be taken):
-- at Superhero that gives the timer its time, whenever the 10 free ones are used.
function cp_sh_note_wait(secs)
    if (tonumber(gmcp("char.status.level")) or 0) < CP_SH_LEVEL then return end
    local day = os.date("%Y-%m-%d")
    local n = snd_get_setting("cp_sh_day", "") == day and tonumber(snd_get_setting("cp_sh_n", "0")) or 0
    if secs and secs > 0 then
        snd_set_setting("cp_sh_day", day, false)
        snd_set_setting("cp_sh_n", tostring(math.max(n, CP_SH_FREE)), false)
        snd_set_setting("cp_sh_last", tostring(os.time() - CP_SH_WAIT + math.min(secs, CP_SH_WAIT)), false)
    elseif n >= CP_SH_FREE then
        snd_set_setting("cp_sh_last", tostring(os.time() - CP_SH_WAIT), false)      -- ready
    end
end

local _cp_timer_shown = nil
function cp_sh_timer_tick()
    local text = cp_sh_timer_text()
    if text ~= _cp_timer_shown then
        _cp_timer_shown = text
        if type(xg_draw_window) == "function" then xg_draw_window() end
    end
end

-- ─── COLOR HELPERS ────────────────────────────────────────────────────────────

-- Returns the display color string for a target row.
function color_for_target(target, targeted)
    if targeted then
        return snd_get_setting("color_targeted", "#FF4000")
    elseif target.unlikely then
        return snd_get_setting("color_unlikely", "#484848")
    elseif target.is_dead == "yes" and target.link_type == "unknown" then
        return snd_get_setting("color_unknown_dead", "#900000")
    elseif target.is_dead == "yes" then
        return snd_get_setting("color_dead", "#484848")
    elseif target.link_type == "unknown" then
        return snd_get_setting("color_unknown", "#FF0000")
    else
        return snd_get_setting("color_normal", "#E0E0E0")
    end
end

-- Returns a color based on the percentage probability (0–1).
function mob_room_percentage_color(pct)
    if pct >= 0.75 then return "#00FF00"
    elseif pct >= 0.5 then return "#FFFF00"
    elseif pct >= 0.25 then return "#FF8C00"
    else return "#FF4040" end
end

-- ─── AREA-VS-ROOM DETECTION ───────────────────────────────────────────────────

-- Inspect a cp/gq info list and decide whether targets are identified by
-- area or room name.  Returns "area" | "room" | "none".
--
-- One location proves nothing: a room-name campaign lists a dead target's area
-- instead of its room (help campaign), and a room can share an area's full
-- name ("Unearthly Bonds").  So it is an area campaign only when most of the
-- locations are area names; a lone area-named location in a room campaign is
-- handled per target by build_room_targets.
function area_room_type_check(list)
    if not list or #list == 0 then return "none" end
    if not mapper_db_file then return "none" end
    local db = sqlite3.open(mapper_db_file)
    if not db then return "none" end

    local area_names = 0
    for _, entry in ipairs(list) do
        local loc = entry.loc or ""
        local is_area = area_key_from_name(loc) ~= nil
        if not is_area then
            for _ in db:nrows(
                "SELECT uid FROM areas WHERE LOWER(name) = LOWER(" .. fixsql(loc) .. ") LIMIT 1"
            ) do
                is_area = true
            end
        end
        if is_area then area_names = area_names + 1 end
    end
    db:close()

    return (area_names * 2 > #list) and "area" or "room"
end

-- ─── PARSE TARGET LINE ────────────────────────────────────────────────────────

-- Parse a single 'cp check' / 'gq check' target line of the form:
--   "mob name (location)" or "mob name (location - Dead)"
-- Returns mob_name, location, is_dead ("yes"/"no").
function parse_mob_target(target_line)
    local mob_name      = ""
    local temp          = ""
    local location      = nil
    local paren_depth   = 0

    for i = 1, #target_line do
        local ch = target_line:sub(i, i)
        if ch == "(" then
            paren_depth = paren_depth + 1
            if paren_depth == 1 then
                mob_name = mob_name .. temp
                temp     = ch
            else
                temp = temp .. ch
            end
        elseif ch == ")" then
            paren_depth = paren_depth - 1
            temp = temp .. ch
            if paren_depth == 0 then
                if i == #target_line then
                    location = temp
                else
                    mob_name = mob_name .. temp
                end
                temp = ""
            end
        else
            temp = temp .. ch
        end
    end

    if not location then
        ErrorNote("SnD: parse_mob_target: could not parse '" .. target_line .. "'")
        return nil, nil, "no"
    end

    location = Trim(location):sub(2, -2)  -- strip outer parens
    local is_dead = "no"
    if location:match(" %- Dead$") then
        location = location:sub(1, -8)
        is_dead  = "yes"
    end

    return Trim(mob_name), Trim(location), is_dead
end

-- ─── BUILD TARGET LIST ────────────────────────────────────────────────────────

-- Attach room link notes to target entries.
-- Queries the room_links table for any entry whose roomid appears as a link
-- endpoint, and stores the note in entry.rlink_note for display.
local function attach_room_link_notes(list)
    if not list or #list == 0 then return end

    -- Collect all unique positive roomids from the list.
    local rids      = {}
    local rid_set   = {}
    for _, entry in ipairs(list) do
        local rid = tonumber(entry.roomid)
        if rid and rid > 0 and not rid_set[rid] then
            rid_set[rid] = true
            rids[#rids + 1] = rid
        end
    end
    if #rids == 0 then return end

    -- Single query: match any link where either endpoint is in our room set.
    local notes_by_room = {}
    local in_clause     = table.concat(rids, ",")
    local ok = pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT room1, room2, note FROM room_links " ..
            "WHERE (room1 IN (" .. in_clause .. ") OR room2 IN (" .. in_clause .. "))" ..
            " AND note != '' AND note IS NOT NULL"
        ) do
            local r1 = tonumber(row.room1)
            local r2 = tonumber(row.room2)
            -- Associate the note with each endpoint that is in our target-room set.
            if r1 and rid_set[r1] and not notes_by_room[r1] then
                notes_by_room[r1] = row.note
            end
            if r2 and rid_set[r2] and not notes_by_room[r2] then
                notes_by_room[r2] = row.note
            end
        end
        db_close(db)
    end)
    if not ok then return end

    for _, entry in ipairs(list) do
        local rid = tonumber(entry.roomid)
        if rid and notes_by_room[rid] then
            entry.rlink_note = notes_by_room[rid]
        end
    end
end

-- ─── TAG MARKS ───────────────────────────────────────────────────────────────
-- The short marks shown beside a tagged mob, in this order.
local TAG_MARKS = {
    { flag = "unique_mob", code = "UQ", text = "unique: no other mob has a similar name" },
    { flag = "noscan",     code = "NS", text = "noscan: does not show in scan" },
    { flag = "nowhere",    code = "NW", text = "nowhere: 'where' cannot find it" },
    { flag = "nohunt",     code = "NH", text = "nohunt: cannot be hunted" },
}

-- Puts each entry's tags on it, with one query for the whole list, so drawing
-- never has to open the database.
function attach_tag_marks(list)
    local arids, seen = {}, {}
    for _, e in ipairs(list or {}) do
        e.tags = nil
        if e.arid and e.arid ~= "-1" and not seen[e.arid] then
            seen[e.arid] = true
            arids[#arids + 1] = fixsql(e.arid)
        end
    end
    if #arids == 0 then return end
    local tagged = {}
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT zone, mob, unique_mob, noscan, nowhere, nohunt FROM mob_tags" ..
            " WHERE zone IN (" .. table.concat(arids, ",") .. ")" ..
            " AND (unique_mob=1 OR noscan=1 OR nowhere=1 OR nohunt=1)"
        ) do
            tagged[tostring(row.zone) .. "\0" .. tostring(row.mob):lower()] = {
                unique_mob = row.unique_mob == 1, noscan = row.noscan == 1,
                nowhere = row.nowhere == 1, nohunt = row.nohunt == 1 }
        end
        db_close(db)
    end)
    for _, e in ipairs(list) do
        e.tags = tagged[tostring(e.arid) .. "\0" .. tostring(e.mob):lower()]
    end
end

-- The marks an entry carries: a list of TAG_MARKS rows.
function target_tag_marks(entry)
    local out = {}
    if entry and entry.tags then
        for _, m in ipairs(TAG_MARKS) do
            if entry.tags[m.flag] then out[#out + 1] = m end
        end
    end
    return out
end

-- After a tag changes: new marks on the same rows, in the same order.
function refresh_target_tag_marks()
    attach_tag_marks(main_target_list)
    -- The window keeps a list per tab, and only one of them is this one.
    if type(xg_attach_tag_marks) == "function" then xg_attach_tag_marks() end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Attach area difficulty ratings to target entries.
-- Queries the areas table once for every distinct area key in the list, and
-- stores the result in entry.difficulty for display in the miniwindow's
-- "Diff" column.  Entries with no area (arid nil or "-1") are left alone.
local function attach_difficulty(list)
    if not list or #list == 0 then return end

    local arids     = {}
    local arid_set  = {}
    for _, entry in ipairs(list) do
        local arid = entry.arid
        if arid and arid ~= "-1" and not arid_set[arid] then
            arid_set[arid] = true
            arids[#arids + 1] = fixsql(arid)
        end
    end
    if #arids == 0 then return end

    local diff_by_arid = {}
    local ok = pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT key, difficulty FROM areas WHERE key IN (" .. table.concat(arids, ",") .. ")"
        ) do
            -- 0 is "not rated", not "rated zero": leaving it as a number
            -- would draw a 0 in the Diff column and sort the area as easier
            -- than anything anyone had actually rated.
            local d = tonumber(row.difficulty)
            diff_by_arid[row.key] = (d and d > 0) and d or nil
        end
        db_close(db)
    end)
    if not ok then return end

    -- Per-mob ratings for the same areas.  Guarded separately: a mob rating
    -- refines the display, so a database predating mob_tags.difficulty should
    -- still show area ratings rather than none at all.
    local mob_diff = {}   -- arid -> { [mob_lc] = difficulty }
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT zone, mob, difficulty FROM mob_tags WHERE difficulty > 0" ..
            " AND zone IN (" .. table.concat(arids, ",") .. ")"
        ) do
            local z, m = row.zone, row.mob
            if z and m then
                z = tostring(z)
                mob_diff[z] = mob_diff[z] or {}
                mob_diff[z][tostring(m):lower()] = tonumber(row.difficulty)
            end
        end
        db_close(db)
    end)

    -- Each row in the target list IS a mob, so its own rating is the more
    -- useful number when it has one; otherwise fall back to its area's.
    for _, entry in ipairs(list) do
        if entry.arid then
            local own
            if entry.mob then
                local by_zone = mob_diff[entry.arid]
                own = by_zone and by_zone[tostring(entry.mob):lower()]
            end
            entry.difficulty     = own or diff_by_arid[entry.arid]
            entry.mob_difficulty = own      -- set only when the mob is rated
        end
    end
end

-- A mob with a pinned room goes to that room, not to the best-guess one.
--
-- priority_room is written by 'xset mob express' (the standalone 'xset mob
-- priority'/'unpriority' commands that used to write it too are gone --
-- nobody used them apart from express, and they could desync from it).
-- Overriding the roomid here rather than at navigation time means the
-- window, the hop counts and 'xcp' all agree about where the target is.
-- The level a pin by level is matched against: the one the campaign (or
-- gquest) was taken at, else the character's own.
local function level_pin_level()
    local lvl
    if current_activity == "gq" then lvl = tonumber(gq_info_efflvl)
    else lvl = tonumber(cp_info_level) end
    if lvl and lvl > 0 then return lvl end
    return tonumber(gmcp("char.status.level")) or 0
end

local function attach_level_rooms(list, arids)
    local lvl = level_pin_level()
    if lvl <= 0 then return end
    local best = {}     -- arid -> { [mob_lc] = { room, span } }
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT zone, mob, min_level, max_level, roomid FROM mob_level_rooms " ..
            "WHERE min_level <= " .. lvl .. " AND max_level >= " .. lvl ..
            " AND zone IN (" .. table.concat(arids, ",") .. ")"
        ) do
            local z, m = tostring(row.zone), tostring(row.mob):lower()
            local span = (tonumber(row.max_level) or 0) - (tonumber(row.min_level) or 0)
            best[z] = best[z] or {}
            -- the narrowest range that fits is the most specific
            if not best[z][m] or span < best[z][m].span then
                best[z][m] = { room = tonumber(row.roomid), span = span }
            end
        end
        db_close(db)
    end)
    for _, entry in ipairs(list) do
        local hit = entry.arid and entry.mob and best[entry.arid]
                    and best[entry.arid][tostring(entry.mob):lower()]
        if hit and hit.room then
            entry.roomid, entry.pinned_room, entry.level_pinned = hit.room, true, true
            if entry.link_type == "area" then entry.link_type = "room" end
        end
    end
end

-- The name of the room a target is going to, for display.  A target pinned to
-- a room ('xset mob express', a level room) has a room number but was never
-- given a name, so it showed as "? (areakey)".  Looked up in the mapper's
-- database once per room.
local _room_name_cache = {}
function target_room_label(entry)
    if type(entry) ~= "table" then return nil end
    if entry.roomName and entry.roomName ~= "" then return entry.roomName end
    local rid = tonumber(entry.roomid)
    if not rid or rid <= 0 then return nil end
    local c = _room_name_cache[rid]
    if c ~= nil then return c or nil end
    local name = false
    if rawget(_G, "mapper_db_file") and mapper_db_file then
        pcall(function()
            local mapdb = sqlite3.open(mapper_db_file, sqlite3.OPEN_READONLY)
            if mapdb then
                for r in mapdb:nrows("SELECT name FROM rooms WHERE uid = " .. fixsql(tostring(rid)) .. " LIMIT 1") do
                    if r.name and r.name ~= "" then name = r.name end
                end
                mapdb:close()
            end
        end)
    end
    _room_name_cache[rid] = name
    return name or nil
end

-- The activity ("cp" or "gq") the list was last built for.
local _list_activity = nil

local function attach_activity_rooms(list, arids)
    local col = (_list_activity == "gq" and "gq_room") or (_list_activity == "cp" and "cp_room")
    if not col then return end
    local rooms = {}    -- "arid\0mob" -> roomid
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT zone, mob, " .. col .. " AS room FROM mob_tags WHERE " .. col .. " > 0" ..
            " AND zone IN (" .. table.concat(arids, ",") .. ")"
        ) do
            rooms[tostring(row.zone) .. "\0" .. tostring(row.mob):lower()] = tonumber(row.room)
        end
        db_close(db)
    end)
    for _, entry in ipairs(list) do
        local rid = entry.arid and entry.mob
            and rooms[tostring(entry.arid) .. "\0" .. tostring(entry.mob):lower()]
        if rid then
            entry.roomid, entry.pinned_room, entry.activity_pinned = rid, true, _list_activity
            entry.level_pinned = nil
            if entry.link_type == "area" then entry.link_type = "room" end
        end
    end
end

local function attach_priority_rooms(list)
    if not list or #list == 0 then return end

    local arids, seen = {}, {}
    for _, entry in ipairs(list) do
        local arid = entry.arid
        if arid and arid ~= "-1" and not seen[arid] then
            seen[arid] = true
            arids[#arids + 1] = fixsql(arid)
        end
    end
    if #arids == 0 then return end

    local pinned = {}   -- arid -> { [mob_lc] = roomid }
    -- Guarded on its own: a database predating the column must still build a
    -- list, just without the pins.
    pcall(function()
        local db = db_open()
        for row in db:nrows(
            "SELECT zone, mob, priority_room FROM mob_tags " ..
            "WHERE priority_room IS NOT NULL AND priority_room > 0" ..
            " AND zone IN (" .. table.concat(arids, ",") .. ")"
        ) do
            local z, m, r = row.zone, row.mob, tonumber(row.priority_room)
            if z and m and r then
                z = tostring(z)
                pinned[z] = pinned[z] or {}
                pinned[z][tostring(m):lower()] = r
            end
        end
        db_close(db)
    end)

    for _, entry in ipairs(list) do
        entry.level_pinned, entry.activity_pinned = nil, nil
        if entry.arid and entry.mob then
            local by_zone = pinned[entry.arid]
            local rid     = by_zone and by_zone[tostring(entry.mob):lower()]
            if rid then
                entry.roomid       = rid
                entry.pinned_room  = true
                -- An area target with a room to walk to is a room target as
                -- far as everything downstream is concerned.
                if entry.link_type == "area" then entry.link_type = "room" end
            end
        end
    end
    -- A mob of a listed maze (Partroxis) lives in a known room: that is where
    -- it is, and its place in the walking order sorts the list.  A pin the
    -- player set stays as it is.
    for _, entry in ipairs(list) do
        if entry.maze_room then entry.pinned_room, entry.maze_room = nil, nil end
        entry.maze_order = nil
        if entry.arid and entry.mob and type(maze_mob_room) == "function" then
            local room, order = maze_mob_room(entry.arid, entry.mob)
            if room then
                entry.maze_order = order
                if not entry.pinned_room then
                    entry.roomid, entry.pinned_room, entry.maze_room = room, true, true
                    if entry.link_type == "area" then entry.link_type = "room" end
                end
            end
        end
    end
    -- A room set for the level the campaign was taken at wins over a plain pin.
    attach_level_rooms(list, arids)
    -- A room marked for this activity wins over both.
    attach_activity_rooms(list, arids)
    -- A pinned area target is a room target now: it needs the room's name.
    for _, entry in ipairs(list) do
        if entry.pinned_room and (not entry.roomName or entry.roomName == "") then
            entry.roomName = target_room_label(entry)
        end
    end
end

-- Entry point: build and store main_target_list, then refresh the window.
-- cp_or_gq: "cp" | "gq"
-- area_or_room: "area" | "room"
-- The level this campaign was taken at, or nil when we were never told.
--
-- It comes from 'cp info' / 'gq info' and from nothing else; the checks that
-- build the list do not carry it. Zero is the never-set value, not a level.
-- Written out rather than as an and/or chain: with `a and b or c`, a nil b
-- silently falls through to c, which here would answer a gquest with the
-- campaign's level.
local function activity_level(cp_or_gq)
    local lvl
    if cp_or_gq == "gq" then
        lvl = tonumber(gq_info_efflvl)
    else
        lvl = tonumber(cp_info_level)
    end
    if lvl and lvl > 0 then return lvl end
    return nil
end

-- Carry forward kills recorded since the list was last rebuilt from a real
-- check.
--
-- build_area_targets / build_room_targets read cp_check_list / gq_check_list,
-- which only reflects whichever mobs were still alive as of the last 'cp
-- check' / 'cp info' -- a kill made through the plugin only ever marks
-- main_target_list[i].is_dead = "yes" in memory (handle_mob_killed), with no
-- way back into the check list. So any rebuild -- toggling 'xset express',
-- or anything else that calls build_main_target_list -- silently resurrected
-- every mob killed since the last real check.
--
-- Matched by (mob, arid), the same identity find_killed_target_by_last_mob
-- already uses to record a kill in the first place. Each old row is handed to
-- at most one new row, the one for the same room first: a mob can have several
-- rows, and a kill on one of them must neither be lost nor spread to the rest.
--
-- Only for LOCAL rebuilds. A rebuild from a fresh check must not use this: the
-- server's list is the correction for whatever was marked wrongly here.
-- A row with other areas behind it is one target whichever area is showing: the
-- area can change with a rebuild or a choice, so identity is the mob plus the
-- whole set of areas.
local function has_area(e, arid)
    if e.arid == arid then return true end
    for _, a in ipairs(e.alts or {}) do
        if a.arid == arid then return true end
    end
    return false
end

local function area_set_key(e)
    if not (e.alts and #e.alts > 0) then return tostring(e.arid) end
    local ids = { tostring(e.arid) }
    for _, a in ipairs(e.alts) do ids[#ids + 1] = tostring(a.arid) end
    table.sort(ids)
    return "*" .. table.concat(ids, ",")
end

local function carry_forward_kills(old_list, new_list)
    if not old_list or #old_list == 0 then return end
    local prior = {}
    for _, e in ipairs(old_list) do
        local key = tostring(e.mob) .. "\0" .. area_set_key(e)
        prior[key] = prior[key] or {}
        table.insert(prior[key], e)
    end

    local used, match = {}, {}
    local function pair_up(same_room_only)
        for _, e in ipairs(new_list) do
            if not match[e] then
                local key = tostring(e.mob) .. "\0" .. area_set_key(e)
                for _, p in ipairs(prior[key] or {}) do
                    if not used[p]
                    and (not same_room_only or p.roomName == e.roomName) then
                        used[p], match[e] = true, p
                        break
                    end
                end
            end
        end
    end
    pair_up(true)
    pair_up(false)
    for _, e in ipairs(new_list) do
        if not match[e] then
            for _, p in ipairs(old_list) do
                if not used[p] and p.mob == e.mob
                and (has_area(p, e.arid) or has_area(e, p.arid)) then
                    used[p], match[e] = true, p
                    break
                end
            end
        end
    end

    for _, e in ipairs(new_list) do
        local p = match[e]
        if p then
            if p.is_dead == "yes" then
                e.is_dead = "yes"
                if p.player_killed then e.player_killed = true end
            end
            -- A lower remembered qty means kills happened since the list was
            -- last rebuilt from a real check; never let a rebuild raise a
            -- multi-kill gquest count back up.
            local old_qty = tonumber(p.qty)
            local new_qty = tonumber(e.qty)
            if old_qty and new_qty and old_qty < new_qty then
                e.qty = p.qty
            end
        end
    end
end

-- ─── FAVORITE AREAS ──────────────────────────────────────────────────────────
-- 'xset area edit <key> favorite on' marks an area. With 'xset favorites on',
-- targets in favorite areas are always listed first, whatever route the
-- pathing worked out. Which areas are favorites is about the area, not the
-- character; whether they come first is the character's own switch.

local FAVORITE_SETTING = "favorite_areas"

local function favorite_set()
    local set = {}
    for key in tostring(snd_get_setting(FAVORITE_SETTING, "") or ""):gmatch("[^,]+") do
        set[key] = true
    end
    return set
end

-- True only while favorites are switched on AND the area is one.
function area_is_favorite(arid)
    if snd_get_setting("favorites_first", "off") ~= "on" then return false end
    return arid ~= nil and favorite_set()[tostring(arid):lower()] == true
end

-- Whether to mark the rows of favorite areas ('xset favstar'). Independent of
-- 'xset favorites', which only decides whether they sort first.
function favorite_star_for(arid)
    if snd_get_setting("favorite_star", "on") ~= "on" then return false end
    return arid ~= nil and favorite_set()[tostring(arid):lower()] == true
end

-- on/off/blank (flip) for a setting with a default. Returns the new state, or
-- false after saying what it takes.
function toggle_with_default(key, default, wildcards, label)
    local state = tostring(wildcards and wildcards.state or ""):lower():match("^%s*(.-)%s*$")
    if state == "" then
        state = snd_get_setting(key, default) == "on" and "off" or "on"
    end
    if state ~= "on" and state ~= "off" then
        InfoNote("Syntax: " .. label .. " [on|off]")
        return false
    end
    snd_set_setting(key, state, false)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    return state
end

function xset_favorite_star(name, line, wildcards)
    local state = toggle_with_default("favorite_star", "on", wildcards, "xset favstar")
    if not state then return end
    if type(xg_draw_window) == "function" then xg_draw_window() end
    InfoNote(state == "on"
        and "SnD: favstar ON -- rows of favorite areas carry a star."
        or  "SnD: favstar OFF -- favorite areas are not marked.")
end

-- Puts the rows of favorite areas first, each group keeping its order, and
-- renumbers. Returns true when anything moved.
function favorites_to_front(list)
    if type(list) ~= "table" or #list < 2 then return false end
    if snd_get_setting("favorites_first", "off") ~= "on" then return false end
    local favs, rest = {}, {}
    for _, e in ipairs(list) do
        if area_is_favorite(e.arid) then favs[#favs + 1] = e else rest[#rest + 1] = e end
    end
    if #favs == 0 or #rest == 0 then return false end
    local moved = false
    for i, e in ipairs(favs) do if list[i] ~= e then moved = true break end end
    if not moved then return false end
    for i, e in ipairs(favs) do list[i] = e end
    for i, e in ipairs(rest) do list[#favs + i] = e end
    for i, e in ipairs(list) do e.index = i end
    return true
end

function favorites_changed()
    if type(snd_route_dirty) == "function" then snd_route_dirty() end
    if type(build_main_target_list) == "function"
    and (current_activity == "cp" or current_activity == "gq") then
        build_main_target_list(current_activity, area_room_type)
    end
end

function xset_area_edit_favorite(name, line, wildcards)
    local key = tostring(wildcards.key or ""):lower()
    local on  = ({ on = true, ["1"] = true })[tostring(wildcards.val or ""):lower()] == true
    local set = favorite_set()
    set[key] = on or nil
    local keys = {}
    for k in pairs(set) do keys[#keys + 1] = k end
    table.sort(keys)
    snd_set_install_setting(FAVORITE_SETTING, table.concat(keys, ","))
    InfoNote("SnD: area '", key, "' favorite ", on and "ON" or "OFF",
             snd_get_setting("favorites_first", "off") == "on" and "."
             or " -- favorites come first only while 'xset favorites on'.")
    InfoNote("SnD: favorite areas: ", #keys > 0 and table.concat(keys, ", ") or "none")
    favorites_changed()
end

-- 'xset favorites [on|off]'
function xset_favorites(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower():match("^%s*(.-)%s*$")
    if state == "" then
        state = snd_get_setting("favorites_first", "off") == "on" and "off" or "on"
    end
    if state ~= "on" and state ~= "off" then
        InfoNote("Syntax: xset favorites [on|off]")
        return
    end
    snd_set_setting("favorites_first", state, false)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    local keys = {}
    for k in pairs(favorite_set()) do keys[#keys + 1] = k end
    table.sort(keys)
    InfoNote("SnD: favorite areas first: ", state:upper(), ". Favorites: ",
             #keys > 0 and table.concat(keys, ", ") or "none (mark one with 'xset area edit <key> favorite on')")
    favorites_changed()
end

-- ─── GQUEST REPOPS ───────────────────────────────────────────────────────────
-- A dead gquest mob in an area you are not in is normally back on the next
-- tick. Areas that take longer
-- are listed with 'xset area edit <key> longrepop on'.

local LONG_REPOP_SETTING = "gq_longrepop_areas"

local function long_repop_areas()
    local set = {}
    for key in tostring(snd_get_setting(LONG_REPOP_SETTING, "") or ""):gmatch("[^,]+") do
        set[key] = true
    end
    return set
end

function gq_area_is_long_repop(arid)
    return long_repop_areas()[tostring(arid):lower()] == true
end

function xset_area_edit_longrepop(name, line, wildcards)
    local key = tostring(wildcards.key or ""):lower()
    local on  = ({ on = true, ["1"] = true })[tostring(wildcards.val or ""):lower()] == true
    local set = long_repop_areas()
    set[key] = on or nil
    local keys = {}
    for k in pairs(set) do keys[#keys + 1] = k end
    table.sort(keys)
    -- About the area, not the character.
    snd_set_install_setting(LONG_REPOP_SETTING, table.concat(keys, ","))
    InfoNote("SnD: area '", key, "' longrepop ", on and "ON -- a tick does not revive its dead gquest mobs; an area repop or a check does."
             or "OFF -- when you are elsewhere, the next tick revives its dead gquest mobs.")
    InfoNote("SnD: long repop areas: ", #keys > 0 and table.concat(keys, ", ") or "none")
end

-- Dead gquest mobs that can come back, by name: { areas = {[arid]=true},
-- long = true|nil }. Kept apart from the shared list: that may be showing the
-- campaign when the game says something has repopped.
local _repop_mobs = {}

local function remember_repop(mob, arid, long)
    local m = _repop_mobs[mob] or { areas = {} }
    m.areas[tostring(arid):lower()] = true
    m.long = long or m.long
    _repop_mobs[mob] = m
end

local function mark_repops(list)
    local long = long_repop_areas()
    local before = _repop_mobs
    _repop_mobs = {}
    for _, e in ipairs(list) do
        local dead = e.is_dead == "yes" and not e.player_killed
        local slow = long[tostring(e.arid):lower()] == true
        e.repop = (dead and not slow) or nil
        if dead then
            remember_repop(e.mob, e.arid, slow)
            -- It may have died in any area it could be in.
            for _, a in ipairs(e.alts or {}) do remember_repop(e.mob, a.arid, slow) end
            _repop_mobs[e.mob].at = before[e.mob] and before[e.mob].at
        end
    end
end

-- Which activity main_target_list was last built for: "cp" | "gq" | nil.

-- Set when a kill could not be matched, so the check that follows drops a
-- target the server no longer lists as alive.
local _unmatched_kill = {}

-- Kills so far per activity. A check sent before the latest one cannot know
-- about it, so its reply must not undo local marks or run a held xcp.
local _kills = { cp = 0, gq = 0 }
local _reply_stale = false

local function capture_for(activity, handler)
    local sent_after = _kills[activity]
    return function(...)
        _reply_stale = sent_after ~= _kills[activity]
        local ok, err = pcall(handler, ...)
        _reply_stale = false
        if not ok then error(err, 0) end
    end
end

-- Position in `list` of the row for this mob: the same room before any other
-- room, and a live row before a dead one. nil when the mob is not listed.
local function find_list_position(list, mob, arid, room_name)
    local best, best_score
    for i, e in ipairs(list) do
        if e.mob == mob and has_area(e, arid) then
            local score = (e.roomName == room_name and 2 or 0)
                        + (e.is_dead ~= "yes" and 1 or 0)
            if not best_score or score > best_score then
                best, best_score = i, score
            end
        end
    end
    return best
end

-- current_target.index and _saved_nav.target_id are positions in the shared
-- list, so a rebuild or re-sort has to move them. Only for their own activity:
-- a campaign target must never take a position from the gquest list.
-- The field is written directly so no target_changed broadcast goes out.
-- Both are found by what the target IS, not from the previous list, which may
-- have been emptied or belonged to the other activity. No match gives nil: a
-- saved route must never be resumed for a same-named mob somewhere else.
local function remap_list_positions(cp_or_gq)
    local t = current_target
    local saved = _saved_nav
    if saved and saved.activity == cp_or_gq and saved.arid then
        saved.target_id = find_list_position(main_target_list,
            saved.mob_key, saved.arid, saved.room_name)
    end
    if t and t.activity == cp_or_gq then
        t.index = find_list_position(main_target_list, t.name, t.area, t.room_name)
    end
end

-- Which activity last set the shared area_room_type: "cp" | "gq" | nil.
local _area_type_owner = nil

-- Whether this activity's targets are named by area or by room, taken from its
-- own info list. area_room_type is shared, so with a campaign and a gquest of
-- different types it only describes whichever info was read last.
local function activity_room_type(cp_or_gq, fallback)
    local info
    if cp_or_gq == "cp" then info = cp_info_list
    elseif cp_or_gq == "gq" then info = gq_info_list end
    if info and #info > 0 then
        local own = area_room_type_check(info)
        if own ~= "none" then return own end
    elseif fallback == area_room_type
    and _area_type_owner and _area_type_owner ~= cp_or_gq then
        -- Typically after a reload: only the other activity's info has been
        -- read. "none" makes the caller fetch this one's.
        return "none"
    end
    return fallback
end

local _routed_with = nil   -- the routing settings the shown order came from

local function route_settings()
    return tostring(snd_get_setting("pathing_enabled", "on")) .. "/" ..
           tostring(snd_get_setting("pathing_express_group", "off")) .. "/" ..
           tostring(snd_get_setting("favorites_first", "off")) .. "/" ..
           tostring(snd_get_setting("favorite_areas", ""))
end

-- Something the route depends on changed (a rating, an express flag).
function snd_route_dirty()
    _routed_with = nil
end

-- The room number is a best guess that a kill can change, so it only counts
-- when the player pinned it.
local function row_key(e)
    return table.concat({ tostring(e.mob), area_set_key(e),
                          tostring(e.pinned_room and e.roomid or ""),
                          tostring(e.roomName or e.location) }, "\1")
end

-- When a rebuild brings nothing new, puts the rows back in the order they were
-- shown in, so a kill or a re-check does not renumber the list. Returns false
-- when the list needs routing.
local function keep_previous_order(old)
    local places = {}
    for i, e in ipairs(old or {}) do
        local k = row_key(e)
        places[k] = places[k] or {}
        table.insert(places[k], { at = i, hops = e.path_hops, linked = e.path_linked })
    end
    local used = {}
    for _, e in ipairs(main_target_list) do
        local k = row_key(e)
        local p = places[k] and places[k][(used[k] or 0) + 1]
        if not p then return false end
        used[k] = (used[k] or 0) + 1
        e._was, e.path_hops, e.path_linked = p.at, p.hops, p.linked
    end
    table.sort(main_target_list, function(a, b) return a._was < b._was end)
    for _, e in ipairs(main_target_list) do e._was = nil end
    return true
end

-- from_check: the rebuild comes straight from a fresh 'cp check' / 'gq check'.
function build_main_target_list(cp_or_gq, area_or_room, from_check)
    -- Captured before anything below can reassign main_target_list, so any
    -- kill recorded on it since the last real check survives this rebuild.
    local _prev_main_target_list = main_target_list
    local _prev_activity = _list_activity

    area_or_room = activity_room_type(cp_or_gq, area_or_room)

    -- Room targets are filtered against the campaign level, so a room list
    -- built without one is either unfiltered or -- before the level was
    -- allowed to be unknown -- empty. Fetch the level the same way, and for
    -- the same reason, as the type below.
    local need_level = (area_or_room == "room")
                       and not activity_level(cp_or_gq)

    if area_or_room == "none" or area_or_room == nil or need_level then
        -- The campaign type is not known yet, which after a reload is every
        -- time: it comes from parsing 'cp info' / 'gq info' output and does
        -- not survive one.
        --
        -- Telling the player to go and run that themselves was busywork -- the
        -- command is known, nothing is ambiguous, and the info handler already
        -- chains back into the check when it finishes. So fetch it.
        local what  = (cp_or_gq == "gq") and "gq info" or "cp info"
        local fetch = (cp_or_gq == "gq") and do_gq_info or do_cp_info

        -- Once only. If the info comes back and the type is still unknown --
        -- which is what happens when there is no campaign at all -- asking
        -- again would run the pair forever, since info always ends by running
        -- the check.
        if _type_recovery_tried or type(fetch) ~= "function" then
            _type_recovery_tried = false
            if need_level then
                -- Not fatal any more: the list is built without the level
                -- filter rather than filtered down to nothing. Said out loud
                -- because it is the reason targets in wildly wrong areas can
                -- appear, and because 'gq info' is the fix and no amount of
                -- re-running the check is.
                InfoNote("SnD: '", what, "' did not give a level, so no area ",
                         "is being ruled out by level. Run '", what,
                         "' if the list looks too broad.")
            else
                InfoNote("SnD: '", what, "' did not say whether this campaign is ",
                         "by area or by room. If you are not on one, that is why.")
                return false   -- nothing built
            end
        else
            _type_recovery_tried = true
            InfoNote("SnD: no target list yet -- running '", what, "' first.")
            fetch()
            return false   -- nothing built
        end
    end

    if area_or_room == "area" then
        main_target_list = build_area_targets(cp_or_gq)
    elseif area_or_room == "room" then
        main_target_list, room_targets_ignored = build_room_targets(cp_or_gq)
    else
        ErrorNote("SnD: build_main_target_list: unknown area_or_room value: " .. tostring(area_or_room))
        return false   -- nothing built
    end
    _list_activity = cp_or_gq
    local same_activity = _prev_activity == nil or _prev_activity == cp_or_gq
    if not from_check and same_activity then
        carry_forward_kills(_prev_main_target_list, main_target_list)
    end
    if cp_or_gq == "gq" then mark_repops(main_target_list) end

    -- A list was built, so whatever the recovery was for is over.
    _type_recovery_tried = false

    -- Before the link notes and the routing: a pinned room changes which room
    -- the rest of this is about.
    attach_priority_rooms(main_target_list)

    -- Attach room link notes to any target whose roomid has a configured link.
    attach_room_link_notes(main_target_list)

    -- Attach each target's area difficulty rating for the window's Diff column.
    attach_difficulty(main_target_list)
    attach_tag_marks(main_target_list)

    -- Optimize visit order using TSP pathing (pathing.lua).
    local routing = route_settings()
    if type(optimize_target_order) == "function"
    and not (_prev_activity == cp_or_gq and _routed_with == routing
             and keep_previous_order(_prev_main_target_list)) then
        optimize_target_order()
        _routed_with = routing
    end

    -- Favorite areas lead, whatever the route said (and with routing off).
    favorites_to_front(main_target_list)

    -- After the sort: positions are final from here.
    remap_list_positions(cp_or_gq)

    if from_check and _unmatched_kill[cp_or_gq] then
        _unmatched_kill[cp_or_gq] = nil
        local t = current_target
        if t and t.activity == cp_or_gq then
            local row = t.index and main_target_list[t.index]
            local waited = type(gq_repop_waiting_for) == "function" and gq_repop_waiting_for(t.name)
            if not waited and (not row or row.is_dead == "yes") then clear_target() end
        end
    end

    if type(xg_update_target_list) == "function" then
        xg_update_target_list(cp_or_gq, main_target_list)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
    print_target_links(main_target_list)
    return true
end

-- If the player is on both a campaign and a gquest, current_activity only
-- reflects whichever was checked most recently (do_cp_check/do_cp_info vs.
-- do_gq_check/do_gq_info) -- not which one the player is looking at, or
-- means by a bare 'xcp'. main_target_list is a single shared list that gets
-- overwritten by whichever was checked last, so a player working both could
-- type 'xcp' meaning their campaign target and be walked to their gquest
-- target instead, silently.
--
-- When that disagreement exists, this switches current_activity to match
-- whichever tab is actually showing and rebuilds main_target_list for it --
-- area_room_type_check() is a pure read of the campaign/gquest TYPE from its
-- own preserved info list (cp_info_list / gq_info_list, never overwritten by
-- the other activity), so no extra state has to be tracked to make this
-- possible. Only relevant when both are active; an unambiguous single
-- activity, or a focused tab that already agrees, is left untouched.
function reconcile_activity_with_focused_tab()
    if player_on_cp ~= "yes" or player_on_gq ~= "yes" then return end
    if type(xg_get_active_tab) ~= "function" then return end
    local tab = xg_get_active_tab()
    if tab ~= "cp" and tab ~= "gq" then return end   -- quest tab: no opinion
    if tab == current_activity then return end

    local info_list    = (tab == "gq") and gq_info_list or cp_info_list
    local area_or_room = area_room_type_check(info_list)
    current_activity = tab
    InfoNote("SnD: you're on both a campaign and a global quest -- using ",
             "your ", (tab == "gq") and "GQ" or "CP",
             " view since that's the tab you have open.")
    build_main_target_list(tab, area_or_room)
end

-- ─── WHICH AREA: CANDIDATES, RANKING, STRIKES ────────────────────────────────
--
-- A campaign or global quest target names a room or an area, and the same name
-- often fits several areas. Lookup works in three steps:
--   1. the candidate areas are every area with a room of exactly that name
--      (or, for an area target, every area of that name);
--   2. the mob's own name is looked up in those areas, whatever room it was in:
--      the areas with any sign of it (sighted, killed, a keyword) are the
--      potential ones, and with no sign anywhere all of them are;
--   3. the best potential area is the target's row; the others wait in its
--      `alts` list. Any area can be struck off a mob for good.

local STRIKE_SQL = "CREATE TABLE IF NOT EXISTS mob_area_strikes (" ..
    "mob TEXT NOT NULL COLLATE NOCASE, zone TEXT NOT NULL, PRIMARY KEY (mob, zone))"

local _strikes = nil   -- cache: [lower(mob) .. "|" .. zone] = true

local function strike_key(mob, zone) return tostring(mob):lower() .. "|" .. tostring(zone) end

local function load_strikes()
    if _strikes then return _strikes end
    local set = {}
    local ok = pcall(function()
        local db = db_open()
        local good, err = pcall(function()
            db:exec(STRIKE_SQL)
            for r in db:nrows("SELECT mob, zone FROM mob_area_strikes") do
                set[strike_key(r.mob, r.zone)] = true
            end
        end)
        db_close(db)
        if not good then error(err, 0) end
    end)
    if ok then _strikes = set end
    return set
end

local function strike_write(sql, what)
    local ok, err = pcall(function()
        local db = db_open()
        local good, e2 = pcall(function()
            local rc = db:exec(STRIKE_SQL)
            if rc ~= 0 then error(db:errmsg(), 0) end
            rc = db:exec(sql)
            if rc ~= 0 then error(db:errmsg(), 0) end
        end)
        db_close(db)
        if not good then error(e2, 0) end
    end)
    _strikes = nil
    if not ok then ErrorNote("SnD: could not " .. what .. ": " .. tostring(err)) end
    return ok
end

function mobarea_is_struck(mob, zone)
    return load_strikes()[strike_key(mob, zone)] == true
end

function mobarea_strike(mob, zone)
    return strike_write("INSERT OR IGNORE INTO mob_area_strikes (mob, zone) VALUES (" ..
        fixsql(tostring(mob):lower()) .. "," .. fixsql(zone) .. ")", "save that area strike")
end

-- One area back, or (no zone) all of the mob's.
function mobarea_unstrike(mob, zone)
    local sql = "DELETE FROM mob_area_strikes WHERE mob=" .. fixsql(tostring(mob):lower()) ..
                ((zone and zone ~= "") and (" AND zone=" .. fixsql(zone)) or "")
    return strike_write(sql, "remove that area strike")
end

-- Everything struck, or one mob's: { {mob=, zone=}, ... } in order.
function mobarea_strikes(mob)
    local out = {}
    local ok = pcall(function()
        local db = db_open()
        local good, err = pcall(function()
            db:exec(STRIKE_SQL)
            local q = "SELECT mob, zone FROM mob_area_strikes" ..
                      (mob and (" WHERE mob=" .. fixsql(tostring(mob):lower())) or "") ..
                      " ORDER BY mob, zone"
            for r in db:nrows(q) do out[#out + 1] = { mob = r.mob, zone = r.zone } end
        end)
        db_close(db)
        if not good then error(err, 0) end
    end)
    return out
end

-- What is known of the mob in each of the areas, for ranking. 'loc' is the room
-- name a room target gave (nil for an area target).
local function gather_evidence(snddb, mob, loc, arids)
    local ev = {}
    local list = {}
    for _, a in ipairs(arids) do
        ev[a] = { exact = 0, seen = 0, kills = 0, kw = false, rooms = {} }
        list[#list + 1] = fixsql(a)
    end
    if #list == 0 then return ev end
    local name, zones = fixsql(tostring(mob):lower()), table.concat(list, ",")
    local function room(a, id)
        id = tonumber(id)
        ev[a].rooms[id or 0] = ev[a].rooms[id or 0] or { sight = 0, kills = 0 }
        return ev[a].rooms[id or 0]
    end
    pcall(function()
        for r in snddb:nrows("SELECT zone, roomid, room_name, seen_count FROM mob_sightings " ..
                             "WHERE mob=" .. name .. " AND zone IN (" .. zones .. ")") do
            local e = ev[r.zone]
            if e then
                local n = math.max(1, tonumber(r.seen_count) or 1)
                e.seen = e.seen + n
                room(r.zone, r.roomid).sight = room(r.zone, r.roomid).sight + n
                if loc and tostring(r.room_name):lower() == tostring(loc):lower() then
                    e.exact = e.exact + 1
                end
            end
        end
    end)
    pcall(function()
        for r in snddb:nrows("SELECT zone, roomid, kill_count FROM mob_kills " ..
                             "WHERE mob=" .. name .. " AND zone IN (" .. zones .. ")") do
            local e = ev[r.zone]
            if e then
                local n = tonumber(r.kill_count) or 0
                e.kills = e.kills + n
                room(r.zone, r.roomid).kills = room(r.zone, r.roomid).kills + n
            end
        end
    end)
    pcall(function()
        for r in snddb:nrows("SELECT DISTINCT zone FROM mob_keywords WHERE mob_name=" ..
                             fixsql(mob) .. " COLLATE NOCASE AND zone IN (" .. zones .. ")") do
            if ev[r.zone] then ev[r.zone].kw = true end
        end
    end)
    return ev
end

local function evidence_text(e)
    local parts = {}
    if e.exact > 0 then parts[#parts + 1] = "seen in this room" end
    if e.kills > 0 then parts[#parts + 1] = "killed " .. e.kills end
    if e.seen > 0 and e.exact == 0 then parts[#parts + 1] = "seen " .. e.seen end
    if e.kw then parts[#parts + 1] = "keyword" end
    return #parts > 0 and table.concat(parts, ", ") or "no record"
end

-- The candidate entries for one mob (several rooms per area are allowed) become
-- one entry with the rest of the areas in `.alts`. Returns nil when every area
-- was struck off. 'level' (may be nil) only orders areas that are otherwise
-- equal: one the level fits comes first.
local function group_candidates(snddb, mob, loc, cands, level)
    local live, struck = {}, load_strikes()
    for _, c in ipairs(cands) do
        if not struck[strike_key(mob, c.arid)] then live[#live + 1] = c end
    end
    if #live == 0 then return nil end

    local arids, seen_area = {}, {}
    for _, c in ipairs(live) do
        if not seen_area[c.arid] then seen_area[c.arid] = true; arids[#arids + 1] = c.arid end
    end
    local ev = gather_evidence(snddb, mob, loc, arids)

    -- One entry per area: the room the mob was killed or seen in, else the first.
    local per = {}
    for _, c in ipairs(live) do
        local cur = per[c.arid]
        local function score(x)
            local r = ev[c.arid].rooms[tonumber(x.roomid) or 0] or { sight = 0, kills = 0 }
            return r.kills * 1000 + r.sight
        end
        if not cur or score(c) > score(cur) then per[c.arid] = c end
    end

    local pool, with_signs = {}, {}
    for _, a in ipairs(arids) do
        local c, e = per[a], ev[a]
        c.ev_text = evidence_text(e)
        if loc then   -- a room target: what it already reports about itself
            local r = e.rooms[tonumber(c.roomid) or 0]
            c.found     = e.exact > 0 or nil
            c.area_seen = e.seen > 0 and e.seen or nil
            c.results   = e.exact > 0 and e.exact or (e.seen > 0 and 1 or 0)
            c.kills     = -1
            if e.exact > 0 then c.kills = 1 end
            if r and r.kills > 0 then c.kills = r.kills + 1 end
        end
        c._ev = e
        pool[#pool + 1] = c
        if e.exact > 0 or e.seen > 0 or e.kills > 0 or e.kw then with_signs[#with_signs + 1] = c end
    end
    if #with_signs > 0 then pool = with_signs end

    local function fits(c)
        if c.included then return true end
        return level and c.minlvl and c.maxlvl and level >= c.minlvl and level <= c.maxlvl
    end
    table.sort(pool, function(x, y)
        local ex, ey = x._ev, y._ev
        if (ex.exact > 0) ~= (ey.exact > 0) then return ex.exact > 0 end
        if ex.kills ~= ey.kills then return ex.kills > ey.kills end
        if ex.seen ~= ey.seen then return ex.seen > ey.seen end
        if ex.kw ~= ey.kw then return ex.kw end
        if (fits(x) and 1 or 0) ~= (fits(y) and 1 or 0) then return fits(x) end
        return tostring(x.arid) < tostring(y.arid)
    end)

    -- An area the player chose with 'use' stays first until the activity ends.
    local chosen = target_area_choice[tostring(mob):lower()]
    if chosen then
        for i, c in ipairs(pool) do
            if c.arid == chosen then table.remove(pool, i); table.insert(pool, 1, c) break end
        end
    end

    local main = pool[1]
    main.alts = {}
    for i = 2, #pool do main.alts[#main.alts + 1] = pool[i] end
    main.duplicates = #pool
    main.index = 1
    for _, c in ipairs(pool) do c._ev = nil end
    return main
end

-- Rows whose list of other areas is open in the window, by mob name.
target_alts_open = target_alts_open or {}
-- The area chosen for a mob with 'xset mobarea use', until its activity ends.
target_area_choice = target_area_choice or {}

-- The fields that say where a target is; swapped when another area is chosen.
local AREA_FIELDS = { "arid", "roomid", "roomName", "results", "kills", "area_seen",
                      "found", "minlvl", "maxlvl", "ev_text", "link_type", "location",
                      "room_when_alive", "included" }

-- Make alternative k of row n the row; the old row takes its place in the list.
function target_use_alt(n, k)
    local e = main_target_list and main_target_list[tonumber(n)]
    local a = e and e.alts and e.alts[tonumber(k)]
    if not a then return false end
    for _, f in ipairs(AREA_FIELDS) do e[f], a[f] = a[f], e[f] end
    if e.link_type == "unknown" then e.link_type = "room" end
    target_area_choice[tostring(e.mob):lower()] = e.arid
    if type(gmkw) == "function" then e.kw = gmkw(e.mob, e.arid) end
    e.rlink_note, e.pinned_room, e.path_hops, e.path_linked = nil, nil, nil, nil
    local one = { e }
    for _, f in ipairs{ attach_priority_rooms, attach_difficulty, attach_tag_marks,
                        attach_room_link_notes } do
        pcall(f, one)
    end
    if type(snd_route_dirty) == "function" then snd_route_dirty() end
    return true
end

local function rebuild_after_strike()
    if (current_activity == "cp" or current_activity == "gq")
    and type(build_main_target_list) == "function" then
        build_main_target_list(current_activity, nil)
    elseif type(xg_draw_window) == "function" then
        xg_draw_window()
    end
end

local function strike_row(n, k)
    local e = main_target_list and main_target_list[n]
    if not e or not e.mob then InfoNote("SnD: no target ", tostring(n), ".") return end
    if k and k > 0 then
        local a = e.alts and e.alts[k]
        if not a then InfoNote("SnD: target ", n, " has no area ", k, " in its list.") return end
        if mobarea_strike(e.mob, a.arid) then
            table.remove(e.alts, k)
            e.duplicates = 1 + #e.alts
            InfoNote("SnD: ", a.arid, " struck off ", e.mob, " for good. 'xset mobarea restore ",
                     a.arid, " ", e.mob, "' brings it back.")
            if type(xg_draw_window) == "function" then xg_draw_window() end
        end
        return
    end
    if not e.arid or e.arid == "-1" then InfoNote("SnD: target ", n, " has no area to strike.") return end
    local arid = e.arid
    if mobarea_strike(e.mob, arid) then
        InfoNote("SnD: ", arid, " struck off ", e.mob, " for good. 'xset mobarea restore ",
                 arid, " ", e.mob, "' brings it back.")
        rebuild_after_strike()
    end
end

-- 'xset mobarea ...' (wildcards.args)
function xset_mobarea(name, line, wildcards)
    local args = Trim(tostring(type(wildcards) == "table" and wildcards.args or ""))
    local verb, rest = args:match("^(%S+)%s*(.-)$")
    verb = (verb or ""):lower()
    -- Rows are numbered in the list on screen, which may be the other activity's.
    if (verb == "strike" or verb == "use" or verb == "toggle") and rest:match("^%d")
    and type(reconcile_activity_with_focused_tab) == "function" then
        reconcile_activity_with_focused_tab()
    end

    if verb == "strike" then
        local n, k = rest:match("^(%d+)%s*(%d*)$")
        if n then strike_row(tonumber(n), tonumber(k)) return end
        local zone, mob = rest:match("^(%S+)%s+(.+)$")
        if not zone then
            InfoNote("Usage: xset mobarea strike <row> [<area number>]  |  <area> <mob name>")
            return
        end
        if mobarea_strike(mob, zone) then
            InfoNote("SnD: ", zone, " struck off ", mob, " for good.")
            rebuild_after_strike()
        end
    elseif verb == "restore" then
        local zone, mob = rest:match("^(%S+)%s+(.+)$")
        if not zone then InfoNote("Usage: xset mobarea restore <area>|all <mob name>") return end
        if mobarea_unstrike(mob, zone ~= "all" and zone or nil) then
            InfoNote("SnD: ", zone == "all" and "every area" or zone, " restored for ", mob, ".")
            rebuild_after_strike()
        end
    elseif verb == "list" or verb == "" then
        local rows = mobarea_strikes(rest ~= "" and rest or nil)
        if #rows == 0 then InfoNote("SnD: no areas are struck off any mob.") return end
        InfoNote("SnD: areas struck off:")
        for _, r in ipairs(rows) do InfoNote(string.format("  %-14s %s", r.zone, r.mob)) end
    elseif verb == "use" then
        local n, k = rest:match("^(%d+)%s+(%d+)$")
        if not n then InfoNote("Usage: xset mobarea use <row> <area number>") return end
        if not target_use_alt(tonumber(n), tonumber(k)) then
            InfoNote("SnD: target ", n, " has no area ", k, " in its list.")
            return
        end
        if type(xg_draw_window) == "function" then xg_draw_window() end
        Execute("xcp " .. n)
    elseif verb == "toggle" then
        local e = main_target_list and main_target_list[tonumber(rest)]
        if e and e.mob then
            local key = e.mob:lower()
            target_alts_open[key] = not target_alts_open[key] or nil
            if type(xg_draw_window) == "function" then xg_draw_window() end
        end
    else
        InfoNote("Usage: xset mobarea strike|restore|list|use  (xhelp mobarea)")
    end
end

-- The School of Horror's second half ("Outer Space", area sohtwo) shares its
-- name with the first, so the game's area name alone fits both. Its mobs are
-- recognizable: the built-in keyword list and the player's own keywords name
-- them under sohtwo, and a sighting in the room "Outer Space" is the same.
local function is_sohtwo_mob(snddb, mob)
    local name = tostring(mob):lower()
    if type(SND_KEYWORD_DEFAULTS) == "table" then
        for known in pairs(SND_KEYWORD_DEFAULTS.sohtwo or {}) do
            if known:lower() == name then return true end
        end
    end
    local yes = false
    pcall(function()
        for _ in snddb:nrows("SELECT 1 FROM mob_keywords WHERE zone='sohtwo' AND mob_name=" ..
                             fixsql(mob) .. " COLLATE NOCASE LIMIT 1") do yes = true end
        if not yes then
            for _ in snddb:nrows("SELECT 1 FROM mob_sightings WHERE zone='sohtwo' AND mob=" ..
                                 fixsql(name) .. " AND room_name='Outer Space' LIMIT 1") do yes = true end
        end
    end)
    return yes
end

-- Build a target list using area-level lookups (area CP or dead mobs).
function build_area_targets(cp_gq)
    local list = (cp_gq == "cp") and cp_check_list or gq_check_list
    local t, unlikely = {}, {}

    if not mapper_db_file then return t end
    local mapdb = sqlite3.open(mapper_db_file)
    local snddb = db_open()

    local ok, err = pcall(function()
    for _, v in ipairs(list) do
        local dead  = v.is_dead
        local possibilities = {}
        local areas_sql     = {}

        -- Mapper lookup: area by name (case-insensitive).
        for row in mapdb:nrows(
            "SELECT uid AS arid, name AS area_name FROM areas " ..
            "WHERE LOWER(name) = LOWER(" .. fixsql(v.loc) .. ") ORDER BY uid"
        ) do
            possibilities[#possibilities+1] = {
                mob=v.mob, arid=row.arid, qty=v.qty,
                is_dead=dead, link_type="area"
            }
            areas_sql[#areas_sql+1] = fixsql(row.arid)
        end

        -- Fallback: areaNameXref lookup.
        if #possibilities == 0 then
            local key = area_key_from_name(v.loc)
            if key then
                for row in mapdb:nrows(
                    "SELECT uid AS arid FROM areas WHERE uid=" .. fixsql(key) .. " LIMIT 1"
                ) do
                    possibilities[#possibilities+1] = {
                        mob=v.mob, arid=row.arid, qty=v.qty,
                        is_dead=dead, link_type="area"
                    }
                    areas_sql[#areas_sql+1] = fixsql(row.arid)
                end
            end
        end

        -- A mob that lives in Outer Space is in sohtwo, not in soh, whatever
        -- the shared area name suggests: no guessing from sightings, no 'unknown'.
        if #possibilities > 1 then
            local has_soh, two
            for _, p in ipairs(possibilities) do
                if p.arid == "soh" then has_soh = true elseif p.arid == "sohtwo" then two = p end
            end
            if has_soh and two and is_sohtwo_mob(snddb, v.mob) then
                possibilities = { two }
                areas_sql     = { fixsql("sohtwo") }
            end
        end

        -- One row per mob (see group_candidates): the area that fits best, the
        -- others in its list. Each carries its best kill room.
        if #possibilities > 0 then
            for _, entry in ipairs(possibilities) do
                for row in snddb:nrows(
                    "SELECT roomid, kill_count FROM mob_kills " ..
                    "WHERE mob=" .. fixsql(v.mob:lower()) ..
                    " AND zone=" .. fixsql(entry.arid) ..
                    " ORDER BY kill_count DESC LIMIT 1"
                ) do
                    entry.roomid  = row.roomid
                    entry.kills   = row.kill_count
                end
                for row in snddb:nrows(
                    "SELECT COUNT(*) AS n FROM mob_kills " ..
                    "WHERE mob=" .. fixsql(v.mob:lower()) ..
                    " AND zone=" .. fixsql(entry.arid)
                ) do
                    entry.results = row.n
                end
            end
            local main = group_candidates(snddb, v.mob, nil, possibilities, nil)
            if main then
                t[#t+1] = main
            else
                t[#t+1] = {mob=v.mob, location=v.loc, arid="-1", qty=v.qty,
                           is_dead=dead, link_type="unknown", struck_all=true}
            end
        else
            -- Unknown location.
            t[#t+1] = {
                mob=v.mob, location=v.loc, arid="-1",
                qty=v.qty, is_dead=dead, link_type="unknown"
            }
        end
    end
    end)  -- end pcall

    snddb:close()
    mapdb:close()

    if not ok then
        ErrorNote("SnD: build_area_targets: " .. tostring(err))
    end

    for _, mob in ipairs(unlikely) do t[#t+1] = mob end
    for _, v   in ipairs(t)        do v.kw = gmkw(v.mob, v.arid) end
    return t
end

-- Parse per-area level overrides from settings.
-- Format stored: "sohtwo:120:250,anotherarea:1:200" (arid:min:max).
-- Returns a table {arid -> {min, max}}.
local function get_level_overrides()
    local s = snd_get_setting("area_level_overrides", "") or ""
    local t = {}
    for entry in s:gmatch("[^,]+") do
        local arid, mn, mx = entry:match("^([^:]+):(%d+):(%d+)$")
        if arid then t[arid] = {tonumber(mn), tonumber(mx)} end
    end
    return t
end

-- Extra levels at which an area's rooms are considered, on top of its normal
-- range: 'xset area edit <key> include <level|range>'. Kept in the settings,
-- not the areas table, so base areas can have them too. Stored like the
-- overrides, "arid:min:max,...". No level buffer applies to these.
local BUILTIN_LEVEL_INCLUDES = {
    prosper = { {200, 201} },   -- the theatre, far above the island's range
}

local function stored_level_includes()
    local t = {}
    for entry in (snd_get_setting("area_level_includes", "") or ""):gmatch("[^,]+") do
        local arid, mn, mx = entry:match("^([^:]+):(%d+):(%d+)$")
        if arid then t[#t+1] = {arid, tonumber(mn), tonumber(mx)} end
    end
    return t
end

local function area_includes_level(arid, level, stored)
    for _, r in ipairs(BUILTIN_LEVEL_INCLUDES[arid] or {}) do
        if level >= r[1] and level <= r[2] then return true end
    end
    for _, r in ipairs(stored) do
        if r[1] == arid and level >= r[2] and level <= r[3] then return true end
    end
    return false
end

local function range_text(mn, mx)
    return mn == mx and tostring(mn) or (mn .. "-" .. mx)
end

-- Alias handler: 'xset area edit <key> include [<level>|<min>-<max>|clear]'
function xset_area_edit_include(name, line, wildcards)
    local key = tostring(wildcards.key or ""):lower()
    local arg = Trim(tostring(wildcards.range or "")):lower()

    local db, known = db_open(), false
    for _ in db:nrows("SELECT 1 FROM areas WHERE key=" .. fixsql(key)) do known = true end
    db_close(db)
    if not known then
        UsageNote("SnD: Area '" .. key .. "' not found.")
        return
    end

    local stored, kept, mine = stored_level_includes(), {}, {}
    for _, r in ipairs(stored) do
        local text = r[1] .. ":" .. r[2] .. ":" .. r[3]
        if r[1] == key then mine[#mine+1] = r else kept[#kept+1] = text end
    end

    if arg == "" then
        local shown = {}
        for _, r in ipairs(BUILTIN_LEVEL_INCLUDES[key] or {}) do
            shown[#shown+1] = range_text(r[1], r[2]) .. " (built in)"
        end
        for _, r in ipairs(mine) do shown[#shown+1] = range_text(r[2], r[3]) end
        InfoNote("SnD: extra levels for '", key, "': ",
                 #shown > 0 and table.concat(shown, ", ") or "none", ".")
        InfoNote("SnD: Usage: xset area edit ", key, " include <level|min-max|clear>")
        return
    end

    if arg == "clear" then
        snd_set_setting("area_level_includes", table.concat(kept, ","), true)
        InfoNote("SnD: your extra levels for '", key, "' are cleared.")
        return
    end

    local mn, mx = arg:match("^(%d+)%s*%-%s*(%d+)$")
    if not mn then mn = arg:match("^(%d+)$"); mx = mn end
    mn, mx = tonumber(mn), tonumber(mx)
    if not mn or mn < 1 or mx > 300 or mn > mx then
        UsageNote("SnD: give a level or a range, e.g. 'include 201' or 'include 200-201'.")
        return
    end

    for _, r in ipairs(mine) do
        if r[2] ~= mn or r[3] ~= mx then kept[#kept+1] = key .. ":" .. r[2] .. ":" .. r[3] end
    end
    kept[#kept+1] = key .. ":" .. mn .. ":" .. mx
    snd_set_setting("area_level_includes", table.concat(kept, ","), true)
    InfoNote("SnD: '", key, "' rooms are now also searched at level ",
             range_text(mn, mx), ". Run 'cp check' or 'gq check' to rebuild the list.")
end

-- The levels an activity's targets are chosen for: a campaign's level taken,
-- or a gquest's level range (its effective level when the range is unknown).
-- Returns lo, hi, or nil when nothing is known yet.
local function activity_level_range(cp_gq)
    if cp_gq == "gq" then
        local lo = tonumber(gq_info_minlvl) or 0
        local hi = tonumber(gq_info_maxlvl) or 0
        if lo > 0 and hi >= lo then return lo, hi end
        local eff = tonumber(gq_info_efflvl) or 0
        if eff > 0 then return eff, eff end
        return nil
    end
    local level = tonumber(cp_info_level) or 0
    if level > 0 then return level, level end
    return nil
end

-- Build a target list using room-level lookups (room CP with live mobs).
function build_room_targets(cp_gq)
    local list         = (cp_gq == "cp") and cp_check_list or gq_check_list
    local level_taken  = (cp_gq == "cp")
        and tonumber(cp_info_level)
        or  tonumber(gq_info_efflvl) or 0
    -- A gquest's targets come from its whole level range, not its midpoint.
    local level_lo, level_hi = activity_level_range(cp_gq)

    -- Zero is "we were never told", not "level zero".  The level comes from
    -- 'cp info' / 'gq info' and nothing else -- 'cp check' and 'gq check' do
    -- not carry it -- so it is absent for a whole campaign whenever the info
    -- was not parsed: a gquest joined before the plugin loaded, or the first
    -- one after installing.
    --
    -- Filtering on it anyway rejected every candidate area, since no area has
    -- a minimum level of zero, and every room target came out as "unknown
    -- location": red, unclickable, no area.  The list looked broken rather
    -- than unfiltered, and re-running the check could not fix it because the
    -- check is not where the level comes from.
    --
    -- An unknown level now filters nothing.  Too many targets is a far better
    -- failure than none, and it is visibly a smaller lie.
    local level_known = level_taken and level_taken > 0

    local high, low, ig = {}, {}, {}
    local level_overrides = get_level_overrides()
    local level_includes  = stored_level_includes()
    local lvl_buf         = tonumber(snd_get_setting("level_buffer", "25")) or 25
    -- A common room name matches many rooms of one area: look each area, and
    -- each mob's tag there, up once per build (mob_has_tag opens a connection).
    local area_rows, levelok_tags = {}, {}

    if not mapper_db_file then return high, ig end
    local mapdb = sqlite3.open(mapper_db_file)
    local snddb = db_open()

    -- table.sort is not stable: rows of one area keep the game's order.
    local area_sorter = function(a, b)
        if a.arid == b.arid then return a._seq < b._seq end
        if a.arid == "-1" then return false
        elseif b.arid == "-1" then return true
        else return a.arid < b.arid end
    end

    for _, v in ipairs(list) do
        local dead        = v.is_dead
        -- A dead mob keeps its room: 'xcp N' goes there whatever the check said.
        local link_type   = "room"
        local possibilities = {}
        local areas_sql   = {}

        -- Room lookup in mapper.
        --
        -- No join to the mapper's areas table. It used to be an INNER JOIN,
        -- which read as harmless because the area key it returned was the
        -- room's own r.area by the join condition, and the area name it also
        -- selected was never used -- so the join contributed nothing but a
        -- requirement that the area have a row of its own. Mapper databases
        -- carried over from years of earlier plugins do not always have one
        -- for every area they have rooms in, and every room in such an area
        -- was dropped here and reported as an unknown location.
        for row in mapdb:nrows(
            "SELECT uid AS roomid, name AS room_name, area AS arid FROM rooms " ..
            "WHERE name = " .. fixsql(v.loc) .. " ORDER BY area"
        ) do
            local area = area_rows[row.arid]
            if not area then
                area = { min = 1, max = 201, noquest = false }
                -- Look up level range from areas table.
                for ar in snddb:nrows(
                    "SELECT minlvl, maxlvl, noquest FROM areas WHERE key=" .. fixsql(row.arid) .. " LIMIT 1"
                ) do
                    area.min = ar.minlvl
                    area.max = ar.maxlvl
                    area.noquest = tonumber(ar.noquest) == 1
                end
                -- Apply per-area override if configured.
                local ov = level_overrides[row.arid]
                if ov then area.min = ov[1]; area.max = ov[2] end
                if level_known and level_lo then
                    for lvl = level_lo, math.min(level_hi, 300) do
                        if area_includes_level(row.arid, lvl, level_includes) then area.included = true; break end
                    end
                end
                area_rows[row.arid] = area
            end
            local lvl_min, lvl_max = area.min, area.max
            local noquest, included = area.noquest, area.included

            -- 'levelok' overrides the level-range check entirely for mobs known
            -- to be outside their zone's normal range (e.g. a level-40 mob in an
            -- otherwise level-90+ area) -- otherwise a genuinely-present room
            -- match gets silently discarded before we ever check the room name.
            local tag_key  = tostring(v.mob):lower() .. "\0" .. tostring(row.arid)
            local level_ok = levelok_tags[tag_key]
            if level_ok == nil then
                level_ok = mob_has_tag(v.mob, row.arid, "levelok") and true or false
                levelok_tags[tag_key] = level_ok
            end
            -- noquest areas (clan halls, unlevelled areas) never hold targets, as
            -- 'xset area edit <key> noquest' says. The game never picks a target from
            -- an area whose range starts above the level; the buffer allows mobs above
            -- their area's range.
            if not noquest
            and (level_ok or included or not level_known or not level_lo
                 or (level_hi >= lvl_min and level_lo <= (lvl_max + lvl_buf))) then
                possibilities[#possibilities+1] = {
                    mob=v.mob, arid=row.arid,
                    roomid=tonumber(row.roomid), roomName=row.room_name,
                    qty=v.qty, is_dead=dead,
                    results=0, kills=-1,
                    minlvl=lvl_min, maxlvl=lvl_max,
                    link_type=link_type, included=included,
                    room_when_alive = dead == "yes" or nil,
                }
                areas_sql[#areas_sql+1] = fixsql(row.arid)
            else
                ig[#ig+1] = {
                    mob=v.mob, arid=row.arid,
                    roomid=tonumber(row.roomid), roomName=row.room_name,
                    qty=v.qty, is_dead=dead,
                    results=0, kills=-1,
                    minlvl=lvl_min, maxlvl=lvl_max,
                    link_type="ignored",
                }
            end
        end

        -- One row per mob. The areas that fit it are ranked (group_candidates);
        -- the best is the row and the rest wait in its list.
        if #possibilities > 0 then
            local main = group_candidates(snddb, v.mob, v.loc, possibilities,
                                          level_known and level_taken or nil)
            if main then
                high[#high+1] = main
            else
                -- Every area that fits was struck off for this mob.
                high[#high+1] = {mob=v.mob, arid="-1", location=v.loc, qty=v.qty,
                                 is_dead=dead, link_type="unknown", struck_all=true}
            end
        else
            -- No room match. A room-name campaign lists a target's area instead
            -- of its room while the target is dead (help campaign), and 'cp
            -- info' does not say so; a location naming an area is that area.
            local arid = nil
            for row in mapdb:nrows(
                "SELECT uid AS arid FROM areas " ..
                "WHERE LOWER(name)=LOWER(" .. fixsql(v.loc) .. ") LIMIT 1"
            ) do
                arid = row.arid
            end
            arid = arid or area_key_from_name(v.loc)
            if arid then
                high[#high+1] = {mob=v.mob, arid=arid, qty=v.qty,
                                 is_dead=dead, link_type="area"}
            else
                high[#high+1] = {mob=v.mob, arid="-1", location=v.loc,
                                 qty=v.qty, is_dead=dead, link_type="unknown"}
            end
        end
    end

    for _, group in ipairs{ ig, high, low } do
        for i, e in ipairs(group) do e._seq = i end
    end
    table.sort(ig,   area_sorter)
    table.sort(high, area_sorter)
    table.sort(low,  area_sorter)

    for _, v in ipairs(low)  do high[#high+1] = v end

    snddb:close()
    mapdb:close()

    for _, v in ipairs(high) do v.kw = gmkw(v.mob, v.arid) end
    return high, ig
end

-- ─── DISPLAY ──────────────────────────────────────────────────────────────────

-- Print clickable target links into the MUD output window.
function print_target_links(list)
    if snd_get_setting("silent_mode", "off") == "on" then return end

    -- Ignored rooms: always log to the debug file; show on screen only in debug mode.
    if #room_targets_ignored > 0 then
        if type(debug_log_write) == "function" then
            debug_log_write("DEBUG", string.format(
                "Ignored room targets (%d):", #room_targets_ignored
            ))
            for _, v in ipairs(room_targets_ignored) do
                debug_log_write("DEBUG", string.format(
                    "  (lvl %d-%d) %s - '%s' (%s)",
                    v.minlvl or 0, v.maxlvl or 0,
                    v.mob, v.roomName or "?", v.arid
                ))
            end
        end
        if type(snd_get_setting) == "function"
        and snd_get_setting("debug_mode", "off") == "on" then
            print_room_links_ignored()
        end
    end

    if #list == 0 then
        InfoNote("   No target items to show.")
        return
    end

    local alt_bg = snd_get_setting("color_alternating_row", "#0C0C1A")
    local shown_express = false
    ColourNote("#808080", "", string.rep("-", 80))

    for i, v in ipairs(list) do
        local is_current  = current_target
            and current_target.name == v.mob
            and current_target.area == v.arid
        local color       = color_for_target(v, is_current)
        local bg          = (i % 2 == 0) and alt_bg or ""
        -- Express targets carry a leading asterisk, as they did in 5.99.
        -- The destination column already says "Mob " for them, but that is a
        -- distinction nobody reads as "express" -- and when xcp behaves oddly
        -- on one, being unable to tell which targets are express is the
        -- difference between a useful report and a guess.
        local is_express  = (v.link_type == "room") and is_express_target(v)
        if is_express then shown_express = true end
        local mob_text    = string.format("%s%s%s%s",
            favorite_star_for(v.arid) and "[*] " or "",
            (v.is_dead == "no") and "" or (v.repop and "[repop] " or "[D] "),
            is_express and "*" or "", v.mob)
        local marks, codes, legend = target_tag_marks(v), {}, ""
        for k, m in ipairs(marks) do
            codes[k] = m.code
            legend = legend .. "\n" .. m.code .. " " .. m.text
        end
        if #codes > 0 then
            local lead  = mob_text:sub(1, #mob_text - #v.mob)
            local block = "{" .. table.concat(codes, " ") .. "} "
            -- Keep the name readable: count the marks rather than list them.
            local width = v.unlikely and 28 or 32
            if #codes > 1 and #lead + #block + math.min(#v.mob, 16) > width then
                block = "{" .. codes[1] .. "+" .. (#codes - 1) .. "} "
            end
            mob_text = lead .. block .. v.mob
        end
        local arid_str    = tostring(v.arid):sub(1, 10)
        local tooltip     = "Target mob " .. i .. " - " .. mob_text .. legend
        if is_express then
            tooltip = tooltip .. "\n* express: goes straight to the room you " ..
                      "have killed it in, not the area entrance."
        end
        mob_text          = ellipsify(mob_text, 32)

        -- Destination type: "Mob " = go navigates to mob's kill room (express),
        --                   "Area" = go navigates to area start room only.
        local dest_type, dest_color
        if v.link_type == "area" then
            dest_type  = "Area"
            dest_color = "#808080"
        elseif is_express then
            dest_type  = "Mob "
            dest_color = "#FFD700"
        elseif v.link_type == "room" then
            dest_type  = "Area"
            dest_color = "#808080"
        else
            dest_type  = "----"
            dest_color = "#404040"
        end

        if v.link_type == "area" then
            local txt = string.format("%2d  %-32s - %-10s  ", i, mob_text, arid_str)
            Hyperlink("xcp " .. i, txt, tooltip, color, bg, 0, 1)
            Hyperlink("xcp " .. i, dest_type, tooltip, dest_color, bg, 0, 1)
            Hyperlink("roomnote area " .. v.arid,
                string.format("  %-29s", "[notes]"),
                "Notes for " .. v.arid,
                (v.is_dead == "yes") and "#006000" or "lightgreen", bg, 0, 1)

        elseif v.link_type == "room" and v.unlikely then
            Hyperlink("xcp " .. i, string.format("%2d  ", i), tooltip, color, bg, 0, 1)
            Hyperlink("xcp " .. i, "(U) ", tooltip,
                snd_get_setting("color_unlikely_tag", "#0000CD"), bg, 0, 1)
            Hyperlink("xcp " .. i, dest_type, tooltip, dest_color, bg, 0, 1)
            local rt  = string.format("'%s'", ellipsify(target_room_label(v) or "", 27))
            local txt = string.format("%-28s - %-10s  %-29s",
                ellipsify(mob_text, 28), arid_str, rt)
            Hyperlink("xcp " .. i, txt, tooltip, color, bg, 0, 1)

        elseif v.link_type == "room" then
            local rt  = string.format("'%s'", ellipsify(target_room_label(v) or "", 27))
            local txt = string.format("%2d  %-32s - %-10s  ", i, mob_text, arid_str)
            Hyperlink("xcp " .. i, txt, tooltip, color, bg, 0, 1)
            Hyperlink("xcp " .. i, dest_type, tooltip, dest_color, bg, 0, 1)
            Hyperlink("xcp " .. i, string.format("  %-29s", rt), tooltip, color, bg, 0, 1)

        elseif v.link_type == "unknown" then
            local loc = ellipsify(v.location or "?", 30)
            local txt = string.format("%2d  %-32s - unknown: '%s'%s  ",
                i, mob_text, loc, string.rep(" ", 30 - #loc))
            -- Space command: no navigation for unknown-location targets; row is display-only.
            Hyperlink(" ", txt, "Location not in mapper database", color, bg, 0, 1)
            Hyperlink(" ", dest_type, "Location not in mapper database", dest_color, bg, 0, 1)
        end

        -- Room link annotation: shown after the main line when configured.
        if v.rlink_note then
            ColourTell("#5858CC", bg, "  {" .. v.rlink_note .. "}")
        end

        -- Other areas the mob could be in: click one to go there.
        if v.alts and #v.alts > 0 then
            ColourTell("#808080", bg, "  also:")
            for k, a in ipairs(v.alts) do
                Hyperlink("xset mobarea use " .. i .. " " .. k, " " .. tostring(a.arid),
                    "Go to " .. tostring(a.arid) .. " (" .. tostring(a.ev_text or "") .. ")",
                    "#7090B0", bg, 0, 1)
            end
            Hyperlink("xset mobarea list", " [strike: xset mobarea strike " .. i .. " <n>]",
                "Never offer one of these areas for this mob again", "#505050", bg, 0, 1)
        end

        -- Hop count from previous stop (set by optimize_target_order).
        if v.path_hops then
            local hops_str = v.path_hops < 99999 and tostring(v.path_hops) .. (v.path_linked and "*" or "") or "?"
            ColourTell("#4488AA", bg, "  " .. hops_str .. "h")
        end

        print("")
    end

    ColourNote("#808080", "", string.rep("-", 80))
    ColourNote("#808080", "", "Type 'xcp <index>' or click a link to go to that target.")
    if shown_express then
        ColourNote("#808080", "", "* express — goes straight to a known kill " ..
                   "room rather than the area entrance.")
    end
end

-- Print ignored targets (out-of-level-range room CP results).
function print_room_links_ignored()
    ColourNote("#808080", "", string.rep("-", 80))
    for _, v in ipairs(room_targets_ignored) do
        local txt = string.format(" ** Ignoring (level %d-%d): %s - '%s' (%s)",
            v.minlvl, v.maxlvl, v.mob, v.roomName or "?", v.arid)
        if v.roomid then
            Hyperlink("xmapper move " .. v.roomid, txt,
                "Move to room " .. v.roomid, "#002460", "", 0, 1)
            print("")
        else
            ColourNote("#002460", "", txt)
        end
    end
end

-- ─── TARGET STATE API ─────────────────────────────────────────────────────────

function has_target()
    return current_target ~= nil
end

function has_activity_target()
    return current_target ~= nil
        and (current_target.activity == "cp"
          or current_target.activity == "gq"
          or current_target.activity == "quest")
end

function has_active_quest()
    return quest_target and quest_target.qstat == "2"
end

function is_quest_mob_targeted()
    return current_target ~= nil and current_target.activity == "quest"
end

function is_cp_or_gq_mob_targeted()
    return current_target ~= nil
        and (current_target.activity == "cp" or current_target.activity == "gq")
end

function target_matches_current_target(target, index)
    if not current_target then return false end
    if target.mob       ~= current_target.name     then return false end
    if target.roomName  ~= current_target.room_name then return false end
    if target.arid      ~= current_target.area      then return false end
    if current_activity ~= current_target.activity  then return false end
    if index and index  ~= current_target.index     then return false end
    return true
end

function set_target_from_main_target_list(index, keyword)
    local target = main_target_list[index]
    if not target then return end
    keyword = keyword or target.kw
    change_target({
        name      = target.mob,
        keyword   = keyword,
        room_name = target.roomName,
        index     = index,
        area      = target.arid,
        activity  = current_activity,
    })
end

function set_target_from_quest(qt)
    -- Special-case SoH2 outer-space rooms.
    if qt.room == "Outer Space" and qt.areaName == "The School of Horror" then
        qt.arid = "sohtwo"
    end

    -- Look up the mapper room ID so navigation can path directly to the room.
    local roomid = nil
    if mapper_db_file and (qt.room or "") ~= "" then
        local ok = pcall(function()
            local mapdb = sqlite3.open(mapper_db_file)
            -- Prefer exact area-key match (fast path).
            if (qt.arid or "") ~= "" then
                for row in mapdb:nrows(
                    "SELECT r.uid FROM rooms r " ..
                    "INNER JOIN areas a ON r.area = a.uid " ..
                    "WHERE r.name = " .. fixsql(qt.room) ..
                    " AND a.uid = "   .. fixsql(qt.arid) ..
                    " LIMIT 1"
                ) do
                    roomid = tonumber(row.uid)
                end
            end
            -- Fallback: match by area display name (handles cases where arid
            -- resolution via area_key_from_name() did not find a mapper key).
            if not roomid and (qt.areaName or "") ~= "" then
                for row in mapdb:nrows(
                    "SELECT r.uid, r.area FROM rooms r " ..
                    "INNER JOIN areas a ON r.area = a.uid " ..
                    "WHERE r.name = "          .. fixsql(qt.room) ..
                    " AND LOWER(a.name) = LOWER(" .. fixsql(qt.areaName) .. ")" ..
                    " LIMIT 1"
                ) do
                    roomid = tonumber(row.uid)
                    -- The room says which area it is in. The name lookup can
                    -- hand back a display name or a stale key instead, and
                    -- searching rooms by that finds nothing.
                    if row.area and row.area ~= "" then qt.arid = row.area end
                end
            end
            mapdb:close()
        end)
        if ok then
            if roomid then
                DebugNote("SnD: quest room lookup: '" .. qt.room .. "' → roomid " .. roomid)
            else
                DebugNote("SnD: quest room lookup: '" .. qt.room .. "' not found in mapper")
            end
        else
            DebugNote("SnD: quest room lookup failed (mapper DB error)")
        end
    end

    qt.keyword = gmkw(qt.mob, qt.arid)

    change_target({
        name      = qt.mob,
        keyword   = qt.keyword,
        room_name = qt.room,
        roomid    = roomid,
        area      = qt.arid,
        activity  = "quest",
    })
end

-- A target the player named directly, via 'qw <mob>' or 'ht <mob>', rather
-- than one picked off the campaign list.
--
-- `name` matters: it is what the rest of the plugin prints when it refers to
-- "the mob you are targeting", and it was left unset here. Killing a campaign
-- mob while one of these was current then hit
-- ".. current_target.name" with nil and threw, which also poisoned the trigger
-- so the window stopped updating for the rest of the session. The typed
-- keyword is the only name we have, and it is what the player called it.
function set_adhoc_target(keyword)
    change_target({
        name     = keyword,
        keyword  = keyword,
        area     = gmcp("room.info.zone") or "",
    })
end

function clear_target()
    change_target(nil)
end

function change_target(new_target)
    if are_targets_identical(current_target, new_target) then
        DebugNote("SnD: change_target: target unchanged")
        return
    end
    current_target = new_target
    if new_target then
        BroadcastPlugin(1, "target_changed")
    else
        BroadcastPlugin(2, "target_cleared")
    end
end

function update_target_keyword(new_keyword)
    if not current_target then return end
    current_target.keyword = new_keyword
    BroadcastPlugin(3, "keyword_changed")
end

function are_targets_identical(a, b)
    if a == b then return true end
    if not a or not b then return false end
    return a.name     == b.name
       and a.keyword  == b.keyword
       and a.room_name== b.room_name
       and a.area     == b.area
       and a.activity == b.activity
       and a.index    == b.index
end

function target_as_json()
    return json.encode(current_target)
end

-- ─── CP/GQ CAPTURE HELPERS ────────────────────────────────────────────────────

-- Concatenate style-run text fields from one captured output line.
-- MUSHclient passes styles as {[1]={text="..",textcolour=..}, [2]=...}.
local function styles_to_text(line_styles)
    local parts = {}
    for _, run in ipairs(line_styles) do
        if run.text then parts[#parts+1] = run.text end
    end
    return table.concat(parts)
end

-- Re-emit a captured (and gagged) block of lines to the output window with
-- their original colors intact.  Used when a capture that was hidden by
-- omit_response_from_output turns out to contain output the player should see
-- (e.g. "You are not currently on a campaign").
-- With 'config echocommands' on, the capture also holds the game's
-- "You entered: ..." echoes of the command and the closing echo tag; they
-- are not output the player asked for, so they are not replayed.
local function replay_captured_styles(captured_styles)
    for _, line_styles in ipairs(captured_styles) do
        if not styles_to_text(line_styles):match("^You entered: ") then
            for _, run in ipairs(line_styles) do
                if run.text then
                    ColourTell(
                        RGBColourToName(run.textcolour),
                        RGBColourToName(run.backcolour),
                        run.text
                    )
                end
            end
            print("")
        end
    end
end

-- ─── CAPTURE TIMEOUT ─────────────────────────────────────────────────────────

-- Capture.untagged_output fires this only when a capture genuinely times out:
-- the library nils the timeout callback as soon as the end tag is seen, so a
-- successful capture never reaches here.
--
-- Every capture below clears the target list and redraws BEFORE sending its
-- command, so a timeout used to leave an empty CP/GQ tab with nothing said
-- about why -- indistinguishable from "you have no targets". Say what
-- happened and what to run again.
local function capture_timeout(what, retry_cmd)
    return function()
        ErrorNote("SnD: '" .. what .. "' did not finish within 20 seconds.")
        InfoNote("SnD: The target list may be empty or stale — run '" ..
                 retry_cmd .. "' to try again.")
        if type(xg_draw_window) == "function" then xg_draw_window() end
    end
end

-- ─── CP INFO ─────────────────────────────────────────────────────────────────

-- Send "cp info" and capture the full response via echo bookmarks.
-- Capture.untagged_output handles paging, compact, and prompt mode.
function do_cp_info()
    cp_info_list         = {}
    main_target_list     = {}
    room_targets_ignored = {}
    if type(xg_draw_window) == "function" then xg_draw_window() end
    Capture.untagged_output(
        "cp info",
        true,                -- no_command_echo: suppress the sent line
        false,               -- omit_response_from_output: show output to user
        false,               -- no_prompt_after
        on_cp_info_captured, -- callback(captured_styles, start_line, end_line)
        false,               -- send_via_execute
        capture_timeout("cp info", "xcp"),   -- timeout_callback
        20                   -- timeout_duration (seconds)
    )
end

-- ── When the campaign ends ──────────────────────────────────────────────────
-- A campaign lasts 168 hours. One that runs out while the player is away gets
-- no message, so the saved level has to know when to stop being shown.
local CP_LASTS_SECS = 168 * 3600

function cp_set_deadline(when)
    snd_set_setting("cp_deadline", tostring(math.floor(when or 0)), false)
end

-- "6 days, 22 hours and 53 minutes" -> seconds, or nil.
local function time_left_seconds(text)
    local total, found = 0, false
    for unit, secs in pairs{ day = 86400, hour = 3600, minute = 60, second = 1 } do
        local n = tonumber(text:match("(%d+) " .. unit))
        if n then total, found = total + n * secs, true end
    end
    return found and total or nil
end

-- The level to show as "campaign taken at", or 0 when there is none or that
-- campaign's time is up.
function cp_shown_level()
    local level = tonumber(cp_info_level) or 0
    if level <= 0 then return 0 end
    if not get_current_char_id() then return level end
    local deadline = tonumber(snd_get_setting("cp_deadline", "0")) or 0
    if deadline <= 0 then
        -- Saved by an older version. Count from the start on record, or from
        -- now: either way it is gone within 168 hours. 'cp info' corrects it.
        local started = type(history_open_cp_start) == "function"
                        and history_open_cp_start(level) or nil
        deadline = (started or os.time()) + CP_LASTS_SECS
        cp_set_deadline(deadline)
    end
    if os.time() >= deadline then return 0 end
    return level
end

-- Nothing else need happen when the time runs out, so a timer redraws then.
local _level_last_shown = nil

function cp_expiry_tick()
    cp_sh_timer_tick()
    if type(cp_warning_tick) == "function" then cp_warning_tick() end
    local level = cp_shown_level()
    local gone = level == 0 and (_level_last_shown or 0) > 0
    _level_last_shown = level
    if gone and type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Called by Capture once the full "cp info" response has been collected.
function on_cp_info_captured(captured_styles, start_line, end_line)
    for _, ls in ipairs(captured_styles) do
        local text = styles_to_text(ls)
        -- "Level Taken........: [  201 ]"
        local level = text:match("Level Taken%.+:%s*%[%s*(%d+)%s*%]")
        if level then
            cp_info_level = tonumber(level) or 0
            snd_set_setting("cp_level_taken", tostring(cp_info_level), false)
        end
        -- "Time Left  ........: [ 6 days, 22 hours and 53 minutes ]"
        local left = text:match("Time Left%s*%.+:%s*%[(.-)%]")
        local secs = left and time_left_seconds(left)
        if secs then cp_set_deadline(os.time() + secs) end
        -- "Find and kill 1 * mob name (location)"
        local target = text:match("^Find and kill %d+ %* (.+)$")
        if target then
            local mob, loc = parse_mob_target(target)
            if mob then cp_info_list[#cp_info_list+1] = {mob=mob, loc=loc} end
        end
    end
    cp_info_end()
end

function cp_info_end()
    player_on_cp    = "yes"
    current_activity= "cp"
    area_room_type  = area_room_type_check(cp_info_list)
    _area_type_owner = "cp"
    InfoNote("SnD: cp type: " .. area_room_type .. " (level " .. cp_info_level .. ")")
    if type(xg_draw_window) == "function" then xg_draw_window() end
    DoAfterSpecial(0.1, [[ do_cp_check() ]], sendto.script)
end

-- ─── CP CHECK ────────────────────────────────────────────────────────────────

-- A check asked for during the throttle is sent when it ends, not dropped. The
-- one that follows a kill is what corrects a reply already on its way when the
-- mob died; so is the one that follows 'cp info' (core-11).
local _cp_check_deferred = false

function cp_check_deferred()
    _cp_check_deferred = false
    do_cp_check()
end

function do_cp_check()
    local now = os.clock()
    local wait = 1.0 - (now - last_cp_check)
    if wait > 0 then
        if not _cp_check_deferred then
            _cp_check_deferred = true
            DoAfterSpecial(wait + 0.1, "cp_check_deferred()", sendto.script)
        end
        return
    end
    last_cp_check  = now
    Capture.untagged_output(
        "cp ch",
        true,                 -- no_command_echo
        true,                 -- omit_response_from_output: hide from user
        false,                -- no_prompt_after
        capture_for("cp", on_cp_check_captured), -- callback
        false,                -- send_via_execute
        capture_timeout("cp check", "xcp"),  -- timeout_callback
        20                    -- timeout_duration (seconds)
    )
end

-- Called by Capture once the full "cp ch" response has been collected.
-- Works regardless of 'nohelp' setting — no sentinel line required.
function on_cp_check_captured(captured_styles, start_line, end_line)
    cp_check_list = {}
    local not_on_cp = false
    for _, ls in ipairs(captured_styles) do
        local text = styles_to_text(ls)

        -- Detect "not on a campaign" — bail out cleanly.
        if text:match("You are not currently on a campaign") then
            not_on_cp = true
        end

        -- Parse today's CP completion counts (appear when not on a campaign).
        -- "You have completed N campaign(s) today."
        local n = text:match("You have completed (%d+) campaigns? today%.$")
        if n then
            note_cp_today("today_cp_total", tonumber(n))
            if type(xg_draw_window) == "function" then xg_draw_window() end
        end
        -- "You have completed N campaign(s) today at this superhero."
        local m = text:match("You have completed (%d+) campaigns? today at this superhero%.$")
        if m then
            note_cp_today("today_cp_superhero", tonumber(m))
            if type(xg_draw_window) == "function" then xg_draw_window() end
        end

        -- "You still have to kill * mob name (location)"
        local target = text:match("^You still have to kill %* (.+)$")
        if target then
            DebugNote(string.format("SnD: cp_check raw text=|%s|", text))
            local mob, loc, is_dead = parse_mob_target(target)
            if mob then
                DebugNote(string.format("SnD: cp_check parsed mob=|%s| loc=|%s|", mob, loc or ""))
                cp_check_list[#cp_check_list+1] = {mob=mob, qty=1, loc=loc, is_dead=is_dead}
            end
        end
    end

    if not_on_cp then
        replay_captured_styles(captured_styles)
        player_not_on_cp()
    else
        cp_check_end()
    end
end

function cp_check_end()
    player_on_cp    = "yes"
    -- A reply with a kill list: on a campaign, so no new one yet.
    if not anex_cp_known then
        can_get_new_cp = "no"
        anex_cp_known = true
        if type(anex_status_update) == "function" then anex_status_update() end
    end
    current_activity= "cp"
    local stale = _reply_stale
    local built = build_main_target_list("cp", area_room_type, not stale)
    if type(print_cp_prediction) == "function" then print_cp_prediction() end
    -- 'cp check' is a deliberate look back at the campaign, so it is one of
    -- the two ways back to the cp tab after an explicit quest request took
    -- it (see quest_status_gmcp) -- the other being switching by hand.
    if type(xg_set_active_tab) == "function" then xg_set_active_tab("cp") end
    -- Last, so the tab it picks is not overridden. Only for a list that was
    -- built from a reply new enough to know about every kill.
    if built ~= false and not stale and type(xcp_retry) == "function" then
        xcp_retry("cp")
    end
end

-- ─── GQ INFO ─────────────────────────────────────────────────────────────────

-- Called from gqmsg_joined / gqmsg_started in the XML script block.
-- Only asks. A reply for a gquest that has not started, or is over, carries no
-- targets, so nothing may be cleared before it arrives -- the list on screen can
-- be the campaign's. A reply with targets replaces what it needs to.
function do_gq_info()
    if gqid_joined ~= "-1" then
        send_gq_info(gqid_joined)
    else
        send_gq_info()
    end
end

-- Joined a gquest that has not loaded yet. Not the same as being on it:
-- player_on_gq stays "no" until there are targets.
gq_join_pending = false

function gq_note_joined()
    gq_join_pending = true
    if type(xg_set_active_tab) == "function" then xg_set_active_tab("gq") end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- ── The player's own refresh command ─────────────────────────────────────────
-- The player picks a command (their own alias, say) with 'xset gqrefresh'.
-- It still goes to the game; seeing it go out reloads the gquest list.
local _gq_refresh_at = nil

local function normalise_command(text)
    return (tostring(text or ""):lower():gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

function snd_gq_refresh_command()
    return snd_get_setting("gq_refresh_command", "")
end

-- Returns false when the command cannot be watched. "off" or "" stops watching.
function snd_set_gq_refresh_command(text)
    local cmd = normalise_command(text)
    if cmd == "off" then cmd = "" end
    -- S&D sends these itself, so watching one would never stop.
    if cmd:match("^gq ") or cmd:match("^gquest ") or cmd == "gq" or cmd == "gquest" then
        return false
    end
    snd_set_setting("gq_refresh_command", cmd, true)
    return true
end

-- Called for every command sent to the game.
function snd_gq_refresh_watch(text)
    local cmd = snd_gq_refresh_command()
    if cmd == "" or normalise_command(text) ~= cmd then return end
    if _gq_refresh_at and os.time() - _gq_refresh_at < 2 then return end
    _gq_refresh_at = os.time()
    -- After the player's command has gone, and not from inside the send.
    DoAfterSpecial(0.2, "gq_refresh_quietly()", sendto.script)
end

-- The player's command already shows what it shows; do not print a second copy.
function gq_refresh_quietly()
    if gqid_joined ~= "-1" then
        send_gq_info(gqid_joined, true)
    else
        send_gq_info(nil, true)
    end
end

function send_gq_info(gqid, quiet)
    if debug_gq_mode then
        simulate_send_gq_info(gqid)
        return
    end
    local cmd = gqid and ("gq info " .. gqid) or "gq info"
    Capture.untagged_output(
        cmd,
        true,                -- no_command_echo
        quiet == true,       -- omit_response_from_output: show unless quiet
        false,               -- no_prompt_after
        on_gq_info_captured, -- callback
        false,               -- send_via_execute
        capture_timeout("gq info", "xgq"),   -- timeout_callback
        20                   -- timeout_duration (seconds)
    )
end

-- Called by Capture once the full "gq info" response has been collected.
function on_gq_info_captured(captured_styles, start_line, end_line)
    local pg = { id=nil, targets={}, extended=false, finished=false, efflvl=0 }
    for _, ls in ipairs(captured_styles) do
        local text = styles_to_text(ls)
        -- "Quest Name.........: [ Global quest # 1234 ]"
        local gqid = text:match("Quest Name%.+:%s*%[ Global quest # (%d+) %]")
        if gqid then pg.id = gqid end
        -- "Quest Status.......: [ Extended ]"
        if text:match("Quest Status%.+:%s*%[ Extended %]") then pg.extended = true end
        -- "Quest Status.......: [ Finished ]"
        if text:match("Quest Status%.+:%s*%[ Finished %]") then pg.finished = true end
        -- "Level range........: [  186 ] - [  201 ]"
        local minlvl, maxlvl =
            text:match("Level range%.+:%s*%[%s*(%d+)%s*%]%s*%-%s*%[%s*(%d+)%s*%]")
        if minlvl then
            pg.minlvl = tonumber(minlvl)
            pg.maxlvl = tonumber(maxlvl)
            pg.efflvl = math.floor((pg.minlvl + pg.maxlvl) / 2)
        end
        -- "Kill at least 1 * mob name (location)."
        local qty, target = text:match("^Kill at least (%d+) %* (.+)%.$")
        if qty and target then
            local mob, loc = parse_mob_target(target)
            if mob then table.insert(pg.targets, {mob=mob, qty=qty, loc=loc}) end
        end
    end
    on_gq_info_parsed(pg)
end

-- Process a fully-built gq-info record.  Called from on_gq_info_captured for
-- live output or directly from simulate_send_gq_info in debug mode.
function on_gq_info_parsed(pg)
    if pg.finished then
        DebugNote("SnD: gq info — finished quest, no action.")
        return
    elseif #pg.targets > 0 then
        player_is_on_gq()
        if pg.id ~= gq_history_id then
            -- A different gquest: a target left from the last one is stale.
            if current_target and current_target.activity == "gq"
            and type(xcp_clear_target) == "function" then
                xcp_clear_target(false)
            end
            -- Not after a reload: that would restart the row already open.
            if snd_get_setting("gq_history_id", "-1") ~= pg.id then
                history_start(HISTORY_TYPE_GQ, _snd_gq_seen_id ~= pg.id)
                snd_set_setting("gq_history_id", pg.id, false)
            end
            gq_history_id = pg.id
        end
        gq_info_list   = pg.targets
        gqid_joined    = pg.id
        gqid_started   = pg.id
        gqid_extended  = pg.extended and pg.id or "-1"
        snd_set_setting("gqid_joined",    gqid_joined,   false)
        snd_set_setting("gqid_started",   gqid_started,  false)
        snd_set_setting("gqid_extended",  gqid_extended, false)
        gq_info_efflvl = pg.efflvl
        snd_set_setting("gq_info_efflvl", tostring(gq_info_efflvl), false)
        gq_info_minlvl = pg.minlvl or 0
        gq_info_maxlvl = pg.maxlvl or 0
        area_room_type = area_room_type_check(gq_info_list)
        _area_type_owner = "gq"
        DebugNote("SnD: gq type: ", area_room_type, " (level ", gq_info_efflvl, ")")
        if type(xg_draw_window) == "function" then xg_draw_window() end
        DoAfterSpecial(0.1, "do_gq_check()", sendto.script)
    else
        DebugNote("SnD: gq info — no targets in the reply (not started yet, or not yours).")
    end
end

-- ─── GQ CHECK ────────────────────────────────────────────────────────────────

function do_gq_check()
    if debug_gq_mode then
        gq_check_list = {}
        simulate_send_gq_check()
        return
    end
    Capture.untagged_output(
        "gq ch",
        true,                  -- no_command_echo
        true,                  -- omit_response_from_output: hide from user
        false,                 -- no_prompt_after
        capture_for("gq", on_gq_check_captured),  -- callback
        false,                 -- send_via_execute
        capture_timeout("gq check", "xgq"),  -- timeout_callback
        20                     -- timeout_duration (seconds)
    )
end

-- Called by Capture once the full "gq ch" response has been collected.
-- Works regardless of 'nohelp' setting — no sentinel line required.
function on_gq_check_captured(captured_styles, start_line, end_line)
    gq_check_list = {}
    local not_on_gq, not_started = false, false
    for _, ls in ipairs(captured_styles) do
        local text = styles_to_text(ls)

        -- Detect "not in a global quest" — bail out cleanly.
        if text:match("You are not in a global quest") then
            not_on_gq = true
        end
        if text:match("^Global [Qq]uest # %d+ has not yet started") then
            not_started = true
        end

        -- "You still have to kill N * mob name (location)"
        local qty, target = text:match("^You still have to kill (%d+) %* (.+)$")
        if qty and target then
            DebugNote("SnD: gq_check raw text=|", text, "|")
            local mob, loc, is_dead = parse_mob_target(target)
            if mob then
                gq_check_list[#gq_check_list+1] = {mob=mob, qty=qty, loc=loc, is_dead=is_dead}
            end
        end
    end

    if not_on_gq then
        replay_captured_styles(captured_styles)
        player_not_on_gq()
    elseif not_started then
        replay_captured_styles(captured_styles)   -- joined, nothing to load yet
    else
        gq_check_end()
    end
end

function gq_check_end()
    player_is_on_gq()
    -- Every other assignment of current_activity is "cp" or "none" -- this one
    -- was missing, so on a gquest it stayed "none" and every command that
    -- guards on it refused to run. 'xcp' in particular aborted with "not on a
    -- CP or GQ" while the gq target list sat fully populated beside it.
    current_activity = "gq"
    local stale = _reply_stale
    local built = build_main_target_list("gq", area_room_type, not stale)
    -- 'gq check' is a deliberate look back at the gquest, so it is one of the
    -- two ways back to the gq tab after an explicit quest request took it
    -- (see quest_status_gmcp) -- the other being switching by hand.
    if type(xg_set_active_tab) == "function" then xg_set_active_tab("gq") end
    -- Last, so the tab it picks is not overridden. Only for a list that was
    -- built from a reply new enough to know about every kill.
    if built ~= false and not stale and type(xcp_retry) == "function" then
        xcp_retry("gq")
    end
end

function player_is_on_gq()
    player_on_gq = "yes"
    gq_join_pending = false
    -- The end, winner and quit messages. Arming them only from the join and
    -- start messages missed every gquest loaded by 'gq info' or 'gq check'.
    if type(EnableTriggerGroup) == "function" then
        EnableTriggerGroup("trg_gqmsg", true)
    end
end

function player_not_on_gq()
    if player_on_gq == "yes" and player_on_cp ~= "yes" then target_area_choice = {} end
    _unmatched_kill.gq = nil   -- a kill nothing could match belonged to the activity that ended
    player_on_gq = "no"
    gq_join_pending = false
    if type(rooms_popup_end) == "function" then rooms_popup_end("gq") end
    if type(scan_popup_hide) == "function" then scan_popup_hide() end
    if type(gq_repop_cancel) == "function" then gq_repop_cancel() end
    if type(xcp_refresh_done) == "function" then xcp_refresh_done("gq") end
    -- The next gquest gets told again if its mode still substitutes.
    if type(reset_ht_on_gq_notice) == "function" then reset_ht_on_gq_notice() end
    -- These are the groups the XML actually defines. The previous name here,
    -- "trg_gq", matches no trigger at all, so EnableTriggerGroup was a silent
    -- no-op and the GQ message triggers -- switched on when a GQ starts, and
    -- shipped enabled="n" precisely because they should only be live during
    -- one -- stayed armed for the rest of the session.
    EnableTriggerGroup("trg_gqmsg", false)
    EnableTriggerGroup("trg_gqmsg_ext", false)
    gq_check_list    = {}
    gq_info_list     = {}
    gq_info_efflvl   = 0
    -- Cleared in the settings table too, not just in memory. The campaign side
    -- has always done this for cp_level_taken; the gquest side zeroed the
    -- variable and left the stored value, so the next reload read a finished
    -- gquest's level back in and the next gquest was filtered against it. A
    -- stale level is worse than none: an absent one is noticed and fetched,
    -- while a plausible wrong one is used without question.
    snd_set_setting("gq_info_efflvl", "0", false)
    gq_info_minlvl   = 0
    gq_info_maxlvl   = 0
    -- Always flush the GQ window cache so the tab clears immediately.
    if type(xg_update_target_list) == "function" then
        xg_update_target_list("gq", {})
    end
    -- xg_update_target_list("gq", ...) always focuses the gq tab, even here,
    -- where the gquest just ended and that tab is now the empty one. Move
    -- focus to whatever is actually still happening instead of leaving the
    -- window stuck on a blank tab -- this is also what makes single-tab mode
    -- ('xset win tabs single') track the active activity correctly.
    if type(xg_get_active_tab) == "function" and type(xg_set_active_tab) == "function"
    and xg_get_active_tab() == "gq" then
        xg_set_active_tab(player_on_cp == "yes" and "cp" or "quest")
    end
    if player_on_cp ~= "yes" then
        main_target_list    = {}
        room_targets_ignored= {}
        area_room_type      = "none"
        current_activity    = "none"
        if is_cp_or_gq_mob_targeted() then clear_target() end
    else
        -- A campaign is still running: the tab focus above already moved to
        -- it, but main_target_list/current_activity were left pointed at
        -- the gquest that just ended -- 'xcp' then iterated its now-empty
        -- list and aborted with "no reachable targets" even though the
        -- campaign the player is now looking at has live ones. Recompute
        -- the type from cp_info_list rather than trusting area_room_type,
        -- which may still hold whatever the gquest's own last check set it
        -- to -- same lookup reconcile_activity_with_focused_tab uses.
        current_activity = "cp"
        if type(build_main_target_list) == "function"
        and type(area_room_type_check) == "function" then
            build_main_target_list("cp", area_room_type_check(cp_info_list))
        end
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Original campaign target numbering, captured from the Oracle premonition
-- text shown unprompted on taking a new campaign (see the triggers in
-- Search_and_Destroy.xml). 'campaign reroll #' only understands this
-- numbering, not the route-optimized order main_target_list displays in --
-- see cp_reroll_lookup (below) for the translation.
cp_reroll_positions       = {}
_cp_premonition_capturing = false
cp_rerolled               = false   -- the campaign's one reroll has been used

-- Trigger handler: the premonition's header line. Starts a fresh capture,
-- discarding anything a previous campaign left behind.
function cp_premonition_start()
    cp_reroll_positions       = {}
    _cp_premonition_capturing = true
    _cp_reroll_merge, _cp_reroll_seen = false, false
    cp_rerolled = false
    if type(EnableTrigger) == "function" then EnableTrigger("trg_cp_reroll_end", false) end
end

-- A reroll prints the whole list again with the one slot replaced. Take it
-- over the stored order (slot by slot) so the next reroll translates against
-- what the game now numbers, not the list from the campaign's start.
_cp_reroll_merge, _cp_reroll_seen = false, false
function cp_reroll_result_start()
    _cp_premonition_capturing = true
    _cp_reroll_merge, _cp_reroll_seen = true, false
    cp_rerolled = true
    -- The one reroll is spent: the window has done its job.
    if type(reroll_popup_hide) == "function" then reroll_popup_hide() end
    if type(EnableTrigger) == "function" then EnableTrigger("trg_cp_reroll_end", true) end
end

-- The blank line that follows the list. One before the first slot is ignored.
function cp_reroll_result_end()
    if not _cp_reroll_merge or not _cp_reroll_seen then return end
    _cp_premonition_capturing = false
    _cp_reroll_merge, _cp_reroll_seen = false, false
    if type(EnableTrigger) == "function" then EnableTrigger("trg_cp_reroll_end", false) end
end

-- Trigger handler: one numbered line of the premonition list. A no-op
-- outside an active capture, so an accidental pattern match elsewhere never
-- records anything.
function cp_premonition_body(name, line, wildcards)
    if not _cp_premonition_capturing then return end
    local w   = (type(wildcards) == "table" and wildcards) or {}
    local num = tonumber(w.num)
    if not num or not w.mob or not w.loc then return end
    local entry = { num = num, mob = w.mob, loc = w.loc }
    if _cp_reroll_merge then
        _cp_reroll_seen = true
        for i, p in ipairs(cp_reroll_positions) do
            if p.num == num then cp_reroll_positions[i] = entry; return end
        end
        cp_reroll_positions[#cp_reroll_positions + 1] = entry
        table.sort(cp_reroll_positions, function(a, b) return a.num < b.num end)
        return
    end
    cp_reroll_positions[#cp_reroll_positions + 1] = entry
end

-- Trigger handler: the premonition's footer line. Closes the capture and
-- says how many targets were recorded, matching this codebase's practice
-- of narrating state changes that would otherwise be invisible.
function cp_premonition_end()
    if not _cp_premonition_capturing then return end
    _cp_premonition_capturing = false
    InfoNote("SnD: Captured original campaign order (" ..
             #cp_reroll_positions .. " target(s)).")
    if not cp_rerolled and type(reroll_window_on) == "function" and reroll_window_on()
    and type(reroll_popup_show) == "function" then
        reroll_popup_show()
    end
end

-- Translates a mob name into its original campaign slot number ('campaign
-- reroll #' only understands that numbering). Matches on mob name alone --
-- see the plan/spec for why this is simpler and just as safe as matching on
-- (mob, location). Returns slot, nil on an unambiguous match, or nil, reason
-- ("no-data" | "ambiguous") otherwise -- never a guess.
function cp_reroll_lookup(mob)
    if not mob or mob == "" or #cp_reroll_positions == 0 then
        return nil, "no-data"
    end
    local mob_lc = mob:lower()
    local found, count = nil, 0
    for _, p in ipairs(cp_reroll_positions) do
        if type(p.mob) == "string" and p.mob:lower() == mob_lc then
            count = count + 1
            found = p.num
        end
    end
    if count == 1 then return found, nil end
    if count > 1  then return nil, "ambiguous" end
    return nil, "no-data"
end

-- Translates and sends a campaign reroll for 'entry' (a main_target_list
-- entry, or any table with at least a .mob field), which display_index
-- names purely for the confirmation/refusal message. Shared by the 'cp
-- reroll <n>' alias and the row right-click menu's reroll item.
function send_cp_reroll(display_index, entry)
    if not entry then
        InfoNote("SnD: No target at position " .. tostring(display_index) .. ".")
        return
    end
    local slot, reason = cp_reroll_lookup(entry.mob)
    if not slot then
        InfoNote("SnD: Can't confirm slot " .. tostring(display_index) ..
                 "'s original campaign number.")
        if reason == "ambiguous" then
            InfoNote("SnD: More than one target shares that mob name in " ..
                     "this campaign's premonition list.")
        end
        if #cp_reroll_positions > 0 then
            InfoNote("SnD: Original campaign order:")
            for _, p in ipairs(cp_reroll_positions) do
                InfoNote(string.format("SnD:   %d - %s", p.num, tostring(p.mob)))
            end
        else
            InfoNote("SnD: No premonition data captured for this campaign.")
        end
        InfoNote("SnD: Use 'campaign reroll <n>' (the full word) to send a " ..
                 "raw, untranslated number directly.")
        return
    end
    Send("cp reroll " .. slot)
    InfoNote("SnD: Rerolling display slot " .. tostring(display_index) ..
             " -> original campaign slot " .. slot .. " (" .. entry.mob .. ").")
end

-- Another character logged in: every list, target and choice in memory was
-- the last one's. Nothing is written to the settings table.
function reset_activity_state()
    main_target_list, room_targets_ignored = {}, {}
    current_activity, area_room_type, _list_activity = "none", "none", nil
    cp_info_list, cp_check_list, cp_info_level = {}, {}, 0
    gq_info_list, gq_check_list = {}, {}
    gq_info_efflvl, gq_info_minlvl, gq_info_maxlvl = 0, 0, 0
    target_area_choice, target_alts_open = {}, {}
    _unmatched_kill.cp, _unmatched_kill.gq = nil, nil
    cp_reroll_positions = {}
    _cp_premonition_capturing = false
    _cp_reroll_merge, _cp_reroll_seen = false, false
    cp_rerolled = false
    -- So the next character's gquest gets its own history row.
    gq_history_id = nil
    clear_target()
    if type(reset_navigation_state) == "function" then reset_navigation_state() end
    if type(reroll_popup_hide) == "function" then reroll_popup_hide() end
    if type(rooms_popup_end) == "function" then
        rooms_popup_end("cp")
        rooms_popup_end("gq")
    end
    if type(scan_popup_hide) == "function" then scan_popup_hide() end
    if type(gq_repop_cancel) == "function" then gq_repop_cancel() end
    if type(EnableTriggerGroup) == "function" then
        EnableTriggerGroup("trg_gqmsg", false)
        EnableTriggerGroup("trg_gqmsg_ext", false)
    end
end

function player_not_on_cp()
    _unmatched_kill.cp = nil   -- a kill nothing could match belonged to the activity that ended
    -- The game says this again in answer to every later check; only the first
    -- time is the end of a campaign.
    local was_cp = player_on_cp == "yes" or current_activity == "cp" or _list_activity == "cp"
    player_on_cp = "no"
    -- Areas picked with 'xset mobarea use' belong to whatever is running.
    if was_cp and player_on_gq ~= "yes" then target_area_choice = {} end
    if type(xcp_refresh_done) == "function" then xcp_refresh_done("cp") end
    if type(rooms_popup_end) == "function" then rooms_popup_end("cp") end
    if type(scan_popup_hide) == "function" then scan_popup_hide() end
    -- No EnableTriggerGroup call here on purpose.  This used to disable
    -- "trg_campaign", a group no trigger belongs to, so it did nothing.  The
    -- campaign groups the XML does define must stay enabled: trg_cp_2 carries
    -- player_start_new_cp and player_not_on_cp themselves (disabling it would
    -- stop the next campaign being noticed), and nothing anywhere re-enables
    -- trigger_group_campaign_rewards, so switching that off would silently
    -- kill reward capture for the rest of the session.
    cp_info_level = 0
    snd_set_setting("cp_level_taken", "0", false)
    cp_set_deadline(0)
    cp_info_list  = {}
    cp_check_list = {}
    cp_reroll_positions       = {}
    _cp_premonition_capturing = false
    _cp_reroll_merge, _cp_reroll_seen = false, false
    cp_rerolled = false
    if type(EnableTrigger) == "function" then EnableTrigger("trg_cp_reroll_end", false) end
    if type(reroll_popup_hide) == "function" then reroll_popup_hide() end
    -- Always flush the CP window cache so the tab clears immediately.
    local repeated = not was_cp and player_on_gq == "yes"
    local tab = repeated and type(xg_get_active_tab) == "function" and xg_get_active_tab()
    if type(xg_update_target_list) == "function" then
        xg_update_target_list("cp", {})      -- this also shows the cp tab
    end
    if repeated then
        if tab and type(xg_set_active_tab) == "function" then xg_set_active_tab(tab) end
        if type(xg_draw_window) == "function" then xg_draw_window() end
        return
    end
    -- See the matching comment in player_not_on_gq: move focus off the tab
    -- that just went empty instead of leaving it stuck there.
    if type(xg_get_active_tab) == "function" and type(xg_set_active_tab) == "function"
    and xg_get_active_tab() == "cp" then
        xg_set_active_tab(player_on_gq == "yes" and "gq" or "quest")
    end
    if player_on_gq ~= "yes" then
        main_target_list    = {}
        room_targets_ignored= {}
        area_room_type      = "none"
        current_activity    = "none"
        if is_cp_or_gq_mob_targeted() then clear_target() end
    else
        -- A gquest is still running: mirrors the same fix in
        -- player_not_on_gq -- the tab focus above already moved to it, but
        -- main_target_list/current_activity were left pointed at the
        -- campaign that just ended.
        current_activity = "gq"
        if type(build_main_target_list) == "function"
        and type(area_room_type_check) == "function" then
            build_main_target_list("gq", area_room_type_check(gq_info_list))
        end
        -- That list is from memory. The gquest may be over: ask.
        -- A moment later: this may be running inside the campaign check's reply.
        DoAfterSpecial(0.5, "do_gq_check()", sendto.script)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Search main_target_list for the mob we just killed using the damage/XP
-- tracking globals (last_mob_killed, set by trigger_receive_xp in the XML).
-- Returns index, entry (the first alive target matching the killed mob name in
-- the current zone), or nil, nil if no match is found.
-- Falls back to a zone-independent search so kills in adjacent rooms still work.
local function find_killed_target_by_last_mob(name)
    local killed_name = type(name) == "string" and name:lower() or nil
    if not killed_name or killed_name == "" then return nil, nil end

    local cur_zone = gmcp("room.info.zone") or ""

    -- Pass 1: match by mob name AND current zone (most precise).
    for i, entry in ipairs(main_target_list) do
        if entry.is_dead ~= "yes"
        and type(entry.mob) == "string"
        and entry.mob:lower() == killed_name
        and entry.arid == cur_zone then
            return i, entry
        end
    end
    -- Pass 2: match by mob name only (handles edge cases where zone differs).
    for i, entry in ipairs(main_target_list) do
        if entry.is_dead ~= "yes"
        and type(entry.mob) == "string"
        and entry.mob:lower() == killed_name then
            return i, entry
        end
    end
    -- Pass 3: a gquest mob can be killed after it repopped but before the tick
    -- or a check said so.
    for i, entry in ipairs(main_target_list) do
        if entry.repop
        and type(entry.mob) == "string"
        and entry.mob:lower() == killed_name then
            return i, entry
        end
    end
    return nil, nil
end

-- Common kill handler.  Identifies the killed mob via last_mob_killed (damage
-- tracker), marks it dead, and records the kill.  If the killed mob is the
-- same as current_target, clears navigation.  If it's a DIFFERENT mob (player
-- killed a CP mob incidentally while targeting another), the kill is recorded
-- and the list is updated but current_target is left unchanged so navigation
-- continues toward the originally-targeted mob.
-- What to call the current target in a message.
--
-- Never nil: a nil here does not just spoil the wording, it throws inside a
-- trigger, and MUSHclient then refuses to run that trigger again for the rest
-- of the session -- so one bad message stops the CP window updating entirely.
function snd_target_label()
    if type(current_target) ~= "table" then return "your target" end
    return tostring(current_target.name
                 or current_target.keyword
                 or "your target")
end

-- The keyword to send to the MUD for the current target, or nil.
--
-- Returns nil rather than a placeholder on purpose: a caller about to send
-- "scan <keyword>" must say it cannot, not send "scan " and confuse the
-- parser. Keywords come from gmkw(), which can legitimately have nothing for
-- a mob it has never seen.
function snd_target_keyword()
    if type(current_target) ~= "table" then return nil end
    local kw = current_target.keyword or current_target.name
    if type(kw) ~= "string" or kw == "" then return nil end
    return kw
end

-- A mob that is needed more than once: after one dies, look for the next with
-- the player's 'xcp mode' action. Delayed so the game has had time to say
-- whether they are still fighting.
local _repeat_token, _repeat_mob = 0, nil
local _repeat_pending = nil   -- a search put off while fighting

local function schedule_repeat_kill_action(mob)
    _repeat_token, _repeat_mob = _repeat_token + 1, mob
    DoAfterSpecial(1.0, string.format("gq_repeat_kill_action(%d, %q)", _repeat_token, mob),
                   sendto.script)
end

function gq_repeat_kill_action(token, mob)
    if token ~= _repeat_token then return end          -- a later kill took over
    if current_character_state ~= "3" then             -- 3: standing, not fighting
        _repeat_pending = { token = token, mob = mob }
        DebugNote("SnD: not searching for the next ", mob, " (character state ",
                  tostring(current_character_state), ")")
        return
    end
    if not current_target or current_target.activity ~= "gq"
    or current_target.name ~= mob then
        return
    end
    for _, e in ipairs(main_target_list) do
        if e.mob == mob and e.is_dead ~= "yes" then
            if type(xcp_run_mode_action) == "function" then
                xcp_run_mode_action(current_target.keyword)
            end
            return
        end
    end
    -- All shown dead: with 'xset gqdead' on, wait for the repop.
    if type(gq_repop_wait_start) == "function" then
        for _, e in ipairs(main_target_list) do
            if e.mob == mob and not e.player_killed then
                gq_repop_wait_start()
                return
            end
        end
    end
end

-- Called when the character's state changes: runs a search that was put off.
function gq_repeat_kill_resume()
    local p = _repeat_pending
    if not p or current_character_state ~= "3" then return end
    _repeat_pending = nil
    if p.token ~= _repeat_token then return end
    DoAfterSpecial(1.0, string.format("gq_repeat_kill_action(%d, %q)", p.token, p.mob),
                   sendto.script)
end

-- Returns the index that was marked dead, or nil.
local function handle_mob_killed(activity)
    -- last_mob_damaged first. The XP line that copies it into last_mob_killed
    -- clears it, so when it is still set it is newer than any XP kill -- and
    -- gquest kills give no XP line at all. Both are used up by this kill.
    local damaged, xp_killed = last_mob_damaged, last_mob_killed
    last_mob_damaged, last_mob_killed = nil, nil
    local killed_index, killed_entry = find_killed_target_by_last_mob(damaged)
    if not killed_entry then
        killed_index, killed_entry = find_killed_target_by_last_mob(xp_killed)
    end

    if killed_entry then
        -- Record the kill against the mob that was actually killed.
        record_target_killed({ mob = killed_entry.mob, area = killed_entry.arid })
        if type(pace_record_kill) == "function" then
            pcall(pace_record_kill, activity, killed_entry.arid, killed_entry.mob, killed_entry.alts)
        end
        if type(rooms_popup_forget) == "function" then rooms_popup_forget(killed_entry.mob) end

        -- Multi-kill handling: GQ entries can have qty > 1 (e.g. "kill 2 * a hawk").
        -- Decrement the remaining count on each kill; only mark dead on the last one.
        -- CP entries always have qty = 1, so they always take the else branch.
        local qty = tonumber(main_target_list[killed_index].qty) or 1
        if qty > 1 then
            main_target_list[killed_index].qty = tostring(qty - 1)
            DebugNote("SnD: " .. activity .. " mob killed (multi): " .. killed_entry.mob ..
                      " (index " .. killed_index .. ", " .. (qty - 1) .. " remaining)")
        else
            main_target_list[killed_index].is_dead      = "yes"
            main_target_list[killed_index].player_killed = true
            main_target_list[killed_index].repop = nil
            DebugNote("SnD: " .. activity .. " mob killed: " .. killed_entry.mob ..
                      " (index " .. killed_index .. ")")
        end

        -- A newer kill of that mob replaces any search still waiting: it may
        -- have been the last one, with other rows for it not yet updated.
        if killed_entry.mob == _repeat_mob then _repeat_token = _repeat_token + 1 end
        -- By name, not row: one mob can have a row for each room it may be in.
        if qty > 1 and current_target and current_target.activity == activity
        and current_target.name == killed_entry.mob then
            schedule_repeat_kill_action(killed_entry.mob)
        end

        -- Only clear navigation if the killed mob WAS our current nav target.
        local is_nav_target = current_target
            and current_target.activity == activity
            and current_target.index   == killed_index
            and current_target.name    == killed_entry.mob
        if is_nav_target then
            -- Still more of this mob to kill at the same spot; keep navigating.
            if qty <= 1 then clear_target() end
        else
            -- Killed a mob we weren't explicitly heading toward.  Keep targeting.
            if current_target then
                if qty > 1 then
                    InfoNote("SnD: " .. killed_entry.mob ..
                             " [" .. activity:upper() .. "] count now " .. (qty - 1) ..
                             " (killed incidentally). Still targeting: " .. snd_target_label())
                else
                    InfoNote("SnD: " .. killed_entry.mob ..
                             " [" .. activity:upper() .. "] marked dead (killed incidentally)." ..
                             " Still targeting: " .. snd_target_label())
                end
            end
        end
        return killed_index

    end

    -- Not identified. No guessing from the current target: it is often not what
    -- died. The check that follows says what is left.
    DebugNote("SnD: ", activity, " kill not matched (last damaged=", tostring(damaged),
              ", last XP kill=", tostring(xp_killed), "); waiting for the check.")
    _unmatched_kill[activity] = true
    return nil
end

-- 'xset killcheck': whether a kill is followed by a 'campaign check' /
-- 'gquest check'. On unless the player turned it off.
function kill_check_enabled()
    return snd_get_setting("kill_check", "on") ~= "off"
end

-- Called after the player kills a CP mob.
function cp_mob_killed()
    _kills.cp = _kills.cp + 1
    _unmatched_kill.cp = nil
    handle_mob_killed("cp")
    -- Hold an 'xcp' only when the kill was not identified (the list still shows
    -- the mob alive) AND a check is coming to fix it. A matched kill is already
    -- off the list, so 'xcp' goes straight to the next mob.
    if _unmatched_kill.cp and kill_check_enabled()
    and type(xcp_mark_refresh_pending) == "function" then xcp_mark_refresh_pending("cp") end
    -- Same reason gq_mob_killed re-checks below: a background 'cp check' is
    -- the one thing that resyncs against the server's own authoritative
    -- list, self-healing anything the local last_mob_killed match got wrong
    -- (an ambiguous mob/room resolved to the wrong area, a kill the damage
    -- tracker never saw). Without it, a match miss left the mob listed and
    -- alive with no recovery short of the player typing 'cp check'
    -- themselves. Reported by Obyron: killed a campaign mob whose area SnD
    -- had guessed wrong, and 'xcp 1' kept routing back to it until a manual
    -- 'cp check' caught the miniwindow up.
    if kill_check_enabled() then
        DoAfterSpecial(0.3, [[ do_cp_check() ]], sendto.script)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Called after a GQ mob kill.
function gq_mob_killed()
    _kills.gq = _kills.gq + 1
    if type(history_gq_kill) == "function" then history_gq_kill() end
    _unmatched_kill.gq = nil
    handle_mob_killed("gq")
    -- Hold an 'xcp' only when the kill was not identified (the list still shows
    -- the mob alive) AND a check is coming to fix it. A matched kill is already
    -- off the list, so 'xcp' goes straight to the next mob.
    if _unmatched_kill.gq and kill_check_enabled()
    and type(xcp_mark_refresh_pending) == "function" then xcp_mark_refresh_pending("gq") end
    -- Slightly longer than the cp path to let the server finish the kill-confirmation message.
    if kill_check_enabled() then
        DoAfterSpecial(0.3, [[ do_gq_check() ]], sendto.script)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Marks alive again every remembered mob that 'back' says has returned.
local function revive_repops(back)
    if player_on_gq ~= "yes" then return end
    local revived = {}
    for mob, m in pairs(_repop_mobs) do
        if back(m) then revived[mob] = true end
    end
    -- So that a rebuild does not kill them again.
    for _, v in ipairs(gq_check_list or {}) do
        if revived[v.mob] then v.is_dead = "no" end
    end
    for mob in pairs(revived) do _repop_mobs[mob] = nil end
    if _list_activity ~= "gq" then return end
    local changed = false
    for _, e in ipairs(main_target_list) do
        if revived[e.mob] and e.is_dead == "yes" and not e.player_killed then
            e.repop, e.is_dead = nil, "no"
            if e.room_when_alive then e.link_type = "room" end
            changed = true
        end
    end
    -- The window holds this same list. Redrawing keeps the tab and scroll.
    if changed and type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Called on each game tick. A mob in an area you are not standing in is back,
-- unless that area is longrepop. Where you stand, the game says when the area
-- repops (gq_repop_zone).
function gq_repop_tick()
    local here = tostring(gmcp("room.info.zone") or ""):lower()
    revive_repops(function(m)
        if m.long then return false end
        if m.at then return m.at ~= here end
        return not m.areas[here]
    end)
end

-- Called when the game says an area has repopped.
function gq_repop_zone(zone)
    zone = tostring(zone or ""):lower()
    revive_repops(function(m) return m.areas[zone] == true end)
end

-- 'where' did not find a gquest mob: flag it 'repop' until it comes back.
function gq_flag_repop(mob, arid)
    local slow = gq_area_is_long_repop(arid)
    for _, v in ipairs(gq_check_list or {}) do
        if v.mob == mob then v.is_dead = "yes" end
    end
    local flagged = false
    if _list_activity == "gq" then
        for _, e in ipairs(main_target_list) do
            if e.mob == mob and not e.player_killed
            and tostring(e.arid):lower() == tostring(arid):lower() then
                e.is_dead, e.repop, flagged = "yes", true, true
            end
        end
    end
    remember_repop(mob, arid, slow)
    -- Where it was missed: only standing there holds back a tick.
    _repop_mobs[mob].at = tostring(arid):lower()
    if flagged and type(xg_draw_window) == "function" then xg_draw_window() end
end

local _tab_before_quest = nil   -- where the player was when they took a quest

-- After a quest ends, back to the campaign or gquest tab 'quest' took over
-- from -- unless the player has since chosen a tab themselves.
local function return_from_quest_tab()
    local was = _tab_before_quest
    _tab_before_quest = nil
    if not was or type(xg_get_active_tab) ~= "function"
    or xg_get_active_tab() ~= "quest" then return end
    local on = { cp = player_on_cp == "yes", gq = player_on_gq == "yes" }
    local target = on[was] and was or (on.cp and "cp") or (on.gq and "gq")
    if target then xg_set_active_tab(target) end
end

-- 'where' found the mob in row i, so it is not dead, whatever the last check
-- said. Never revives one you finished off.
function mob_seen_alive(i)
    local e = main_target_list[i]
    if not e or e.is_dead ~= "yes" or e.player_killed then return end
    e.is_dead, e.repop = "no", nil
    local checked = (_list_activity == "gq" and gq_check_list) or cp_check_list
    for _, v in ipairs(checked or {}) do
        if v.mob == e.mob then v.is_dead = "no" end
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- "10, 5" -> "10,5": the warning times, largest first; "" for none.
function quest_warn_list(text)
    local seen, out = {}, {}
    for n in tostring(text or ""):gmatch("%d+") do
        n = tonumber(n)
        if n > 0 and not seen[n] then seen[n] = true; out[#out + 1] = n end
    end
    table.sort(out, function(a, b) return a > b end)
    return table.concat(out, ",")
end

-- Warning times already given for the quest in hand.
local _quest_warned = {}

-- Called every second by quest_timer_tick. The quest timer runs until the
-- quest is turned in, so this covers hunting and turning in alike.
function quest_warning_tick()
    local qstat = quest_target and tostring(quest_target.qstat)
    if qstat ~= "2" and qstat ~= "3" then
        _quest_warned = {}
        return
    end
    if not next_quest_time then return end
    local mins = math.ceil((next_quest_time - os.time()) / 60)
    if mins <= 0 then return end

    local due = false
    for n in quest_warn_list(snd_get_setting("quest_warn_minutes", "")):gmatch("%d+") do
        if mins <= tonumber(n) and not _quest_warned[n] then
            _quest_warned[n], due = true, true
        end
    end
    if not due then return end
    ColourNote("orange", "", string.format("SnD: %d minute%s left on your quest%s.",
        mins, mins == 1 and "" or "s", qstat == "3" and " -- turn it in!" or ""))
    if type(play_quest_warning_sound) == "function" then play_quest_warning_sound() end
end

-- Gquests announced and not yet won or over, whoever's they are. One that is
-- never heard to end is forgotten after an hour.
local _gq_open = {}

function gq_open_add(id, lo, hi)
    if not tonumber(lo) or not tonumber(hi) then return end
    _gq_open[tostring(id)] = { lo = tonumber(lo), hi = tonumber(hi), at = os.time() }
end

function gq_open_remove(id)
    if id then _gq_open[tostring(id)] = nil end
end

function gq_open_in_range(level)
    for _, g in pairs(_gq_open) do
        if os.time() - g.at < 3600 and level >= g.lo and level <= g.hi then
            return true
        end
    end
    return false
end

-- Quest GMCP handler.
function quest_status_gmcp(q)
    local quest_time = q.wait or q.timer
    if quest_time then
        next_quest_time = os.time() + quest_time * 60
    end

    -- Which of the two tab behaviors this event calls for, if either:
    --   explicit_request -- the player just typed 'quest' and got one. A
    --     direct request deserves the tab, the same way 'xcp' earns it by
    --     navigating -- not just a flash. Stays on the quest tab until the
    --     player switches back themselves, or 'cp check'/'gq check' does.
    --   ready_transition -- the cooldown lapsing on its own, with no action
    --     from the player. See the flash-vs-switch note below.
    local explicit_request = false
    local ready_transition = false

    -- A daily blessing 'quest reset' clears the wait: you can quest again,
    -- unless the game says there is still time to run.
    local reset_ready = q.action == "reset" and (tonumber(quest_time) or 0) <= 0

    if q.action == "start" then
        _quest_warned = {}
        history_start(HISTORY_TYPE_QUEST)
        quest_target = {
            qstat    = "2",
            mob      = q.targ,
            areaName = q.area,
            arid     = area_key_from_name(q.area) or q.area,
            room     = (q.room or ""):gsub("@[bcgmrwyBCDGMRWY]", ""),
        }
        target_quest_mob(true)
        explicit_request = true

    elseif q.action == "status" and q.targ and q.timer then
        quest_target = {
            qstat    = "2",
            mob      = q.targ,
            areaName = q.area,
            arid     = area_key_from_name(q.area) or q.area,
            room     = (q.room or ""):gsub("@[bcgmrwyBCDGMRWY]", ""),
        }
        target_quest_mob(true)

    -- The reply to 'request quest' for a quest in hand whose mob is dead, or
    -- gone: it names no mob, so take the one saved (a reload forgets it).
    elseif q.action == "status" and (q.target == "killed" or q.target == "missing") then
        if not quest_target.mob then
            local function saved(k)
                local v = snd_get_setting(k, "")
                return v ~= "" and v or nil
            end
            quest_target.mob,  quest_target.arid = saved("qt_mob"), saved("qt_arid")
            quest_target.room, quest_target.areaName = saved("qt_room"), saved("qt_areaName")
        end
        quest_target.qstat = q.target == "killed" and "3" or "2"

    elseif q.action == "killed" then
        quest_target.qstat = "3"

    elseif q.action == "comp" or q.action == "fail" or q.action == "reset" then
        local status = HISTORY_STATUS_COMPLETE
        if q.action == "fail"  then status = HISTORY_STATUS_FAILED end
        if q.action == "reset" then status = HISTORY_STATUS_RESET  end
        local was = quest_target or {}
        -- Whatever of the total is not base, tier or lucky QP is bonus.
        local bonus
        if tonumber(q.totqp) and tonumber(q.qp) then
            bonus = math.max(0, q.totqp - q.qp - (tonumber(q.tierqp) or 0)
                                - (tonumber(q.lucky) or 0))
        end
        history_quest_end(status, q.totqp, q.gold, q.pracs, q.trains, q.tp, {
            lucky = bonus and (tonumber(q.lucky) or 0), bonus = bonus,
            target = was.mob, room = was.room, area = was.areaName,
        })
        quest_target = {qstat = reset_ready and "0" or "1"}
        if reset_ready then
            next_quest_time  = os.time()
            ready_transition = true
        end
        -- Only the quest's own target: a campaign or gquest one stays.
        if is_quest_mob_targeted() then
            if type(xcp_clear_target) == "function" then xcp_clear_target(false) end
            if type(qw_reset)         == "function" then qw_reset(false)          end
        end

    elseif q.action == "ready" or q.action == "timeout" then
        quest_target     = {qstat = "0"}
        next_quest_time  = os.time()
        ready_transition = true

    elseif q.action == "status" and q.status == "ready" then
        next_quest_time  = os.time()
        quest_target     = {qstat = "0"}
        ready_transition = true

    elseif q.action == "status" and q.wait then
        quest_target     = {qstat = "1"}
    end

    if quest_target.qstat ~= "2" and type(rooms_popup_end) == "function" then
        rooms_popup_end("quest")
    end
    if (q.action == "comp" or q.action == "fail" or q.action == "reset"
    or q.action == "killed") and type(scan_popup_hide) == "function" then
        scan_popup_hide()
    end

    snd_set_setting("qt_mob",      quest_target.mob      or "", false)
    snd_set_setting("qt_arid",     quest_target.arid     or "", false)
    snd_set_setting("qt_areaName", quest_target.areaName or "", false)
    snd_set_setting("qt_room",     quest_target.room     or "", false)

    if is_quest_mob_targeted() and quest_target.qstat ~= "2" then
        clear_target()
    end

    if type(quest_timer_tick)    == "function" then quest_timer_tick() end

    -- There are two resets: one leaves about a minute, a daily blessing token
    -- leaves nothing. Ask the game which; its 'status' reply is the answer.
    if q.action == "reset" and type(send_gmcp_packet) == "function" then
        send_gmcp_packet("request quest")
    end

    -- Reported by Selitos: the quest timer popping (the cooldown simply
    -- becoming ready again, with no action from the player) yanked the
    -- miniwindow away from the GQ tab mid-global -- and there is nothing new
    -- to look at on the quest tab from a background event like that, so
    -- there is nothing gained by switching. Only 'ready' actually calls for
    -- a flash: a new target, a kill, or the quest ending mid-campaign are
    -- all still just data updates with nothing new to look at either.
    --
    -- An explicit request is different again -- the player asked for this,
    -- the same way 'xcp' earns the tab by navigating there, so it always
    -- switches rather than merely flashing, even mid-campaign/gquest.
    local mid_activity = (player_on_cp == "yes") or (player_on_gq == "yes")
                         or gq_join_pending
    if explicit_request then
        local now = type(xg_get_active_tab) == "function" and xg_get_active_tab()
        if now == "cp" or now == "gq" then _tab_before_quest = now end
        if type(xg_set_active_tab) == "function" then xg_set_active_tab("quest") end
    elseif mid_activity then
        if q.action == "comp" or q.action == "fail" or q.action == "reset"
        or q.action == "timeout" then
            return_from_quest_tab()
        end
        if ready_transition and type(xg_flash_quest_tab) == "function" then
            xg_flash_quest_tab()
        end
    elseif type(xg_set_active_tab) == "function" then
        xg_set_active_tab("quest")
    end
    if type(xg_draw_window)      == "function" then xg_draw_window() end
end

-- Re-target the quest mob if it is not already targeted.
-- On the initial accept (force=true) also pre-populates the nx room list so
-- the player sees the search results immediately without needing to type 'go'.
function target_quest_mob(force)
    if not quest_target or quest_target.qstat ~= "2" then return end
    if not force and has_activity_target() then return end
    set_target_from_quest(quest_target)
    -- The room list belonged to the last target, so it goes even when there is
    -- nothing to put in its place: 'go' walked to the campaign mob otherwise.
    -- An empty list makes 'go' work from the quest target itself.
    if force then
        gotoArea  = -1
        gotoIndex = 1
        next_room = -1
        gotoList  = {}
    end
    -- Auto-populate the goto/nx list when we have both a resolved roomid and a room name.
    if force and current_target and current_target.roomid
    and (current_target.room_name or "") ~= ""
    and type(search_rooms_exact) == "function" then
        search_rooms_exact(current_target.room_name, current_target.area, current_target.name)
        next_room = tostring(current_target.roomid)
    end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end
