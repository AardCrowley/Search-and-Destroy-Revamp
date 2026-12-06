-- Usage: lua tests/maze_exit_counts_test.lua lua/maze.lua
local load_maze = assert(loadfile(assert(arg[1])))
local db = {}
local exit_counts = {}
local exit_writes = 0
local completions = 0

function db:exec(sql)
    -- db.lua already creates maze_rooms with other columns, so maze.lua must not use that name.
    if sql:find("maze_rooms", 1, true) then return 1 end
    if sql == "INSERT OR REPLACE INTO maze_room_exits (uid, area, exits) VALUES (1, 'a', 1)" then
        exit_counts[1] = 1
        exit_writes = exit_writes + 1
    elseif sql == "DELETE FROM maze_room_exits WHERE area = 'a'" then
        exit_counts = {}
    end
    return 0
end

function db:nrows(sql)
    if sql == "SELECT fromuid, touid FROM maze_links WHERE area = 'a'" then return function() end end
    assert(sql == "SELECT uid, exits FROM maze_room_exits WHERE area = 'a'", sql)
    return coroutine.wrap(function()
        for uid, exits in pairs(exit_counts) do coroutine.yield({uid = uid, exits = exits}) end
    end)
end

function db:changes() return 1 end
current_character_state = "3"
function db_open() return db end
function db_close() end
function dbcheck(_, code, operation) assert(code == 0, operation) end
function fixsql(s) return "'" .. s .. "'" end
function DebugNote() end
function execute_in_transaction(conn, fn) fn(conn) end
function InfoNote(message)
    if message:find("every maze room reached from here has all exits linked", 1, true) then
        completions = completions + 1
    end
end

local room = {rmid = 1, arid = "a", maze = 1, exits = {n = 2}}
local dead_end = {rmid = 2, arid = "a", maze = 1, exits = {}}

load_maze()
maze_on_room(room)
assert(exit_counts[room.rmid] == 1, "exit count was not stored")
local writes_before_reload = exit_writes
load_maze()
maze_on_room(room)
assert(exit_writes == writes_before_reload, "stored exit count was not reused")
maze_on_send("n")
maze_on_room(dead_end)
assert(completions == 1, "maze completion was not recorded")

xset_maze_forget()
assert(next(exit_counts) == nil, "exit counts survived forget")
maze_on_room(room)
assert(exit_counts[room.rmid] == 1, "exit count cache survived forget")
maze_on_send("n")
maze_on_room(dead_end)
assert(completions == 2, "maze completion cache survived forget")
print("SnD maze exit-count regression checks passed")
