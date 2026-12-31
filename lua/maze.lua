-- maze.lua (Search & Destroy)
-- Maze guidance. In an Aardwolf maze a room always leads to the same rooms;
-- only which direction goes where changes when the area repops. The mapper
-- cannot see where the exits go, so S&D learns it as you walk:
--   * connections (room -> room) are kept for good, in maze_links;
--   * directions are kept only until the area repops.
-- When the mapper has no path but the learned connections do, S&D runs you to
-- the maze, guides you through ('mstep' moves one room), and carries on.
-- It never moves by itself inside a maze.
-- Dependencies: constants.lua, util.lua, db.lua; pathing.lua
-- (pathing_distances), navigation.lua (do_mapper_goto).

local PAIR_WINDOW  = 5     -- seconds an arrival may follow its move
local LOOP_WAIT    = 2     -- seconds a repeated room waits before it is a loop
local ENTRY_LIMIT  = 120   -- seconds to reach the maze before the walk is dropped
local RLINK_LIMIT  = 600   -- seconds a room link waits to be crossed by hand
local ALINK_LIMIT  = 180   -- seconds 'xset alink' waits, and counts a link as just used

local DIRECTIONS = {
    n = "n", north = "n", e = "e", east = "e", s = "s", south = "s",
    w = "w", west = "w", u = "u", up = "u", d = "d", down = "d",
}
local DIR_ORDER = { "n", "e", "s", "w", "u", "d" }

-- The only commands that may be sent between a move and its arrival. Anything
-- else might move you another way (recall, a portal, a special exit, a speedwalk
-- ...), so a move it overlaps is not trusted.
local HARMLESS = {
    l = true, look = true, scan = true, exits = true, con = true, consider = true,
    where = true, map = true, who = true, i = true, inv = true, inventory = true,
    eq = true, equipment = true, score = true, sc = true, affects = true, aff = true,
}

local _pending = nil      -- { dir, from, at, looped? } or { poisoned = true, at, mv? }
                          -- mv: when the last move that may still be on its way was sent
local _here    = nil      -- the last room.info: { rmid, arid, maze, exits }
local _dirs    = {}       -- [area][from][dir] = to, since the last repop
local _seen    = {}       -- [area][room] = its exits, since the last repop
local _stepped = nil      -- { from, dir }: the last mstep
local _generation = 0     -- changes whenever guidance starts or stops
local _auto = nil          -- automatic mstep run: { id, steps, waits }
local _auto_id = 0
local _held = nil          -- a recall held while mstep walks the maze out: the command
local custom_step         -- the custom exit that is the next step (defined with the guide)
local release_held         -- sends it, once out of the maze (defined with the guard)
local RECALL = { recall = true, rec = true, home = true }
local auto_begin           -- starts an automatic run on a walk (defined with 'xset mstep auto')
local _links   = {}       -- [area] = { [from] = { [to] = true } }  (cache)
local _trip    = nil      -- { target, area, graph, entered }
local _atrip   = nil      -- a walk through an 'xset alink': { target, link, arrived, started }
local _acap    = nil      -- 'xset alink <command>' waiting for the room it leads to: { from, command, at }
local _alast   = nil      -- the last action link recorded or used: { from, to, at }
local _done    = {}       -- [area] = true once "every exit linked" has been said (until a repop)
local maze_all_linked      -- (room) -> true when nothing reachable has anything left to learn
local _exitnames = {}      -- [room] = { [dir] = lower-case name of the room that exit leads to }, since the last repop
local _xlast     = nil     -- the listing just read: its custom exits may still be coming
local _xcap      = nil     -- an 'exits' listing being read: { rmid, at, id, n, got, names }
local listed_member       -- (area, id) -> true for a room of a listed maze (not its landing)

-- Mazes whose rooms have distinct names and known links: the way is found by
-- room name, and only the direction moves with a repop. S&D follows the chain from any
-- room, and picks the exit whose room name is the next room's. { room name, mob }.
local ORDERED = {
    partroxis = {
        hunt   = "Hunt a mob that lives in the area (a cherub, for example): that puts you out, in the room before the maze.",
        first  = 5763,
        custom = { [5777] = "enter gate", [5792] = "enter gate" },   -- the mapper lacks the second
        rooms  = {
        { "Strange New World", "the cheryb sitter" },
        { "In the Mountains", "a mountain of rock" },
        { "Through the Woods", "the rabid tiger-man" },
        { "The Forest", "the man-eating wolfen" },
        { "Swampy Path", "the buck-toothed lizard-man" },
        { "The Forest", "the living tree" },
        { "Along the River", "the furious flying fish man" },
        { "The Desert", "the quicksand" },
        { "The Desert", "the flesh eating ants" },
        { "The Wheat Fields", "the living vines" },
        { "In the Mountains", "the gigantic bulette" },
        { "In the Mountains", "a bird of prey" },
        { "A Cave", "the otherworld assassin" },
        { "The Wheat Fields", "vision of a false portal" },
        { "The Wheat Fields", "the hungry dragon" },
        { "The Forest", "a bloodthirsty tiger-man" },
        { "The Swamp", "the cold hearted lizard-man" },
        { "The Swamp", "the insane cheryb" },
        { "River of Blood", "flowing blood" },
        { "A small Cave", "a collapsing cave" },
        { "A small Cave", "the dream eater" },
        { "Through the Passage of Time", "reality check" },
        { "The Swamp", "blood sucking vines" },
        { "The Forest", "the golden haired assassin" },
        { "The Wheat Fields", "mass of flying dismembered body parts" },
        { "The Wheat Fields", "bloodthirsty killer gerbils" },
        { "In the Mountains", "a monster bulette" },
        { "The Wheat Fields", "the thing" },
        { "Along the River", "the big and deadly dragon" },
        { "The Wheat Field", "soul of the damned" },
        { "In the Mountains", "lesser chitryn" },
        { "In the Mountains", "delusions of hope" },
        { "The Desert", "swarm of blood sucking bio-chemical gnats" },
        { "The Swamp", "it" },
        { "The Desert", "your worst nightmare" },
        { "The Wheat Field", "walking suit of armor" },
        { "A Cave", "lesser otherworld dragon" },
        { "A Cave", "insane cheryb" },
        { "In the Mountains", "otherworld dragon" },
        { "In the Mountains", "hell hound behemoths" },
        { "A vast Expanse of Plains", "chitryn" },
        },
    },
}

-- High-resolution time where MUSHclient offers it.
function maze_now()
    if type(utils) == "table" and type(utils.timer) == "function" then return utils.timer() end
    return os.time()
end

local function guide_on()
    return snd_get_setting("maze_guide", "on") ~= "off"
end

-- ─── STORED CONNECTIONS ──────────────────────────────────────────────────────

local TABLE_SQL = "CREATE TABLE IF NOT EXISTS maze_links (" ..
    "fromuid INTEGER NOT NULL, touid INTEGER NOT NULL, area TEXT NOT NULL, " ..
    "PRIMARY KEY (fromuid, touid))"

-- How many exits each maze room has. A room whose exits all lead somewhere
-- known (as many distinct links as exits) has nothing left to learn.
local ROOMS_SQL = "CREATE TABLE IF NOT EXISTS maze_room_exits (" ..
    "uid INTEGER PRIMARY KEY, area TEXT NOT NULL, exits INTEGER NOT NULL)"

local function with_links_db(what, fn)
    local db = db_open()
    local ok, err = pcall(function()
        dbcheck(db, db:exec(TABLE_SQL), "maze_links: create")
        dbcheck(db, db:exec(ROOMS_SQL), "maze_room_exits: create")
        fn(db)
    end)
    db_close(db)
    if not ok then DebugNote("SnD: maze " .. what .. " failed: " .. tostring(err)) end
    return ok
end

local function area_links(area)
    if _links[area] then return _links[area] end
    local out = {}
    local ok = with_links_db("read", function(db)
        for r in db:nrows("SELECT fromuid, touid FROM maze_links WHERE area = " .. fixsql(area)) do
            local from, to = tonumber(r.fromuid), tonumber(r.touid)
            out[from] = out[from] or {}
            out[from][to] = true
        end
    end)
    if ok then _links[area] = out end
    return out
end

local _exitn = {}        -- [area] = { [uid] = number of exits }  (cache)
local _names = {}        -- [uid] = room name, as last seen

local function area_exit_counts(area)
    if _exitn[area] then return _exitn[area] end
    local out = {}
    local ok = with_links_db("read exits", function(db)
        for r in db:nrows("SELECT uid, exits FROM maze_room_exits WHERE area = " .. fixsql(area)) do
            out[tonumber(r.uid)] = tonumber(r.exits)
        end
    end)
    if ok then _exitn[area] = out end
    return out
end

local function exit_count(area, uid) return area_exit_counts(area)[uid] end

local function record_exits(area, uid, n)
    local known = area_exit_counts(area)
    if known[uid] == n then return end
    if with_links_db("save exits", function(db)
        dbcheck(db, db:exec(string.format(
            "INSERT OR REPLACE INTO maze_room_exits (uid, area, exits) VALUES (%d, %s, %d)",
            uid, fixsql(area), n)), "maze_room_exits: save")
    end) then
        known[uid] = n
    end
end

-- Distinct rooms this room is known to lead to (not itself).
local function link_count(area, uid)
    local n = 0
    for to in pairs(area_links(area)[uid] or {}) do if to ~= uid then n = n + 1 end end
    return n
end

local function count_maze_rooms(area)
    local n = 0
    for _ in pairs(area_exit_counts(area)) do n = n + 1 end
    return n
end

local function exits_linked(area, uid)
    local n = exit_count(area, uid)
    return n ~= nil and link_count(area, uid) >= n
end

local function label(uid)
    local name = _names[uid]
    return name and string.format("%s (%d)", name, uid) or tostring(uid)
end

local function insert_link(db, from, to, area)
    dbcheck(db, db:exec(string.format(
        "INSERT OR IGNORE INTO maze_links (fromuid, touid, area) VALUES (%d, %d, %s)",
        from, to, fixsql(area))), "maze_links: add")
    return db:changes()
end

local function save_link(from, to, area)
    local known = area_links(area)
    if known[from] and known[from][to] then return end
    if with_links_db("save", function(db) insert_link(db, from, to, area) end) then
        known[from] = known[from] or {}
        known[from][to] = true
    end
end

local function forget_link(from, to, area)
    if with_links_db("drop", function(db)
        dbcheck(db, db:exec(string.format(
            "DELETE FROM maze_links WHERE fromuid = %d AND touid = %d", from, to)), "maze_links: drop")
    end) then
        local known = area_links(area)
        if known[from] then known[from][to] = nil end
    end
end

-- ─── DIRECTIONS SINCE THE LAST REPOP ─────────────────────────────────────────

local function dirs_of(area, from)
    return _dirs[area] and _dirs[area][from] or {}
end

-- Returns the room this exit led to before, when it now leads elsewhere: the
-- area repopped without saying, so every direction is forgotten. The
-- connections between rooms (maze_links) are never touched.
local function set_dir(area, from, dir, to)
    local before = dirs_of(area, from)[dir]
    local repopped
    if before and before ~= to then
        _dirs[area], _seen[area], _done[area] = nil, nil, nil
        repopped = before
    end
    _dirs[area] = _dirs[area] or {}
    _dirs[area][from] = _dirs[area][from] or {}
    _dirs[area][from][dir] = to
    return repopped
