-- export.lua (Search & Destroy)
-- 'snd export history' and 'snd export grind': this character's records as CSV
-- files in the plugin folder, for a spreadsheet.
-- Dependencies: constants.lua, util.lua, db.lua, characters.lua.

-- One field, quoted when a comma, quote, line break or edge space needs it.
function csv_field(v)
    if v == nil then return "" end
    local s = tostring(v)
    if s:find('[,"\r\n]') or s:find("^%s") or s:find("%s$") then
        return '"' .. s:gsub('"', '""') .. '"'
    end
    return s
end

local function when(t)
    return t and os.date("%Y-%m-%d %H:%M:%S", t) or nil
end

local function history_rows(db, char_id)
    local types = { [HISTORY_TYPE_QUEST] = "quest", [HISTORY_TYPE_CP] = "campaign",
                    [HISTORY_TYPE_GQ] = "gquest" }
    local states = { [HISTORY_STATUS_IN_PROGRESS] = "in progress", [HISTORY_STATUS_COMPLETE] = "complete",
                     [HISTORY_STATUS_TIMEOUT] = "timeout", [HISTORY_STATUS_FAILED] = "failed",
                     [HISTORY_STATUS_RESET] = "reset", [HISTORY_STATUS_SKIPPED] = "skipped" }
    local head = { "type", "status", "level", "started", "ended", "seconds", "qp", "qp_bonus",
                   "trivia_points", "trains", "practices", "gold", "lucky_qp", "quest_bonus_qp",
                   "target", "room", "area" }
    -- The quest details table only exists once a quest has been looked at.
    local details = false
    for _ in db:nrows("SELECT 1 AS n FROM sqlite_master WHERE name = 'quest_details'") do details = true end
    local sql = "SELECT h.*" ..
        (details and ", d.lucky_qp, d.bonus_qp AS quest_bonus_qp, d.target, d.room, d.area" or "") ..
        " FROM history h" ..
        (details and " LEFT JOIN quest_details d ON d.history_id = h.id" or "") ..
        " WHERE h.char_id = " .. char_id .. " ORDER BY h.start_time, h.id"
    local rows = {}
    for r in db:nrows(sql) do
        rows[#rows + 1] = { types[r.type] or r.type, states[r.status] or r.status, r.level_taken,
            when(r.start_time), when(r.end_time), r.end_time and (r.end_time - r.start_time),
            r.qp_base, r.qp_bonus, r.tp_rewards, r.train_rewards, r.prac_rewards, r.gold_rewards,
            r.lucky_qp, r.quest_bonus_qp, r.target, r.room, r.area }
    end
    return head, rows
end

local function grind_rows(db, char_id)
    local head = { "time", "area", "mob", "level", "alignment", "exp", "bonus_exp", "rare_exp",
                   "double_exp", "blessing_exp", "gold", "bonus_gold", "fight_seconds",
                   "seconds_since_last_kill" }
    local rows = {}
    for r in db:nrows("SELECT * FROM grind_kills WHERE char_id = " .. char_id .. " ORDER BY id") do
        rows[#rows + 1] = { when(r.at), r.zone, r.mob, r.level, r.align, r.exp, r.bonus, r.rare,
            r.dbl, r.blessing, r.gold, r.gold_bonus, r.secs, r.gap }
    end
    return head, rows
end

-- Returns true, or nil and why.  A row may have gaps (nil fields).
local function write_csv(path, head, rows)
    local f, why = io.open(path, "wb")
    if not f then return nil, why end
    local function line(cells)
        local out = {}
        for i = 1, #head do out[i] = csv_field(cells[i]) end
        return f:write(table.concat(out, ","), "\r\n")
    end
    local ok, err = line(head)
    for _, r in ipairs(rows) do
        if not ok then break end
        ok, err = line(r)
    end
    local closed, close_err = f:close()
    if not ok or not closed then return nil, err or close_err end
    return true
end

function snd_export_cmd(name, line, wildcards)
    local what = Trim(tostring(wildcards and wildcards.what or "")):lower()
    local read = (what == "history" and history_rows) or (what == "grind" and grind_rows)
    if not read then
        UsageNote("SnD: Usage: snd export history|grind")
        return
    end
    local char_id = get_current_char_id()
    if not char_id then
        InfoNote("SnD: character not identified yet.")
        return
    end
    local db = db_open()
    local ok, head, rows = pcall(read, db, char_id)
    db_close(db)
    if not ok then
        ErrorNote("SnD: could not read the " .. what .. " records: " .. tostring(head))
        return
    end
    if #rows == 0 then
        InfoNote("SnD: there is no ", what, " data to export yet.")
        return
    end
    local who = tostring(get_current_char_name and get_current_char_name() or char_id):gsub("[^%w]", "")
    local path = GetPluginInfo(GetPluginID(), 20) ..
                 "SnD_" .. what .. "_" .. who .. "_" .. os.date("%Y%m%d_%H%M%S") .. ".csv"
    local wrote, why = write_csv(path, head, rows)
    if not wrote then
        ErrorNote("SnD: could not write " .. path .. ": " .. tostring(why))
        return
    end
    InfoNote("SnD: wrote ", #rows, " ", what, " rows to ", path)
end
