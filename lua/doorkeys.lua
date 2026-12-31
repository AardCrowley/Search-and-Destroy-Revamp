-- doorkeys.lua (Search & Destroy)
-- "You do not have a key for ...": says which key opens the door, and where
-- to find it, from the Gaardian Map Archives (https://maps.gaardian.com),
-- whose mappers record the locked doors of most areas.
--
-- Nothing is bundled. The first time a locked door is met in an area, that
-- area's map page is fetched once and its locked doors are kept in S&D's own
-- database (gaardian_doors); the list of areas is fetched once too. After that
-- a lookup is local. Credit for the maps belongs to their mappers and the
-- Gaardian Map Archives, and the answer says so.
--
-- The door is found by the area's name, the room's name, the direction last
-- tried and the door's name, in that order, and each step is used only when it
-- leaves something. When more than one door still fits, all of them are listed.
-- The same cached pages answer 'xmap keys' (every locked door in the area) and
-- 'xmap cexits' (every custom exit: 'enter grate', 'say glass', ...).
-- Dependencies: util.lua (fixsql), db.lua (db_open), the 'areas' table.

local INDEX_URL = "https://maps.gaardian.com/"
local AREA_URL  = "https://maps.gaardian.com/index.php?areaid="
local STALE     = 90 * 24 * 3600       -- seconds before an area page is fetched again
local DIR_WINDOW = 30                  -- seconds a typed direction still counts

local DIR_OF_TYPE = { [0] = "n", "e", "s", "w", "u", "d" }
local DIR_WORD = {
    n = "n", north = "n", e = "e", east = "e", s = "s", south = "s",
    w = "w", west = "w", u = "u", up = "u", d = "d", down = "d",
}
local DIR_NAME = { n = "north", e = "east", s = "south", w = "west", u = "up", d = "down" }

local _busy      = false      -- a page is on its way
local _last_dir  = nil        -- { dir, at }

-- ─── TEXT ─────────────────────────────────────────────────────────────────────

local function utf8_char(n)
    if n < 0x80 then return string.char(n) end
    if n < 0x800 then
        return string.char(0xC0 + math.floor(n / 64), 0x80 + n % 64)
    end
    return string.char(0xE0 + math.floor(n / 4096),
                       0x80 + math.floor(n / 64) % 64, 0x80 + n % 64)
end

local ESCAPES = { n = " ", r = " ", t = " ", b = "", f = "" }

-- A JavaScript string body (between its quotes) as plain text.
local function js_unescape(s)
    s = s:gsub("\\u(%x%x%x%x)", function(h) return utf8_char(tonumber(h, 16)) end)
    s = s:gsub("\\(.)", function(c) return ESCAPES[c] or c end)
    return s
end

local ENTITIES = { amp = "&", lt = "<", gt = ">", quot = '"', apos = "'", nbsp = " " }

-- Page text as plain text: tags dropped, entities decoded, spaces collapsed.
local function plain(s)
    s = s:gsub("</p>", " "):gsub("<br%s*/?>", " "):gsub("<[^>]*>", "")
    s = s:gsub("&#(%d+);", function(n) return utf8_char(tonumber(n)) end)
    s = s:gsub("&(%a+);", function(n) return ENTITIES[n] or ("&" .. n .. ";") end)
    s = s:gsub("\194\160", " "):gsub("%s+", " ")
    return (s:gsub("^ ", ""):gsub(" $", ""))
end

-- For comparing names: case, punctuation and a leading "the" do not count.
local function norm(s)
    s = plain(tostring(s or "")):lower():gsub("[^%w]+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^the ", "")
    return s
end

-- A door's name as the game words it: "the door", "a door" and "door" agree.
local function door_norm(s)
    s = plain(tostring(s or "")):lower():gsub("[^%w]+", " ")
    s = s:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^the ", ""):gsub("^an? ", "")
    return s
end

-- ─── PARSING THE GAARDIAN PAGES ───────────────────────────────────────────────

-- The string literal whose opening quote is at i: its text and the next position.
local function read_string(s, i)
    if s:sub(i, i) ~= '"' then return nil end
    local j = i + 1
    while true do
        local c = s:sub(j, j)
        if c == "" then return nil end
        if c == "\\" then j = j + 2
        elseif c == '"' then break
        else j = j + 1 end
    end
    return js_unescape(s:sub(i + 1, j - 1)), j + 1
end

-- The list of areas: { { gid, name }, ... }.
function doorkeys_parse_index(page)
    local list = {}
    for gid, name in tostring(page):gmatch('<a href="index%.php%?areaid=(%d+)">([^<]*)') do
        name = plain(name)
        if name ~= "" then list[#list + 1] = { gid = tonumber(gid), name = name } end
    end
    return list
end

-- One area: { rooms = { [id] = name }, doors = { ... } }. A door is recorded
-- once per side, so a locked door appears in both rooms.
function doorkeys_parse_area(page)
    page = tostring(page)
    local rooms, doors, exits = {}, {}, {}
    local pos = 1
    while true do
        local s, e, id = page:find("rooms%[(%d+)%] = new Room%(%d+, ", pos)
        if not s then break end
        local name = read_string(page, e + 1)
        if name then rooms[tonumber(id)] = plain(name) end
        pos = e + 1
    end

    local starts = {}
    pos = 1
    while true do
        local s = page:find("new RoomExit(", pos, true)
        if not s then break end
        starts[#starts + 1] = s
        pos = s + 1
    end
    for n, s in ipairs(starts) do
        local chunk = page:sub(s, (starts[n + 1] or #page + 1) - 1)
        local from, to, typ = chunk:match("^new RoomExit%(rooms%[(%d+)%], (%S-), [%w_]+, (%d+), ")
        local _, a_end = chunk:find('^new RoomExit%(rooms%[%d+%], %S-, [%w_]+, %d+, ')
        local action, after = nil, nil
        if a_end then action, after = read_string(chunk, a_end + 1) end
        -- Types 6 and 7 are the exits that are not a compass direction or up/down;
        -- what is typed to take one is in the action.
        local custom = from and action and action ~= "" and tonumber(typ) and tonumber(typ) >= 6
        if custom then
            exits[#exits + 1] = {
                from = tonumber(from), to = tonumber(to:match("rooms%[(%d+)%]")),
                action = plain(action),
            }
        end
        local d_start = after and chunk:find("new DoorInfo(", after, true)
        if from and d_start then
            local door, p = read_string(chunk, d_start + #"new DoorInfo(")
            local dtype
            if door then dtype, p = chunk:match("^, (%d+), ()", p) end
            local key, desc
            if dtype then key, p = read_string(chunk, p) end
            if key then
                if chunk:sub(p, p + 1) == ", " then desc, p = read_string(chunk, p + 2) end
            end
            local keyroom = desc and chunk:match("^, rooms%[(%d+)%]", p)
            if desc and tonumber(dtype) >= 2 then
                doors[#doors + 1] = {
                    from = tonumber(from),
                    to = tonumber(to:match("rooms%[(%d+)%]")),
                    dir = DIR_OF_TYPE[tonumber(typ)] or "x",
                    action = action ~= "" and action or nil,
                    door = plain(door), key = plain(key), desc = plain(desc),
                    keyroom = tonumber(keyroom),
                }
            end
        end
    end
    return { rooms = rooms, doors = doors, exits = exits }
end

-- ─── CHOOSING THE DOOR ────────────────────────────────────────────────────────

-- doors: the locked doors of the room (fields: dir, door, key, desc, to_room).
-- dir: the direction last tried, or nil. what: the door as the game named it.
-- neighbors: { [dir] = normalized name of the room the mapper has that way }.
-- Each clue narrows the list only when something is left afterwards.
function doorkeys_pick(doors, what, dir, neighbors)
    local list = doors
    local function narrow(test)
        local kept = {}
        for _, d in ipairs(list) do if test(d) then kept[#kept + 1] = d end end
        if #kept > 0 then list = kept end
    end
    if dir then narrow(function(d) return d.dir == dir end) end
    if what and what ~= "" then
        local w = door_norm(what)
        narrow(function(d) return door_norm(d.door) == w end)
    end
    if neighbors and #list > 1 then
        narrow(function(d)
            return d.to_room and neighbors[d.dir] == norm(d.to_room)
        end)
    end
    local seen, out = {}, {}
    for _, d in ipairs(list) do
        local id = table.concat({ d.dir, d.door, d.key, d.desc }, "\1")
        if not seen[id] then seen[id] = true; out[#out + 1] = d end
    end
    return out
end

-- ─── STORAGE ──────────────────────────────────────────────────────────────────

local SCHEMA = {
    "CREATE TABLE IF NOT EXISTS gaardian_areas (gid INTEGER PRIMARY KEY, name TEXT, norm TEXT)",
    "CREATE TABLE IF NOT EXISTS gaardian_fetched (gid INTEGER PRIMARY KEY, at INTEGER)",
    "CREATE TABLE IF NOT EXISTS gaardian_doors (gid INTEGER, room TEXT, room_norm TEXT, " ..
        "dir TEXT, door TEXT, key TEXT, desc TEXT, keyroom TEXT, to_room TEXT)",
    "CREATE INDEX IF NOT EXISTS gaardian_doors_room ON gaardian_doors (gid, room_norm)",
    "CREATE TABLE IF NOT EXISTS gaardian_exits (gid INTEGER, room TEXT, room_norm TEXT, " ..
        "action TEXT, to_room TEXT)",
    "CREATE INDEX IF NOT EXISTS gaardian_exits_room ON gaardian_exits (gid, room_norm)",
    -- areas stored before custom exits were kept have no row here, so they are fetched again
    "CREATE TABLE IF NOT EXISTS gaardian_exits_done (gid INTEGER PRIMARY KEY)",
}

local function with_db(fn)
    local db = db_open()
    for _, sql in ipairs(SCHEMA) do db:exec(sql) end
    -- a door on a custom exit remembers what is typed to take it (fails harmlessly once added)
    pcall(function() db:exec("ALTER TABLE gaardian_doors ADD COLUMN action TEXT") end)
    local ok, a, b = pcall(fn, db)
    db_close(db)
    if not ok then
        DebugNote("SnD: door keys database failed: ", tostring(a))
        return nil
    end
    return a, b
end

local function store_index(list)
    with_db(function(db)
        db:exec("BEGIN")
        db:exec("DELETE FROM gaardian_areas")
        for _, a in ipairs(list) do
            db:exec(string.format("INSERT OR REPLACE INTO gaardian_areas VALUES (%d, %s, %s)",
                a.gid, fixsql(a.name), fixsql(norm(a.name))))
        end
        db:exec("COMMIT")
    end)
end

local function store_area(gid, parsed)
    with_db(function(db)
        db:exec("BEGIN")
        db:exec("DELETE FROM gaardian_doors WHERE gid = " .. gid)
        db:exec("DELETE FROM gaardian_exits WHERE gid = " .. gid)
        for _, d in ipairs(parsed.doors) do
            local room = parsed.rooms[d.from]
            if room then
                db:exec(string.format(
                    "INSERT INTO gaardian_doors (gid, room, room_norm, dir, door, key, desc, keyroom, to_room, action) " ..
                    "VALUES (%d, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
                    gid, fixsql(room), fixsql(norm(room)), fixsql(d.dir), fixsql(d.door),
                    fixsql(d.key), fixsql(d.desc),
                    fixsql(d.keyroom and parsed.rooms[d.keyroom] or nil),
                    fixsql(d.to and parsed.rooms[d.to] or nil),
                    fixsql(d.dir == "x" and d.action or nil)))
            end
        end
        for _, x in ipairs(parsed.exits or {}) do
            local room = parsed.rooms[x.from]
            if room then
                db:exec(string.format("INSERT INTO gaardian_exits VALUES (%d, %s, %s, %s, %s)",
                    gid, fixsql(room), fixsql(norm(room)), fixsql(x.action),
                    fixsql(x.to and parsed.rooms[x.to] or nil)))
            end
        end
        db:exec("INSERT OR REPLACE INTO gaardian_exits_done VALUES (" .. gid .. ")")
        db:exec(string.format("INSERT OR REPLACE INTO gaardian_fetched VALUES (%d, %d)", gid, os.time()))
        db:exec("COMMIT")
    end)
end

-- Gaardian's id for an area: its name as the mapper has it, then a unique
-- partial match either way round.
local function find_gid(area_name)
    local want = norm(area_name)
    return with_db(function(db)
        for r in db:nrows("SELECT gid FROM gaardian_areas WHERE norm = " .. fixsql(want) .. " LIMIT 1") do
            return r.gid
        end
        local found, count = nil, 0
        for r in db:nrows("SELECT gid, norm FROM gaardian_areas") do
            if #r.norm >= 5 and #want >= 5
            and (r.norm:find(want, 1, true) or want:find(r.norm, 1, true)) then
                found, count = r.gid, count + 1
            end
        end
        if count == 1 then return found end
    end)
end

local function index_known()
    return with_db(function(db)
        for _ in db:nrows("SELECT 1 FROM gaardian_areas LIMIT 1") do return true end
    end) or false
end

local function area_fresh(gid)
    return with_db(function(db)
        local done = false
        for _ in db:nrows("SELECT 1 FROM gaardian_exits_done WHERE gid = " .. gid) do done = true end
        if not done then return false end
        for r in db:nrows("SELECT at FROM gaardian_fetched WHERE gid = " .. gid) do
            return os.time() - (tonumber(r.at) or 0) < STALE
        end
    end) or false
end

local function room_doors(gid, room)
    return with_db(function(db)
        local out = {}
        for r in db:nrows("SELECT * FROM gaardian_doors WHERE gid = " .. gid ..
                          " AND room_norm = " .. fixsql(norm(room)) .. " ORDER BY dir") do
            out[#out + 1] = r
        end
        return out
    end) or {}
end

-- Every locked door of the area; a door recorded from both of its sides is listed once.
local function area_doors(gid)
    return with_db(function(db)
        local out, seen = {}, {}
        for r in db:nrows("SELECT * FROM gaardian_doors WHERE gid = " .. gid .. " ORDER BY rowid") do
            local a, b = norm(r.room), norm(r.to_room or "")
            if a > b then a, b = b, a end
            local id = table.concat({ a, b, r.door or "", r.key or "", r.desc or "" }, "\1")
            if not seen[id] then seen[id] = true; out[#out + 1] = r end
        end
        return out
    end) or {}
end

local function area_exits(gid, only_room)
    return with_db(function(db)
        local out = {}
        local sql = "SELECT * FROM gaardian_exits WHERE gid = " .. gid
        if only_room then sql = sql .. " AND room_norm = " .. fixsql(norm(only_room)) end
        for r in db:nrows(sql .. " ORDER BY rowid") do out[#out + 1] = r end
        return out
    end) or {}
end

-- ─── ASKING ───────────────────────────────────────────────────────────────────

-- The rooms the mapper has beside this one: { [dir] = normalized name }.
local function mapper_neighbors(uid)
    if not mapper_db_file or not tonumber(uid) then return nil end
    local out, any = {}, false
    local db = sqlite3.open(mapper_db_file)
    pcall(function()
        for r in db:nrows("SELECT e.dir AS dir, r.name AS name FROM exits e JOIN rooms r " ..
                          "ON r.uid = e.touid WHERE e.fromuid = " .. fixsql(uid)) do
            out[r.dir] = norm(r.name)
            any = true
        end
    end)
    db:close()
    return any and out or nil
end

local function area_name_of(arid)
    return with_db(function(db)
        for r in db:nrows("SELECT name FROM areas WHERE key = " .. fixsql(arid) .. " LIMIT 1") do
            return r.name
        end
    end)
end

local function show(area_name, room, doors, what)
    local who = what and what ~= "" and ("'" .. what .. "'") or "a locked door"
    if #doors == 0 then
        InfoNote("SnD: the Gaardian Map Archives list no locked door in '", room,
                 "' (", area_name, ") for ", who, ".")
        return
    end
    if #doors == 1 then
        InfoNote("SnD: key for ", who, " in '", room, "':")
    else
        InfoNote("SnD: ", #doors, " locked doors fit ", who, " in '", room, "':")
    end
    for _, d in ipairs(doors) do
        local dn = DIR_NAME[d.dir] or (d.action and d.action ~= "" and d.action) or "exit"
        local head = string.format("  %s (%s): %s", dn, d.door ~= "" and d.door or "door",
                                   d.key ~= "" and d.key or "key not named")
        InfoNote(head)
        if d.desc and d.desc ~= "" then InfoNote("    ", d.desc) end
        if d.keyroom and d.keyroom ~= "" then
            InfoNote("    Found in or near: ", d.keyroom)
        end
    end
    InfoNote("  (From the Gaardian Map Archives, maps.gaardian.com.)")
end

local function answer(gid, area_name, room, what, dir, uid)
    local doors = room_doors(gid, room)
    local picked = doorkeys_pick(doors, what, dir, #doors > 1 and mapper_neighbors(uid) or nil)
    show(area_name, room, picked, what)
end

local function fetch(url, on_page)
    if type(snd_http_get) ~= "function" then return false end
    _busy = true
    local started = snd_http_get(url, function(_, page, status)
        _busy = false
        if status ~= 200 or type(page) ~= "string" or page == "" then
            InfoNote("SnD: could not reach the Gaardian Map Archives (HTTP ", tostring(status), ").")
            return
        end
        local ok, err = pcall(on_page, page)
        if not ok then DebugNote("SnD: door keys failed: ", tostring(err)) end
    end)
    if not started then _busy = false end
    return started
end

-- Finds the Gaardian map of the area you are in, fetching its page when it is
-- not kept yet, then calls on_area(gid, area_name, room, uid). Says why, and
-- does not call, when there is no map. need_room: the room has to be known.
local function with_area(need_room, on_area)
    if _busy then return end
    local arid = gmcp("room.info.zone")
    local room = gmcp("room.info.name")
    local uid  = gmcp("room.info.num")
    local area_name = arid and area_name_of(arid)
    if not area_name or (need_room and (not room or room == "")) then
        InfoNote("SnD: no lookup -- the area or room is not known yet.")
        return
    end

    local function with_gid(gid)
        if area_fresh(gid) then
            on_area(gid, area_name, room, uid)
            return
        end
        InfoNote("SnD: looking up the Gaardian map of ", area_name, " ...")
        fetch(AREA_URL .. gid, function(page)
            local parsed = doorkeys_parse_area(page)
            if next(parsed.rooms) == nil then
                InfoNote("SnD: the Gaardian page for ", area_name, " could not be read.")
                return
            end
            store_area(gid, parsed)
            on_area(gid, area_name, room, uid)
        end)
    end

    local function with_index()
        local gid = find_gid(area_name)
        if not gid then
            InfoNote("SnD: the Gaardian Map Archives have no map named '", area_name, "'.")
            return
        end
        with_gid(gid)
    end

    if index_known() then
        with_index()
    else
        InfoNote("SnD: fetching the list of Gaardian maps (once) ...")
        fetch(INDEX_URL, function(page)
            local list = doorkeys_parse_index(page)
            if #list == 0 then
                InfoNote("SnD: the list of Gaardian maps could not be read.")
                return
            end
            store_index(list)
            with_index()
        end)
    end
end

-- Looks up the door in the room you are standing in. what: the door's name
-- as the game gave it ("the large door"); dir: the direction tried, if known.
function doorkey_lookup(what, dir)
    if snd_get_setting("door_keys", "on") == "off" then return end
    with_area(true, function(gid, area_name, room, uid)
        answer(gid, area_name, room, what, dir, uid)
    end)
end

local CREDIT = "  (From the Gaardian Map Archives, maps.gaardian.com.)"

-- 'xmap keys [here]': every locked door of the area, or of this room only.
function doorkeys_list_keys(here)
    with_area(here, function(gid, area_name, room)
        local doors = area_doors(gid)
        if here then
            local want, kept = norm(room), {}
            for _, d in ipairs(doors) do if norm(d.room) == want or norm(d.to_room or "") == want then kept[#kept + 1] = d end end
            doors = kept
        end
        if #doors == 0 then
            InfoNote("SnD: the Gaardian Map Archives list no locked doors ",
                     here and ("in '" .. room .. "' (") or "in ", area_name, here and ")." or ".")
            return
        end
        InfoNote("SnD: ", #doors, " locked door(s) in ", here and ("'" .. room .. "'") or area_name, ":")
        local last
        for _, d in ipairs(doors) do
            if d.room ~= last then InfoNote(d.room); last = d.room end
            local way = DIR_NAME[d.dir] or (d.action and d.action ~= "" and d.action) or "exit"
            InfoNote(string.format("  %s (%s): %s", way, d.door ~= "" and d.door or "door",
                                   d.key ~= "" and d.key or "key not named"))
            if d.desc and d.desc ~= "" then InfoNote("    ", d.desc) end
            if d.keyroom and d.keyroom ~= "" then InfoNote("    Found in or near: ", d.keyroom) end
        end
        InfoNote(CREDIT)
    end)
end

-- 'xmap cexits [here]': every custom exit (not a compass direction, up or
-- down) of the area, or of this room only.
function doorkeys_list_cexits(here)
    with_area(here, function(gid, area_name, room)
        local exits = area_exits(gid, here and room or nil)
        if #exits == 0 then
            InfoNote("SnD: the Gaardian Map Archives list no custom exits ",
                     here and ("in '" .. room .. "' (") or "in ", area_name, here and ")." or ".")
            return
        end
        InfoNote("SnD: ", #exits, " custom exit(s) in ", here and ("'" .. room .. "'") or area_name, ":")
        local last
        for _, x in ipairs(exits) do
            if x.room ~= last then InfoNote(x.room); last = x.room end
            InfoNote(string.format("  %s  ->  %s", x.action,
                x.to_room and x.to_room ~= "" and x.to_room or "(not on this map)"))
        end
        InfoNote(CREDIT)
    end)
end

-- ─── BEFORE A WALK ─────────────────────────────────────────────────────────

local WARN_REPEAT, WARN_MAX = 600, 5
local _warned = {}

-- Before walking to an area: the keys its locked doors need, and where each is
-- found. Only from maps already kept; nothing is fetched.
function doorkeys_warn(arid)
    if snd_get_setting("door_warn", "on") ~= "on" then return end
    if not arid or arid == "" or arid == "-1" then return end
    if _warned[arid] and os.time() - _warned[arid] < WARN_REPEAT then return end
    local area_name = area_name_of(arid)
    local gid = area_name and find_gid(area_name)
    if not gid then return end
    local keys, by_name = {}, {}
    for _, d in ipairs(area_doors(gid)) do
        if d.key and d.key ~= "" then
            local where = d.keyroom ~= "" and d.keyroom or nil
            where = where or (d.desc ~= "" and d.desc) or nil
            local k = by_name[d.key]
            if not k then
                k = { key = d.key, where = where }
                by_name[d.key] = k
                keys[#keys + 1] = k
            end
            k.where = k.where or where
        end
    end
    if #keys == 0 then return end
    _warned[arid] = os.time()
    InfoNote("SnD: ", area_name, " has locked doors. Keys:")
    for i = 1, math.min(#keys, WARN_MAX) do
        InfoNote("  ", keys[i].key, " -- ", keys[i].where or "where it is found is not recorded")
    end
    if #keys > WARN_MAX then
        InfoNote("  and ", #keys - WARN_MAX, " more ('xmap keys' lists them once you are there).")
    end
    InfoNote("  (From the Gaardian Map Archives, maps.gaardian.com.)")
end

function xset_doorwarn(name, line, wildcards)
    local state = tostring(wildcards and wildcards.arg or ""):lower():match("^%s*(.-)%s*$")
    if state == "" then
        state = snd_get_setting("door_warn", "on") == "on" and "off" or "on"
    end
    if state ~= "on" and state ~= "off" then
        UsageNote("SnD: Usage: xset doorwarn [on|off]")
        return
    end
    snd_set_setting("door_warn", state, true)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote("SnD: locked-door warnings before a walk are ", state:upper(), ".")
end

-- ─── TRIGGER, ALIASES ─────────────────────────────────────────────────────────

-- OnPluginSend: remembers the direction last tried, whether walked or as the
-- target of open/unlock/pick.
function doorkeys_on_send(text)
    local cmd = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local words = {}
    for w in cmd:gmatch("%S+") do words[#words + 1] = w end
    local dir
    if #words == 1 then
        dir = DIR_WORD[words[1]]
    elseif #words >= 2 and (words[1] == "open" or words[1] == "unlock" or words[1] == "pick") then
        dir = DIR_WORD[words[#words]]
    end
    if dir then _last_dir = { dir = dir, at = os.time() } end
end

-- "You do not have a key for ...".
function doorkey_trigger(name, line, wildcards)
    local what = tostring(wildcards and wildcards.what or ""):gsub("%.$", "")
    local dir = _last_dir and os.time() - _last_dir.at <= DIR_WINDOW and _last_dir.dir or nil
    doorkey_lookup(what, dir)
end

-- 'xkey': the same, typed.
function doorkey_alias(name, line, wildcards)
    local dir = DIR_WORD[tostring(wildcards and wildcards.dir or ""):lower()]
    doorkey_lookup("", dir)
end

-- 'xmap keys [here]' and 'xmap cexits [here]'.
function xmap_keys(name, line, wildcards)
    doorkeys_list_keys(tostring(wildcards and wildcards.where or ""):lower() == "here")
end

function xmap_cexits(name, line, wildcards)
    doorkeys_list_cexits(tostring(wildcards and wildcards.where or ""):lower() == "here")
end

function xset_doorkeys(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower():match("^%s*(.-)%s*$")
    if state == "" then
        state = snd_get_setting("door_keys", "on") == "off" and "on" or "off"
    end
    if state ~= "on" and state ~= "off" then
        InfoNote("Syntax: xset doorkeys [on|off]")
        return
    end
    snd_set_setting("door_keys", state, true)
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote("SnD: door key lookups are ", state:upper(), ".")
end
