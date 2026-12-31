-- goals.lua (Search & Destroy)
-- Daily and weekly targets: 'snd goal'.  Quest points and campaign and global
-- quest completions come from the history table; gold is history reward gold
-- plus the kill gold kept for 'snd grind'.  A day starts at local midnight, a
-- week on Sunday.  Targets are per character.
-- Dependencies: constants.lua, util.lua, db.lua, characters.lua, settings.lua.

local PERIODS = { "daily", "weekly" }
local KINDS = {
    { key = "qp",   label = "quest points" },
    { key = "cp",   label = "campaigns" },
    { key = "gq",   label = "global quests" },
    { key = "gold", label = "gold" },
}
local WORDS = {
    qp = "qp", questpoints = "qp", ["quest points"] = "qp",
    cp = "cp", campaign = "cp", campaigns = "cp",
    gq = "gq", gquest = "gq", gquests = "gq",
    gold = "gold",
}
local USAGE = "SnD: Usage: snd goal [daily|weekly <qp|cp|gq|gold> <number|off>] | clear [daily|weekly] | window"

local function commas(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local k
    repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end

local function setting(period, kind)
    return "goal_" .. period .. "_" .. kind
end

local function target_of(period, kind)
    local n = tonumber(snd_get_setting(setting(period, kind), ""))
    return n and n > 0 and n or nil
end

local function period_start(period, now)
    local t = os.date("*t", now)
    local back = period == "weekly" and (t.wday - 1) or 0
    return os.time({ year = t.year, month = t.month, day = t.day - back, hour = 0, min = 0, sec = 0 })
end

local function query(db, sql)
    local n = 0
    for r in db:nrows(sql) do n = tonumber(r.n) or 0 end
    return n
end

local function earned(db, char_id, kind, since)
    local mine = " FROM history WHERE char_id = " .. char_id ..
                 " AND COALESCE(end_time, start_time) >= " .. since
    local done = " AND status = " .. HISTORY_STATUS_COMPLETE
    if kind == "qp" then
        -- A gquest pays for each mob as it dies, won or not.
        return query(db, "SELECT TOTAL(qp_base + qp_bonus) AS n" .. mine ..
                         " AND (status = " .. HISTORY_STATUS_COMPLETE .. " OR type = " .. HISTORY_TYPE_GQ .. ")")
    elseif kind == "cp" then
        return query(db, "SELECT COUNT(*) AS n" .. mine .. done .. " AND type = " .. HISTORY_TYPE_CP)
    elseif kind == "gq" then
        return query(db, "SELECT COUNT(*) AS n" .. mine .. done .. " AND type = " .. HISTORY_TYPE_GQ)
    end
    return query(db, "SELECT TOTAL(gold_rewards) AS n" .. mine .. done) +
           query(db, "SELECT TOTAL(gold) AS n FROM grind_kills WHERE char_id = " .. char_id ..
                     " AND at >= " .. since)
end

-- Every goal set, as { period, kind, label, have, target, since }.
function goals_progress()
    local char_id = get_current_char_id()
    if not char_id then return {} end
    local out = {}
    for _, period in ipairs(PERIODS) do
        for _, k in ipairs(KINDS) do
            local target = target_of(period, k.key)
            if target then
                out[#out + 1] = { period = period, kind = k.key, label = k.label, target = target }
            end
        end
    end
    if #out == 0 then return out end
    local now = os.time()
    local db = db_open()
    local ok, err = pcall(function()
        for _, g in ipairs(out) do
            g.since = period_start(g.period, now)
            g.have = earned(db, char_id, g.kind, g.since)
        end
    end)
    db_close(db)
    if not ok then
        DebugNote("SnD: could not work out goals: " .. tostring(err))
        return {}
    end
    return out
end

function goal_text(g)
    local name = (g.period == "daily" and "Daily " or "Weekly ") .. g.label
    return string.format("%s: %s of %s (%d%%)", name, commas(g.have), commas(g.target),
                         math.floor(g.have / g.target * 100))
end

-- Says so, once per period and target, when a goal has been reached.
function goals_check()
    for _, g in ipairs(goals_progress()) do
        if g.have >= g.target then
            local told = setting(g.period, g.kind) .. "_told"
            local mark = g.since .. ":" .. g.target
            if snd_get_setting(told, "") ~= mark then
                snd_set_setting(told, mark, false)
                InfoNote("SnD: goal reached! ", goal_text(g))
            end
        end
    end
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

local function set_goal(period, kind, n)
    snd_set_setting(setting(period, kind), tostring(n), false)
end

function snd_goal_cmd(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower():gsub("%s+", " ")
    if arg == "window" or arg == "win" then
        if type(stats_popup_show) == "function" then stats_popup_show("goals") end
        return
    end
    if not get_current_char_id() then
        InfoNote("SnD: character not identified yet.")
        return
    end
    if arg == "" then
        local list = goals_progress()
        if #list == 0 then
            InfoNote("SnD: no goals set. For example: snd goal daily qp 200")
        end
        for _, g in ipairs(list) do InfoNote("SnD: ", goal_text(g)) end
        return
    end

    local clear = arg == "clear" and "" or arg:match("^clear (%a+)$")
    if clear and (clear == "" or clear == "daily" or clear == "weekly") then
        for _, period in ipairs(PERIODS) do
            if clear == "" or clear == period then
                for _, k in ipairs(KINDS) do set_goal(period, k.key, 0) end
            end
        end
        InfoNote("SnD: ", clear == "" and "all" or clear, " goals cleared.")
        if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
        return
    end

    local period, what, value = arg:match("^(%a+) (.-) ([%w,]+)$")
    local kind = what and WORDS[what]
    if (period ~= "daily" and period ~= "weekly") or not kind then
        UsageNote(USAGE)
        return
    end
    local n = 0
    if value ~= "off" and value ~= "clear" then
        local digits = value:gsub(",", "")
        n = digits:match("^%d+$") and tonumber(digits) or nil
        if not n then UsageNote(USAGE) return end
    end
    set_goal(period, kind, n)
    if n == 0 then
        InfoNote("SnD: ", period, " ", kind, " goal cleared.")
    else
        InfoNote("SnD: ", period, " ", kind, " goal set to ", commas(n), ".")
    end
    goals_check()
end
