-- mobs.lua
-- Mob sightings, kills, tags (nowhere/nohunt/express), and room lookups.
-- Depends on: constants.lua, util.lua, db.lua, areas.lua

-- Sightings, kills and mob settings all reference areas(key).
local function area_is_known(db, zone)
    local known = false
    for _ in db:nrows("SELECT 1 FROM areas WHERE key=" .. fixsql(zone)) do
        known = true
    end
    return known
end

-- ─── MOB SIGHTINGS ────────────────────────────────────────────────────────────

-- Record a list of mob names seen in the current room.
-- Inserts into mob_sightings (INSERT OR IGNORE) then increments seen_count.
-- room_name, roomid, and zone are read from gmcp() at call time, unless 'at'
-- ({ rmid, name, zone }) says where the mobs were seen.
function write_mob_list_to_db(mob_list, at)
    if not mob_list or #mob_list < 1 then
        DebugNote("SnD: write_mob_list_to_db: no mobs to write")
        return
    end

    at = at or { rmid = gmcp("room.info.num"), name = gmcp("room.info.name"),
                 zone = gmcp("room.info.zone") }
    local rname = strip_colours(at.name)
    local rmid  = tonumber(at.rmid)
    local zone  = at.zone

    if not rmid or rmid <= 0 then
        DebugNote("SnD: write_mob_list_to_db: invalid roomid")
        return
    end

    local db = db_open()
    local skipped = false
    local ok, err = pcall(function()
        -- Routine while a new area is still being indexed, so not an error.
        if not area_is_known(db, zone) then skipped = true; return end
        execute_in_transaction(db, function(db)
            for _, mob in ipairs(mob_list) do
                local mob_lc = mob:lower()
                DebugNote(string.format("SnD: write_mob_list_to_db storing mob=|%s|", mob_lc))
                dbcheck(db, db:exec(
                    "INSERT OR IGNORE INTO mob_sightings " ..
                    "(mob, room_name, roomid, zone, seen_count, last_seen) VALUES (" ..
                    fixsql(mob_lc) .. ", " ..
                    fixsql(rname) .. ", " ..
                    rmid .. ", " ..
                    fixsql(zone) .. ", " ..
                    "0, " ..
                    tostring(os.time()) .. ")"
                ), "sighting insert")
                dbcheck(db, db:exec(
                    "UPDATE mob_sightings " ..
                    "SET seen_count = seen_count + 1, last_seen = " .. tostring(os.time()) ..
                    " WHERE mob = " .. fixsql(mob_lc) ..
                    " AND roomid = " .. rmid
                ), "sighting update")
            end
        end)
    end)

    db_close(db)

    if not ok then
        ErrorNote("SnD: write_mob_list_to_db failed: " .. tostring(err))
    elseif skipped then
        DebugNote("SnD: sightings not stored, unknown area: " .. tostring(zone))
    else
        DebugNote("SnD: wrote " .. #mob_list .. " mob sighting(s) to DB")
    end
end

-- Record one kill for target.mob at the current room.
-- Inserts into mob_kills (INSERT OR IGNORE) then increments kill_count.
function record_target_killed(target)
    if not target or not target.mob then return end

    local rmid = tonumber(gmcp("room.info.num"))
    local zone = gmcp("room.info.zone")

    if not rmid or rmid <= 0 then
        DebugNote("SnD: record_target_killed: invalid roomid")
        return
    end

    local db = db_open()
    local skipped = false
    local ok, err = pcall(function()
        if not area_is_known(db, zone) then skipped = true; return end
        execute_in_transaction(db, function(db)
            local mob_lc = target.mob:lower()
            dbcheck(db, db:exec(
                "INSERT OR IGNORE INTO mob_kills " ..
                "(mob, roomid, zone, kill_count, last_killed) VALUES (" ..
                fixsql(mob_lc) .. ", " ..
                rmid .. ", " ..
                fixsql(zone) .. ", " ..
                "0, " ..
                tostring(os.time()) .. ")"
            ), "kill insert")
            dbcheck(db, db:exec(
                "UPDATE mob_kills " ..
                "SET kill_count = kill_count + 1, last_killed = " .. tostring(os.time()) ..
                " WHERE mob = " .. fixsql(mob_lc) ..
                " AND roomid = " .. rmid
            ), "kill update")
        end)
    end)

    db_close(db)

    if not ok then
        ErrorNote("SnD: record_target_killed failed: " .. tostring(err))
    elseif skipped then
        DebugNote("SnD: kill not stored, unknown area: " .. tostring(zone))
    else
        DebugNote("SnD: recorded kill for " .. target.mob .. " in room " .. rmid)
    end
end

-- Returns a list of {rmid, room_name, zone, seen_count} rows for mob_name in zone,
-- sorted by seen_count descending. Used when a "not found" response fires during qw.
function lookup_not_found_mob(mob_name, zone)
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT roomid, room_name, zone, seen_count " ..
        "FROM mob_sightings " ..
        "WHERE mob = " .. fixsql(mob_name:lower()) ..
        " AND zone = " .. fixsql(zone) ..
        " ORDER BY seen_count DESC"
    ) do
        rows[#rows + 1] = {
            rmid       = row.roomid,
            name       = row.room_name,
            zone       = row.zone,
            seen_count = row.seen_count,
        }
    end
    db_close(db)
    return rows
