-- areas.lua
-- Area data management: JSON seed loading, in-memory cross-reference,
-- maze room management, and CRUD for user/scraped (non-JSON) areas.
-- Depends on: constants.lua, util.lua, db.lua, characters.lua

-- ─── CONSTANTS ────────────────────────────────────────────────────────────────

-- Raw URL for the areas.json seed file.  Only fetched on fresh installs.
-- Resolved at call time through snd_raw_url() (XML preamble) rather than
-- hardcoded here, so the repository is named in exactly one place.
local function areas_json_url()
    if type(snd_raw_url) == "function" then return snd_raw_url("areas.json") end
    ErrorNote("SnD: remote source is not configured; cannot fetch areas.json.")
    return nil
end

-- ─── IN-MEMORY CROSS-REFERENCE ────────────────────────────────────────────────

-- Maps lowercased area name → area key string.
-- Built by build_area_name_xref() during init_plugin_after_load().
local _area_xref = {}

-- Returns the area key for a given area name (case-insensitive), or nil.
function area_key_from_name(name)
    if not name then return nil end
    return _area_xref[name:lower()]
end

-- Return the start_room id for the given area identifier.
-- exact=true  : arid must match areas.key exactly.
-- exact=false : tries exact key first, then falls back to a substring search on key and name.
-- Returns a positive integer room id, or nil if no start room is set.
function get_start_room(arid, exact)
    if not arid or arid == "" then return nil end
    local db  = db_open()
    local rid = nil

    -- Always try exact key match first.
    for row in db:nrows(
        "SELECT start_room FROM areas WHERE key=" .. fixsql(arid) ..
        " AND start_room IS NOT NULL LIMIT 1"
    ) do
        rid = row.start_room
    end

    -- Partial/name fallback when exact=false and key match found nothing.
    if not rid and not exact then
        local lc = arid:lower()
        -- Try the in-memory name xref first (fast path).
        local key = _area_xref[lc]
        if key then
            for row in db:nrows(
                "SELECT start_room FROM areas WHERE key=" .. fixsql(key) ..
                " AND start_room IS NOT NULL LIMIT 1"
            ) do
                rid = row.start_room
            end
        end
        -- Last resort: LIKE search on key and name columns.
        if not rid then
            for row in db:nrows(
                "SELECT start_room FROM areas " ..
                "WHERE (key LIKE " .. fixsql("%" .. arid .. "%") ..
                "    OR name LIKE " .. fixsql("%" .. arid .. "%") .. ")" ..
                " AND start_room IS NOT NULL LIMIT 1"
            ) do
                rid = row.start_room
            end
        end
    end

    db_close(db)
    return rid and tonumber(rid) or nil
end

-- Tables whose rows belong to an area, and the column that names it.
local AREA_OWNED = {
    { "mob_keywords", "zone" }, { "mob_sightings", "zone" }, { "mob_kills", "zone" },
    { "maze_rooms", "zone" }, { "mob_tags", "zone" }, { "mob_duplicates", "arid" },
}

-- A stub area is one the keyword migration made out of a display name
-- ("Chakra Spire" as a key) when the real area ("chakra") has the same name.
-- Moves what was filed under the stub to the real key and drops the stub.
-- Returns how many stubs were folded in. Safe to run any number of times.
function repair_stub_areas(db)
    local pairs_found = {}
    for row in db:nrows(
        "SELECT s.key AS stub, r.key AS real FROM areas s " ..
        "JOIN areas r ON LOWER(r.name) = LOWER(s.name) AND r.key != s.key " ..
        "WHERE s.source = 'stub' AND r.source != 'stub' " ..
        "ORDER BY s.key, r.key"
    ) do
        if not pairs_found[row.stub] then pairs_found[row.stub] = row.real end
    end
    local count, moved = 0, 0
    for stub, real in pairs(pairs_found) do
        -- One stub at a time, all or nothing: a busy database must not leave
        -- rows deleted that were never moved.
        local good = db:exec("SAVEPOINT snd_stub") == 0
        local moved_here = 0
        for _, t in ipairs(AREA_OWNED) do
            if not good then break end
            local tbl, col = t[1], t[2]
            -- Rows the real area already has stay as they are.
            local okp = pcall(function()
                local function run(sql) if db:exec(sql) ~= 0 then error("stub repair: " .. tostring(db:errmsg())) end end
                if tbl == "mob_keywords" then
                    -- char_id is NULL for global keywords and NULLs never
                    -- collide in the UNIQUE index, so this is checked here.
                    run("DELETE FROM mob_keywords WHERE zone = " .. fixsql(stub) ..
                            " AND EXISTS (SELECT 1 FROM mob_keywords k WHERE k.zone = " .. fixsql(real) ..
                            " AND k.mob_name = mob_keywords.mob_name AND k.char_id IS mob_keywords.char_id)")
                end
                run("UPDATE OR IGNORE " .. tbl .. " SET " .. col .. " = " .. fixsql(real) ..
                    " WHERE " .. col .. " = " .. fixsql(stub))
                if tbl == "mob_keywords" then moved_here = moved_here + (db:changes() or 0) end
                run("DELETE FROM " .. tbl .. " WHERE " .. col .. " = " .. fixsql(stub))
            end)
            if not okp then good = false end
        end
        if good then
            good = pcall(function()
                if db:exec("DELETE FROM areas WHERE key = " .. fixsql(stub) .. " AND source = 'stub'") ~= 0 then
                    error("stub repair: " .. tostring(db:errmsg()))
                end
            end)
        end
        if good then
            db:exec("RELEASE snd_stub")
            count, moved = count + 1, moved + moved_here
        else
            db:exec("ROLLBACK TO snd_stub"); db:exec("RELEASE snd_stub")
        end
    end
    if count > 0 and type(InfoNote) == "function" then
        InfoNote(string.format("SnD: folded %d duplicate area row(s) into the real areas (%d keyword(s) moved).",
                               count, moved))
    end
    return count
end

-- Build (or rebuild) the in-memory area name → key cross-reference from the DB.
-- Called once at plugin load; safe to call again after areas table changes.
--
-- Two rows can share a name: the real area and a stub that an old keyword
-- exception filed under the display name. The real one wins, whichever order
-- the rows come in.
function build_area_name_xref()
    _area_xref = {}
    local db = db_open()
    if type(repair_stub_areas) == "function" then pcall(repair_stub_areas, db) end
    local from_stub = {}
    for row in db:nrows("SELECT key, name, source FROM areas") do
        local lc = row.name:lower()
        local is_stub = row.source == "stub"
        if _area_xref[lc] == nil or (from_stub[lc] and not is_stub) then
            _area_xref[lc] = row.key
            from_stub[lc] = is_stub
        end
    end
    db_close(db)
end

-- ─── MARKS: USER-DEFINED ROOM SHORTCUTS ──────────────────────────────────────

-- Look up a custom mark by name (case-insensitive). Returns the room_id or nil.
function get_mark_room(name)
    if not name or name == "" then return nil end
    local db  = db_open()
    local rid = nil
    for row in db:nrows(
        "SELECT room_id FROM marks WHERE name=" .. fixsql(name) .. " LIMIT 1"
    ) do
        rid = row.room_id
    end
    db_close(db)
    return rid and tonumber(rid) or nil
end

-- Fetch all marks ordered by name.
-- Returns array of {id, name, room_id, area_name, room_name}.
local function db_get_all_marks()
    local db   = db_open()
    local rows = {}
    for row in db:nrows(
        "SELECT id, name, room_id, area_name, room_name FROM marks ORDER BY name ASC"
    ) do
        rows[#rows + 1] = {
            id        = row.id,
            name      = row.name,
            room_id   = row.room_id,
            area_name = row.area_name or "",
            room_name = row.room_name or "",
        }
    end
    db_close(db)
    return rows
end

-- Return the area_name and room_name for the current GMCP room if its id
-- matches roomid, otherwise return empty strings.
local function gmcp_room_info(roomid)
    local cur = tonumber(gmcp("room.info.num") or "")
    if cur == roomid then
        return gmcp("room.info.zone") or "", gmcp("room.info.name") or ""
    end
    return "", ""
end