end

local function say_repop(from, dir, expected, got)
    InfoNote("SnD: maze: ", label(from), " -", dir, "-> led to ", label(got), ", not ", label(expected),
             " as before: the area must have repopped. The exits are forgotten; the connections ",
             "between rooms are kept.")
end

-- The direction from one maze room to another, if walked since the repop.
function maze_known_dir(from, to)
    for _, byroom in pairs(_dirs) do
        for dir, dest in pairs(byroom[tonumber(from)] or {}) do
            if dest == tonumber(to) then return dir end
        end
    end
end

function maze_on_repop(zone)
    _exitnames = {}                    -- the exits have moved: the names must be read again
    if not zone or not _dirs[zone] then return end
    _dirs[zone], _seen[zone], _stepped = nil, nil, nil
    _done[zone] = nil
    _exitnames = {}
    if _trip and _trip.area == zone and _trip.entered then
        InfoNote("SnD: maze: ", zone, " repopped -- the exits have moved. The rooms they join have not.")
    end
end

-- ─── WATCHING MOVES ──────────────────────────────────────────────────────────

-- 'moving': the command that caused this was itself a move. Whatever else was
-- typed, a move still on its way is remembered in 'mv' -- only that holds mstep
-- back; a typed command alone never does.
local _mstep_sending = false  -- mstep is sending its own move right now

local function poison(now, moving)
    local old = _pending
    if old and old.own then return end   -- mstep chose that exit itself: other commands do not change what it learns
    local mv
    if moving then mv = now
    elseif old and old.poisoned then mv = old.mv
    elseif old and old.dir then mv = old.at end
    _pending = { poisoned = true, at = now, mv = mv }
end

-- A room repeated after a move, with nothing else arriving since: that exit
-- leads back where you were, until the next repop. Never saved for good.
local function settle_loop(now)
    local p = _pending
    if p and p.looped and now - p.looped >= LOOP_WAIT then
        _pending = nil
        if _here then
            local was = set_dir(_here.arid, p.from, p.dir, p.from)
            if was then say_repop(p.from, p.dir, was, p.from) end
        end
    end
end

function maze_step_flush()
    settle_loop(maze_now())
end

-- Every command sent to the game passes through here (OnPluginSend).
function maze_on_send(text)
    local cmd = tostring(text or ""):lower():match("^%s*(.-)%s*$")
    local now = maze_now()
    local dir = DIRECTIONS[cmd]
    if RECALL[cmd] and maze_recall_guard and maze_recall_guard(cmd) then return true end
    if _mstep_sending and dir then
        -- mstep's own move: it knows the room and the exit it chose, so nothing
        -- sent around it needs watching.
        _pending = nil
        if _here and _here.exits[dir] ~= nil then
            _pending = { dir = dir, from = _here.rmid, at = now, own = true }
        end
        return
    end
    if not dir then
        local word = cmd:match("^%S*")
        if word == "" or (HARMLESS[word] and not cmd:find("[;\n]")) then return end
        poison(now)
        return
    end
    settle_loop(now)
    if _pending and now - _pending.at < PAIR_WINDOW then
        -- Something is still on its way: which arrival is this move's is a guess.
        poison(now, true)
        return
    end
    _pending = nil
    -- A move that cannot happen must not be paired with a later arrival.
    if current_character_state == "3" and _here and _here.maze
    and _here.exits[dir] ~= nil then
        _pending = { dir = dir, from = _here.rmid, at = now }
    end
end

-- The character's state changed: a fight or a stun can move you by itself.
function maze_on_state(state)
    if _pending and not _pending.poisoned and tostring(state) ~= "3" then
        _pending = { poisoned = true, at = maze_now() }   -- a fight or stun can move you by itself
    end
    if tostring(state) == "3" and maze_exit_waiting then maze_exit_waiting() end
end

-- A room the player marked as a maze start ('xset maze') is a maze room for
-- stepping and guiding, whether or not the mapper flags it as a maze.
local function marked_start(id)
    local m = mazeStartRooms
    if type(m) ~= "table" or not id then return false end
    return m[id] ~= nil or m[tostring(id)] ~= nil
end

local function snapshot(room)
    return {
        rmid = tonumber(room.rmid), arid = room.arid, name = room.name,
        maze = tostring(room.maze) == "1" or listed_member(room.arid, tonumber(room.rmid))
               or marked_start(tonumber(room.rmid)),
        exits = room.exits or {},
    }
end

-- Prosper's Superhero area: no order, but every link is known. 2010 (the
-- Imaginarium, in another area) is the landing and the only way out, and it
-- joins the maze at its start, 28257.
ORDERED.prosper = {
    start   = 28257,
    outside = { [2010] = true },
    names = {
        [2010] = "The Imaginarium", [28267] = "In Moriarty's Room", [28261] = "A Storage Room",
        [28258] = "A Dressing Room", [28255] = "Behind the Stage", [28256] = "Entering the Theater",
        [28266] = "At 'The Bridge'?", [28252] = "On a Tribune", [28253] = "Standing in Line",
        [28265] = "In Brawn's Room", [28257] = "The Play is the Thing",
        [28254] = "Intruding upon 'Act I, Scene II'", [28264] = "In Stalwart's Room",
        [28260] = "On 'The Bridge'", [28263] = "A Dark Room", [28259] = "Behind the Stage",
        [28262] = "Behind the Stage",
    },
    links = {
        [2010] = {28257}, [28267] = {28261}, [28261] = {28267, 28258}, [28258] = {28261, 28255},
        [28255] = {28258, 28256}, [28256] = {28255, 28253, 28257}, [28266] = {28252},
        [28253] = {28256, 28252, 28254}, [28252] = {28266, 28253},
        [28257] = {28256, 28254, 28260, 2010}, [28254] = {28257, 28253, 28265}, [28265] = {28254},
        [28260] = {28257, 28263, 28259}, [28263] = {28260, 28264}, [28264] = {28263},
        [28259] = {28260, 28262}, [28262] = {28259},
    },
}

-- Is this room one of a listed maze (not its outside landing)?
function listed_member(area, id)
    local c = ORDERED[area]
    if c and c.rooms and id then return id >= c.first and id < c.first + #c.rooms end
    return c ~= nil and c.links ~= nil and c.links[id] ~= nil and not c.outside[id]
end

-- ─── WHO LIVES WHERE (mazes of named rooms) ──────────────────────────────────
-- Partroxis lists its rooms in order, each with the mob that lives there, so a
-- campaign mob's room is known without ever having seen it.