end

-- Returns a list of {roomid, kill_count} rows for mob_name, sorted by kill_count
-- descending. Used by express mode and target list building.
function mob_kill_rooms(mob_name, zone)
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT roomid, kill_count " ..
        "FROM mob_kills " ..
        "WHERE mob = " .. fixsql(mob_name:lower()) ..
        " AND zone = " .. fixsql(zone) ..
        " ORDER BY kill_count DESC"
    ) do
        rows[#rows + 1] = { roomid = row.roomid, kill_count = row.kill_count }
    end
    db_close(db)
    return rows
end

-- ─── MOB DUPLICATES ───────────────────────────────────────────────────────────
-- mob_duplicates tracks how many times each mob appears in an area and the set
-- of levels at which it has been seen dying (from 'mobdeaths here hs' output).
-- This data is used by consider output to narrow down a mob's level given its
-- CON_DETAILS difficulty band.

-- Returns {count=N, levels={L1,L2,...}} for mob_name in arid, or nil if unknown.
function mob_duplicates_get(mob_name, arid)
    local db = db_open()
    local result = nil
    for row in db:nrows(
        "SELECT count, levels FROM mob_duplicates " ..
        "WHERE arid=" .. fixsql(arid) ..
        " AND mob_name=" .. fixsql(mob_name:lower())
    ) do
        local lvls = {}
        -- levels is stored as a JSON array: '[10,12,15]'
        local s = (row.levels or "[]"):match("^%[(.-)%]$") or ""
        for n in s:gmatch("([^,]+)") do
            local v = tonumber(n)
            if v then lvls[#lvls+1] = v end
        end
        result = { count = row.count or 0, levels = lvls }
    end
    db_close(db)
    return result
end

-- Every row of one area, kept for the length of a consider so that each line
-- does not open the database again.
local _dup_cache = nil

function mob_duplicates_cache_clear() _dup_cache = nil end

local function mob_duplicates_cached(mob_name, arid)
    if not _dup_cache or _dup_cache.arid ~= arid then
        local rows = {}
        local db = db_open()
        for row in db:nrows("SELECT mob_name, levels FROM mob_duplicates WHERE arid=" .. fixsql(arid)) do
            local lvls = {}
            for n in tostring(row.levels or ""):gmatch("%d+") do lvls[#lvls + 1] = tonumber(n) end
            rows[row.mob_name] = { levels = lvls }
        end
        db_close(db)
        _dup_cache = { arid = arid, rows = rows }
    end
    return _dup_cache.rows[mob_name:lower()]
end

-- Merge a mob_duplicates row with what is already stored.  count is the number
-- of distinct mobs with this name in the area; levels is an integer array.
-- Each 'mobdeaths here' lists only mobs killed since the monthly reset, so
-- levels are unioned, and count is the smallest total both runs imply: each
-- run's count plus the levels only the other run saw.
function mob_duplicates_set(mob_name, arid, count, levels)
    local new_set, new_count = {}, math.floor(tonumber(count) or 0)
    for _, v in ipairs(levels or {}) do
        local n = tonumber(v)
        if n then new_set[math.floor(n)] = true end
    end

    mob_duplicates_cache_clear()
    local db = db_open()
    local ok, err = pcall(function()
        execute_in_transaction(db, function(db)
            local old_set, old_count = {}, 0
            for row in db:nrows(
                "SELECT count, levels FROM mob_duplicates " ..
                "WHERE arid=" .. fixsql(arid) ..
                " AND mob_name=" .. fixsql(mob_name:lower())
            ) do
                old_count = tonumber(row.count) or 0
                local s = (row.levels or "[]"):match("^%[(.-)%]$") or ""
                for n in s:gmatch("([^,]+)") do
                    local v = tonumber(n)
                    if v then old_set[math.floor(v)] = true end
                end
            end

            local merged, only_new, only_old = {}, 0, 0
            for v in pairs(new_set) do
                merged[#merged+1] = v
                if not old_set[v] then only_new = only_new + 1 end
            end
            for v in pairs(old_set) do
                if not new_set[v] then
                    merged[#merged+1] = v
                    only_old = only_old + 1
                end
            end
            table.sort(merged)
            local merged_count = math.max(old_count + only_new, new_count + only_old)

            dbcheck(db, db:exec(
                "INSERT OR REPLACE INTO mob_duplicates (arid, mob_name, count, levels) " ..
                "VALUES (" ..
                fixsql(arid) .. ", " ..
                fixsql(mob_name:lower()) .. ", " ..
                merged_count .. ", " ..
                fixsql("[" .. table.concat(merged, ",") .. "]") .. ")"
            ), "mob_duplicates_set")
        end)
    end)
    db_close(db)
    if not ok then
        ErrorNote("SnD: mob_duplicates_set failed: " .. tostring(err))
        return false
    end
    return true
end

-- Guess the level of mob_name (in arid) given a CON_DETAILS entry.
-- Returns a level integer if exactly one candidate level falls in the band,
-- nil otherwise (ambiguous or no data).
function mob_guess_level(mob_name, arid, con_details)
    if not con_details then return nil end
    local data = mob_duplicates_cached(mob_name, arid)
    if not data or #data.levels == 0 then return nil end

    local char_level = tonumber(gmcp("char.base.level")) or 1
    local lo = math.max(1,   char_level + con_details.min_modifier)
    local hi = math.min(250, char_level + con_details.max_modifier) -- 250 is Aardwolf max level

    local candidates = {}
    for _, lvl in ipairs(data.levels) do
        if lvl >= lo and lvl <= hi then
            candidates[#candidates+1] = lvl
        end
    end

    if #candidates == 1 then return candidates[1] end
    return nil  -- ambiguous
end

-- ─── MOB TAGS ─────────────────────────────────────────────────────────────────

-- ─── INTERNAL HELPERS ─────────────────────────────────────────────────────────

-- Ensure a mob_tags row exists for (mob, zone) with all defaults.
-- Uses INSERT OR IGNORE so it is safe to call unconditionally.
-- Returns false, having told the player, when no row could be made: OR IGNORE
-- does not ignore a foreign key failure, so for an unknown area nothing is
-- inserted and every later UPDATE would "succeed" on no rows.
local function ensure_mob_tag_row(db, mob, zone)
    local code = db:exec(
        "INSERT OR IGNORE INTO mob_tags (mob, zone) VALUES (" ..
        fixsql(mob) .. ", " .. fixsql(zone) .. ")"
    )
    if code == sqlite3.OK then return true end
    if not area_is_known(db, zone) then
        ErrorNote("SnD: nothing saved -- the area '" .. tostring(zone) ..
                  "' is not in S&D's area list yet.")
    else
        ErrorNote("SnD: nothing saved: " .. tostring(db:errmsg()))
    end
    return false
end

-- ─── PUBLIC API ───────────────────────────────────────────────────────────────

-- Returns true if the given mob in zone has the specified boolean flag set.
-- flag must be one of BOOL_FLAGS. 'unique_mob' (UNIQUE is an SQL word) means
-- no other mob has a similar name: a priority to spot, nothing more.
local BOOL_FLAGS = { nowhere = true, nohunt = true, noscan = true, express = true,
                     levelok = true, unique_mob = true }

-- Brings the marks on the list being shown up to date.
local function tags_changed()
    if type(refresh_target_tag_marks) == "function" then refresh_target_tag_marks() end
end

function mob_has_tag(mob, zone, flag)
    if not BOOL_FLAGS[flag] then return false end
    local db = db_open()
    local result = false
    for row in db:nrows(
        "SELECT " .. flag .. " FROM mob_tags " ..
        "WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ) do
        result = row[flag] == 1
    end
    db_close(db)
    return result
end

-- Toggle a boolean mob flag ("nowhere", "nohunt", "noscan", or "express") for mob in zone.
-- Returns the new flag value: true = now on, false = now off,
-- nil = nothing was saved (the player has been told).
function mob_toggle_tag(mob, zone, flag)
    if not BOOL_FLAGS[flag] then
        ErrorNote("SnD: mob_toggle_tag: unknown flag '" .. tostring(flag) .. "'")
        return nil
    end

    local db = db_open()
    if not ensure_mob_tag_row(db, mob, zone) then
        db_close(db)
        return nil
    end

    local current = 0
    for row in db:nrows(
        "SELECT " .. flag .. " FROM mob_tags " ..
        "WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ) do
        current = row[flag] or 0
    end

    local new_val = (current == 0) and 1 or 0
    local ok, err = pcall(dbcheck, db, db:exec(
        "UPDATE mob_tags SET " .. flag .. "=" .. new_val ..
        " WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ), "mob_toggle_tag: " .. flag)

    db_close(db)
    if not ok then
        ErrorNote("SnD: mob_toggle_tag failed: " .. tostring(err))
        return nil
    end
    tags_changed()
    return new_val == 1
end

-- Set multiple boolean mob flags in one DB write.
-- flags = { nowhere=bool, nohunt=bool, noscan=bool } (any subset).
function mob_set_tags(mob, zone, flags)
    local db    = db_open()
    if not ensure_mob_tag_row(db, mob, zone) then
        db_close(db)
        return false
    end
    local saved = true
    local parts = {}
    for flag, val in pairs(flags) do
        if BOOL_FLAGS[flag] then
            parts[#parts + 1] = flag .. "=" .. (val and 1 or 0)
        end
    end
    if #parts > 0 then
        local ok, err = pcall(dbcheck, db, db:exec(
            "UPDATE mob_tags SET " .. table.concat(parts, ", ") ..
            " WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
        ), "mob_set_tags")
        if not ok then
            saved = false
            ErrorNote("SnD: mob_set_tags failed: " .. tostring(err))
        end
    end
    db_close(db)
    if saved then tags_changed() end
    return saved
end

-- Set or clear the priority room for a mob in a zone.
-- Pass roomid=nil to clear (the next sightings/kills rank is used instead).
function mob_set_priority_room(mob, zone, roomid)
    local db = db_open()
    if not ensure_mob_tag_row(db, mob, zone) then
        db_close(db)
        return false
    end

    local rid_sql = roomid and tostring(math.floor(tonumber(roomid))) or "NULL"
    if not dbguard(db, db:exec(
        "UPDATE mob_tags SET priority_room=" .. rid_sql ..
        " WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ), "mob_set_priority_room") then return false end

    db_close(db)
    return true
end

-- Returns the priority room ID for a mob in a zone, or nil if none is set.
function mob_get_priority_room(mob, zone)
    local db = db_open()
    local result = nil
    for row in db:nrows(
        "SELECT priority_room FROM mob_tags " ..
        "WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ) do
        result = row.priority_room
    end
    db_close(db)
    return result
end

-- ─── ROOMS BY ACTIVITY ───────────────────────────────────────────────────────

-- 'xset mob gq' / 'xset mob cp': the room this mob is in on a global quest (or
-- campaign), for a name several different mobs share.
local ACTIVITY_COLUMN = { gq = "gq_room", cp = "cp_room" }

-- Pass roomid=nil to remove the mark.
function mob_set_activity_room(mob, zone, kind, roomid)
    local col = ACTIVITY_COLUMN[kind]
    if not col then return false end
    local db = db_open()
    if not ensure_mob_tag_row(db, mob, zone) then
        db_close(db)
        return false
    end
    local rid_sql = roomid and tostring(math.floor(tonumber(roomid))) or "NULL"
    if not dbguard(db, db:exec(
        "UPDATE mob_tags SET " .. col .. "=" .. rid_sql ..
        " WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ), "mob_set_activity_room") then return false end
    db_close(db)
    return true
end

function mob_get_activity_room(mob, zone, kind)
    local col = ACTIVITY_COLUMN[kind]
    if not col then return nil end
    local db = db_open()
    local result = nil
    for row in db:nrows(
        "SELECT " .. col .. " AS room FROM mob_tags " ..
        "WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ) do
        result = row.room
    end
    db_close(db)
    return result
end

-- ─── ROOMS BY LEVEL ──────────────────────────────────────────────────────────

-- 'xset mob levelroom <mob> <min>-<max> [here|roomid]': where this mob is when
-- the campaign was taken at a level in that range. For a name that is two
-- different mobs in one area. Rows are one per (mob, zone, range).
function mob_level_room_set(mob, zone, min_level, max_level, roomid)
    local db = db_open()
    local ok = dbguard(db, db:exec(string.format(
        "INSERT OR REPLACE INTO mob_level_rooms (mob, zone, min_level, max_level, roomid) " ..
        "VALUES (%s, %s, %d, %d, %d)",
        fixsql(mob), fixsql(zone), min_level, max_level, roomid)), "mob_level_room_set")
    db_close(db)
    return ok ~= false
end

-- Removes every level room of a mob in a zone; returns how many there were.
function mob_level_room_clear(mob, zone)
    local db = db_open()
    local n = 0
    for row in db:nrows("SELECT COUNT(*) AS n FROM mob_level_rooms WHERE mob=" ..
                        fixsql(mob) .. " AND zone=" .. fixsql(zone)) do n = row.n end
    dbguard(db, db:exec("DELETE FROM mob_level_rooms WHERE mob=" .. fixsql(mob) ..
                        " AND zone=" .. fixsql(zone)), "mob_level_room_clear")
    db_close(db)
    return n
end

-- { {mob, min_level, max_level, roomid}, ... } for a zone.
function mob_level_rooms_list(zone)
    local out = {}
    local db = db_open()
    pcall(function()
        for row in db:nrows("SELECT mob, min_level, max_level, roomid FROM mob_level_rooms " ..
                            "WHERE zone=" .. fixsql(zone) .. " ORDER BY mob, min_level") do
            out[#out + 1] = { mob = row.mob, min_level = row.min_level,
                              max_level = row.max_level, roomid = row.roomid }
        end
    end)
    db_close(db)
    return out
end

-- "18-60" or "201+": { min, max }, or nil when it is not a range.
function mob_level_range(tok)
    tok = tostring(tok or "")
    local a, b = tok:match("^(%d+)%-(%d+)$")
    if a then
        a, b = tonumber(a), tonumber(b)
        if a > b then a, b = b, a end
        return a, b
    end
    a = tok:match("^(%d+)%+$")
    if a then return tonumber(a), 9999 end
    return nil
end

-- 'xset mob levelroom [list | <mob> clear | <mob> <min>-<max> [here|roomid]]'
function xset_mob_levelroom(name, line, wildcards)
    local args = Trim(tostring(wildcards and wildcards.args or ""))
    local zone = current_room and current_room.arid or ""
    local function usage()
        InfoNote("Usage: xset mob levelroom <mob> <min>-<max> [here|roomid]   (e.g. roc 1-100, roc 201+)")
        InfoNote("       xset mob levelroom <mob> clear      xset mob levelroom list")
    end
    if zone == "" then
        InfoNote("SnD: Not in a known area (no GMCP zone data).")
        return
    end
    if args == "" or args:lower() == "list" then
        local rows = mob_level_rooms_list(zone)
        if #rows == 0 then
            InfoNote("SnD: no level rooms set for ", zone, ".")
            usage()
            return
        end
        InfoNote("SnD: level rooms in ", zone, ":")
        for _, r in ipairs(rows) do
            InfoNote(string.format("  %-30s levels %d-%s  ->  room %d", r.mob, r.min_level,
                r.max_level >= 9999 and "up" or tostring(r.max_level), r.roomid))
        end
        return
    end

    local toks = {}
    for t in args:gmatch("%S+") do toks[#toks + 1] = t end
    local mob, clear = nil, false
    if #toks >= 2 and toks[#toks]:lower() == "clear" then
        mob, clear = table.concat(toks, " ", 1, #toks - 1), true
    end
    if clear then
        local n = mob_level_room_clear(mob, zone)
        InfoNote(n > 0 and string.format("SnD: cleared %d level room%s for '%s' (%s).", n, n == 1 and "" or "s", mob, zone)
                       or string.format("SnD: '%s' has no level rooms in %s.", mob, zone))
        if n > 0 then
            if type(snd_route_dirty) == "function" then snd_route_dirty() end
            if type(build_main_target_list) == "function" and (current_activity == "cp" or current_activity == "gq") then
                build_main_target_list(current_activity, area_room_type)
            end
        end
        return
    end

    local minl, maxl, roomtok
    local last, prev = toks[#toks], toks[#toks - 1]
    if mob_level_range(last) then
        minl, maxl = mob_level_range(last)
        mob = table.concat(toks, " ", 1, #toks - 1)
    elseif prev and mob_level_range(prev) and (last:lower() == "here" or tonumber(last)) then
        minl, maxl = mob_level_range(prev)
        roomtok = last
        mob = table.concat(toks, " ", 1, #toks - 2)
    end
    if not minl or not mob or mob == "" then usage() return end

    local roomid = tonumber(current_room.rmid)
    if roomtok and roomtok:lower() ~= "here" then roomid = tonumber(roomtok) end
    if not roomid or roomid <= 0 then
        InfoNote("SnD: Not in a known room. Stand where you find it, or give a room ID.")
        return
    end
    if not mob_level_room_set(mob, zone, minl, maxl, roomid) then return end
    InfoNote(string.format("SnD: '%s' (%s): campaign levels %d-%s go to room %d.", mob, zone, minl,
        maxl >= 9999 and "up" or tostring(maxl), roomid))
    if type(snd_route_dirty) == "function" then snd_route_dirty() end
    if type(build_main_target_list) == "function" and (current_activity == "cp" or current_activity == "gq") then
        build_main_target_list(current_activity, area_room_type)
    end
end

-- ─── MOB DIFFICULTY ───────────────────────────────────────────────────────────

-- Per-mob difficulty on the same 1-5 scale as areas.difficulty.
-- 0 means unrated: the mob inherits whatever its area is rated.
--
-- Ratings are per (mob, zone), so the same mob name in two areas is rated
-- independently -- the same grain the rest of mob_tags already uses.

-- Returns the stored rating for a mob, or 0 when it has none.
function mob_get_difficulty(mob, zone)
    local db     = db_open()
    local result = 0
    for row in db:nrows(
        "SELECT difficulty FROM mob_tags " ..
        "WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ) do
        result = tonumber(row.difficulty) or 0
    end
    db_close(db)
    return result
end

-- Set a mob's difficulty. Pass 0 to clear it (back to the area's rating).
-- Returns true on success, false when the value is out of range or the write
-- failed.
function mob_set_difficulty(mob, zone, value)
    local n = tonumber(value)
    if not n then
        ErrorNote("SnD: mob difficulty must be a number 0-5 (0 clears it).")
        return false
    end
    n = math.floor(n)
    if n < 0 or n > 5 then
        ErrorNote("SnD: mob difficulty must be 1-5, or 0 to clear it.")
        return false
    end

    local db = db_open()
    if not ensure_mob_tag_row(db, mob, zone) then
        db_close(db)
        return false
    end
    if not dbguard(db, db:exec(
        "UPDATE mob_tags SET difficulty=" .. n ..
        " WHERE mob=" .. fixsql(mob) .. " AND zone=" .. fixsql(zone)
    ), "mob_set_difficulty") then return false end
    db_close(db)
    return true
end

-- Returns { [mob_lowercase] = difficulty } for every rated mob in a zone.
-- Batched so the target list can annotate a whole campaign in one query
-- rather than one per mob.
function mob_difficulties_for_zone(zone)
    local out = {}
    local db  = db_open()
    for row in db:nrows(
        "SELECT mob, difficulty FROM mob_tags " ..
        "WHERE zone=" .. fixsql(zone) .. " AND difficulty > 0"
    ) do
        if row.mob then out[tostring(row.mob):lower()] = tonumber(row.difficulty) or 0 end
    end
    db_close(db)
    return out
end

-- Remove all tag data for a specific mob in a zone.
-- This deletes the entire mob_tags row (all flags cleared).
function mob_clear_tags(mob, zone)
    local db = db_open()
    if not dbguard(db, db:exec(
        "DELETE FROM mob_tags WHERE mob=" .. fixsql(mob) ..
        " AND zone=" .. fixsql(zone)
    ), "mob_clear_tags") then return false end
    db_close(db)
    tags_changed()
    return true
end

-- Return all mob_tags rows for a zone that have at least one flag or priority set.
-- Returns a list of {mob, nowhere, nohunt, noscan, express, levelok, priority_room} tables, sorted by mob.
function mob_list_tags(zone)
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT mob, nowhere, nohunt, noscan, express, levelok, unique_mob, difficulty, priority_room, gq_room, cp_room FROM mob_tags " ..
        "WHERE zone=" .. fixsql(zone) ..
        " AND (nowhere=1 OR nohunt=1 OR noscan=1 OR express=1 OR levelok=1 OR unique_mob=1" ..
        "      OR difficulty > 0 OR priority_room IS NOT NULL" ..
        "      OR gq_room IS NOT NULL OR cp_room IS NOT NULL) " ..
        "ORDER BY mob"
    ) do
        rows[#rows + 1] = {
            mob           = row.mob,
            nowhere       = row.nowhere == 1,
            nohunt        = row.nohunt == 1,
            noscan        = row.noscan == 1,
            express       = row.express == 1,
            levelok       = row.levelok == 1,
            unique_mob    = row.unique_mob == 1,
            difficulty    = tonumber(row.difficulty) or 0,
            priority_room = row.priority_room,
            gq_room       = row.gq_room,
            cp_room       = row.cp_room,
        }
    end
    db_close(db)
    return rows
end

-- ─── DB CLEANUP ───────────────────────────────────────────────────────────────

-- Alias handler: 'xdb clean'
-- Phase 1: strip aura/status flags from mob names already in the DB.
-- Phase 2: merge case-variant duplicates within the same (roomid, zone),
--          keeping the name with the most uppercase letters, summing counts.
function xdb_clean(name, line, wildcards)
    local db = db_open()
    local fixed_flags = 0
    local fixed_case  = 0

    local function count_upper(s)
        local n = 0
        for c in s:gmatch(".") do if c:match("%u") then n = n + 1 end end
        return n
    end

    local function strip_flags_phase(tbl, cnt_col)
        local flagged = {}
        for row in db:nrows(
            "SELECT id, mob, roomid, zone, " .. cnt_col ..
            " FROM " .. tbl .. " WHERE mob GLOB '(*' OR mob GLOB '[[]*'"
        ) do
            local stripped = strip_mob_flags(row.mob)
            if stripped ~= row.mob then
                flagged[#flagged+1] = {
                    id       = row.id,
                    stripped = stripped,
                    roomid   = row.roomid,
                    zone     = row.zone,
                    cnt      = row[cnt_col] or 0,
                }
            end
        end
        local ok, err = pcall(function()
            execute_in_transaction(db, function(db)
                for _, r in ipairs(flagged) do
                    local ex_id, ex_cnt
                    for row in db:nrows(
                        "SELECT id, " .. cnt_col .. " FROM " .. tbl ..
                        " WHERE mob=" .. fixsql(r.stripped) ..
                        " AND roomid=" .. r.roomid ..
                        " AND zone=" .. fixsql(r.zone)
                    ) do
                        ex_id  = row.id
                        ex_cnt = row[cnt_col] or 0
                    end
                    if ex_id then
                        db:exec("UPDATE " .. tbl .. " SET " .. cnt_col .. "=" ..
                            (ex_cnt + r.cnt) .. " WHERE id=" .. ex_id)
                        db:exec("DELETE FROM " .. tbl .. " WHERE id=" .. r.id)
                    else
                        db:exec("UPDATE " .. tbl .. " SET mob=" .. fixsql(r.stripped) ..
                            " WHERE id=" .. r.id)
                    end
                    fixed_flags = fixed_flags + 1
                end
            end)
        end)
        if not ok then ErrorNote("SnD: xdb clean (flags/" .. tbl .. "): " .. tostring(err)) end
    end

    local function merge_case_phase(tbl, cnt_col)
        local groups = {}
        for row in db:nrows(
            "SELECT LOWER(mob) AS ml, roomid, zone, COUNT(*) AS n FROM " .. tbl ..
            " GROUP BY LOWER(mob), roomid, zone HAVING n > 1"
        ) do
            groups[#groups+1] = {ml=row.ml, roomid=row.roomid, zone=row.zone}
        end
        local ok, err = pcall(function()
            execute_in_transaction(db, function(db)
                for _, g in ipairs(groups) do
                    local variants = {}
                    for row in db:nrows(
                        "SELECT id, mob, " .. cnt_col .. " FROM " .. tbl ..
                        " WHERE LOWER(mob)=" .. fixsql(g.ml) ..
                        " AND roomid=" .. g.roomid ..
                        " AND zone=" .. fixsql(g.zone)
                    ) do
                        variants[#variants+1] = {id=row.id, mob=row.mob, cnt=row[cnt_col] or 0}
                    end
                    if #variants > 1 then
                        local best = variants[1]
                        local best_u = count_upper(best.mob)
                        for i = 2, #variants do
                            local v = variants[i]
                            local vu = count_upper(v.mob)
                            if vu > best_u or (vu == best_u and #v.mob > #best.mob) then
                                best = v; best_u = vu
                            end
                        end
                        local total = 0
                        for _, v in ipairs(variants) do total = total + v.cnt end
                        db:exec("UPDATE " .. tbl .. " SET " .. cnt_col .. "=" .. total ..
                            " WHERE id=" .. best.id)
                        for _, v in ipairs(variants) do
                            if v.id ~= best.id then
                                db:exec("DELETE FROM " .. tbl .. " WHERE id=" .. v.id)
                                fixed_case = fixed_case + 1
                            end
                        end
                    end
                end
            end)
        end)
        if not ok then ErrorNote("SnD: xdb clean (case/" .. tbl .. "): " .. tostring(err)) end
    end

    strip_flags_phase("mob_sightings", "seen_count")
    strip_flags_phase("mob_kills",     "kill_count")
    merge_case_phase("mob_sightings",  "seen_count")
    merge_case_phase("mob_kills",      "kill_count")

    db_close(db)
    InfoNote(string.format(
        "SnD: DB cleanup complete — %d flag entries cleaned, %d case duplicates merged.",
        fixed_flags, fixed_case))
end

-- ─── XMOB ─────────────────────────────────────────────────────────────────────

local XMOB_MAX = 40

-- Rooms where a mob has been seen or killed. An exact name wins; otherwise any
-- name containing the text.
local function find_mob_rooms(text)
    local db = db_open()
    local function query(cond)
        local rows = {}
        for row in db:nrows(
            "SELECT mob, zone, roomid, MAX(room_name) AS room_name, " ..
            "SUM(seen) AS seen, SUM(killed) AS killed FROM (" ..
            "SELECT mob, zone, roomid, room_name, seen_count AS seen, 0 AS killed " ..
            "FROM mob_sightings WHERE " .. cond ..
            " UNION ALL SELECT mob, zone, roomid, NULL, 0, kill_count " ..
            "FROM mob_kills WHERE " .. cond ..
            ") WHERE roomid > 0 GROUP BY LOWER(mob), zone, roomid " ..
            "ORDER BY zone, LOWER(mob), killed DESC, seen DESC, roomid"
        ) do
            rows[#rows + 1] = row
        end
        return rows
    end
    local lc = text:lower()
    local rows = query("LOWER(mob)=" .. fixsql(lc))
    if #rows == 0 then
        local like = lc:gsub("[\\%%_]", "\\%0")
        rows = query("LOWER(mob) LIKE " .. fixsql("%" .. like .. "%") .. " ESCAPE '\\'")
    end
    db_close(db)
    -- A room only ever killed in has no name here: the map has it.
    local nameless = {}
    for i = 1, math.min(#rows, XMOB_MAX) do
        if not rows[i].room_name then nameless[#nameless + 1] = rows[i] end
    end
    if #nameless > 0 and mapper_db_file then
        pcall(function()
            local mapdb = sqlite3.open(mapper_db_file)
            for _, r in ipairs(nameless) do
                for m in mapdb:nrows("SELECT name FROM rooms WHERE uid=" .. fixsql(tostring(r.roomid))) do
                    r.room_name = m.name
                end
            end
            mapdb:close()
        end)
    end
    return rows
end

-- Alias handler: 'xmob <name>'
function xmob_command(name, line, wildcards)
    local text = Trim(wildcards and wildcards.mob or "")
    if text == "" then
        InfoNote("Usage: xmob <mob name>")
        return
    end
    local rows = find_mob_rooms(text)
    if #rows == 0 then
        InfoNote("SnD: you have never seen or killed a mob matching '", text, "'.")
        return
    end
    local shown = {}
    for i = 1, math.min(#rows, XMOB_MAX) do
        shown[i] = { rmid = tonumber(rows[i].roomid), arid = rows[i].zone, name = rows[i].room_name }
    end
    set_result_list(shown, text)
    InfoNote("SnD: rooms for '", text, "':")
    local group
    for i = 1, #shown do
        local r = rows[i]
        local head = r.zone .. " -- " .. r.mob
        if head:lower() ~= group then
            group = head:lower()
            InfoNote(head)
        end
        print_go_link(i, string.format("  %3d  %-34s  room %-6d  seen %-4d  killed %d",
            i, tostring(r.room_name or "?"):sub(1, 34), r.roomid, r.seen, r.killed))
    end
    if #rows > XMOB_MAX then
        InfoNote("SnD: ", #rows - XMOB_MAX, " more room(s) not shown; type more of the name.")
    end
end