-- If mark_name exactly matches a known area key that has no start room set,
-- also fill in areas.start_room.  xset_area_list_unset's own hint text
-- promises this ("visit entry point, then: xset mark"), and real routing
-- (area_anchor_room in pathing.lua, get_start_room's exact-key lookup) only
-- ever reads areas.start_room -- a same-named mark alone doesn't help
-- anything but 'xrt <name>'.  Only fills a genuinely empty start_room;
-- never overwrites one that's already configured.
-- Returns true if it filled in a start room.
local function _fill_area_start_room_from_mark(db, mark_name, roomid)
    local key = mark_name:lower()
    local found, existing = false, nil
    for row in db:nrows(
        "SELECT start_room FROM areas WHERE key=" .. fixsql(key) .. " LIMIT 1"
    ) do
        found = true
        existing = tonumber(row.start_room)
    end
    if not found or (existing and existing > 0) then return false end

    dbcheck(db, db:exec(
        "UPDATE areas SET start_room=" .. roomid .. ", updated_at=" .. os.time() ..
        " WHERE key=" .. fixsql(key)
    ), "_fill_area_start_room_from_mark")
    return true
end

-- Alias handler: 'xset mark'  (no arguments)
-- Inserts a mark for the current room using the GMCP zone name as the mark name.
function xset_mark_current(name, line, wildcards)
    local zone   = gmcp("room.info.zone") or ""
    local roomid = tonumber(gmcp("room.info.num") or "")
    local rname  = strip_colours(gmcp("room.info.name") or "")

    if zone == "" or not roomid or roomid <= 0 then
        UsageNote("SnD: No room data available — are you connected and in a room?")
        return
    end

    local db = db_open()
    if not dbguard(db, db:exec(
        "INSERT OR REPLACE INTO marks (name, room_id, area_name, room_name) VALUES (" ..
        fixsql(zone) .. ", " .. tostring(roomid) .. ", " ..
        fixsql(zone) .. ", " .. fixsql(rname) .. ")"
    ), "xset_mark_current") then return end
    local filled_start = _fill_area_start_room_from_mark(db, zone, roomid)
    db_close(db)

    InfoNote(string.format(
        "SnD: Mark '%s' → %s (room %d) saved. Use 'xrt %s' to navigate here.",
        zone, rname ~= "" and rname or "unknown room", roomid, zone))
    if filled_start then
        InfoNote(string.format(
            "SnD: '%s' had no start room configured — set it to room %d.", zone, roomid))
    end
end

-- Alias handler: 'xset mark <name> <roomid>'
-- Inserts or replaces a named room shortcut.
-- If the player is currently standing in <roomid>, area_name and room_name
-- are captured from GMCP automatically.
function xset_mark_set(name, line, wildcards)
    local mname  = Trim((wildcards and (wildcards.mname  or wildcards[1])) or "")
    local roomid = tonumber((wildcards and (wildcards.roomid or wildcards[2])) or "")
    if mname == "" or not roomid or roomid <= 0 then
        InfoNote("SnD: Usage: xset mark <name> <roomid>")
        InfoNote("SnD: Example: xset mark bloodlust 45933")
        return
    end
    local area_name, room_name = gmcp_room_info(roomid)
    local db = db_open()
    if not dbguard(db, db:exec(
        "INSERT OR REPLACE INTO marks (name, room_id, area_name, room_name) VALUES (" ..
        fixsql(mname)      .. ", " .. tostring(roomid) .. ", " ..
        fixsql(area_name)  .. ", " .. fixsql(room_name) .. ")"
    ), "xset_mark_set") then return end
    local filled_start = _fill_area_start_room_from_mark(db, mname, roomid)
    db_close(db)

    local loc = (room_name ~= "" and room_name) or ("room " .. roomid)
    InfoNote(string.format(
        "SnD: Mark '%s' → %s saved. Use 'xrt %s' to navigate there.",
        mname, loc, mname))
    if filled_start then
        InfoNote(string.format(
            "SnD: '%s' had no start room configured — set it to room %d.", mname, roomid))
    end
end

-- ─── MARKS TABLE DISPLAY ─────────────────────────────────────────────────────

-- Column widths for the marks table (content width, not including borders).
local MW_NUM  = 4
local MW_NAME = 22
local MW_AREA = 14
local MW_ROOM = 30
local MW_VNUM = 6

-- Truncate/pad s to exactly n chars.
local function mpad(s, n)
    s = tostring(s or "")
    if #s > n then return s:sub(1, n - 1) .. "…" end
    return s .. string.rep(" ", n - #s)
end
local function mpad_r(s, n)
    s = tostring(s or "")
    if #s > n then return s:sub(1, n) end
    return string.rep(" ", n - #s) .. s
end

-- Row of separator dashes.
local _MARKS_BORDER =
    "+" .. string.rep("-", MW_NUM  + 2) ..
    "+" .. string.rep("-", MW_NAME + 2) ..
    "+" .. string.rep("-", MW_AREA + 2) ..
    "+" .. string.rep("-", MW_ROOM + 2) ..
    "+" .. string.rep("-", MW_VNUM + 2) .. "+"

-- Print a formatted table of marks rows.  All rows is the full sorted list so
-- indices (i) are globally stable for edit/delete commands.
-- If filter_fn is provided only rows where filter_fn(row) is true are shown,
-- but they are displayed with their original index.
local function marks_print_table(all_rows, filter_fn, title)
    local C_BORDER = ColourNameToRGB "gray"
    local C_HEADER = ColourNameToRGB "white"
    local C_ODD    = ColourNameToRGB "silver"
    local C_EVEN   = ColourNameToRGB "lightcyan"
    local C_NAME   = ColourNameToRGB "yellow"
    local C_STAR   = ColourNameToRGB "lightgreen"
    local C_BG     = ColourNameToRGB "black"

    local old_fg = GetNoteColourFore()

    -- Helper: print one color segment without newline.
    local function t(fg, text) ColourTell(fg, C_BG, text) end

    -- Header line above the table.
    if title then
        SetNoteColourFore(C_HEADER)
        Note(title)
    end

    SetNoteColourFore(C_BORDER)
    Note(_MARKS_BORDER)

    -- Column headers.
    t(C_BORDER, "| ")
    t(C_HEADER, mpad_r("#", MW_NUM))
    t(C_BORDER, " | ")
    t(C_HEADER, mpad("name", MW_NAME))
    t(C_BORDER, " | ")
    t(C_HEADER, mpad("area", MW_AREA))
    t(C_BORDER, " | ")
    t(C_HEADER, mpad("room name", MW_ROOM))
    t(C_BORDER, " | ")
    t(C_HEADER, mpad_r("vnum", MW_VNUM))
    t(C_BORDER, " |")
    Note("")

    SetNoteColourFore(C_BORDER)
    Note(_MARKS_BORDER)

    local printed = 0
    for i, row in ipairs(all_rows) do
        if not filter_fn or filter_fn(row) then
            local C_ROW = (printed % 2 == 0) and C_ODD or C_EVEN
            local area  = row.area_name ~= "" and row.area_name or "?"
            local rname = row.room_name ~= "" and row.room_name or "?"
            local marked = (row.area_name == "" or row.room_name == "") and "*" or " "
            t(C_BORDER, "|")
            t(C_STAR,   marked)
            t(C_ROW,    mpad_r(i, MW_NUM))
            t(C_BORDER, " | ")
            t(C_NAME,   mpad(row.name, MW_NAME))
            t(C_BORDER, " | ")
            t(C_ROW,    mpad(area,     MW_AREA))
            t(C_BORDER, " | ")
            t(C_ROW,    mpad(rname,    MW_ROOM))
            t(C_BORDER, " | ")
            t(C_ROW,    mpad_r(row.room_id, MW_VNUM))
            t(C_BORDER, " |")
            Note("")
            printed = printed + 1
        end
    end

    SetNoteColourFore(C_BORDER)
    Note(_MARKS_BORDER)

    SetNoteColourFore(old_fg)
    return printed
end

-- How many areas have a start room.  Before v6 'xset mark' set exactly that,
-- so these are a pre-v6 player's marks; 'xset marks' lists only the named
-- shortcuts that came with v6.
local function start_room_count()
    local n = 0
    pcall(function()
        local db = db_open()
        for r in db:nrows("SELECT COUNT(*) AS n FROM areas WHERE start_room IS NOT NULL AND start_room > 0") do
            n = tonumber(r.n) or 0
        end
        db_close(db)
    end)
    return n
end

local function start_room_pointer()
    local n = start_room_count()
    if n > 0 then
        InfoNote(string.format(
            "  Before v6, 'xset mark' set an area's start room. Those marks are kept: %d area%s with one are listed by 'xmark list'.",
            n, n == 1 and "" or "s"))
    end
end

-- Alias handler: 'xset marks'
-- Prints a numbered list of all user-defined marks.
function xset_marks_list(name, line, wildcards)
    local rows = db_get_all_marks()
    if #rows == 0 then
        InfoNote("SnD: No marks defined. Use 'xset mark <name> <roomid>' to add one.")
        start_room_pointer()
        return
    end
    local title = string.format("Marks (%d):", #rows)
    marks_print_table(rows, nil, title)
    InfoNote("  * = room/area name not yet resolved from mapper DB.")
    InfoNote("  Commands: xset marks edit <#>  |  xset marks delete <#>  |  xset marks <search>")
    start_room_pointer()
end

-- Alias handler: 'xset marks <keyword>'
-- Shows marks whose name, area, or room name contains the keyword (case-insensitive).
function xset_marks_search(name, line, wildcards)
    local kw = Trim((wildcards and (wildcards.kw or wildcards[1])) or "")
    if kw == "" or kw:lower() == "list" or kw:lower() == "all" then
        xset_marks_list(name, line, wildcards)   -- 'xset marks list' is the list, not a search for "list"
        return
    end
    local rows = db_get_all_marks()
    if #rows == 0 then
        InfoNote("SnD: No marks defined.")
        return
    end
    local lkw = kw:lower()
    local function matches(row)
        return row.name:lower():find(lkw, 1, true) or
               row.area_name:lower():find(lkw, 1, true) or
               row.room_name:lower():find(lkw, 1, true) or
               tostring(row.room_id):find(lkw, 1, true)
    end
    local title = string.format("Marks matching '%s':", kw)
    local n = marks_print_table(rows, matches, title)
    if n == 0 then
        InfoNote(string.format("SnD: No marks match '%s'.", kw))
    else
        InfoNote(string.format("  %d match%s. Index numbers are global (for edit/delete).",
            n, n == 1 and "" or "es"))
    end
end

-- Alias handler: 'xset marks edit <N>'
-- Opens inputboxes pre-filled with the current name and room for entry N.
-- If the player is standing in the new room, area_name/room_name are refreshed.
function xset_marks_edit(name, line, wildcards)
    local idx = tonumber((wildcards and (wildcards.idx or wildcards[1])) or "")
    if not idx then
        InfoNote("SnD: Usage: xset marks edit <#>  (see 'xset marks' for numbers)")
        return
    end
    local rows = db_get_all_marks()
    local row  = rows[idx]
    if not row then
        InfoNote(string.format("SnD: No entry #%d. Run 'xset marks' to see valid numbers.", idx))
        return
    end

    local function nonempty(s)  return #Trim(s) > 0 end
    local function isnumber(s)  return tonumber(Trim(s)) ~= nil end

    local new_name = utils.inputbox(
        string.format("Edit name for mark (currently → room %d).", row.room_id),
        "Mark name", row.name, nil, 0, { validate = nonempty }
    )
    if not new_name then return end
    new_name = Trim(new_name)

    local new_room_str = utils.inputbox(
        string.format("Edit room ID for mark '%s'.", new_name),
        "Room ID", tostring(row.room_id), nil, 0, { validate = isnumber }
    )
    if not new_room_str then return end
    local new_room = tonumber(Trim(new_room_str))

    -- Refresh area/room name from GMCP if standing in the (possibly new) room.
    local area_name, room_name = gmcp_room_info(new_room)
    -- If GMCP didn't match, preserve existing names when the room id didn't change.
    if area_name == "" and new_room == row.room_id then
        area_name = row.area_name
        room_name = row.room_name
    end

    local db = db_open()
    if not dbguard(db, db:exec("DELETE FROM marks WHERE id=" .. tostring(row.id)),
                   "xset_marks_edit delete") then return end
    if not dbguard(db, db:exec(
        "INSERT OR REPLACE INTO marks (name, room_id, area_name, room_name) VALUES (" ..
        fixsql(new_name)  .. ", " .. tostring(new_room) .. ", " ..
        fixsql(area_name) .. ", " .. fixsql(room_name)  .. ")"
    ), "xset_marks_edit insert") then return end
    local filled_start = _fill_area_start_room_from_mark(db, new_name, new_room)
    db_close(db)

    local loc = (room_name ~= "" and room_name) or ("room " .. new_room)
    InfoNote(string.format("SnD: Mark updated: '%s' → %s.", new_name, loc))
    if filled_start then
        InfoNote(string.format(
            "SnD: '%s' had no start room configured — set it to room %d.", new_name, new_room))
    end
end

-- Alias handler: 'xset marks delete <N>'
-- Deletes mark entry N by its database id.
function xset_marks_delete(name, line, wildcards)
    local idx = tonumber((wildcards and (wildcards.idx or wildcards[1])) or "")
    if not idx then
        InfoNote("SnD: Usage: xset marks delete <#>  (see 'xset marks' for numbers)")
        return
    end
    local rows = db_get_all_marks()
    local row  = rows[idx]
    if not row then
        InfoNote(string.format("SnD: No entry #%d. Run 'xset marks' to see valid numbers.", idx))
        return
    end
    local db = db_open()
    if not dbguard(db, db:exec("DELETE FROM marks WHERE id=" .. tostring(row.id)),
                   "xset_marks_delete") then return end
    db_close(db)
    local loc = row.room_name ~= "" and row.room_name or ("room " .. row.room_id)
    InfoNote(string.format("SnD: Mark '%s' (%s) deleted.", row.name, loc))
end

-- ─── LEGACY VARIABLE IMPORT ──────────────────────────────────────────────────

-- Alias handler: 'xset import'
-- One-time import of mcvar_area_range and mcvar_areaStartRooms from the
-- old plugin state into the current database.  Safe to re-run — uses
-- INSERT OR IGNORE / UPDATE so nothing is duplicated or overwritten blindly.
--
-- mcvar_area_range:     inserts area rows not already present (source='scrape').
-- mcvar_areaStartRooms: for each key —
--   · known area key, same room   → skip
--   · known area key, diff room   → update areas.start_room
--   · unknown key                 → insert into marks as a user shortcut
function xset_import_area_vars(name, line, wildcards)
    local imported_areas  = 0
    local updated_starts  = 0
    local imported_marks  = 0
    local marks_present   = 0
    local skipped         = 0

    local _pid = GetPluginID()

    -- ── Part A: mcvar_area_range ──────────────────────────────────────────────
    local range_raw  = GetPluginVariable(_pid, "mcvar_area_range")
    local starts_raw = GetPluginVariable(_pid, "mcvar_areaStartRooms")

    if (not range_raw or range_raw == "") and (not starts_raw or starts_raw == "") then
        InfoNote("SnD: mcvar_area_range and mcvar_areaStartRooms are not set — nothing to import.")
        InfoNote("SnD: These variables come from the old plugin state. If you have no prior")
        InfoNote("SnD: installation, use 'xset mark <name> <roomid>' to add marks manually.")
        return
    end

    local db = db_open()

    -- Open the GMCP mapper SQLite database for room/area name lookups.
    -- mapper_db_file is set in db.lua from the mapper plugin variable.
    local mapdb = mapper_db_file and sqlite3.open(mapper_db_file) or nil

    -- Given a room vnum, return area_name and room_name from the mapper DB,
    -- in that order (matching the `local aname, rname = ...` call site below).
    -- Falls back to empty strings if the mapper DB is unavailable or the room
    -- hasn't been mapped yet.
    local function mapper_room_info(rid)
        if not mapdb then return "", "" end
        for row in mapdb:nrows(
            "SELECT r.name AS rname, a.name AS aname " ..
            "FROM rooms r LEFT JOIN areas a ON r.area = a.uid " ..
            "WHERE r.uid = " .. tostring(rid) .. " LIMIT 1"
        ) do
            return row.aname or "", row.rname or ""
        end
        return "", ""
    end

    if range_raw and range_raw ~= "" then
        local ok, obj = pcall(function() return (loadstring("return " .. range_raw))() end)
        if ok and type(obj) == "table" then
            for disp_name, data in pairs(obj) do
                local key = type(data) == "table" and data.arid
                if type(key) == "string" and key ~= "" then
                    local mn = tonumber(data.min)
                    local mx = tonumber(data.max)
                    db:exec(
                        "INSERT OR IGNORE INTO areas (key, name, minlvl, maxlvl, source, difficulty) " ..
                        "VALUES (" .. fixsql(key) .. ", " .. fixsql(tostring(disp_name)) ..
                        ", " .. (mn or 1) .. ", " .. (mx or 201) .. ", 'scrape', 0)"
                    )
                    if db:changes() > 0 then imported_areas = imported_areas + 1 end
                end
            end
        end
    end

    -- ── Part B: mcvar_areaStartRooms ─────────────────────────────────────────
    if starts_raw and starts_raw ~= "" then
        local ok, obj = pcall(function() return (loadstring("return " .. starts_raw))() end)
        if not ok then
            InfoNote("SnD import: areaStartRooms parse error: " .. tostring(obj))
        elseif type(obj) == "table" then
            for key, data in pairs(obj) do
                local roomid = type(data) == "table" and tonumber(data.roomid)
                if type(key) == "string" and key ~= "" and roomid and roomid > 0 then
                    local lc_key     = key:lower()
                    local area_start = nil
                    local area_row   = nil
                    for row in db:nrows(
                        "SELECT start_room FROM areas WHERE key=" .. fixsql(lc_key) .. " LIMIT 1"
                    ) do
                        area_row  = row
                        area_start = tonumber(row.start_room)
                    end

                    if area_row then
                        -- Key is a known area keyword → update its start room if different.
                        if area_start ~= roomid then
                            db:exec(
                                "UPDATE areas SET start_room=" .. roomid ..
                                " WHERE key=" .. fixsql(lc_key)
                            )
                            updated_starts = updated_starts + 1
                        else
                            skipped = skipped + 1
                        end
                    else
                        -- Key is a user mark.  Look up room/area names from the mapper DB.
                        local aname, rname = mapper_room_info(roomid)
                        local ins_ok, ins_err = pcall(function()
                            dbcheck(db, db:exec(
                                "INSERT OR IGNORE INTO marks (name, room_id, area_name, room_name) " ..
                                "VALUES (" .. fixsql(key) .. ", " .. roomid ..
                                ", " .. fixsql(aname) .. ", " .. fixsql(rname) .. ")"
                            ), "import marks insert")
                        end)
                        if not ins_ok then
                            InfoNote("SnD import: INSERT failed for '" .. key ..
                                     "': " .. tostring(ins_err))
                        elseif db:changes() > 0 then
                            imported_marks = imported_marks + 1
                        else
                            marks_present = marks_present + 1      -- came across when the database upgraded
                        end
                    end
                end
            end
        end
    end

    if mapdb then mapdb:close() end
    db_close(db)

    InfoNote(string.format(
        "SnD: Import complete — %d area(s) added, %d start room(s) updated, " ..
        "%d mark(s) added, %d already correct.",
        imported_areas, updated_starts, imported_marks, skipped))
    if imported_marks > 0 then
        InfoNote("SnD: Room names will be filled in automatically as you visit each marked room.")
    end

    -- "0 imported, 28 skipped" reads as a failure, and the command's name
    -- invites the reading that everything from the old plugin comes through
    -- here. Neither is so: skipped rows are ones already matching, and this
    -- only ever covered area ranges, start rooms and marks. Keywords, mob
    -- tags and history come across when the database upgrades itself on the
    -- first run of the new version, which has already happened by the time
    -- anyone can type this. Said plainly, because someone with months of
    -- keyword work has no other way to tell those two apart.
    if imported_areas == 0 and updated_starts == 0 and imported_marks == 0 then
        InfoNote("SnD: Nothing needed importing -- ", tostring(skipped),
                 " entr", (skipped == 1) and "y was" or "ies were",
                 " already correct. That is a finished import, not a failed one.")
    end
    -- Before v6 a 'mark' was an area's start room, and those came across when the
    -- database upgraded. They are listed by 'xmark list', not by 'xset marks',
    -- which holds the named shortcuts added in v6.
    if marks_present > 0 then
        InfoNote("SnD: ", tostring(marks_present), " named mark", marks_present == 1 and " was" or "s were",
                 " already in place from the upgrade: 'xset marks' lists them.")
    end
    if skipped > 0 or updated_starts > 0 then
        InfoNote("SnD: Marks that only set an area's start room are in place too: 'xmark list' shows them. ",
                 "'xset marks' lists the named marks made with 'xset mark <name> <roomid>'.")
    end
    InfoNote("SnD: 'xset import' covers area level ranges, area start rooms " ..
             "and marks. Keywords and mob tags are not part of it: those came " ..
             "across when the database upgraded on first run. " ..
             "'xset kw list' shows the keywords you have.")
end

-- ─── IN-MEMORY MAZE ROOM CACHE ────────────────────────────────────────────────

-- Rebuilds the global mazeStartRooms table from the DB.
-- mazeStartRooms is the in-memory cache used by existing scan display code.
-- Format: mazeStartRooms[roomid] = { areaname = zone_key }
function load_maze_rooms_cache()
    mazeStartRooms = {}
    local db = db_open()
    for row in db:nrows("SELECT roomid, zone FROM maze_rooms") do
        mazeStartRooms[row.roomid] = { areaname = row.zone }
    end
    db_close(db)
end

-- ─── JSON SEED ────────────────────────────────────────────────────────────────

-- Initiate an async download of areas.json if the areas table is empty.
-- Returns immediately; the actual insert happens in areas_json_received().
-- Makes sure the one-time seed (start rooms and keyword exceptions) gets
-- applied: runs it if it is waiting, and downloads it for an install that never
-- had it -- the release archive ships the modules without it.
function snd_ensure_seed_data()
    if snd_get_setting("seed_data_applied", "") ~= "" then return end
    if type(snd_apply_pending_seed) == "function" then
        snd_apply_pending_seed()
        return
    end

    local path = GetPluginInfo(GetPluginID(), 20) .. "snd_modules/seed_data.lua"
    local function run_seed()
        _snd_seed_path = path
        local ok, err = pcall(dofile, path)
        _snd_seed_path = nil
        if not ok then ErrorNote("SnD: seed_data.lua error: " .. tostring(err)) end
    end

    local f = io.open(path, "r")
    if f then
        f:close()
        run_seed()
        return
    end

    if type(snd_raw_url) ~= "function" or type(snd_http_get) ~= "function" then return end
    snd_http_get(snd_raw_url("lua/seed_data.lua"), function(_, page, status)
        -- Compiling is not enough on its own: check it is the seed.
        if status ~= 200 or type(page) ~= "string"
        -- The older seed seeds the moment it runs, areas.json or not, so
        -- require the one that waits.
        or not page:find("snd_apply_pending_seed", 1, true) or not loadstring(page) then
            DebugNote("SnD: could not download seed_data.lua (", tostring(status), ")")
            return
        end
        local out = io.open(path, "wb")
        if not out then
            ErrorNote("SnD: could not save seed_data.lua to " .. path)
            return
        end
        out:write(page)
        out:close()
        run_seed()
    end)
end

-- Whether areas.json has ever been loaded here. A row count cannot say: areas
-- indexed as the player walks fill the table without it.
function areas_json_applied()
    if snd_get_setting("areas_json_applied", "") ~= "" then return true end
    local db = db_open()
    local found = false
    pcall(function()
        for _ in db:nrows("SELECT 1 FROM areas WHERE source='json' LIMIT 1") do
            found = true
        end
    end)
    db_close(db)
    return found
end

function fetch_areas_if_empty()
    if areas_json_applied() then return end

    InfoNote("SnD: Base area list not loaded yet. Fetching areas.json ...")
    if type(async) ~= "table" then
        local ok
        ok, async = pcall(require, "async")
        if not ok then
            ErrorNote("SnD: 'async' library not available. Cannot fetch areas.json.")
            return
        end
    end
    local url = areas_json_url()
    if not url then return end
    -- snd_http_get (XML preamble) owns loading async and picking the third
    -- argument, which has meant different things across package versions.
    -- A function, never its name: the library runs loadstring() on a string,
    -- which gives nil for a bare name. Its argument order differs too.
    snd_http_get(url, function(_, page, status)
        areas_json_received(url, status, page)
    end)
end

-- Callback fired by MUSHclient when the areas.json async request completes.
-- Parses JSON and inserts rows into the areas table with source = 'json'.
-- A copy shipped with the plugin, for installs that cannot reach GitHub
-- (sandboxed clients, offline machines). Returns its text, or nil.
local function read_local_areas_json()
    local base = GetPluginInfo(GetPluginID(), 20)
    if type(base) ~= "string" or base == "" then return nil end
    for _, path in ipairs{ base .. "snd_modules/areas.json", base .. "areas.json" } do
        local f = io.open(path, "rb")
        if f then
            local text = f:read("*a")
            f:close()
            if text and text ~= "" then return text, path end
        end
    end
    return nil
end

function areas_json_received(url, status, content, from_local)
    local reason
    local data
    if status ~= 200 then
        reason = "Failed to fetch areas.json (HTTP " .. tostring(status) .. ")"
    else
        local ok, decoded = pcall(json.decode, content)
        if ok and type(decoded) == "table" then
            data = decoded
        else
            reason = "Failed to parse areas.json: " .. tostring(decoded)
        end
    end

    if not data then
        ErrorNote("SnD: " .. reason)
        if from_local then return end
        local text, path = read_local_areas_json()
        if not text then return end
        InfoNote("SnD: Using the areas.json shipped with the plugin instead.")
        return areas_json_received(path, 200, text, true)
    end

    local db = db_open()
    local inserted = 0

    local insert_ok, insert_err = pcall(function()
        execute_in_transaction(db, function(db)
            for _, entry in ipairs(data) do
                if type(entry.key) == "string" and entry.key ~= "" then
                    local start_sql
                    local sr = tonumber(entry.start_room)
                    if sr and sr > 0 then
                        start_sql = tostring(sr)
                    else
                        start_sql = "NULL"
                    end
                    dbcheck(db, db:exec(
                        "INSERT OR IGNORE INTO areas " ..
                        "(key, name, minlvl, maxlvl, lock, start_room, noquest, vidblain, source, difficulty) " ..
                        "VALUES (" ..
                        fixsql(entry.key)                         .. ", " ..
                        fixsql(entry.name or entry.key)           .. ", " ..
                        tostring(tonumber(entry.minlvl) or 1)     .. ", " ..
                        tostring(tonumber(entry.maxlvl) or 201)   .. ", " ..
                        tostring(tonumber(entry.lock)   or 0)     .. ", " ..
                        start_sql                                  .. ", " ..
                        (entry.noquest  and "1" or "0")           .. ", " ..
                        (entry.vidblain and "1" or "0")           .. ", " ..
                        "'json'" .. ", " ..
                        "0" ..
                        ")"
                    ), "areas.json insert")
                    if db:changes() > 0 then inserted = inserted + 1 end
                end
            end
        end)
    end)

    db_close(db)

    if not insert_ok then
        ErrorNote("SnD: areas.json insert failed: " .. tostring(insert_err))
        return
    end

    build_area_name_xref()
    InfoNote("SnD: Loaded " .. inserted .. " areas from areas.json.")

    if #data > 0 then snd_set_setting("areas_json_applied", "1", true) end
    if type(snd_ensure_seed_data) == "function" then snd_ensure_seed_data() end
end

-- ─── MAZE ROOM MANAGEMENT ─────────────────────────────────────────────────────

-- Add roomid to the maze_rooms table under the given zone key.
-- Also updates the in-memory mazeStartRooms cache.
function maze_room_add(roomid, zone)
    local rid = tonumber(roomid)
    if not rid or rid <= 0 then
        UsageNote("SnD: maze_room_add: invalid room ID: " .. tostring(roomid))
        return false
    end

    local char_id = get_current_char_id()
    local db = db_open()
    -- Return before touching the cache: if the write failed, adding the room
    -- in memory anyway would leave the cache claiming a maze room the DB does
    -- not have, and it would silently vanish on the next reload.
    if not dbguard(db, db:exec(
        "INSERT OR IGNORE INTO maze_rooms (roomid, zone, added_by) VALUES (" ..
        rid .. ", " ..
        fixsql(tostring(zone)) .. ", " ..
        (char_id and tostring(char_id) or "NULL") .. ")"
    ), "maze_room_add") then return false end
    db_close(db)

    -- Keep in-memory cache consistent.
    mazeStartRooms[rid] = { areaname = zone }
    return true
end

-- Remove roomid from the maze_rooms table.
-- Also updates the in-memory mazeStartRooms cache.
function maze_room_delete(roomid)
    local rid = tonumber(roomid)
    if not rid then
        UsageNote("SnD: maze_room_delete: invalid room ID: " .. tostring(roomid))
        return false
    end

    local db = db_open()
    if not dbguard(db, db:exec(
        "DELETE FROM maze_rooms WHERE roomid=" .. rid
    ), "maze_room_delete") then return false end
    db_close(db)

    mazeStartRooms[rid] = nil
    return true
end

-- Return all maze room rows as a list of {roomid, zone, area_name} tables,
-- ordered by zone then roomid.
function maze_room_list()
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT mr.roomid, mr.zone, a.name AS area_name " ..
        "FROM maze_rooms mr " ..
        "LEFT JOIN areas a ON a.key = mr.zone " ..
        "ORDER BY mr.zone, mr.roomid"
    ) do
        rows[#rows + 1] = {
            roomid    = row.roomid,
            zone      = row.zone,
            area_name = row.area_name or row.zone,
        }
    end
    db_close(db)
    return rows
end

-- Returns true if roomid is a registered maze start room (uses in-memory cache).
function is_maze_room(roomid)
    local rid = tonumber(roomid)
    if not rid then return false end
    return mazeStartRooms[rid] ~= nil
end

-- ─── AREA CRUD (non-JSON areas) ───────────────────────────────────────────────

-- Return all areas where source != 'json', ordered by key.
-- These are in-game scraped or user-added areas that the user may edit/delete.
function area_list_custom()
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT key, name, minlvl, maxlvl, lock, start_room, noquest, vidblain, difficulty, source " ..
        "FROM areas WHERE source != 'json' " ..
        "  AND NOT (minlvl = 210 AND maxlvl = 210) " ..
        "  AND NOT (minlvl = 0   AND maxlvl = 0) " ..
        "ORDER BY key"
    ) do
        rows[#rows + 1] = {
            key        = row.key,
            name       = row.name,
            minlvl     = row.minlvl,
            maxlvl     = row.maxlvl,
            lock       = row.lock,
            start_room = row.start_room,
            noquest    = row.noquest == 1,
            vidblain   = row.vidblain == 1,
            difficulty = tonumber(row.difficulty) or 1,
            source     = row.source,
        }
    end
    db_close(db)
    return rows
end

-- Return areas that have no known start room (start_room IS NULL or < 0),
-- excluding clan areas (210-210) and non-player areas (0-0) which don't
-- have meaningful entry points.  Used by 'xset area list unset'.
function area_list_no_start()
    local rows = {}
    local db = db_open()
    for row in db:nrows(
        "SELECT key, name, minlvl, maxlvl, lock, start_room, source " ..
        "FROM areas " ..
        "WHERE (start_room IS NULL OR start_room < 0) " ..
        "  AND NOT (minlvl = 210 AND maxlvl = 210) " ..
        "  AND NOT (minlvl = 0   AND maxlvl = 0) " ..
        "ORDER BY source, key"
    ) do
        rows[#rows + 1] = {
            key    = row.key,
            name   = row.name,
            minlvl = row.minlvl,
            maxlvl = row.maxlvl,
            lock   = row.lock,
            source = row.source,
        }
    end
    db_close(db)
    return rows
end

-- Delete a non-JSON area by key.
-- Returns true on success.  Prints an error and returns false on failure.
function area_delete(key)
    if not key or key == "" then
        UsageNote("SnD: area_delete: no key provided")
        return false
    end

    local db = db_open()
    local source = nil
    for row in db:nrows(
        "SELECT source FROM areas WHERE key=" .. fixsql(key)
    ) do
        source = row.source
    end

    if source == nil then
        db_close(db)
        UsageNote("SnD: Area '" .. key .. "' not found.")
        return false
    end
    if source == "json" then
        db_close(db)
        UsageNote("SnD: Cannot delete '" .. key .. "' — it is a base area seeded from areas.json.")
        return false
    end

    -- Other tables reference the area, so SQLite refuses to delete one that
    -- has data. Say what is in the way instead of raising its error.
    local in_the_way = {}
    for _, ref in ipairs{
        { "mob_sightings",  "zone", "mob sightings" },
        { "mob_kills",      "zone", "kill records" },
        { "mob_keywords",   "zone", "keywords" },
        { "mob_tags",       "zone", "mob settings" },
        { "maze_rooms",     "zone", "maze rooms" },
        { "mob_duplicates", "arid", "duplicate-mob records" },
    } do
        pcall(function()
            for row in db:nrows(
                "SELECT COUNT(*) AS n FROM " .. ref[1] ..
                " WHERE " .. ref[2] .. "=" .. fixsql(key)
            ) do
                if row.n > 0 then
                    in_the_way[#in_the_way + 1] = row.n .. " " .. ref[3]
                end
            end
        end)
    end
    if #in_the_way > 0 then
        db_close(db)
        UsageNote("SnD: Cannot delete '" .. key .. "' while it still has data: " ..
                  table.concat(in_the_way, ", ") .. ".")
        return false
    end

    if not dbguard(db, db:exec(
        "DELETE FROM areas WHERE key=" .. fixsql(key)
    ), "area_delete") then return false end
    db_close(db)

    -- Remove the deleted area from the name cross-reference.
    for name, k in pairs(_area_xref) do
        if k == key then
            _area_xref[name] = nil
            break
        end
    end

    return true
end

-- Edit one field of an area. areas.json areas accept only "difficulty".
-- field: "start_room" | "minlvl" | "maxlvl" | "lock" | "noquest" | "vidblain" | "difficulty" | "name"
-- Returns true on success, false on failure.
function area_edit(key, field, value)
    if not key or key == "" then
        UsageNote("SnD: area_edit: no key provided")
        return false
    end

    local allowed = {
        start_room = true, minlvl = true, maxlvl = true, lock = true,
        noquest = true, vidblain = true, difficulty = true, name = true,
    }
    if not allowed[field] then
        UsageNote("SnD: area_edit: unknown field '" .. tostring(field) .. "'")
        return false
    end

    local db = db_open()
    local source = nil
    for row in db:nrows(
        "SELECT source FROM areas WHERE key=" .. fixsql(key)
    ) do
        source = row.source
    end

    if source == nil then
        db_close(db)
        UsageNote("SnD: Area '" .. key .. "' not found.")
        return false
    end
    -- Base areas are read-only apart from the player's own difficulty rating,
    -- which the window's right-click menu offers for any area.
    if source == "json" and field ~= "difficulty" then
        db_close(db)
        UsageNote("SnD: Cannot edit '" .. key .. "' — it is a base area seeded from areas.json.")
        return false
    end

    local value_sql
    if field == "name" then
        value_sql = fixsql(tostring(value))
    else
        local n = tonumber(value)
        if n == nil then
            db_close(db)
            UsageNote("SnD: area_edit: value must be numeric for field '" .. field .. "'")
            return false
        end
        if field == "difficulty" and (n < 0 or n > 5) then
            db_close(db)
            UsageNote("SnD: area difficulty must be 1-5, or 0 to clear it.")
            return false
        end
        value_sql = tostring(math.floor(n))
    end

    dbcheck(db, db:exec(
        "UPDATE areas SET " .. field .. "=" .. value_sql ..
        ", updated_at=" .. os.time() ..
        " WHERE key=" .. fixsql(key)
    ), "area_edit: " .. field)

    db_close(db)

    -- If the name changed, rebuild the cross-reference.
    if field == "name" then
        build_area_name_xref()
    end

    return true
end

-- ─── AREA INDEXING FROM MUD OUTPUT ───────────────────────────────────────────
-- 'areas keywords 0 300' returns a fixed-width table:
--   cols  1-4  : minlvl
--   cols  6-9  : maxlvl
--   cols 11-14 : lock level (blank = 0)
--   cols 17-31 : area keyword
--   cols 34+   : area name
-- Clan areas (min=210, max=210) are always noquest.
-- Newly inserted areas get start_room = -1 (unknown until 'xset mark' is used).

local function _join_styles(line_styles)
    local parts = {}
    for _, run in ipairs(line_styles) do
        if run.text then parts[#parts+1] = run.text end
    end
    return table.concat(parts)
end

local function _parse_area_keywords_line(raw)
    if #raw < 17 then return nil end
    local min_l = tonumber(raw:sub(1,4))
    local max_l = tonumber(raw:sub(6,9))
    if not min_l or not max_l then return nil end
    local lock  = tonumber(Trim(raw:sub(11,14))) or 0
    local key   = Trim(raw:sub(17, 31))
    local aname = #raw >= 34 and Trim(raw:sub(34)) or ""
    if key == "" or key:match("^%-+$") then return nil end
    return {
        min_l   = min_l,
        max_l   = max_l,
        lock    = lock,
        key     = key,
        name    = aname ~= "" and aname or key,
        noquest = (min_l == 210 and max_l == 210) and 1 or 0,
    }
end

-- A row whose level range nobody has actually answered: a bare 'stub', or an
-- areas.json / seed row at 1-201. areas.json carries 1-201 as a stand-in for
-- nearly every area and the seed has no levels at all, so for those the game's
-- 'areas keywords' output is still wanted.
local function is_placeholder_area(row)
    if row.source == "stub" then return true end
    -- 'scrape' too: older upgrades and imports made 1-201 rows without asking
    -- the game. If an area really is 1-201, the game just says so again.
    return (row.source == "json" or row.source == "seed" or row.source == "scrape")
        and row.minlvl == 1 and row.maxlvl == 201
end

-- Process captured 'areas keywords' output and insert new areas.
-- silent=true suppresses the summary message (used for auto-detection).
local function _areas_index_process(captured_styles, silent)
    local db = db_open()
    local inserted = 0
    local enriched = 0
    local skipped  = 0

    local ok, err = pcall(function()
        execute_in_transaction(db, function(db)
            for _, ls in ipairs(captured_styles) do
                local a = _parse_area_keywords_line(_join_styles(ls))
                if a then
                    db:exec(
                        "INSERT OR IGNORE INTO areas " ..
                        "(key, name, minlvl, maxlvl, lock, start_room, noquest, source, difficulty) " ..
                        "VALUES (" ..
                        fixsql(a.key)  .. ", " ..
                        fixsql(a.name) .. ", " ..
                        a.min_l .. ", " .. a.max_l .. ", " .. a.lock .. ", " ..
                        "-1, " ..
                        a.noquest .. ", " ..
                        "'scrape'" .. ", " ..
                        "0" ..
                        ")"
                    )
                    if db:changes() > 0 then
                        inserted = inserted + 1
                    else
                        -- Already present. Fill in a placeholder from the
                        -- game's own answer; leave a real range alone.
                        local existing = nil
                        for row in db:nrows(
                            "SELECT * FROM areas WHERE key=" ..
                            fixsql(a.key) .. " LIMIT 1"
                        ) do
                            existing = row
                        end
                        -- updated_at marks a row the player has edited: only
                        -- its missing levels are filled. An answer that changes
                        -- nothing (a real 1-201) is not "filled in".
                        local edited = existing and existing.updated_at ~= nil
                        local news = existing and (existing.source == "stub"
                            or existing.minlvl ~= a.min_l or existing.maxlvl ~= a.max_l
                            or (not edited and (existing.lock or 0) ~= a.lock))
                        if news and is_placeholder_area(existing) then
                            -- A base area keeps its curated name and stays a
                            -- base area. noquest is only ever added: the line
                            -- parser knows of clan areas and no others.
                            local own = ""
                            if not edited
                            and (existing.source == "stub" or existing.source == "seed") then
                                own = "name=" .. fixsql(a.name) .. ", source='scrape', "
                            end
                            db:exec(
                                "UPDATE areas SET " .. own ..
                                "minlvl=" .. a.min_l ..
                                ", maxlvl=" .. a.max_l ..
                                (edited and "" or (", lock=" .. a.lock)) ..
                                ", noquest=MAX(noquest, " .. a.noquest .. ")" ..
                                " WHERE key=" .. fixsql(a.key)
                            )
                            enriched = enriched + 1
                        else
                            skipped = skipped + 1
                        end
                    end
                end
            end
        end)
    end)

    db_close(db)

    if not ok then
        ErrorNote("SnD: xset index — failed: " .. tostring(err))
        return
    end

    build_area_name_xref()

    if not silent then
        if inserted > 0 or enriched > 0 then
            InfoNote(string.format(
                "SnD: Area index — %d new area(s) added, %d filled in from a " ..
                "stub or placeholder, %d already known.", inserted, enriched, skipped))
        else
            InfoNote("SnD: Area index — no new areas, and no missing level ranges to fill in.")
        end
    elseif inserted > 0 or enriched > 0 then
        InfoNote(string.format(
            "SnD: Auto-indexed %d new area(s), filled in %d stub(s) or placeholder(s).", inserted, enriched))
    end
end

-- Alias handler: 'xset index areas' or 'xset index <zone>'
-- Sends 'areas keywords 0 300' (or 'areas keywords <zone>') and inserts any
-- areas not yet in the database.  A bare 'stub' row (key + name only, no
-- real level range -- see migration_step3_mobs/step4 in db.lua) is filled in
-- from this command's answer, since that is exactly the data a stub is
-- waiting on.  Any other existing entry -- from areas.json, or a prior run
-- of this command -- is left untouched.
function xset_index_areas(name, line, wildcards)
    local target = Trim((wildcards and (wildcards.target or wildcards[1])) or "")
    local cmd
    if target == "" or target:lower() == "areas" then
        cmd = "areas keywords 0 300"
    else
        cmd = "areas keywords " .. target
    end
    InfoNote("SnD: Indexing areas via '" .. cmd .. "'...")
    Capture.untagged_output(
        cmd,
        true,   -- suppress command echo
        false,  -- show output to user
        false,
        function(styles) _areas_index_process(styles, false) end,
        false,
        nil,
        30
    )
end

-- Put every stored level range back to what the game says, then drop the
-- player's own level settings ('xset level', 'area edit include'). Nothing is
-- touched unless the answer actually lists areas.
local function _areas_reset_levels(captured_styles)
    local areas = {}
    for _, ls in ipairs(captured_styles) do
        areas[#areas+1] = _parse_area_keywords_line(_join_styles(ls))
    end
    if #areas == 0 then
        ErrorNote("SnD: resetlevels - the game listed no areas, so nothing was changed. " ..
                  "Try again while awake.")
        return
    end

    local db, changed = db_open(), 0
    local ok, err = pcall(function()
        execute_in_transaction(db, function(db)
            for _, a in ipairs(areas) do
                -- Outer Space is listed up to 175, but 201s are sent there too.
                local max_l = (a.key == "sohtwo" and a.max_l == 175) and 201 or a.max_l
                dbcheck(db, db:exec(
                    "UPDATE areas SET minlvl=" .. a.min_l .. ", maxlvl=" .. max_l ..
                    " WHERE key=" .. fixsql(a.key) ..
                    " AND (minlvl IS NOT " .. a.min_l .. " OR maxlvl IS NOT " .. max_l .. ")"
                ), "resetlevels")
                changed = changed + db:changes()
            end
        end)
    end)
    db_close(db)
    if not ok then
        ErrorNote("SnD: resetlevels - failed: " .. tostring(err))
        return
    end

    _areas_index_process(captured_styles, true)   -- areas not stored yet
    InfoNote(string.format("SnD: Level ranges reset from the game - %d area(s) corrected.", changed))

    for _, s in ipairs{ { "area_level_overrides", "'xset level' override" },
                        { "area_level_includes",  "included level" } } do
        local gone = {}
        for arid, mn, mx in (snd_get_setting(s[1], "") or ""):gmatch("([^,:]+):(%d+):(%d+)") do
            gone[#gone+1] = arid .. " " .. (mn == mx and mn or (mn .. "-" .. mx))
        end
        if #gone > 0 then
            snd_set_setting(s[1], "", true)
            InfoNote("SnD: Removed your " .. s[2] .. "(s): " .. table.concat(gone, ", ") .. ".")
        end
    end
    InfoNote("SnD: Run 'cp check' or 'gq check' to rebuild the list.")
end

-- Alias handler: 'xset index areas resetlevels'
function xset_index_resetlevels(name, line, wildcards)
    InfoNote("SnD: Resetting area level ranges from 'areas keywords 0 300'...")
    Capture.untagged_output("areas keywords 0 300", true, false, false,
        _areas_reset_levels, false, function()
            ErrorNote("SnD: resetlevels - the game did not answer in time, so nothing was changed.")
        end, 30)
end

-- Called from OnPluginBroadcast when room.info fires with a new zone.
-- Silently indexes the zone if it's not yet in the areas table.
local _last_auto_indexed_zone = nil
local _asked_placeholders = {}   -- once per session: some really are 1-201
function check_zone_known(zone)
    if not zone or zone == "" or zone == _last_auto_indexed_zone then return end
    local db = db_open()
    local existing = nil
    for row in db:nrows(
        "SELECT source, minlvl, maxlvl FROM areas WHERE key=" .. fixsql(zone) .. " LIMIT 1"
    ) do existing = row end
    db_close(db)
    local wanted = existing == nil
    if existing and is_placeholder_area(existing) and not _asked_placeholders[zone] then
        _asked_placeholders[zone] = true
        wanted = true
    end
    if wanted then
        _last_auto_indexed_zone = zone
        DebugNote("SnD: Zone '" .. zone .. "' has no level range yet — auto-indexing.")
        Capture.untagged_output(
            "areas keywords " .. zone,
            true,   -- suppress echo
            true,   -- suppress output (silent)
            false,
            function(styles) _areas_index_process(styles, true) end,
            false,
            nil,
            15
        )
    end
end

-- ─── EXPORT / IMPORT ──────────────────────────────────────────────────────────
--
-- 'xset export [name]' writes what you have set up to a plain text file in the
-- plugin folder, and 'xset import <name>' reads one back, on this character or
-- another, or on another player's install. It carries the areas you edited,
-- favorites, long-repop areas, keywords and level rooms -- not kill history or
-- sightings, which are yours alone. Importing only ever adds or updates; it
-- never removes anything.

local EXPORT_VERSION = 1
local EXPORT_DEFAULT = "snd_export"

local function export_esc(s)
    s = tostring(s == nil and "" or s)
    return (s:gsub("[%%|\r\n]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function export_unesc(s)
    return (tostring(s):gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function export_split(line)
    local out = {}
    for field in (line .. "|"):gmatch("([^|]*)|") do out[#out + 1] = export_unesc(field) end
    return out
end

-- The file name: letters, digits, dashes and underscores only, so that a name
-- can never point outside the plugin folder.
local function export_path(name)
    name = tostring(name or ""):match("^%s*(.-)%s*$")
    if name == "" then name = EXPORT_DEFAULT end
    if not name:match("^[%w_%-]+$") then return nil end
    return GetPluginInfo(GetPluginID(), 20) .. name .. ".txt", name
end

local function csv_list(setting)
    local out = {}
    for key in tostring(snd_get_setting(setting, "") or ""):gmatch("[^,]+") do out[#out + 1] = key end
    table.sort(out)
    return out
end

-- Lines of the export, as an array of strings.
function snd_export_lines()
    local lines = { "# S&D export v" .. EXPORT_VERSION .. " (S&D " .. tostring(snd_version()) .. ")" }
    local db = db_open()
    for r in db:nrows(
        "SELECT key, name, minlvl, maxlvl, lock, start_room, noquest, vidblain, difficulty, source " ..
        "FROM areas WHERE updated_at IS NOT NULL ORDER BY key") do
        lines[#lines + 1] = table.concat({ "area", export_esc(r.key), export_esc(r.name),
            r.minlvl, r.maxlvl, r.lock, r.start_room or "", r.noquest, r.vidblain,
            r.difficulty, export_esc(r.source) }, "|")
    end
    local char_id = get_current_char_id and get_current_char_id()
    local kw = "SELECT zone, mob_name, keyword FROM mob_keywords WHERE char_id IS NULL" ..
               (char_id and (" OR char_id = " .. tonumber(char_id)) or "") ..
               " ORDER BY zone, mob_name"
    for r in db:nrows(kw) do
        lines[#lines + 1] = table.concat({ "keyword", export_esc(r.zone),
            export_esc(r.mob_name), export_esc(r.keyword) }, "|")
    end
    pcall(function()
        for r in db:nrows("SELECT mob, zone, min_level, max_level, roomid FROM mob_level_rooms ORDER BY zone, mob") do
            lines[#lines + 1] = table.concat({ "levelroom", export_esc(r.zone), export_esc(r.mob),
                r.min_level, r.max_level, r.roomid }, "|")
        end
    end)
    db_close(db)
    local fav = csv_list("favorite_areas")
    if #fav > 0 then lines[#lines + 1] = "favorites|" .. export_esc(table.concat(fav, ",")) end
    local lr = csv_list("gq_longrepop_areas")
    if #lr > 0 then lines[#lines + 1] = "longrepop|" .. export_esc(table.concat(lr, ",")) end
    return lines
end

function xset_export(name, line, wildcards)
    local path, shown = export_path(wildcards and wildcards.file)
    if not path then
        UsageNote("SnD: a name for 'xset export' is letters, digits, - and _ only.")
        return
    end
    local lines = snd_export_lines()
    local f = io.open(path, "wb")
    if not f then
        UsageNote("SnD: could not write " .. path)
        return
    end
    f:write(table.concat(lines, "\n"), "\n")
    f:close()
    local counts = {}
    for i = 2, #lines do
        local kind = lines[i]:match("^(%a+)|")
        counts[kind] = (counts[kind] or 0) + 1
    end
    InfoNote(string.format("SnD: exported %d area(s), %d keyword(s), %d level room(s)%s%s to %s",
        counts.area or 0, counts.keyword or 0, counts.levelroom or 0,
        counts.favorites and ", favorites" or "", counts.longrepop and ", long-repop areas" or "", path))
    InfoNote("SnD: copy that file to another install and run 'xset import " .. shown .. "' there.")
end

-- Applies export lines. Returns a table of counts, or nil and a reason.
function snd_import_lines(lines)
    if not lines[1] or not lines[1]:match("^# S&D export v(%d+)") then
        return nil, "that is not an S&D export file"
    end
    local version = tonumber(lines[1]:match("^# S&D export v(%d+)"))
    if version > EXPORT_VERSION then
        return nil, "it was made by a newer S&D (export v" .. version .. "); run 'snd update' first"
    end
    local n = { area = 0, area_skipped = 0, keyword = 0, levelroom = 0, favorites = 0, longrepop = 0 }
    local db = db_open()
    local exists = {}
    for r in db:nrows("SELECT key, source FROM areas") do exists[r.key] = r.source end

    local function num(v, default)
        local x = tonumber(v)
        return x and math.floor(x) or default
    end

    for i = 2, #lines do
        local f = export_split(lines[i])
        local kind = f[1]
        if kind == "area" and f[2] ~= "" then
            local key = f[2]
            local minl, maxl, lock = num(f[4], 1), num(f[5], 201), num(f[6], 0)
            local start = f[7] ~= "" and tostring(num(f[7], -1)) or "NULL"
            local noq, vid, diff = num(f[8], 0), num(f[9], 0), num(f[10], 0)
            if exists[key] == nil then
                local src = (f[11] == "json" or f[11] == "") and "scrape" or f[11]
                db:exec(string.format(
                    "INSERT OR IGNORE INTO areas (key, name, minlvl, maxlvl, lock, start_room, noquest, vidblain, difficulty, source, updated_at) " ..
                    "VALUES (%s, %s, %d, %d, %d, %s, %d, %d, %d, %s, %d)",
                    fixsql(key), fixsql(f[3]), minl, maxl, lock, start, noq, vid, diff, fixsql(src), os.time()))
                exists[key] = src
                n.area = n.area + 1
            elseif exists[key] == "json" then
                -- A base area: only the player's own rating is theirs to set.
                if diff > 0 then
                    db:exec(string.format("UPDATE areas SET difficulty = %d, updated_at = %d WHERE key = %s",
                        diff, os.time(), fixsql(key)))
                    n.area = n.area + 1
                else
                    n.area_skipped = n.area_skipped + 1
                end
            else
                -- Only what the file actually says: a blank start room or a
                -- rating of 0 means "not set there", not "clear it here".
                local sets = {}
                if not (minl == 1 and maxl == 201) then
                    sets[#sets + 1] = "minlvl=" .. minl
                    sets[#sets + 1] = "maxlvl=" .. maxl
                end
                if lock > 0 then sets[#sets + 1] = "lock=" .. lock end
                if start ~= "NULL" then sets[#sets + 1] = "start_room=" .. start end
                if noq == 1 then sets[#sets + 1] = "noquest=1" end
                if vid == 1 then sets[#sets + 1] = "vidblain=1" end
                if diff > 0 then sets[#sets + 1] = "difficulty=" .. diff end
                if #sets > 0 then
                    sets[#sets + 1] = "updated_at=" .. os.time()
                    db:exec("UPDATE areas SET " .. table.concat(sets, ", ") .. " WHERE key=" .. fixsql(key))
                    n.area = n.area + 1
                else
                    n.area_skipped = n.area_skipped + 1
                end
            end
        elseif kind == "keyword" and f[2] ~= "" and exists[f[2]] ~= nil then
            local have = false
            for _ in db:nrows("SELECT 1 FROM mob_keywords WHERE char_id IS NULL AND zone=" .. fixsql(f[2]) ..
                              " AND mob_name=" .. fixsql(f[3])) do have = true end
            if not have then
                db:exec("INSERT INTO mob_keywords (char_id, zone, mob_name, keyword) VALUES (NULL, " ..
                        fixsql(f[2]) .. ", " .. fixsql(f[3]) .. ", " .. fixsql(f[4]) .. ")")
                n.keyword = n.keyword + 1
            end
        elseif kind == "levelroom" and f[2] ~= "" and exists[f[2]] ~= nil and tonumber(f[6]) then
            db:exec(string.format(
                "INSERT OR REPLACE INTO mob_level_rooms (mob, zone, min_level, max_level, roomid) VALUES (%s, %s, %d, %d, %d)",
                fixsql(f[3]), fixsql(f[2]), num(f[4], 1), num(f[5], 9999), num(f[6], 0)))
            n.levelroom = n.levelroom + 1
        elseif kind == "favorites" or kind == "longrepop" then
            local setting = kind == "favorites" and "favorite_areas" or "gq_longrepop_areas"
            local set, order = {}, {}
            for _, k in ipairs(csv_list(setting)) do if not set[k] then set[k] = true; order[#order + 1] = k end end
            local added = 0
            for k in tostring(f[2] or ""):gmatch("[^,]+") do
                k = k:lower()
                if not set[k] then set[k] = true; order[#order + 1] = k; added = added + 1 end
            end
            table.sort(order)
            if added > 0 then snd_set_install_setting(setting, table.concat(order, ",")) end
            n[kind] = added
        end
    end
    db_close(db)
    if type(build_area_name_xref) == "function" then build_area_name_xref() end
    if type(favorites_changed) == "function" and n.favorites > 0 then favorites_changed() end
    return n
end

function xset_import(name, line, wildcards)
    local path, shown = export_path(wildcards and wildcards.file)
    if not path then
        UsageNote("SnD: a name for 'xset import' is letters, digits, - and _ only.")
        return
    end
    local f = io.open(path, "rb")
    if not f then
        UsageNote("SnD: no file " .. path .. ". Put the export file in the plugin folder, or run 'xset export' first.")
        return
    end
    local text = f:read("*a")
    f:close()
    local lines = {}
    for l in text:gmatch("[^\r\n]+") do lines[#lines + 1] = l end
    local n, why = snd_import_lines(lines)
    if not n then
        UsageNote("SnD: " .. tostring(why) .. ".")
        return
    end
    InfoNote(string.format(
        "SnD: imported from %s: %d area(s) (%d base area(s) skipped), %d keyword(s), %d level room(s), %d favorite(s), %d long-repop area(s) added.",
        shown .. ".txt", n.area, n.area_skipped, n.keyword, n.levelroom, n.favorites, n.longrepop))
    InfoNote("SnD: nothing was removed. Existing keywords were kept; 'xset favorites' and 'snd reload' pick up the rest.")
end

-- ─── IMPORT FROM MOBBER / MOB LOGGER ──────────────────────────────────────────
-- Moves the data of two older plugins into S&D's own tables.
--   mobber.db  (mobber, and the older mobs.db): where each mob was seen, the
--              level range of each area, and a keyword per mob.
--   loot.db    (Nok3 Mob Logger): where each mob was fought, how often, and the
--              keywords set with 'lm <#> kw'.
-- Only adds. A row S&D already has is never changed, a real area is never
-- touched, and the source file is opened and read, never written.

local function mobber_tables(src)
    local have = {}
    for r in src:nrows("SELECT name FROM sqlite_master WHERE type='table'") do
        have[r.name:lower()] = true
    end
    return have
end

-- What the current Rauru_Mobber (2.4.x) guesses: whitespace words with every
-- non-letter removed, then "a an the of some whelp dragon lizardman sea" dropped,
-- then four letters of the first and last word left.  "<name> evil/good" is the
-- name alone.  The older mobber used mobber_guess below.
local function mobber_guess_current(name)
    local words = {}
    for w in tostring(name):lower():gmatch("[^ ]+") do words[#words + 1] = (w:gsub("[^%a]", "")) end
    local drop = { a = true, an = true, the = true, of = true, some = true,
                   whelp = true, dragon = true, lizardman = true, sea = true }
    local kept = {}
    for _, w in ipairs(words) do
        if #words == 2 and (w == "evil" or w == "good") then return words[1] end
        if not drop[w] and w ~= "" then kept[#kept + 1] = w end
    end
    if #kept == 0 then return tostring(name):lower() end
    if #kept == 1 then return kept[1] end
    return kept[1]:sub(1, 4) .. " " .. kept[#kept]:sub(1, 4)
end

-- Roughly what mobber itself guessed: four letters of the first and of the
-- last word that is left once articles and one-letter words are dropped.  A
-- keyword equal to this was never chosen by anybody, so it is not carried over.
local function mobber_guess(name)
    local parts = {}
    for w in tostring(name):gmatch("[^ ]+") do parts[#parts + 1] = w end
    if #parts > 1 and parts[1]:find(",", 1, true) == #parts[1] then
        return (parts[1]:gsub(",$", "")):lower()
    end
    local kept = {}
    for _, w in ipairs(parts) do
        local lw = w:lower()
        if lw ~= "an" and lw ~= "the" and lw ~= "of" and lw ~= "some" and #w > 1 then
            local word = w:match("^[a-zA-Z]+")
            if word then kept[#kept + 1] = word end
        end
    end
    if #kept == 0 then return tostring(name):lower() end
    if #kept == 1 then return kept[1]:lower() end
    return (kept[1]:sub(1, 4) .. " " .. kept[#kept]:sub(1, 4)):lower()
end

-- Make sure the area exists before anything points at it.  A new area gets
-- the level range the old plugin had; a bare stub gets filled in; a real one
-- is left alone.
local function ensure_import_area(db, key, name, minlvl, maxlvl, start_room, counts)
    local existing
    for r in db:nrows("SELECT source FROM areas WHERE key=" .. fixsql(key)) do existing = r.source end
    if not existing then
        if name and minlvl then
            db:exec(string.format(
                "INSERT INTO areas (key, name, minlvl, maxlvl, start_room, source) VALUES (%s, %s, %d, %d, %s, 'scrape')",
                fixsql(key), fixsql(name), minlvl, maxlvl, start_room and tostring(start_room) or "NULL"))
        else
            db:exec(string.format(
                "INSERT INTO areas (key, name, source, difficulty) VALUES (%s, %s, 'stub', 0)",
                fixsql(key), fixsql(name or key)))
        end
        counts.area = counts.area + 1
    elseif existing == "stub" and name and minlvl then
        db:exec(string.format(
            "UPDATE areas SET name=%s, minlvl=%d, maxlvl=%d, start_room=COALESCE(start_room, %s), source='scrape' WHERE key=%s",
            fixsql(name), minlvl, maxlvl, start_room and tostring(start_room) or "NULL", fixsql(key)))
        counts.area_filled = counts.area_filled + 1
    end
end

local function import_keyword(db, zone, mob, keyword, counts)
    local present = false
    for _ in db:nrows("SELECT 1 FROM mob_keywords WHERE zone=" .. fixsql(zone) ..
                      " AND mob_name=" .. fixsql(mob) .. " LIMIT 1") do present = true end
    if present then counts.keyword_kept = counts.keyword_kept + 1; return end
    local known = false
    for _ in db:nrows("SELECT 1 FROM areas WHERE key=" .. fixsql(zone) .. " LIMIT 1") do known = true end
    if not known then counts.keyword_nozone = counts.keyword_nozone + 1; return end
    if db:exec("INSERT INTO mob_keywords (char_id, zone, mob_name, keyword) VALUES (NULL, " ..
               fixsql(zone) .. ", " .. fixsql(mob) .. ", " .. fixsql(keyword) .. ")") == 0 then
        counts.keyword = counts.keyword + 1
    end
end

-- path: a mobber.db, a mobs.db, or a loot.db.  Returns counts, or nil and why.
function snd_import_mobber(path)
    local src = sqlite3.open(path, sqlite3.OPEN_READONLY)
    if not src then return nil, "could not open " .. tostring(path) end
    local counts = { area = 0, area_filled = 0, sighting = 0, seen = 0, keyword = 0, keyword_kept = 0,
                     keyword_default = 0, keyword_nozone = 0, kind = "" }
    local ok, err = pcall(function()
        local have = mobber_tables(src)
        local rows_sql, kind
        if have.mob and have.area then
            kind = "mobber"
            rows_sql = "SELECT mob_name AS mob, room_name AS room, room_id AS roomid, zone_name AS zone FROM mob"
        elseif have.mobs then
            kind = "mobs"
            rows_sql = "SELECT mob, room, roomid, zone FROM mobs"
        elseif have.moblocation and have.mob then
            kind = "loot"
        else
            error("this is not a mobber, mobs or loot database")
        end
        counts.kind = kind
        local db = db_open()
        local ok2, err2 = pcall(function()
            execute_in_transaction(db, function(db)
                local zones_of = {}   -- lower-case mob name -> { zone = true }
                local function note_zone(mob, zone)
                    local k = mob:lower()
                    zones_of[k] = zones_of[k] or {}
                    zones_of[k][zone] = true
                end

                if have.area then
                    for a in src:nrows("SELECT zone_name, area_name, min_lvl, max_lvl, room_id FROM area") do
                        if a.zone_name and a.zone_name ~= "" then
                            ensure_import_area(db, a.zone_name, a.area_name, tonumber(a.min_lvl) or 1,
                                tonumber(a.max_lvl) or 201, tonumber(a.room_id), counts)
                        end
                    end
                end

                local ins = db:prepare("INSERT OR IGNORE INTO mob_sightings " ..
                    "(mob, room_name, roomid, zone, seen_count) VALUES (?, ?, ?, ?, ?)")
                local function add_sighting(mob, room, roomid, zone, seen)
                    mob = tostring(mob or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    roomid = tonumber(roomid)
                    zone = tostring(zone or "")
                    if mob == "" or zone == "" or not roomid or roomid <= 0 then return end
                    if not zones_of["\0known" .. zone] then
                        zones_of["\0known" .. zone] = true
                        ensure_import_area(db, zone, nil, nil, nil, nil, counts)
                    end
                    ins:bind_values(mob:lower(), tostring(room or ""), roomid, zone, seen or 1)
                    ins:step(); ins:reset()
                    if db:changes() > 0 then counts.sighting = counts.sighting + 1 end
                    note_zone(mob, zone)
                end

                if kind == "loot" then
                    local mapdb = mapper_db_file and sqlite3.open(mapper_db_file, sqlite3.OPEN_READONLY) or nil
                    local function room_name(id)
                        if not mapdb then return "" end
                        for r in mapdb:nrows("SELECT name FROM rooms WHERE uid=" .. fixsql(tostring(id)) .. " LIMIT 1") do
                            return r.name or ""
                        end
                        return ""
                    end
                    local okl, errl = pcall(function()
                        for r in src:nrows("SELECT m.Name AS name, m.Keyword AS keyword, l.Area AS area, " ..
                                           "l.RoomNumber AS room, l.Occurrences AS occ " ..
                                           "FROM Mob m JOIN MobLocation l ON l.MobId = m.MobId") do
                            add_sighting(r.name, room_name(r.room), r.room, r.area, math.max(1, tonumber(r.occ) or 1))
                            counts.seen = counts.seen + 1
                        end
                    end)
                    if mapdb then mapdb:close() end
                    if not okl then error(errl, 0) end
                    -- Keywords set with 'lm <#> kw' were chosen by hand.
                    for r in src:nrows("SELECT m.Name AS name, m.Keyword AS keyword, l.Area AS area " ..
                                       "FROM Mob m JOIN MobLocation l ON l.MobId = m.MobId " ..
                                       "WHERE m.Keyword IS NOT NULL AND m.Keyword != ''") do
                        import_keyword(db, tostring(r.area or ""), tostring(r.name or ""):lower(), r.keyword, counts)
                    end
                else
                    for r in src:nrows(rows_sql) do add_sighting(r.mob, r.room, r.roomid, r.zone, 1) end
                    if have.keyword then
                        for k in src:nrows("SELECT mob_name, mob_keyword FROM keyword") do
                            local name, kw = tostring(k.mob_name or ""), tostring(k.mob_keyword or "")
                            local zs = zones_of[name:lower()]
                            if name == "" or kw == "" then
                                -- nothing to carry
                            elseif not zs then
                                counts.keyword_nozone = counts.keyword_nozone + 1
                            elseif kw:lower() == mobber_guess(name) or kw:lower() == mobber_guess_current(name) then
                                counts.keyword_default = counts.keyword_default + 1
                            else
                                for zone in pairs(zs) do
                                    local mine = type(gmkw_algorithm) == "function" and gmkw_algorithm(name, zone) or nil
                                    if mine and mine:lower() == kw:lower() then
                                        counts.keyword_default = counts.keyword_default + 1
                                    else
                                        import_keyword(db, zone, name:lower(), kw, counts)
                                    end
                                end
                            end
                        end
                    end
                end
                ins:finalize()
            end)
        end)
        db_close(db)
        if not ok2 then error(err2, 0) end
    end)
    src:close()
    if not ok then return nil, tostring(err) end
    return counts
end

function snd_import_mobber_cmd(name, line, wildcards)
    local arg = tostring(wildcards and wildcards.file or ""):match("^%s*(.-)%s*$")
    arg = arg:gsub('^"(.*)"$', "%1")      -- a path pasted with 'Copy as path'
    local candidates = {}
    if arg ~= "" then
        candidates[1] = arg
        if not arg:find("[/\\]") then
            candidates[#candidates + 1] = GetPluginInfo(GetPluginID(), 20) .. arg
        end
    else
        -- Rauru_Mobber keeps mobber.db in its own plugin folder (and a daily copy,
        -- mobber.db.backup, in db_backups).
        local plug = GetInfo(60) or ""
        local dirs = { GetPluginInfo(GetPluginID(), 20), GetInfo(66) or "", (GetInfo(66) or "") .. "Logs\\",
                       plug .. "ThirdParty\\Rauru\\mobber\\", plug .. "Rauru\\mobber\\", plug .. "mobber\\",
                       GetPluginInfo(GetPluginID(), 20) .. "..\\..\\Rauru\\mobber\\" }
        for _, d in ipairs(dirs) do
            for _, f in ipairs({ "mobber.db", "mobs.db", "loot.db", "db_backups\\mobber.db.backup" }) do
                candidates[#candidates + 1] = d .. f
            end
        end
    end
    local path
    for _, c in ipairs(candidates) do
        local f = io.open(c, "rb")
        if f then f:close(); path = c; break end
    end
    if not path then
        UsageNote("SnD: no database found. Give the file: 'snd import mobber <path to mobber.db, mobs.db or loot.db>'.")
        return
    end
    InfoNote("SnD: importing from " .. path .. " ... this can take a few seconds.")
    local c, why = snd_import_mobber(path)
    if not c then
        UsageNote("SnD: import failed: " .. tostring(why) .. ". Nothing was changed.")
        return
    end
    InfoNote(string.format("SnD: imported from the %s database: %d mob location(s) added, %d area(s) added, %d area(s) filled in.",
        c.kind, c.sighting, c.area, c.area_filled))
    if c.kind == "loot" then
        InfoNote(string.format("SnD: %d keyword(s) set by hand were added (%d already had one and were kept).",
            c.keyword, c.keyword_kept))
    else
        InfoNote(string.format("SnD: %d keyword(s) you had changed were added (%d already had one and were kept; %d were just the old automatic guess and %d belong to a mob with no known area).",
            c.keyword, c.keyword_kept, c.keyword_default, c.keyword_nozone))
    end
    InfoNote("SnD: the file you named was only read. Nothing S&D already had was changed.")
end

-- ─── SND ZONES ──────────────────────────────────────────────────────────────
-- 'snd zones [mobs|rooms|level|name] [text]': every area S&D knows, with how
-- many different mobs and rooms it has on record.  Read-only.
function snd_zones_cmd(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower()
    local sort, filter = "name", nil
    for word in arg:gmatch("%S+") do
        if word == "mobs" or word == "rooms" or word == "level" or word == "name" then
            sort = word
        else
            filter = (filter and (filter .. " ") or "") .. word
        end
    end
    local db = db_open()
    local rows = {}
    for r in db:nrows(
        "SELECT a.key, a.name, a.minlvl, a.maxlvl, a.start_room, a.source, " ..
        "(SELECT COUNT(DISTINCT s.mob)    FROM mob_sightings s WHERE s.zone = a.key) AS mobs, " ..
        "(SELECT COUNT(DISTINCT s.roomid) FROM mob_sightings s WHERE s.zone = a.key) AS rooms " ..
        "FROM areas a") do
        local hay = (tostring(r.key) .. " " .. tostring(r.name)):lower()
        if not filter or hay:find(filter, 1, true) then rows[#rows + 1] = r end
    end
    db_close(db)
    if #rows == 0 then
        InfoNote("SnD: no areas" .. (filter and (" match '" .. filter .. "'") or "") .. ".")
        return
    end
    table.sort(rows, function(a, b)
        if sort == "mobs" and a.mobs ~= b.mobs then return a.mobs > b.mobs end
        if sort == "rooms" and a.rooms ~= b.rooms then return a.rooms > b.rooms end
        if sort == "level" and a.minlvl ~= b.minlvl then return a.minlvl < b.minlvl end
        if sort == "level" and a.maxlvl ~= b.maxlvl then return a.maxlvl < b.maxlvl end
        return tostring(a.key) < tostring(b.key)
    end)
    local bar = string.rep("-", 78)
    InfoNote("  " .. bar)
    InfoNote(string.format("  %-14s  %-9s  %5s  %5s  %-5s  %s", "Key", "Levels", "Mobs", "Rooms", "Start", "Name"))
    InfoNote("  " .. bar)
    local tm, tr = 0, 0
    for _, r in ipairs(rows) do
        tm, tr = tm + r.mobs, tr + r.rooms
        InfoNote(string.format("  %-14s  %-9s  %5d  %5d  %-5s  %s", r.key,
            tostring(r.minlvl) .. "-" .. tostring(r.maxlvl), r.mobs, r.rooms,
            r.start_room and "yes" or "no", tostring(r.name)))
    end
    InfoNote("  " .. bar)
    InfoNote(string.format("  %d area(s), %d mob(s) on record in %d room(s) (sorted by %s)", #rows, tm, tr, sort))
end

-- Alias handler: 'xmark near' -- named marks, the closest first.
function xmark_near(name, line, wildcards)
    local here = tonumber(gmcp("room.info.num"))
    if not here or here <= 0 then
        InfoNote("SnD: your room is not known yet. Type 'look' and try again.")
        return
    end
    local db = db_open()
    local marks, ids = {}, {}
    for row in db:nrows("SELECT name, room_id, area_name, room_name FROM marks") do
        marks[#marks + 1] = row
        ids[#ids + 1] = tonumber(row.room_id)
    end
    db_close(db)
    if #marks == 0 then
        InfoNote("SnD: no named marks yet. 'xset mark <name> <roomid>' saves one.")
        return
    end
    local dist = pathing_distances(here, ids)
    for _, m in ipairs(marks) do
        m.dist = tonumber(m.room_id) == here and 0 or dist[tostring(m.room_id)]
    end
    table.sort(marks, function(a, b)
        local x, y = a.dist or math.huge, b.dist or math.huge
        if x ~= y then return x < y end
        return tostring(a.name):lower() < tostring(b.name):lower()
    end)
    local list = {}
    for i, m in ipairs(marks) do list[i] = { rmid = tonumber(m.room_id), arid = m.area_name, name = m.room_name } end
    set_result_list(list, "marks")
    InfoNote("SnD: marks, nearest first (steps from here):")
    for i, m in ipairs(marks) do
        print_go_link(i, string.format("  %3d  %-20s  %-8s  room %-6d  %s",
            i, m.name, m.dist and (" " .. m.dist .. " ") or "no path", m.room_id,
            tostring(m.room_name or "")))
    end
end