local function mob_key(s)
    s = tostring(s or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    return s
end

local function bare_key(s)
    return (mob_key(s):gsub("^the ", ""):gsub("^an? ", ""))
end

-- The rooms of a named-room maze in walking order:
-- { order, room, name, mob }, or nil for any other area.
function maze_chain_rows(area)
    local c = ORDERED[area]
    if not (c and c.rooms) then return nil end
    local out = {}
    for i, row in ipairs(c.rooms) do
        out[i] = { order = i, room = c.first + i - 1, name = row[1], mob = row[2] }
    end
    return out
end

-- The room a mob lives in, and its place in the walking order; nil when the
-- area is not a listed maze or the mob is not in it.  The mob's full name is
-- tried first ("the insane cheryb" and "insane cheryb" are two mobs), then the
-- name without its article when that is not ambiguous.
function maze_mob_room(area, mob)
    local c = ORDERED[area]
    if not (c and c.rooms) or tostring(mob or "") == "" then return nil end
    local full, bare = mob_key(mob), bare_key(mob)
    local found, count
    for i, row in ipairs(c.rooms) do
        if mob_key(row[2]) == full then return c.first + i - 1, i end
    end
    count = 0
    for i, row in ipairs(c.rooms) do
        if bare_key(row[2]) == bare then found, count = i, count + 1 end
    end
    if count == 1 then return c.first + found - 1, found end
    return nil
end

-- ─── THE MAP THE GUIDE WORKS FROM ────────────────────────────────────────────

-- The target's area: the mapper's exits plus the learned connections.
-- graph.next[from][to] = direction | true (learned);  graph.maze[uid] = true.
local function load_graph(area)
    local graph = { next = {}, prev = {}, maze = {}, name = {}, learned = {}, custom = {} }
    local function add(from, to, how)
        graph.next[from] = graph.next[from] or {}
        graph.prev[to]   = graph.prev[to] or {}
        if graph.next[from][to] == nil or how ~= true then graph.next[from][to] = how end
        graph.prev[to][from] = true
    end
    if not mapper_db_file then return graph end
    local level = tonumber(gmcp("char.status.level")) or 201
    local mapdb = sqlite3.open(mapper_db_file)
    local ok, err = pcall(function()
        for r in mapdb:nrows("SELECT uid, name, info FROM rooms WHERE area = " .. fixsql(area)) do
            local id = tonumber(r.uid)
            if id then
                graph.name[id] = r.name
                if tostring(r.info or ""):find("maze", 1, true) then graph.maze[id] = true end
            end
        end
        for r in mapdb:nrows(
            "SELECT e.fromuid AS f, e.touid AS t, e.dir AS dir, e.level AS lvl FROM exits e " ..
            "JOIN rooms r ON r.uid = e.fromuid WHERE r.area = " .. fixsql(area)
        ) do
            local from, to = tonumber(r.f), tonumber(r.t)
            if from and to and to > 0 and (tonumber(r.lvl) or 0) <= level then
                add(from, to, r.dir)
                if not DIRECTIONS[r.dir] then      -- a custom exit: 'camp', 'enter hole'
                    graph.custom[from] = graph.custom[from] or {}
                    graph.custom[from][to] = r.dir
                end
            end
        end
    end)
    mapdb:close()
    if not ok then DebugNote("SnD: maze map failed: " .. tostring(err)) end
    for from, dests in pairs(area_links(area)) do
        graph.maze[from] = true
        for to in pairs(dests) do
            graph.learned[from .. ">" .. to] = true
            add(from, to, true)
        end
    end
    for id in pairs(mazeStartRooms or {}) do
        if graph.name[tonumber(id)] then graph.maze[tonumber(id)] = true end
    end
    local chain = ORDERED[area]
    if chain and chain.links then
        -- Every link is known from the start; the directions are learned as usual.
        for from, tos in pairs(chain.links) do
            for _, to in ipairs(tos) do
                if not chain.outside[from] then graph.maze[from] = true end
                if not chain.outside[to] then graph.maze[to] = true end
                add(from, to, true)
                graph.learned[from .. ">" .. to] = true
            end
        end
        for id, nm in pairs(chain.names) do graph.name[id] = graph.name[id] or nm end
    elseif chain then
        -- The order is known from the start: each room leads on to the next.
        for i = 1, #chain.rooms - 1 do
            local from, to = chain.first + i - 1, chain.first + i
            graph.maze[to] = true
            if i > 1 then graph.maze[from] = true end
            add(from, to, true)
            graph.learned[from .. ">" .. to] = true
            local command = chain.custom[from]
            if command then
                graph.custom[from] = graph.custom[from] or {}
                graph.custom[from][to] = command
                graph.next[from][to] = command
            end
        end
    end
    return graph
end

-- Rooms from 'from' to the first one 'wanted' accepts, or nil.
local function walk_to(next_of, from, wanted)
    local came, queue, i = { [from] = false }, { from }, 1
    while queue[i] do
        local at = queue[i]
        if at ~= from and wanted(at) then
            local path = { at }
            while came[path[1]] do table.insert(path, 1, came[path[1]]) end
            return path
        end
        local order = {}
        for to in pairs(next_of(at)) do order[#order + 1] = to end
        table.sort(order)
        for _, to in ipairs(order) do
            if came[to] == nil then came[to] = at; queue[#queue + 1] = to end
        end
        i = i + 1
    end
end

local function mapper_reaches(from, to)
    if from == to then return true end
    local d = pathing_distances(from, { to })
    return d[tostring(to)] ~= nil
end

-- Where to enter the maze for 'target': rooms from which a route to it uses
-- learned connections, nearest the target first; the first one you can get to.
local function find_entrance(graph, here, target)
    local used, queue, i = { [target] = false }, { target }, 1
    local candidates = {}
    while queue[i] do
        local at = queue[i]
        if used[at] and graph.maze[at] then candidates[#candidates + 1] = at end
        local order = {}
        for from in pairs(graph.prev[at] or {}) do order[#order + 1] = from end
        table.sort(order)
        for _, from in ipairs(order) do
            if used[from] == nil then
                used[from] = used[at] or graph.learned[from .. ">" .. at] == true
                queue[#queue + 1] = from
            end
        end
        i = i + 1
    end
    if used[here] and graph.maze[here] then return here end     -- already inside
    if #candidates == 0 then return nil end
    local reach = pathing_distances(here, candidates)
    for _, room in ipairs(candidates) do
        if reach[tostring(room)] then return room end
    end
end

-- ─── GUIDANCE ────────────────────────────────────────────────────────────────

local function untried(area, room)
    local known, out = dirs_of(area, room.rmid), {}
    for _, d in ipairs(DIR_ORDER) do
        if room.exits[d] ~= nil and not known[d] then out[#out + 1] = d end
    end
    return out
end

local advice

-- In a maze of named rooms: of the exits not yet tried, those whose room name
-- (as the 'exits' listing showed it) is the next room's go first.
local function chain_narrow(area, room, to, left, graph)
    local chain, names = ORDERED[area], _exitnames[room.rmid]
    if not names or #left < 2 then return left end
    graph = graph or (_trip and _trip.graph)
    local want
    if not chain then
        want = graph and graph.name[to] and graph.name[to]:lower()
    elseif chain.names then
        want = chain.names[to] and chain.names[to]:lower()
    else
        local idx = to - chain.first + 1
        want = chain.rooms[idx] and chain.rooms[idx][1]:lower()
    end
    if not want then return left end
    -- The room's name first; then an exit behind a shut door (it could be
    -- anything); then those known to lead elsewhere.
    local first, hidden, rest = {}, {}, {}
    for _, d in ipairs(left) do
        if names[d] == want then first[#first + 1] = d
        elseif names[d] == "" then hidden[#hidden + 1] = d
        else rest[#rest + 1] = d end
    end
    if #first == 0 and #hidden == 0 then return left end
    for _, d in ipairs(hidden) do first[#first + 1] = d end
    for _, d in ipairs(rest) do first[#first + 1] = d end
    return first
end

-- The next room on the way, and the directions that may lead there:
-- one if it is known, otherwise all not ruled out.
function advice(room)
    local path = walk_to(function(at) return _trip.graph.next[at] or {} end,
                         room.rmid, function(at) return at == _trip.target end)
    if not path then return nil end
    local to = path[2]
    -- Custom exits first: they are fixed, where a maze's directions move. One
    -- is taken when it continues a way that is no longer than the shortest.
    local custom, best = _trip.graph.custom[room.rmid] or {}, #path
    if _trip.nocustom and _trip.nocustom[room.rmid] then custom = {} end
    local via, command
    for dest, cmd in pairs(custom) do
        local rest = dest == _trip.target and { dest } or
            walk_to(function(at) return _trip.graph.next[at] or {} end,
                    dest, function(at) return at == _trip.target end)
        local n = rest and #rest + 1
        if n and (n < best or (n == best and (not via or dest < via))) then
            via, command, best = dest, cmd, n
        end
    end
    if via then return via, { command }, true end
    for _, d in ipairs(DIR_ORDER) do
        if room.exits[d] ~= nil and dirs_of(_trip.area, room.rmid)[d] == to then
            return to, { d }, true
        end
    end
    local how = _trip.graph.next[room.rmid][to]
    if how ~= true and DIRECTIONS[how] then return to, { how }, true end
    local left = untried(_trip.area, room)
    if #left == 0 and how == true then
        -- Every exit has been walked and none leads there: that stored
        -- connection is wrong. Drop it (walking it again would save it again).
        _trip.graph.next[room.rmid][to] = nil
        forget_link(room.rmid, to, _trip.area)
        return advice(room)
    end
    if #left == 0 then
        -- Every exit goes elsewhere, so what is remembered here is out of date.
        if _dirs[_trip.area] then _dirs[_trip.area][room.rmid] = nil end
        left = untried(_trip.area, room)
    end
    return to, chain_narrow(_trip.area, room, to, left), false
end

local function step_link()
    if type(Hyperlink) == "function" then
        Hyperlink("mstep", "  [mstep]", "Move one room", "#00B4E0", "", false, true)
        print("")
    end
end

-- Says how to get on from the room you are in.
function maze_guide_now()
    if not _trip or not _here then return end
    local to, dirs, sure = advice(_here)
    if not to then
        InfoNote("SnD: maze: no learned way from here to the target. 'mstep' tries an exit ",
                 "not yet tried, and S&D learns as you go; 'mstop' ends this.")
    else
        local name = tostring(_trip.graph.name[to] or "?")
        if sure then
            InfoNote("SnD: maze: go ", dirs[1], " -> ", name, " (", to, ")")
            -- A custom exit does not move with a repop, so S&D takes it for
            -- you: once per room per walk, in case it throws you back.
            if (_trip.graph.custom[_here.rmid] or {})[to] == dirs[1] then
                if dirs[1]:find("wait(", 1, true) then
                    InfoNote("SnD: maze: that exit has a wait in it, which only the mapper can run: ",
                             "'mapper goto ", to, "'.")
                else
                    offer_exit()
                end
            end
        else
            InfoNote("SnD: maze: next is ", name, " (", to, "). Direction not known yet; try: ",
                     table.concat(dirs, " "))
        end
    end
    step_link()
end

-- ─── EXIT NAMES (mazes of named rooms) ───────────────────────────────────────

-- Do the exit names help here? In a listed maze always; in any other maze when
-- its rooms have names that differ, so that a name tells one room from another.
local function chain_trip()
    local area, g
    if _trip then area, g = _trip.area, _trip.graph
    elseif _auto and _auto.mode and _auto.graph and _here then area, g = _here.arid, _auto.graph
    elseif _here and ORDERED[_here.arid] then return true end     -- a listed maze: its exit names always help
    if not area then return false end
    if ORDERED[area] ~= nil then return true end
    if g.named == nil then
        local first
        g.named = false
        for id in pairs(g.maze) do
            local n = g.name[id] and g.name[id]:lower()
            if n then
                if first and n ~= first then g.named = true break end
                first = first or n
            end
        end
    end
    return g.named
end

local function finish_exits(id)
    local x = _xcap
    if not x or (id and x.id ~= id) then return end
    _xcap = nil
    EnableTriggerGroup("snd_maze_exit_head", false)
    EnableTriggerGroup("snd_maze_exit_line", false)
    -- Custom exits are listed after the others: their two lines are still let
    -- through quietly until the timer below ends the listing for good.
    _xlast = { id = x.id, custom = {} }
    _exitnames[x.rmid] = x.names or {}
    if _trip and _here and _here.rmid == x.rmid then
        if not _auto then
            maze_guide_now()
        elseif not _trip.took[x.rmid] and custom_step() then
            offer_exit()             -- the guide's note is skipped in a run, but the exit is still taken
        end
    end
end

function maze_exits_timeout(id)
    finish_exits(id)
    if not _xcap and (not _xlast or _xlast.id == id) then
        EnableTriggerGroup("snd_maze_exit_cust", false)
        _xlast = nil
    end
end

-- The room's exit names are known (or have been asked for and are awaited).
-- True when they are known, or the listing never came.
local function exit_names_ready(room)
    if not chain_trip() or _exitnames[room.rmid] then return true end
    if _trip and not ORDERED[_trip.area] then
        -- A maze not listed: the names only matter when the way is not already
        -- known (a direction learned this repop, or a custom exit).
        local to, _, sure = advice(room)
        if not to or sure then return true end
    end
    if _xcap and _xcap.rmid ~= room.rmid then finish_exits() end
    if _xcap then return false end
    local n = 0
    for _ in pairs(room.exits or {}) do n = n + 1 end
    if n == 0 then _exitnames[room.rmid] = {} return true end
    _auto_id = _auto_id + 1
    _xcap, _xlast = { rmid = room.rmid, at = maze_now(), id = _auto_id, n = n, got = 0 }, nil
    EnableTriggerGroup("snd_maze_exit_head", true)
    EnableTriggerGroup("snd_maze_exit_cust", true)
    SendNoEcho("exits")
    DoAfterSpecial(2, string.format("maze_exits_timeout(%d)", _xcap.id), sendto.script)
    return false
end

-- Said at each room of a named-room maze: the advice once the exits are known.
local function guide_here()
    if chain_trip() and _here and not _exitnames[_here.rmid] and not exit_names_ready(_here) then
        return                            -- the advice is given when the listing is in
    end
    maze_guide_now()
end

-- Triggers on the 'exits' listing: its header, then one line per exit.
function maze_exits_head()
    if not _xcap then
        EnableTriggerGroup("snd_maze_exit_head", false)
        EnableTriggerGroup("snd_maze_exit_line", false)
        return
    end
    EnableTriggerGroup("snd_maze_exit_head", false)
    EnableTriggerGroup("snd_maze_exit_line", true)
    _xcap.names = {}
end

-- '(North) : The door is closed.' or ' South : The Castle Gates'. A shut door
-- hides the room: its name is "" (not known). Then, for a custom exit, 'Custom :
-- <room>' and, below it, 'Name:  <command>'.
function maze_exits_line(name, line, wildcards)
    local function trim(v) return (tostring(v or ""):match("^%s*(.-)%s*$")) end
    if wildcards.cmd or wildcards.custom then
        local c = _xlast or _xcap
        if not c then EnableTriggerGroup("snd_maze_exit_cust", false) return end
        c.custom = c.custom or {}
        if wildcards.custom then c.pending = trim(wildcards.custom):lower()
        elseif c.pending then c.custom[trim(wildcards.cmd):lower()] = c.pending; c.pending = nil end
        return
    end
    local x = _xcap
    if not x or not x.names then
        EnableTriggerGroup("snd_maze_exit_line", false)
        return
    end
    local dir = DIRECTIONS[trim(wildcards.dir):lower()]
    if dir then
        local nm = trim(wildcards.name):lower()
        x.names[dir] = nm:find("the door is closed", 1, true) and "" or nm
    end
    x.got = x.got + 1
    if x.got >= x.n then finish_exits(x.id) end
end

-- The custom exit that is the next step from here, and where it leads.
function custom_step()
    if not _trip or not _here then return nil end
    local to, dirs = advice(_here)
    local command = to and (_trip.graph.custom[_here.rmid] or {})[to]
    if command and command == dirs[1] then return command, to end
end

-- A mapper custom exit separates commands with ';'.
local function send_exit(command)
    _mstep_sending = true
    local ok, err = pcall(function()
        for part in command:gmatch("[^;]+") do Execute(part) end
    end)
    _mstep_sending = false
    _pending = nil                  -- not a plain direction: nothing to learn
    if not ok then error(err, 0) end
end

function offer_exit()
    DoAfterSpecial(0.3, string.format("maze_take_exit(%d, %d)", _here.rmid, _generation),
                   sendto.script)
end

-- Sends the custom exit the guide named, if nothing has changed since.
function maze_take_exit(rmid, generation)
    if generation ~= _generation or not _trip or not _here or _here.rmid ~= rmid
    or current_character_state ~= "3" or _trip.took[rmid] then return end
    -- Already on its way (an mstep, or the last walk's): do not send it again.
    if _stepped and _stepped.waiting and _stepped.from == rmid
    and maze_now() - _stepped.at < PAIR_WINDOW then return end
    local command = custom_step()
    if not command or command:find("wait(", 1, true) then return end
    _trip.took[rmid] = true
    _stepped = { from = rmid, dir = command, at = maze_now(), waiting = true }
    send_exit(command)
end

function maze_exit_waiting()
    if _trip and _here and _trip.entered and not _trip.took[_here.rmid] then
        local command = custom_step()
        if command and not command:find("wait(", 1, true) then offer_exit() end
    end
end

local function drop_capture(why)
    if not _acap then return end
    InfoNote("SnD: alink: '", _acap.command, "' was not linked: ", why, ".")
    _acap = nil
end

local function end_trip()
    _trip, _atrip, _generation = nil, nil, _generation + 1
end

-- Disconnected, another character, or the target given up: nothing carries on.
function maze_reset()
    end_trip()
    _auto = nil
    _pending, _stepped = nil, nil
    _acap, _alast, _xcap, _xlast, _exitnames = nil, nil, nil, nil, {}
    EnableTriggerGroup("snd_maze_exit_head", false)
    EnableTriggerGroup("snd_maze_exit_line", false)
    EnableTriggerGroup("snd_maze_exit_cust", false)
end

function maze_stop(quiet)
    if _xcap or _xlast then
        _xcap, _xlast = nil, nil
        EnableTriggerGroup("snd_maze_exit_head", false)
        EnableTriggerGroup("snd_maze_exit_line", false)
        EnableTriggerGroup("snd_maze_exit_cust", false)
    end
    if _held then
        if not quiet then InfoNote("SnD: '", _held, "' was not sent.") end
        _held = nil
    end
    if _auto then _auto = nil; if not quiet then InfoNote("SnD: mstep auto: stopped.") end end
    if _trip and not quiet then InfoNote("SnD: maze guidance stopped.") end
    if _atrip and not quiet then InfoNote("SnD: alink: stopped; the walk is given up.") end
    end_trip()
end

-- Alias handler: 'mstop' (an alias passes arguments maze_stop does not take).
function maze_stop_alias()
    if _acap then InfoNote("SnD: alink: no longer waiting to link '", _acap.command, "'.") end
    _acap = nil
    if not _trip and not _atrip then InfoNote("SnD: no maze guidance is running.") end
    maze_stop()
end

function maze_trip_active()
    return _trip ~= nil or _atrip ~= nil
end

-- Out of the maze: hand the rest of the way back to the mapper. Not if
-- anything has stopped or replaced the guidance during the pause.
function maze_continue(target, generation)
    if generation == _generation and type(do_mapper_goto) == "function" then do_mapper_goto(tostring(target)) end
end

-- The maze part of a walk is over; a link it was leading to carries on.
local function end_maze()
    _trip, _generation = nil, _generation + 1
end

-- A step led out of a maze room to somewhere that is not on the way. Back in
-- by the exit the room's own exit list (GMCP) shows to the maze room, once.
function maze_go_back(rmid, generation, dir)
    if generation ~= _generation or not _trip or not _here or _here.rmid ~= rmid then return end
    _trip.backing = nil
    if current_character_state ~= "3" then return end
    send_exit(dir)
end

local function back_into_maze(room, was)
    local prev = was and was.rmid
    if not prev or prev == room.rmid or not (was.maze or _trip.graph.maze[prev]) then return false end
    _trip.back = _trip.back or {}
    if _trip.back[room.rmid] then return false end
    local dirs = {}
    for dir, dest in pairs(room.exits or {}) do
        if tonumber(dest) == prev then dirs[#dirs + 1] = dir end
    end
    if #dirs == 0 then return false end
    table.sort(dirs)
    _trip.back[room.rmid] = true
    _trip.backing = true
    DebugNote("SnD: maze: ", label(room.rmid), " is not on the way. Back ", dirs[1], " to ", label(prev), ".")
    DoAfterSpecial(0.4, string.format("maze_go_back(%d, %d, %s)", room.rmid, _generation, string.format("%q", dirs[1])),
                   sendto.script)
    return true
end

-- Out of the maze (or a room the walk does not lead through): straight on by
-- the mapper when it has a path, else back in where it came from.
local function follow_trip(room, moved, was)
    if not _trip.entered and maze_now() - _trip.started > ENTRY_LIMIT then
        end_trip()                       -- the run to the maze was given up
        return
    end
    if room.rmid == _trip.target then
        end_maze()                       -- arrival itself is noticed elsewhere
        return
    end
    local function through()
        local target = _trip.target
        InfoNote("SnD: maze: you are through. Carrying on to room ", target, ".")
        end_maze()
        DoAfterSpecial(0.5, string.format("maze_continue(%d, %d)", target, _generation),
                       sendto.script)
    end
    if room.arid ~= _trip.area then
        if _trip.entered then
            if mapper_reaches(room.rmid, _trip.target) then return through() end
            if moved and back_into_maze(room, was) then return end
            InfoNote("SnD: maze: you have left ", _trip.area, " -- guidance stopped.")
            end_trip()
        end
        return
    end
    if room.maze then
        _trip.entered, _trip.backing = true, nil
        if moved then guide_here() end
        auto_begin()
        return
    end
    if not _trip.entered then return end          -- still on the way in
    if mapper_reaches(room.rmid, _trip.target) then
        through()
    elseif advice(room) then
        if moved then guide_here() end
    elseif moved and back_into_maze(room, was) then
        return
    else
        InfoNote("SnD: maze: this room does not lead on to the target -- guidance stopped. ",
                 "'xcp' or 'go' starts again.")
        end_trip()
    end
end

local function room_area(uid)
    local area
    if not mapper_db_file then return nil end
    local mapdb = sqlite3.open(mapper_db_file)
    pcall(function()
        for r in mapdb:nrows("SELECT area FROM rooms WHERE uid = " .. fixsql(tostring(uid))) do
            area = r.area
        end
    end)
    mapdb:close()
    return area
end

-- Is there a learned way through a maze from 'from' to 'to'?
local function maze_reaches(from, to)
    if not guide_on() then return false end
    local area = room_area(to)
    if not area then return false end
    local graph = load_graph(area)
    if next(graph.maze) == nil then return false end
    local entrance = find_entrance(graph, from, to)
    return entrance ~= nil, entrance, graph, area
end

-- Run to the maze (or start at once) and guide the walk to 'target'.
local function start_maze(target, area, graph, here, entrance)
    _trip = { target = target, area = area, graph = graph, entered = false,
              started = maze_now(), took = {} }
    if entrance == here then
        _trip.entered = true
        InfoNote("SnD: maze: the way to room ", target, " is through this maze.")
        guide_here()
        auto_begin()
    else
        InfoNote("SnD: maze: the mapper has no path to room ", target, ", but there is a way ",
                 "through a maze. Running to ", tostring(graph.name[entrance] or "it"),
                 " (", entrance, "); guidance starts there.")
        do_mapper_goto(tostring(entrance))
    end
end

-- ─── ACTION LINKS ('xset alink') ─────────────────────────────────────────────
-- A one-way way between two rooms that needs something done by hand (a kill, a
-- lever) which a custom exit cannot hold or time. Recorded by doing it once;
-- afterwards S&D walks to the first room, says what to do, and carries on from
-- the second. It never performs the action for you again.

local ALINK_SQL = "CREATE TABLE IF NOT EXISTS action_links (" ..
    "fromuid INTEGER NOT NULL, touid INTEGER NOT NULL, command TEXT NOT NULL, " ..
    "PRIMARY KEY (fromuid, touid))"

local function with_alinks(what, fn)
    local db = db_open()
    local ok, err = pcall(function()
        dbcheck(db, db:exec(ALINK_SQL), "action_links: create")
        fn(db)
    end)
    db_close(db)
    if not ok then ErrorNote("SnD: alink " .. what .. " failed: " .. tostring(err)) end
    return ok
end

local function all_alinks()
    local out = {}
    with_alinks("read", function(db)
        for r in db:nrows("SELECT fromuid, touid, command FROM action_links ORDER BY fromuid, touid") do
            out[#out + 1] = { from = tonumber(r.fromuid), to = tonumber(r.touid), command = r.command }
        end
    end)
    return out
end

-- Action links, and room links in both directions (no command: nothing to do
-- there but get across).
local function all_hops()
    local out = all_alinks()
    local db = db_open()
    pcall(function()                     -- the table may not exist yet
        for r in db:nrows("SELECT room1, room2 FROM room_links ORDER BY room1, room2") do
            local a, b = tonumber(r.room1), tonumber(r.room2)
            out[#out + 1] = { from = a, to = b }
            out[#out + 1] = { from = b, to = a }
        end
    end)
    db_close(db)
    return out
end

-- The first link to take from 'here' toward 'target', or nil. Works back from
-- the target, so the shortest chain of links wins, then the nearest.
local function plan_alink(here, target)
    local left = all_hops()
    if #left == 0 or type(pathing_distances) ~= "function" or mapper_reaches(here, target) then return nil end
    -- Already on a learned way to the target (just through a link, say): the
    -- maze guide carries on from here. Another link could only lead back round.
    if maze_reaches(here, target) then return nil end
    local goals = { target }
    while #goals > 0 do
        local found, rest = {}, {}
        for _, link in ipairs(left) do
            local leads = false
            for _, goal in ipairs(goals) do
                if mapper_reaches(link.to, goal) or maze_reaches(link.to, goal) then leads = true break end
            end
            local into = leads and found or rest
            into[#into + 1] = link
        end
        local best, best_d
        goals = {}
        for _, link in ipairs(found) do
            local d = link.from == here and 0 or pathing_distances(here, { link.from })[tostring(link.from)]
            if not d and maze_reaches(here, link.from) then d = 1e9 end
            if d and (not best_d or d < best_d) then best, best_d = link, d end
            goals[#goals + 1] = link.from
        end
        if best then return best end
        left = rest
    end
end

local function say_action()
    local link = _atrip.link
    _atrip.arrived, _atrip.since = true, maze_now()
    if not link.command then
        InfoNote("SnD: link: the mapper stops here. Make your way to room ", link.to,
                 " yourself; the walk carries on when you enter it. ('mstop' gives up.)")
        return
    end
    _alast = { from = link.from, to = link.to, at = maze_now() }
    InfoNote("SnD: alink: do this yourself: ", link.command, "  -- the walk carries on when you reach room ",
             link.to, ". ('mstop' gives up; 'xset alink delete' forgets this link.)")
end

local function alink_takeover(target)
    local here = tonumber(gmcp("room.info.num"))
    if not here or here == target then return false end
    local link = plan_alink(here, target)
    if not link then return false end
    -- A learned maze route beats being told to cross a room link yourself.
    if not link.command and maze_reaches(here, target) then return false end
    _atrip = { target = target, link = link, started = maze_now() }
    if link.from == here then
        say_action()
    else
        InfoNote("SnD: link: the way to room ", target, " goes through a link. Running to room ", link.from, ".")
        local through, entrance, graph, area = false, nil, nil, nil
        if not mapper_reaches(here, link.from) then
            through, entrance, graph, area = maze_reaches(here, link.from)
        end
        if through then start_maze(link.from, area, graph, here, entrance)
        else do_mapper_goto(tostring(link.from)) end
    end
    return true
end

-- On the far side: the next link, or the mapper.
function alink_continue(target, generation)
    if generation ~= _generation then return end
    if not maze_takeover(target) then do_mapper_goto(tostring(target)) end
end

-- For walks started without maze_takeover.
function alink_drop_capture()
    drop_capture("a new walk started first")
end

local function alink_on_room(uid)
    if _acap and maze_now() - _acap.at > ALINK_LIMIT then drop_capture("no new room followed it") end
    if _acap and uid ~= _acap.from then
        local cap = _acap
        _acap = nil
        if with_alinks("save", function(db)
            -- Recording the same action again replaces where it led before.
            dbcheck(db, db:exec(string.format("DELETE FROM action_links WHERE fromuid = %d AND command = %s",
                cap.from, fixsql(cap.command))), "action_links: replace")
            dbcheck(db, db:exec(string.format(
                "INSERT OR REPLACE INTO action_links (fromuid, touid, command) VALUES (%d, %d, %s)",
                cap.from, uid, fixsql(cap.command))), "action_links: add")
        end) then
            _alast = { from = cap.from, to = uid, at = maze_now() }
            InfoNote("SnD: alink: linked room ", cap.from, " -> ", uid, " by '", cap.command,
                     "'. If that was not the way through, type 'xset alink delete'.")
        end
    end

    local trip = _atrip
    if not trip then return end
    if not trip.arrived then
        if uid == trip.link.from then say_action()
        elseif uid == trip.target or (not _trip and maze_now() - trip.started > ENTRY_LIMIT) then end_trip() end
        return
    end
    if not trip.link.command and not _trip and maze_now() - trip.since > RLINK_LIMIT then
        InfoNote("SnD: link: gave up waiting for room ", trip.link.to, ". 'go' starts again.")
        end_trip()
        return
    end
    if uid == trip.link.from then return end
    -- A room link is crossed by hand, through whatever rooms lie between.
    if uid ~= trip.link.to and not trip.link.command then return end
    if uid ~= trip.link.to then
        InfoNote("SnD: alink: that led to room ", uid, ", not ", trip.link.to, " -- stopped. 'go' tries again.")
        end_trip()
        return
    end
    end_trip()
    if uid ~= trip.target then
        DoAfterSpecial(0.5, string.format("alink_continue(%d, %d)", trip.target, _generation), sendto.script)
    end
end

local function alink_delete()
    if _acap then
        InfoNote("SnD: alink: no longer waiting to link '", _acap.command, "'. Nothing was saved.")
        _acap = nil
        return
    end
    local here, doomed = tonumber(gmcp("room.info.num")), {}
    -- The one just recorded or used first: after it goes wrong you are no
    -- longer where it starts, and the room you are in may have a good link.
    if _alast and (here == _alast.to or maze_now() - _alast.at <= ALINK_LIMIT) then
        doomed[1] = _alast
    else
        for _, link in ipairs(all_alinks()) do
            if link.from == here then doomed[#doomed + 1] = link end
        end
    end
    if #doomed == 0 then
        InfoNote("SnD: alink: no link starts in this room.")
        return
    end
    end_trip()
    for _, link in ipairs(doomed) do
        if with_alinks("delete", function(db)
            dbcheck(db, db:exec(string.format("DELETE FROM action_links WHERE fromuid = %d AND touid = %d",
                link.from, link.to)), "action_links: delete")
        end) then
            InfoNote("SnD: alink: removed the link ", link.from, " -> ", link.to, ".")
        end
    end
    _alast = nil
end

-- Alias handler: 'xset alink [<command> | delete]'
function xset_alink(name, line, wildcards)
    local arg = Trim(wildcards.arg or "")
    local here = tonumber(gmcp("room.info.num"))
    if arg:lower() == "delete" then return alink_delete() end
    if arg == "" then
        local n = 0
        for _, link in ipairs(all_alinks()) do
            if link.from == here then
                n = n + 1
                InfoNote("SnD: alink: from here, '", link.command, "' leads to room ", link.to, ".")
            end
        end
        if n == 0 then InfoNote("SnD: alink: no link starts in this room.") end
        InfoNote("SnD: usage: xset alink <command>[;;<command>]  |  xset alink delete")
        return
    end
    if not here or here <= 0 then
        UsageNote("SnD: alink: this room has no room number, so it cannot be linked.")
        return
    end
    end_trip()
    _acap = { from = here, command = arg, at = maze_now() }
    InfoNote("SnD: alink: the next room you reach will be linked to this one.")
    send_exit(arg)
end

-- Every room.info from the game.
function maze_on_room(current, previous)
    local room = snapshot(current)
    if not room.rmid or room.rmid <= 0 then
        drop_capture("it led to a room with no room number")
        if _atrip and _atrip.arrived and _atrip.link.command then
            InfoNote("SnD: alink: that led to a room with no room number -- stopped.")
            end_trip()
        end
        _here, _pending = nil, nil
        return
    end
    alink_on_room(room.rmid)
    local was, now = _here, maze_now()
    if _stepped then _stepped.waiting = false end
    _here = room
    local moved = not was or was.rmid ~= room.rmid

    if room.name and room.name ~= "" then _names[room.rmid] = room.name end
    if room.maze then
        _seen[room.arid] = _seen[room.arid] or {}
        _seen[room.arid][room.rmid] = room.exits
        local n = 0
        for _ in pairs(room.exits) do n = n + 1 end
        record_exits(room.arid, room.rmid, n)
    end

    local p = _pending
    if p and p.poisoned then
        if now - p.at >= PAIR_WINDOW then _pending = nil
        elseif moved then p.mv = nil end    -- something arrived: nothing is known to be in flight
    elseif p and was and p.from == was.rmid and now - p.at <= PAIR_WINDOW then
        if moved then
            local expected = set_dir(was.arid, p.from, p.dir, room.rmid)
            if expected then say_repop(p.from, p.dir, expected, room.rmid) end
            local fresh = not (area_links(was.arid)[p.from] or {})[room.rmid]
            save_link(p.from, room.rmid, was.arid)
            -- Said for mstep's own moves and for anything new; the rest only in debug.
            local total, linked = exit_count(was.arid, p.from), link_count(was.arid, p.from)
            local progress = ""
            if total and linked >= total then
                progress = string.format(" All %d exit%s of %s are linked.", total, total == 1 and "" or "s", label(p.from))
            elseif total then
                progress = string.format(" %d of %d exits of %s linked.", linked, total, label(p.from))
            end
            local say = (p.own or fresh) and InfoNote or DebugNote
            say("SnD: maze: ", label(p.from), " -", p.dir, "-> ", label(room.rmid), ".", progress)
            -- The last exit of the last room: say so now, not at the next mstep.
            if room.maze then
                if maze_all_linked(room) then
                    if not _done[room.arid] then
                        _done[room.arid] = true
                        InfoNote(string.format(
                            "SnD: maze: every maze room reached from here has all exits linked (%d rooms known). " ..
                            "Nothing left to learn until the area repops.", count_maze_rooms(room.arid)))
                    end
                else
                    _done[room.arid] = nil
                end
            end
            if _trip and was.arid == _trip.area then
                _trip.graph.maze[p.from] = true
                _trip.graph.next[p.from] = _trip.graph.next[p.from] or {}
                if _trip.graph.next[p.from][room.rmid] == nil then
                    _trip.graph.next[p.from][room.rmid] = true
                end
            end
            _pending = nil
        else
            -- Perhaps a loop, perhaps the game re-sending the room ahead of
            -- the real arrival: wait and see.
            p.looped = now
        end
    elseif moved then
        _pending = nil
    end

    if _trip then follow_trip(room, moved, was) end
    if type(maze_popup_refresh) == "function" then pcall(maze_popup_refresh) end
end

-- ─── TAKING OVER A WALK ──────────────────────────────────────────────────────

-- The marked maze start ('xset maze') to run to instead of 'target', or nil.
--
-- A player marks the start so one command gets them to the maze. It is used
-- when the target is in that maze: it has the same name as the marked start
-- (maze rooms usually share one, and the mapper's exits there are stale), or
-- the mapper has no path to it. Not when you are already at the start or
-- inside the maze, and not for the start itself.
local function marked_start_for(graph, here, target, reaches)
    local marked = mazeStartRooms or {}
    if marked[target] then return nil end
    -- Already inside a maze: never send the player back out to its start.
    if graph.maze[here] and not marked[here] then return nil end
    local starts, named = {}, {}
    local name = graph.name[target]
    for id in pairs(marked) do
        local n = tonumber(id)
        if n and graph.name[n] then
            starts[#starts + 1] = n
            if name and graph.name[n] == name then named[#named + 1] = n end
        end
    end
    -- On a start, only a target named like some OTHER maze moves you.
    local pool = named
    if #named > 0 then
        if graph.name[here] == name then return nil end
    else
        if reaches or marked[here] then return nil end
        pool = starts
    end
    if #pool == 0 then return nil end
    table.sort(pool)
    local dist, best, best_d = pathing_distances(here, pool), nil, nil
    for _, id in ipairs(pool) do
        local d = dist[tostring(id)]
        if d and (not best_d or d < best_d) then best, best_d = id, d end
    end
    return best
end

-- Called for every walk S&D starts. True when it has taken the walk over (and
-- sent the character to the maze itself). no_start: walk to the room named,
-- never to a marked maze start (the far side of an 'xset rlink').
function maze_takeover(rmid, arid, no_start)
    local target = tonumber(rmid)
    end_trip()                      -- a new walk replaces any guidance
    drop_capture("a new walk started first")
    if target and alink_takeover(target) then return true end
    if not target or type(pathing_distances) ~= "function" then return false end
    local here = tonumber(gmcp("room.info.num"))
    if not here or here == target then return false end
    local area = room_area(target) or arid
    if not area then return false end

    local graph = load_graph(area)
    -- Only areas with a maze are worth the time of a path search.
    if next(graph.maze) == nil then return false end
    local reaches = mapper_reaches(here, target)

    -- Learned connections beat the marked start: they guide all the way.
    local guiding = guide_on() and not reaches
    local entrance = guiding and find_entrance(graph, here, target)
    if entrance then
        start_maze(target, area, graph, here, entrance)
        return true
    end

    local start = not no_start and marked_start_for(graph, here, target, reaches)
    if start then
        InfoNote("SnD: maze: room ", target, " is in a maze. Running to your marked start, ",
                 tostring(graph.name[start] or "it"), " (", start, ").")
        do_mapper_goto(tostring(start))
        return true
    end

    if guiding then
        InfoNote("SnD: no mapper path, and no learned way through the maze in ", area,
                 " yet. Get to the maze and 'mstep' through it; S&D learns each exit.")
    end
    return false
end

-- ─── STEPPING ────────────────────────────────────────────────────────────────

-- Still something to learn at a room: not every exit linked yet, and (when
-- it has been seen since the repop) an exit not yet tried.
local function wants(area, uid)
    if exits_linked(area, uid) then return false end
    local exits = _seen[area] and _seen[area][uid]
    if not exits then return true end
    local known = dirs_of(area, uid)
    for _, d in ipairs(DIR_ORDER) do
        if exits[d] ~= nil and not known[d] then return true end
    end
    return false
end

-- A room worth walking through: one we have learned something about.
local function is_maze_room(area, uid)
    return exit_count(area, uid) ~= nil or area_links(area)[uid] ~= nil or listed_member(area, uid)
end

-- Is uid a room inside a maze: flagged by the mapper, learned, or listed?
-- area and info are its mapper row, looked up when not given.
function maze_is_room(uid, area, info)
    uid = tonumber(uid)
    if not uid then return false end
    if not area and mapper_db_file then
        local mapdb = sqlite3.open(mapper_db_file)
        pcall(function()
            for r in mapdb:nrows("SELECT area, info FROM rooms WHERE uid = " .. fixsql(tostring(uid))) do
                area, info = r.area, r.info
            end
        end)
        mapdb:close()
    end
    if tostring(info or ""):find("maze", 1, true) then return true end
    return area ~= nil and is_maze_room(area, uid) and true or false
end

-- Toward the nearest maze room that still has something to learn, through the
-- connections learned (for good) and the directions known this repop.
local function path_toward_wanted(here)
    local area = here.arid
    return walk_to(function(at)
        local out = {}
        for _, to in pairs(dirs_of(area, at)) do
            if to ~= at and is_maze_room(area, to) then out[to] = true end
        end
        for to in pairs(area_links(area)[at] or {}) do
            if to ~= at and is_maze_room(area, to) then out[to] = true end
        end
        return out
    end, here.rmid, function(at) return wants(area, at) end)
end

function maze_all_linked(room)
    return not wants(room.arid, room.rmid) and path_toward_wanted(room) == nil
end

-- A custom exit that does not work (it is not there in this room, or the game
-- refused it): stop offering it here and go by the exit named for the next room.
function skip_custom(rmid, why)
    if not _trip then return end
    _trip.nocustom = _trip.nocustom or {}
    _trip.nocustom[rmid] = true
    InfoNote("SnD: maze: the exit S&D has listed for ", label(rmid), " is not usable (", why,
             "); trying the exits named for the next room instead.")
end

-- 'mstep' with no walk on, in a maze where the current target lives in a known
-- room: guide there rather than exploring every exit.  False when it does not
-- apply, so mstep explores as before.
local function adopt_target()
    if _trip or _auto or not _here then return false end
    local area = _here.arid
    local c = ORDERED[area]
    if not (c and c.rooms) or type(current_target) ~= "table" then return false end
    local mob = current_target.name
    local room = maze_mob_room(area, mob)
    local through = false
    if not room then
        -- No target in this maze: go through it, in its order, to the last room.
        room, through = c.first + #c.rooms - 1, true
    end
    if room == _here.rmid then return false end
    local graph = load_graph(area)
    if not walk_to(function(at) return graph.next[at] or {} end, _here.rmid,
                   function(at) return at == room end) then return false end
    _trip = { target = room, area = area, graph = graph, entered = true,
              started = maze_now(), took = {} }
    if through then
        InfoNote("SnD: mstep: no target lives in this maze, so S&D guides you through it, room by room, ",
                 "to its last room (", room, "). 'mstep explore' learns every exit instead.")
    else
        InfoNote("SnD: mstep: guiding you to ", tostring(mob), ", in ",
                 tostring(graph.name[room] or "its room"), " (", room, ").")
    end
    return true
end

-- One move: "sent" when it moved, "wait" when the last move has not landed yet,
-- nil when it could not (it says why).
local function step_once(quiet)
    if _trip and _trip.backing then return "wait" end      -- on its way back in
    if not _trip and _here and (_here.maze or marked_start(_here.rmid)) then adopt_target() end
    if not _here or not (_here.maze or (_trip and _trip.entered)) then
        InfoNote("SnD: mstep: you are not in a maze.")
        return
    end
    if current_character_state ~= "3" then
        InfoNote("SnD: mstep: you need to be standing and out of combat.")
        return
    end
    local now = maze_now()
    settle_loop(now)
    local p = _pending
    -- Only a move that may still be arriving holds mstep back: not a command
    -- typed in between, and never for longer than the pairing window.
    local in_flight = _stepped and _stepped.waiting and now - _stepped.at < PAIR_WINDOW
    if in_flight then
        (quiet and DebugNote or InfoNote)("SnD: mstep: waiting for the last move to arrive.")
        return "wait"
    end
    if p and p.looped then
        (quiet and DebugNote or InfoNote)("SnD: mstep: one moment -- checking where that exit led.")
        return "wait"
    end
    if next(_here.exits) == nil and not _trip then
        InfoNote("SnD: mstep: this room shows no exit to try.")
        return
    end
    if not exit_names_ready(_here) then
        if not quiet then InfoNote("SnD: mstep: reading the exits; type 'mstep' again in a moment.") end
        return "wait"
    end

    local area = _here.arid
    local dir, sure, choices
    if _trip and _trip.took[_here.rmid] and not (_trip.nocustom and _trip.nocustom[_here.rmid])
    and custom_step() and (not _stepped or (_stepped.from == _here.rmid and now - _stepped.at >= PAIR_WINDOW)) then
        skip_custom(_here.rmid, "it did not take you anywhere")
    end
    if _trip then
        local to, dirs, known = advice(_here)
        if to then dir, sure, choices = dirs[1], known, dirs end
    end
    if not dir and wants(area, _here.rmid) then
        choices = untried(area, _here)
        dir = choices[1]
    end
    if not dir then
        -- Nothing left to learn here: on to the nearest room that has.
        local path = path_toward_wanted(_here)
        if path then
            local to = path[#path]
            dir = maze_known_dir(_here.rmid, path[2])
            sure = dir ~= nil
            if not dir then
                choices = untried(area, _here)
                if #choices == 0 then          -- what is remembered here is out of date
                    if _dirs[area] then _dirs[area][_here.rmid] = nil end
                    choices = untried(area, _here)
                end
                dir = choices[1]
            end
            local total = exit_count(area, _here.rmid)
            InfoNote("SnD: mstep: ", label(_here.rmid),
                exits_linked(area, _here.rmid)
                    and string.format(" has all %d exit%s linked", total, total == 1 and "" or "s")
                    or " has no exit left to try",
                "; heading for ", label(to), ", which still has exits to learn.")
        else
            InfoNote(string.format(
                "SnD: mstep: every maze room reached from here has all exits linked (%d rooms known). " ..
                "Nothing left to learn until the area repops.", count_maze_rooms(area)))
            return
        end
    end
    if not dir then
        InfoNote("SnD: mstep: this room shows no exit to try.")
        return
    end
    -- Still in the room after trying one (a very late loop, a shut door):
    -- move on to the next instead of repeating it.
    if not sure and _stepped and _stepped.from == _here.rmid then
        for i, d in ipairs(choices) do
            if d == _stepped.dir then dir = choices[i % #choices + 1] break end
        end
    end
    local custom = _trip and (custom_step())
    if custom == dir and dir:find("wait(", 1, true) then
        InfoNote("SnD: mstep: that exit has a wait in it; use the mapper: 'mapper goto ",
                 select(2, custom_step()), "'.")
        return
    end
    _stepped = { from = _here.rmid, dir = dir, at = now, waiting = true }
    if custom == dir then send_exit(dir) return "sent" end
    _mstep_sending = true
    local ok, err = pcall(Execute, dir)
    _mstep_sending = false
    if not ok then error(err, 0) end
    return "sent"
end

-- ─── AUTOMATIC MSTEP ('xset mstep auto') ─────────────────────────────────────
-- Off by default and only on after the player has read and accepted the notice.
-- With it on, typing 'mstep' once keeps stepping until the maze is solved or
-- something stops it. It never starts by itself.

local AUTO_DELAY = 0.6     -- seconds between moves
local AUTO_WAITS = 10      -- ticks to wait for a move that never lands
local AUTO_MAX   = 300     -- moves in one run
local AUTO_RUNNING = 40    -- ticks to wait for a mapper run to end

local function auto_on()
    return snd_get_setting("mstep_auto", "off") == "on"
end

local function auto_stop(why)
    if not _auto then return end
    _auto = nil
    if _held then
        InfoNote("SnD: '", _held, "' was not sent: you are still in the maze.")
        _held = nil
    end
    if why then InfoNote("SnD: mstep auto: stopped -- ", why, ".") end
end

-- ─── 'mstep exit' AND 'mstep explore' (no target) ────────────────────────────
-- Without a target room to run to, a run can still be told what it is for.
--   exit:    walk the maze until a room that is not part of it (and does not
--            just lead back to the marked start), or a custom exit out of it.
--   explore: learn every connection in the maze, going back in whenever a step
--            leaves it; then say so and carry on as 'exit'.

local function is_start(id)
    local m = mazeStartRooms or {}
    if m[id] ~= nil or m[tostring(id)] ~= nil then return true end
    for _, c in pairs(ORDERED) do if c.start == id then return true end end
    return false
end

-- Does a room outside the maze simply lead back to the marked start?
local function leads_back(room)
    if is_start(room.rmid) then return true end
    for _, dest in pairs(room.exits or {}) do
        if is_start(tonumber(dest)) then return true end
    end
    return false
end

-- Is this room part of the maze for the free-roam modes?
-- The landing of a listed maze (outside it, and the way out of it).
local function is_landing(id)
    for _, c in pairs(ORDERED) do
        if c.outside and c.outside[id] then return true end
    end
    return false
end

local function in_maze_now(a)
    return _here and (_here.maze or is_maze_room(_here.arid, _here.rmid))
end

local function send_dir(dir, own)
    _stepped = { from = _here.rmid, dir = dir, at = maze_now(), waiting = true }
    if own == "custom" then send_exit(dir) return end
    _mstep_sending = true
    local ok, err = pcall(Execute, dir)
    _mstep_sending = false
    if not ok then error(err, 0) end
end

-- The first hop of the shortest route, through what has been learned, from here
-- to the first room 'wanted' accepts. Returns dir, kind or nil.
local function route(a, wanted)
    local area, here = _here.arid, _here.rmid
    local chain = ORDERED[area]
    local path = walk_to(function(at)
        if at ~= here and not is_maze_room(area, at) then return {} end
        local out = {}
        if chain and chain.links then          -- every link of a listed maze is known
            for to in pairs(a.graph.next[at] or {}) do if to ~= at then out[to] = true end end
        end
        for _, to in pairs(dirs_of(area, at)) do if to ~= at then out[to] = true end end
        for to in pairs(area_links(area)[at] or {}) do if to ~= at then out[to] = true end end
        for to in pairs(a.graph.custom[at] or {}) do if to ~= at then out[to] = true end end
        return out
    end, here, wanted)
    if not path then return nil end
    local dir = maze_known_dir(here, path[2])
    if dir then return dir, "dir" end
    local cmd = (a.graph.custom[here] or {})[path[2]]
    if cmd and not cmd:find("wait(", 1, true) then return cmd, "custom" end
    if cmd then return nil end
    -- The connection is known but not the direction (the exits move at every
    -- repop): the exits not yet tried, those named for that room first.
    local left = untried(area, _here)
    if #left == 0 then
        if _dirs[area] then _dirs[area][here] = nil end
        left = untried(area, _here)
    end
    if #left == 0 then return nil end
    if not exit_names_ready(_here) then return nil, "wait" end
    left = chain_narrow(area, _here, path[2], left, a.graph)
    if _stepped and _stepped.from == here then      -- still here after trying one: the next
        for i, d in ipairs(left) do
            if d == _stepped.dir then return left[i % #left + 1], "dir" end
        end
    end
    return left[1], "dir"
end

-- A way out of the maze through what has been learned: the first hop of the
-- shortest path to a room that is not in it. Returns dir, kind or nil.
local function way_out(a)
    local area, here = _here.arid, _here.rmid
    local custom = a.graph.custom[here]
    if custom then
        local best
        for to, cmd in pairs(custom) do
            if not a.graph.maze[to] and not is_maze_room(area, to) and not is_start(to)
            and not cmd:find("wait(", 1, true) and (not best or to < best) then best = to end
        end
        if best then return custom[best], "custom" end
    end
    return route(a, function(at)
        if is_maze_room(area, at) or is_start(at) then return false end
        if is_landing(at) then return true end
        for to in pairs(a.graph.next[at] or {}) do          -- a room that only leads back to the start
            if is_start(to) then return false end
        end
        return true
    end)
end

-- One tick of a free-roam run; reschedules itself like the guided ones.
local function free_tick(id)
    local a = _auto
    local function again(delay) DoAfterSpecial(delay, string.format("maze_auto_tick(%d)", id), sendto.script) end
    local function wait()
        a.waits = a.waits + 1
        if a.waits > AUTO_WAITS then return auto_stop("no move landed") end
        again(0.3)
    end
    local now = maze_now()
    if _stepped and _stepped.waiting and now - _stepped.at < PAIR_WINDOW then return wait() end
    if not _here then return auto_stop("no room information") end
    if _stepped then settle_loop(now) end

    if not in_maze_now(a) then
        -- Out of the maze.
        if a.mode == "exit" and (is_landing(_here.rmid) or not leads_back(_here)) then
            InfoNote("SnD: mstep exit: you are out of the maze, at ", label(_here.rmid), ".")
            if release_held then release_held() end
            return auto_stop()
        end
        local last = a.last
        local dirs = {}
        for dir, dest in pairs(_here.exits or {}) do
            if last and tonumber(dest) == last then dirs[#dirs + 1] = dir end
        end
        table.sort(dirs)
        a.out = (a.out or 0) + 1
        if not last or #dirs == 0 or a.out > 20 then
            return auto_stop(a.mode == "exit"
                and "this room only leads back toward the start and no way back in was found"
                or "a step left the maze and there is no way back in from here")
        end
        a.waits, a.steps = 0, a.steps + 1
        DebugNote("SnD: mstep ", a.mode, ": ", label(_here.rmid), " is outside the maze. Back ", dirs[1], ".")
        send_dir(dirs[1], "custom")        -- a way back in teaches nothing: it is not a maze room
        return again(AUTO_DELAY)
    end

    a.last = _here.rmid
    if a.mode == "explore" and maze_all_linked(_here) then
        InfoNote(string.format("SnD: mstep explore: every room of the maze has been explored (%d rooms linked). ",
                 count_maze_rooms(_here.arid)), "Now finding the way out.")
        a.mode, a.explored = "exit", true
    end
    if a.mode == "exit" then
        local dir, kind = way_out(a)
        if kind == "wait" and a.explored then return wait() end     -- reading the exits
        if dir and (a.explored or kind == "custom") then
            a.waits, a.steps = 0, a.steps + 1
            send_dir(dir, kind)
            return again(AUTO_DELAY)
        end
        if a.explored and not dir then
            -- Every link is filled in and the only ways out lead back to the start.
            local listed = ORDERED[_here.arid]
            if listed and listed.hunt then
                InfoNote("SnD: mstep exit: no way out of this maze is found by walking. ", listed.hunt)
                return auto_stop()
            end
            if is_start(_here.rmid) then
                if a.noexit then InfoNote("SnD: mstep exit: back at the start of the maze.") end
                InfoNote("SnD: mstep exit: no other non-maze exit was found.")
                return auto_stop()
            end
            local back, how = route(a, function(at) return at ~= _here.rmid and is_start(at) end)
            if how == "wait" then return wait() end
            if not back then
                if a.noexit then return auto_stop("no way back to the start of the maze was found") end
                return auto_stop()      -- no start is known: nothing to return to
            end
            if not a.noexit then
                a.noexit = true
                InfoNote("SnD: mstep exit: no other non-maze exit located. Returning to the start of the maze.")
            end
            a.waits, a.steps = 0, a.steps + 1
            send_dir(back, how)
            return again(AUTO_DELAY)
        end
    end
    -- Learning the maze as it goes: the same step 'mstep' takes.
    local result = step_once(true)
    if result == "sent" then
        a.steps, a.waits = a.steps + 1, 0
    elseif result == "wait" then
        return wait()
    else
        if a.mode == "exit" and not a.explored then
            a.explored = true         -- nothing left to try: take a way out that is already known
            return again(0.3)
        end
        return auto_stop()
    end
    again(AUTO_DELAY)
end

function maze_auto_tick(id)
    if not _auto or _auto.id ~= id then return end
    if not auto_on() then return auto_stop("the setting was turned off") end
    if current_character_state == "12" then
        -- Still running (the mapper's walk to the maze has only just ended): wait.
        _auto.ran = (_auto.ran or 0) + 1
        if _auto.ran > AUTO_RUNNING then return auto_stop("you are still running") end
        DoAfterSpecial(0.3, string.format("maze_auto_tick(%d)", id), sendto.script)
        return
    end
    _auto.ran = nil
    if current_character_state ~= "3" then
        return auto_stop("you are not standing and out of combat")
    end
    if _auto.steps >= AUTO_MAX then
        return auto_stop(string.format("%d moves in one run is enough; type 'mstep' to go on", AUTO_MAX))
    end
    if _auto.mode then return free_tick(id) end
    -- A run that began on a walk ends when the maze part of it does: the
    -- walk carries on by the mapper, or waits for you at an action link.
    if _auto.guided and not _trip then
        if _atrip and _atrip.arrived then
            return auto_stop("this is the action link; do what S&D said")
        end
        return auto_stop("the walk carries on from here")
    end
    -- The guide takes a custom exit (a 'camp') itself: leave it to do so.
    if _trip and _here and not _trip.took[_here.rmid] and custom_step() then
        _auto.waits = _auto.waits + 1
        if _auto.waits > AUTO_WAITS then
            -- It could not be sent: go on by the exit named for the next room.
            skip_custom(_here.rmid, "S&D could not send it")
            _auto.waits = 0
        else
            offer_exit()
            DoAfterSpecial(0.3, string.format("maze_auto_tick(%d)", id), sendto.script)
            return
        end
    end
    local result = step_once(true)        -- waiting is silent: it repeats every few tenths
    if result == "sent" then
        _auto.steps, _auto.waits = _auto.steps + 1, 0
    elseif result == "wait" then
        _auto.waits = _auto.waits + 1
        if _auto.waits > AUTO_WAITS then return auto_stop("no move landed") end
    else
        return auto_stop()      -- step_once said why (out of the maze, nothing left to learn ...)
    end
    DoAfterSpecial(result == "sent" and AUTO_DELAY or 0.3,
                   string.format("maze_auto_tick(%d)", id), sendto.script)
end

-- A walk has reached its maze and automatic mstep is on: take it from here.
function auto_begin()
    if not auto_on() or _auto or not _trip then return end
    _auto_id = _auto_id + 1
    _auto = { id = _auto_id, steps = 0, waits = 0, guided = true }
    InfoNote("SnD: mstep auto: walking the maze. 'mstop' ends it.")
    DoAfterSpecial(0.5, string.format("maze_auto_tick(%d)", _auto.id), sendto.script)
end

-- ─── LEAVING A MAZE FIRST ────────────────────────────────────────────────────
-- Recall, 'home' and the mapper's own walks all fail from a room the mapper
-- cannot get out of: a norecall room stops recall and 'home', a noportal room
-- stops portals, and a prison is both. With automatic mstep on, a command that
-- needs the way out is held, the maze is walked out of, and it is then sent.

-- Does the mapper know this room as norecall (the flag a prison carries too)?
local function room_norecall(id)
    if not mapper_db_file then return false end
    local flagged = false
    local db = sqlite3.open(mapper_db_file)
    pcall(function()
        for r in db:nrows("SELECT norecall FROM rooms WHERE uid = " .. fixsql(tostring(id))) do
            flagged = tonumber(r.norecall) == 1
        end
    end)
    db:close()
    return flagged
end

function release_held()
    local cmd = _held
    _held = nil
    if not cmd then return end
    InfoNote("SnD: out of the maze: sending '", cmd, "'.")
    DoAfterSpecial(0.5, string.format("Execute(%q)", cmd), sendto.script)
end

-- Holds 'cmd' and walks out of the maze. True when it was held back.
local function hold_for_exit(cmd)
    if _held then return true end                        -- one is already waiting
    local listed = ORDERED[_here.arid]
    if listed and listed.hunt then
        InfoNote("SnD: '", cmd, "' cannot be used from inside this maze, so it was not sent. ", listed.hunt)
        return true
    end
    if _auto then
        if _auto.mode ~= "exit" then
            InfoNote("SnD: '", cmd, "' cannot be used from inside a maze, so it was not sent. ",
                     "'mstop', then 'mstep exit' to walk out.")
            return true
        end
        _held = cmd
        InfoNote("SnD: '", cmd, "' is held until mstep is out of the maze.")
        return true
    end
    _held = cmd
    _auto_id = _auto_id + 1
    _auto = { id = _auto_id, steps = 0, waits = 0, mode = "exit", graph = load_graph(_here.arid) }
    InfoNote("SnD: you are in a maze that blocks '", cmd, "': walking out first, then sending it. ",
             "'mstop' ends both.")
    DoAfterSpecial(0.1, string.format("maze_auto_tick(%d)", _auto.id), sendto.script)
    return true
end

-- Standing in a maze room, with automatic mstep on, that the mapper cannot leave
-- (known norecall, or one of the listed mazes).
local function stuck_in_maze()
    if not auto_on() or not _here or _trip or _atrip then return false end
    if current_character_state ~= "3" then return false end
    if not in_maze_now(_auto) then return false end
    return ORDERED[_here.arid] ~= nil or room_norecall(_here.rmid)
end

-- OnPluginSend: recall and 'home' (which is recall). True when held back.
function maze_recall_guard(cmd)
    if not stuck_in_maze() then return false end
    return hold_for_exit(cmd)
end

-- The mapper's own search output, as it is shown (OnPluginScreendraw). When a
-- walk it was asked for finds no path ("There was 1 match which I could not
-- find a path to ..." and the room, with its number), S&D steps in: a room
-- behind a maze is taken over as a walk of its own; from inside a maze that
-- cannot be left, the command is held, the maze walked out of, and it is sent
-- again. Nothing typed or sent is read or changed, and the mapper is left alone.
local _nopath  = nil        -- { at }: the "could not find a path" line was just shown
local _found_at = nil       -- when a search that only lists ('mapper find') last said "Found"

function maze_nopath_act(id)
    if _trip or _atrip or _auto or not guide_on() then return end
    if maze_takeover(id) then return end
    if stuck_in_maze() then hold_for_exit("mapper goto " .. id) end
end

function maze_on_screen(line)
    line = tostring(line or "")
    if line:sub(1, 6) == "Found " and line:find("^Found %d+ targets?") then
        _found_at = maze_now()
        return
    end
    if line:sub(1, 6) == "There " and line:find("^There w%a+ 1 match which I could not find a path to") then
        local now = maze_now()
        if _found_at and now - _found_at < 10 then return end     -- a search, not a walk
        _nopath = { at = now }
        return
    end
    if not _nopath then return end
    if maze_now() - _nopath.at > 5 then _nopath = nil return end
    local id = line:match("%((%d+)%)%s*$")
    if not id then return end
    _nopath = nil
    DoAfterSpecial(0.3, string.format("maze_nopath_act(%d)", tonumber(id)), sendto.script)
end

-- 'mstep' [exit|explore]
function maze_step(name, line, wildcards)
    local mode = tostring(wildcards and wildcards.mode or ""):lower()
    if mode ~= "" then
        if not auto_on() then
            InfoNote("SnD: mstep ", mode, " is part of automatic mstep. Turn it on first: 'xset mstep auto'",
                     " (it shows a notice the first time).")
            return
        end
        if _auto then
            InfoNote("SnD: mstep auto: already walking; 'mstop' ends it.")
            return
        end
        if _trip then
            InfoNote("SnD: mstep ", mode, " is for when there is no target room. A walk to a target is on: ",
                     "'mstep' follows it, and 'mstop' ends it.")
            return
        end
        if not _here or not _here.maze then
            InfoNote("SnD: mstep ", mode, ": you are not in a maze.")
            return
        end
        _auto_id = _auto_id + 1
        _auto = { id = _auto_id, steps = 0, waits = 0, mode = mode, graph = load_graph(_here.arid) }
        InfoNote("SnD: mstep ", mode, ": ", mode == "exit"
            and "walking the maze until you are out of it" or "exploring every room of the maze",
            ". 'mstop' ends it.")
        maze_auto_tick(_auto.id)
        return
    end
    if not _here or not (_here.maze or (_trip and _trip.entered)) then
        if not auto_on() then return step_once() end
    elseif not _trip and not _auto then
        adopt_target()
    end
    if not auto_on() then return step_once() end
    if _auto then
        InfoNote("SnD: mstep auto: already walking; 'mstop' ends it.")
        return
    end
    if not _here or not (_here.maze or (_trip and _trip.entered)) then
        InfoNote("SnD: mstep: you are not in a maze.")
        return
    end
    _auto_id = _auto_id + 1
    _auto = { id = _auto_id, steps = 0, waits = 0, guided = _trip ~= nil }
    InfoNote("SnD: mstep auto: walking the maze. 'mstop' ends it.")
    maze_auto_tick(_auto.id)
end

local AUTO_NOTICE = {
    "SnD: AUTOMATIC MSTEP -- PLEASE READ",
    "  With this on, typing 'mstep' once makes S&D walk the maze for you, room by room,",
    "  until you are through or you type 'mstop'. It is meant to take the tedium out of",
    "  play you are taking part in. It is not meant for unattended or bot play.",
    "  It never starts by itself, and it stops when you are in combat or not standing.",
    "  You alone are responsible for how you use it, and for keeping to Aardwolf's rules",
    "  on automation. The author of Search and Destroy accepts no responsibility for",
    "  misuse of the automatic maze solver, or for anything that happens to your character",
    "  because of it.",
}

-- Alias handler: 'xset mstep auto [on|off|agree]'
function xset_mstep_auto(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state == "" then state = auto_on() and "off" or "on" end
    if state == "off" then
        snd_set_setting("mstep_auto", "off", true)
        auto_stop("it was turned off")
        InfoNote("SnD: mstep auto is OFF. 'mstep' moves one room at a time.")
    elseif state == "agree" or (state == "on" and snd_get_setting("mstep_auto_agreed", "no") == "yes") then
        -- The notice is shown once; after it has been accepted, on/off is free.
        snd_set_setting("mstep_auto_agreed", "yes", true)
        snd_set_setting("mstep_auto", "on", true)
        InfoNote("SnD: mstep auto is ON. Type 'mstep' once in a maze; 'mstop' ends a run. ",
                 "'xset mstep auto off' turns it off.")
    else
        for _, line in ipairs(AUTO_NOTICE) do InfoNote(line) end
        InfoNote("  To accept this and turn it on, type: xset mstep auto agree")
    end
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
end

-- ─── COMMANDS ────────────────────────────────────────────────────────────────

function xset_maze_guide(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower():match("^%s*(.-)%s*$")
    if state == "" then state = guide_on() and "off" or "on" end
    snd_set_setting("maze_guide", state, true)
    if state == "off" then end_trip() end
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    InfoNote("SnD: maze guidance is ", state:upper(), ". Mazes are learned either way.")
end

function xset_maze_links()
    local rows = {}
    with_links_db("count", function(db)
        for r in db:nrows("SELECT area, COUNT(*) AS n, COUNT(DISTINCT fromuid) AS rooms " ..
                          "FROM maze_links GROUP BY area ORDER BY area") do
            rows[#rows + 1] = r
        end
    end)
    if #rows == 0 then
        InfoNote("SnD: no maze connections learned yet. Walk a maze, or 'xset maze import'.")
        return
    end
    InfoNote("SnD: learned maze connections:")
    for _, r in ipairs(rows) do
        InfoNote(string.format("  %-14s %4d connections from %3d rooms", r.area, r.n, r.rooms))
    end
end

-- ─── SHARING: EXPORT AND IMPORT ──────────────────────────────────────────────
-- A plain text file, one connection per line: "<from room> <to room> <area>".
-- Lines starting with # are comments. It lives in MUSHclient's own folder.

local DEFAULT_FILE = "SnD_maze_links"

-- The path for a file name given by the player: a plain name only, so a command
-- cannot reach outside MUSHclient's folder. ".txt" is added when there is no
-- extension.
local function links_file(name)
    name = (name and name ~= "") and name or DEFAULT_FILE
    if not name:match("^[%w_%-%.]+$") or name:find("..", 1, true) then
        InfoNote("SnD: use a plain file name (letters, numbers, - _ .), not a path.")
        return nil
    end
    if not name:find("%.") then name = name .. ".txt" end
    return GetInfo(66) .. name, name
end

function xset_maze_export(name, line, wildcards)
    local path, shown = links_file(wildcards and wildcards.file)
    if not path then return end
    local rows = {}
    with_links_db("export", function(db)
        for r in db:nrows("SELECT fromuid, touid, area FROM maze_links ORDER BY area, fromuid, touid") do
            rows[#rows + 1] = string.format("%d %d %s", r.fromuid, r.touid, r.area)
        end
    end)
    if #rows == 0 then
        InfoNote("SnD: nothing to export: no maze connections have been learned yet.")
        return
    end
    local f, err = io.open(path, "w")
    if not f then
        ErrorNote("SnD: could not write ", path, ": ", tostring(err))
        return
    end
    local ok = f:write("# Search & Destroy maze connections: <from room> <to room> <area>\n",
                       table.concat(rows, "\n"), "\n")
    local closed = f:close()
    if not (ok and closed) then
        ErrorNote("SnD: writing ", path, " failed; the file may be incomplete.")
        return
    end
    InfoNote("SnD: exported ", #rows, " maze connections to ", path)
    InfoNote("SnD: someone else can put the file in their MUSHclient folder and run 'xset maze import ",
             shown:gsub("%.txt$", ""), "'.")
end

function xset_maze_import(name, line, wildcards)
    local path = links_file(wildcards and wildcards.file)
    if not path then return end
    local f = io.open(path, "r")
    if not f then
        InfoNote("SnD: nothing to import: ", path, " was not found.")
        return
    end
    local found, skipped = {}, 0
    for text in f:lines() do
        text = text:gsub("\r$", "")
        if text:match("%S") and not text:match("^%s*#") then
            local from, to, area = text:match("^%s*(%d+)%s+(%d+)%s+([%w_%-]+)%s*$")
            from, to = tonumber(from), tonumber(to)
            if from and to and from > 0 and to > 0 and from ~= to then
                found[#found + 1] = { from, to, area }
            else
                skipped = skipped + 1
            end
        end
    end
    f:close()
    -- The mapper's area for the room left wins; a room it does not know keeps
    -- the file's.
    local added = 0
    local saved = with_links_db("import", function(db)
        execute_in_transaction(db, function(db)
            for _, c in ipairs(found) do
                local area = room_area(c[1]) or c[3]
                added = added + insert_link(db, c[1], c[2], area)
            end
        end)
    end)
    _links = {}
    if not saved then
        ErrorNote("SnD: the maze import failed; nothing was changed.")
        return
    end
    InfoNote("SnD: imported ", added, " new maze connections (", #found - added,
             " were already known", skipped > 0 and (", " .. skipped .. " lines skipped") or "", ").")
end

-- Re-reads the stored connections on next use.
function xset_maze_forget_cache()
    _links = {}
end

-- 'xset maze express [off]': every mob of a named-room maze (Partroxis) is an
-- express mob, pinned to its own room, so a campaign goes straight to it.
function xset_maze_express(name, line, wildcards)
    local off = tostring(wildcards and wildcards.state or ""):lower() == "off"
    local area = _here and _here.arid
    if not (area and ORDERED[area] and ORDERED[area].rooms) then
        local names = {}
        for a, c in pairs(ORDERED) do if c.rooms then names[#names + 1] = a end end
        table.sort(names)
        InfoNote("SnD: xset maze express: stand in one of these areas first: ", table.concat(names, ", "), ".")
        return
    end
    local chain, done = ORDERED[area], 0
    for i, row in ipairs(chain.rooms) do
        local mob, id = row[2], chain.first + i - 1
        local on = mob_has_tag(mob, area, "express")
        if off then
            if on and mob_toggle_tag(mob, area, "express") ~= nil then
                mob_set_priority_room(mob, area, nil)
                done = done + 1
            end
        elseif not on and mob_toggle_tag(mob, area, "express") then
            mob_set_priority_room(mob, area, id)
            done = done + 1
        elseif on then
            mob_set_priority_room(mob, area, id)
        end
    end
    if type(snd_route_dirty) == "function" then snd_route_dirty() end
    InfoNote(string.format("SnD: %s: %d mob%s %s as express (each pinned to its room).",
        area, done, done == 1 and "" or "s", off and "cleared" or "marked"))
end

-- 'xset maze forget': drop what was learned about the area you are in.
function xset_maze_forget()
    local area = _here and _here.arid
    if not area then
        InfoNote("SnD: stand in the area whose maze connections you want to forget.")
        return
    end
    if with_links_db("forget", function(db)
        execute_in_transaction(db, function(db)
            dbcheck(db, db:exec("DELETE FROM maze_links WHERE area = " .. fixsql(area)), "maze_links: forget")
            dbcheck(db, db:exec("DELETE FROM maze_room_exits WHERE area = " .. fixsql(area)), "maze_room_exits: forget")
        end)
    end) then
        _links[area], _dirs[area], _seen[area] = nil, nil, nil
        _exitn[area], _done[area] = nil, nil
        end_trip()
        InfoNote("SnD: forgot the learned maze connections for ", area, ".")
    end
end
