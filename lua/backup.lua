-- backup.lua (Search & Destroy)
-- Dated copies of the database: 'snd backup', 'snd backup restore'. They are
-- <database>.backup-YYYYMMDD-HHMMSS.bak, beside it, and are separate from the
-- plugin-file copies of 'snd restore' and the .pre-migrate ones.
-- How many are kept and for how long: 'xset dbbackup'. The newest is never
-- removed.
-- Dependencies: constants.lua, util.lua, settings.lua; db.lua (snd_db_file).

local KEEP_DEFAULT, DAYS_DEFAULT = 5, 30
local CONFIRM_SECS = 60
local _pending = nil     -- { path =, at = } waiting for 'restore confirm'

local function limit(key, default)
    local n = tonumber(snd_get_setting(key, ""))
    return n and n >= 1 and math.floor(n) or default
end

local function exists(path)
    local f = io.open(path, "rb")
    if f then f:close() return true end
    return false
end

local function file_names(dir)
    local out = {}
    if type(lfs) == "table" and lfs.dir then
        pcall(function() for name in lfs.dir(dir) do out[#out + 1] = name end end)
    elseif utils and utils.readdir then
        for name in pairs(utils.readdir(dir .. "*") or {}) do out[#out + 1] = name end
    end
    return out
end

-- Newest first: { { path=, name=, at=, n= }, ... }.
function snd_backup_list()
    local dir, base = snd_db_file:match("^(.*[/\\])([^/\\]+)$")
    if not dir then dir, base = "./", snd_db_file end
    local prefix, found = base .. ".backup-", {}
    for _, name in ipairs(file_names(dir)) do
        if name:sub(1, #prefix) == prefix then
            local y, m, d, H, M, S, n = name:sub(#prefix + 1):match(
                "^(%d%d%d%d)(%d%d)(%d%d)%-(%d%d)(%d%d)(%d%d)%-?(%d*)%.bak$")
            if y then
                found[#found + 1] = { path = dir .. name, name = name, n = tonumber(n) or 1,
                    at = os.time{ year = y, month = m, day = d, hour = H, min = M, sec = S } }
            end
        end
    end
    table.sort(found, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.n > b.n
    end)
    return found
end

-- Removes what is over the number or older than the days allowed. The newest
-- is always kept, and so are the paths in 'protect'.
function snd_backup_prune(protect)
    local keep = limit("db_backup_keep", KEEP_DEFAULT)
    local cutoff = os.time() - limit("db_backup_days", DAYS_DEFAULT) * 86400
    local removed = 0
    for i, b in ipairs(snd_backup_list()) do
        if i > 1 and (i > keep or b.at <= cutoff) and not (protect and protect[b.path]) then
            if os.remove(b.path) then removed = removed + 1 end
        end
    end
    return removed
end

local function copy_bytes(from, to)
    local src = io.open(from, "rb")
    if not src then return false end
    local dst = io.open(to, "wb")
    if not dst then src:close() return false end
    local ok = true
    while ok do
        local chunk = src:read(1024 * 1024)
        if not chunk then break end
        ok = dst:write(chunk) and true or false
    end
    src:close()
    return dst:close() and ok
end

local function remove_with_sidecars(path)
    os.remove(path); os.remove(path .. "-wal"); os.remove(path .. "-shm")
end

-- True when the file is a sound S&D database.
local function sound(path)
    if not exists(path) then return false end
    local db = sqlite3.open(path)
    if not db then return false end
    local result, tables = nil, 0
    pcall(function()
        for r in db:nrows("PRAGMA quick_check") do result = result or r.quick_check end
        for r in db:nrows("SELECT COUNT(*) AS n FROM sqlite_master WHERE type = 'table' " ..
                          "AND name IN ('characters', 'settings')") do tables = tonumber(r.n) end
    end)
    db:close()
    return result == "ok" and tables == 2
end

-- Another program holds the database: not the same thing as damaged.
local function held(path)
    if not exists(path) then return false end
    local db = sqlite3.open(path)
    if not db then return false end
    db:busy_timeout(2000)
    local code = db:exec("SELECT COUNT(*) FROM sqlite_master")
    db:close()
    return code == sqlite3.BUSY or code == sqlite3.LOCKED
end

-- A whole, checked copy of the open database at 'path'. VACUUM INTO reads one
-- snapshot, WAL included. An SQLite too old for it (before 3.27) gets the WAL
-- folded in and the file copied while writers are held off.
local function snapshot(path)
    local part = path .. ".part"
    remove_with_sidecars(part)
    if not exists(snd_db_file) then return false, "there is no database yet" end
    local db = sqlite3.open(snd_db_file)
    if not db then return false, "the database could not be opened" end
    db:busy_timeout(2000)
    local why = nil
    if snd_backup_no_vacuum       -- set by the tests
    or db:exec("VACUUM INTO " .. fixsql(part)) ~= sqlite3.OK then
        remove_with_sidecars(part)
        local busy = false
        local read = pcall(function()
            for r in db:nrows("PRAGMA wal_checkpoint(TRUNCATE)") do busy = tonumber(r.busy) ~= 0 end
        end)
        if not read or busy or db:exec("BEGIN IMMEDIATE") ~= sqlite3.OK then
            why = "the database is busy or cannot be read"
        else
            -- A write between the checkpoint and the lock would be left in the WAL.
            local wal = io.open(snd_db_file .. "-wal", "rb")
            local pending = wal and wal:seek("end") or 0
            if wal then wal:close() end
            if pending > 0 then why = "the database is busy"
            elseif not copy_bytes(snd_db_file, part) then why = "the copy could not be written" end
            db:exec("ROLLBACK")
        end
    end
    db:close()
    if not why and not sound(part) then why = "the copy did not pass the database check" end
    if not why and not os.rename(part, path) then why = "the copy could not be named" end
    remove_with_sidecars(part)
    if why then return false, why end
    return true
end

local function new_path()
    local stem = snd_db_file .. ".backup-" .. os.date("%Y%m%d-%H%M%S")
    local path, n = stem .. ".bak", 1
    for _, b in ipairs(snd_backup_list()) do
        -- never reuse a number: a pruned name would sort before later ones
        if b.path:sub(1, #stem) == stem and b.n >= n then n = b.n + 1 end
    end
    if n > 1 then path = stem .. "-" .. n .. ".bak" end
    return path
end

-- Makes a backup and applies the limits. Returns its path, or nil and why.
function snd_db_backup(protect)
    local path = new_path()
    local ok, why = snapshot(path)
    if not ok then return nil, why end
    protect = protect or {}
    protect[path] = true
    snd_backup_prune(protect)
    return path
end

-- At load: applies the limits, then one backup a day when switched on.
function snd_backup_auto()
    snd_backup_prune()
    if snd_get_setting("db_backup_auto", "on") ~= "on" then return end
    local newest = snd_backup_list()[1]
    local today = os.date("%Y%m%d")
    if newest and os.date("%Y%m%d", newest.at) == today then return end
    local path, why = snd_db_backup()
    if not path then ErrorNote("SnD: the automatic database backup failed: ", tostring(why), ".") end
end

-- Puts 'from' in the database's place. Returns true, or false and why.
local function replace_database(from)
    local tmp, old = snd_db_file .. ".restore-tmp", snd_db_file .. ".restore-old"
    remove_with_sidecars(tmp)
    os.remove(old)
    if not copy_bytes(from, tmp) or not sound(tmp) then
        remove_with_sidecars(tmp)
        return false, "the backup could not be copied"
    end
    -- Leaving WAL mode only works when nothing else has the database open.
    local db = sqlite3.open(snd_db_file)
    local mode
    if db then
        db:busy_timeout(2000)
        pcall(function()
            for r in db:nrows("PRAGMA journal_mode = DELETE") do mode = r.journal_mode end
        end)
        db:close()
    end
    if mode ~= "delete" and sound(snd_db_file) then
        remove_with_sidecars(tmp)
        return false, "something else has the database open"
    end
    if exists(snd_db_file) and not os.rename(snd_db_file, old) then
        remove_with_sidecars(tmp)
        return false, "the database file could not be moved"
    end
    os.remove(snd_db_file .. "-wal"); os.remove(snd_db_file .. "-shm")
    if not os.rename(tmp, snd_db_file) then
        os.rename(old, snd_db_file)
        return false, "the backup could not be moved into place"
    end
    os.remove(old)
    return true
end

local function restore(path)
    if not sound(path) then
        InfoNote("SnD: that backup is missing or damaged; nothing was changed.")
        return
    end
    if held(snd_db_file) then
        ErrorNote("SnD: something else has the database locked, so nothing was changed.")
        return
    end
    local saved, why = snd_db_backup({ [path] = true })
    if not saved then
        if sound(snd_db_file) then
            ErrorNote("SnD: the current database could not be backed up (", tostring(why),
                      "), so nothing was changed.")
            return
        end
        -- A damaged database cannot be snapshot: keep its files as they are.
        saved = snd_db_file .. ".damaged"
        os.remove(saved .. "-wal")
        if exists(snd_db_file) and not copy_bytes(snd_db_file, saved) then
            ErrorNote("SnD: the damaged database could not be set aside, so nothing was changed.")
            return
        end
        if exists(snd_db_file .. "-wal") then copy_bytes(snd_db_file .. "-wal", saved .. "-wal") end
    end
    local ok, err = replace_database(path)
    if not ok then
        ErrorNote("SnD: restore failed: ", tostring(err), ". The database was left as it was.")
        return
    end
    InfoNote("SnD: database restored. The one it replaced is saved as ", saved, ". Reloading ...")
    if type(sndReload) == "function" then sndReload() end
end

local function print_list()
    local list = snd_backup_list()
    if #list == 0 then
        InfoNote("SnD: no database backups yet. 'snd backup' makes one.")
        return
    end
    InfoNote("SnD: database backups, newest first:")
    for i, b in ipairs(list) do
        InfoNote(string.format("  %d. %s", i, os.date("%Y-%m-%d %H:%M:%S", b.at)))
    end
    InfoNote("SnD: 'snd backup restore <number>' puts one back.")
end

-- 'snd backup [list | restore [<number>|confirm]]'
function snd_backup_cmd(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower():gsub("%s+", " ")
    if arg == "" then
        local path, why = snd_db_backup()
        if path then InfoNote("SnD: database backed up to ", path)
        else ErrorNote("SnD: backup failed: ", tostring(why), ".") end
    elseif arg == "list" or arg == "restore" then
        print_list()
    elseif arg == "restore confirm" then
        local p = _pending
        _pending = nil
        if not p or os.time() - p.at > CONFIRM_SECS then
            InfoNote("SnD: nothing waiting to be confirmed. Start with 'snd backup restore <number>'.")
            return
        end
        restore(p.path)
    else
        local b = snd_backup_list()[tonumber(arg:match("^restore (%d+)$")) or 0]
        if not b then
            UsageNote("SnD: Usage: snd backup [list | restore <number>]")
            return
        end
        _pending = { path = b.path, at = os.time() }
        InfoNote("SnD: this replaces your whole database with the backup of ",
                 os.date("%Y-%m-%d %H:%M:%S", b.at),
                 ". Everything recorded since is left out. The current one is backed up first.")
        InfoNote("SnD: type 'snd backup restore confirm' within a minute to go ahead.")
    end
end

-- 'xset dbbackup [on|off | keep <n> | days <n>]'
function xset_dbbackup(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower():gsub("%s+", " ")
    local what, n = arg:match("^(%a+) (%d+)$")
    if arg == "on" or arg == "off" then
        snd_set_setting("db_backup_auto", arg, true)
    elseif (what == "keep" or what == "days") and tonumber(n) >= 1 then
        snd_set_setting("db_backup_" .. what, tostring(tonumber(n)), true)
    elseif arg ~= "" then
        UsageNote("SnD: Usage: xset dbbackup [on|off | keep <number> | days <number>]")
        return
    end
    InfoNote("SnD: automatic database backup is ",
             snd_get_setting("db_backup_auto", "on") == "on" and "ON (once a day)" or "OFF",
             "; up to ", limit("db_backup_keep", KEEP_DEFAULT), " backups are kept, none older than ",
             limit("db_backup_days", DAYS_DEFAULT), " days (except the newest).")
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
end
