-- history.lua
-- Activity history: recording, reward capture, display, and stats.
-- Depends on: constants.lua, util.lua, db.lua, characters.lua
--
-- History rows are per-character (char_id NOT NULL).
-- qp_base  = base QP reward from completing the activity.
-- qp_bonus = daily first-campaign bonus QP (captured from a separate trigger).
-- These are stored separately so average-QP stats are not inflated by the bonus.

-- ─── TIMING STATE ────────────────────────────────────────────────────────────
-- Tracks per-activity-type start times (for live elapsed display) and last
-- completion timestamps (for "Last: Xm Ys" display in the status bar).
-- Populated from the DB on load; kept in sync by history_start/history_end.

local _activity_start = {}   -- [htype] = Unix start_time of in-progress activity
local _last_complete  = {}   -- [htype] = Unix end_time of most recent COMPLETE row
local _last_duration  = {}   -- [htype] = duration in seconds of most recent COMPLETE row
local _panels = {}           -- [htype] = cached history_activity_panel() result

-- CP auto-fail threshold: Aardwolf cancels campaigns that are 7 days old.
local CP_TIMEOUT_SECS = 7 * 24 * 3600   -- 604800

-- ─── PENDING REWARD STATE ─────────────────────────────────────────────────────
-- Accumulated between trigger fires and consumed by history_end().

local _cp_qp_base    = 0
local _cp_qp_bonus   = 0
local _cp_tp         = 0
local _cp_trains     = 0
local _cp_pracs      = 0
local _cp_gold       = 0

local _quest_qp      = 0
local _quest_gold    = 0
local _quest_pracs   = 0
local _quest_trains  = 0
local _quest_tp      = 0

-- GQ reward accumulators: populated by reward triggers when _gq_reward_mode is
-- true (set by gq_reward_mode_on() inside gqmsg_winner when winner == you).
local _gq_qp         = 0
local _gq_tp         = 0
local _gq_trains     = 0
local _gq_pracs      = 0
local _gq_gold       = 0
local _gq_reward_mode = false

local function reset_cp_rewards()
    _cp_qp_base  = 0
    _cp_qp_bonus = 0
    _cp_tp       = 0
    _cp_trains   = 0
    _cp_pracs    = 0
    _cp_gold     = 0
end

local function reset_quest_rewards()
    _quest_qp     = 0
    _quest_gold   = 0
    _quest_pracs  = 0
    _quest_trains = 0
    _quest_tp     = 0
end

local function reset_gq_rewards()
    _gq_qp          = 0
    _gq_tp          = 0
    _gq_trains      = 0
    _gq_pracs       = 0
    _gq_gold        = 0
    _gq_reward_mode = false
end

-- Called by gqmsg_winner (XML) before the reward text arrives.
-- Routes subsequent reward trigger fires into GQ accumulators.
function gq_reward_mode_on()
    reset_gq_rewards()
    _gq_reward_mode, _gq_reward_closed = true, false
end

-- ─── HELPERS ──────────────────────────────────────────────────────────────────

local function type_to_string(t)
    if t == HISTORY_TYPE_QUEST    then return "quest"
    elseif t == HISTORY_TYPE_GQ   then return "gquest"
    elseif t == HISTORY_TYPE_CP   then return "campaign"
    end
    return "unknown"
end

local function status_to_string(s)
    if s == HISTORY_STATUS_IN_PROGRESS then return "in progress"
    elseif s == HISTORY_STATUS_COMPLETE then return "complete"
    elseif s == HISTORY_STATUS_TIMEOUT  then return "timeout"
    elseif s == HISTORY_STATUS_FAILED   then return "failed"
    elseif s == HISTORY_STATUS_RESET    then return "reset"
    elseif s == HISTORY_STATUS_SKIPPED  then return "skipped"
    end
    return "unknown"
end

-- ─── CORE RECORD OPS ─────────────────────────────────────────────────────────

-- ─── PERSONAL BEST ────────────────────────────────────────────────────────────
-- The fastest finished campaign and global quest at each level, per character,
-- from the history table. A run with no known start reads as zero seconds and
-- does not count.

local _pb_cache = {}

-- Row id of a run first seen part way through: how long it took is unknown.
local PB_UNSEEN = "snd_unseen_start_row"
local function unseen_row() return GetVariable and tonumber(GetVariable(PB_UNSEEN)) end

local function pb_on() return snd_get_setting("personal_best", "on") == "on" end

local function pb_where(char_id, htype)
    return " FROM history WHERE char_id = " .. tonumber(char_id) ..
           " AND type = " .. tonumber(htype) ..
           " AND status = " .. HISTORY_STATUS_COMPLETE ..
           " AND end_time > start_time AND level_taken > 0"
end

local function pb_query(sql)
    local rows = {}
    local db = db_open()
    local ok, err = pcall(function()
        for r in db:nrows(sql) do rows[#rows + 1] = r end
    end)
    db_close(db)
    if not ok then DebugNote("SnD: personal best: " .. tostring(err)) end
    return rows
end

-- Every level with a finished run: { { level, secs, n }, ... }.
function pb_list(htype)
    local char_id = get_current_char_id()
    if not char_id then return {} end
    return pb_query("SELECT level_taken AS level, MIN(end_time - start_time) AS secs, COUNT(*) AS n" ..
                    pb_where(char_id, htype) .. " GROUP BY level_taken ORDER BY level_taken")
end

-- The best time in seconds at a level, or nil. except: a history row to leave out.
function pb_best(htype, level, except)
    local char_id = get_current_char_id()
    if not char_id or not tonumber(level) then return nil end
    local r = pb_query("SELECT MIN(end_time - start_time) AS secs" .. pb_where(char_id, htype) ..
                       " AND level_taken = " .. tonumber(level) ..
                       (except and (" AND id <> " .. tonumber(except)) or ""))[1]
    return r and r.secs
end

-- What the window shows for "cp" or "gq": the level of the run under way (or
-- yours, if none), its best, and whether this run is ahead of it. Cached, since
-- the window redraws often; history_quickstats_invalidate() empties it.
function pb_line(kind)
    if not pb_on() then return nil end
    local htype = kind == "cp" and HISTORY_TYPE_CP or (kind == "gq" and HISTORY_TYPE_GQ)
    local char_id = htype and get_current_char_id()
    if not char_id then return nil end
    local here = tonumber(gmcp and gmcp("char.status.level")) or 0
    local key = char_id .. ":" .. htype .. ":" .. here
    local c = _pb_cache[key]
    if not c then
        local open = pb_query("SELECT id, level_taken, start_time FROM history WHERE char_id = " .. char_id ..
                              " AND type = " .. htype .. " AND status = " .. HISTORY_STATUS_IN_PROGRESS ..
                              " ORDER BY start_time DESC LIMIT 1")[1]
        local level = open and tonumber(open.level_taken) or here
        c = { level = level,
              start = open and open.id ~= unseen_row() and tonumber(open.start_time) or nil,
              best = level > 0 and pb_best(htype, level) or nil }
        _pb_cache[key] = c
    end
    if not c.best then return nil end
    local text = "Best at level " .. c.level .. ": " .. pace_clock(c.best)
    if not c.start then return text end
    local elapsed = os.time() - c.start
    if elapsed > c.best then return text .. ", passed " .. pace_clock(elapsed - c.best) .. " ago" end
    local left = type(eta_seconds) == "function" and eta_seconds(kind)
    if not left then return text end
    local margin = c.best - (elapsed + left)
    return text .. ", on course to " .. (margin >= 0 and "beat" or "miss") .. " it by " ..
           pace_clock(math.abs(margin))
end

-- Every level's best, for 'snd pace best' and the statistics window; arg: "",
-- "cp" or "gq". A report, or nil and a reason.
function pb_report(arg)
    local report = { title = "Personal bests by level", sections = {} }
    for _, k in ipairs({ { "cp", HISTORY_TYPE_CP, "Campaigns" }, { "gq", HISTORY_TYPE_GQ, "Global quests" } }) do
        if arg ~= "cp" and arg ~= "gq" or arg == k[1] then
            local sec = { heading = k[3], head = { "Level", "Best", "Finished" },
                          align = { "r", "r", "r" }, rows = {} }
            for _, r in ipairs(pb_list(k[2])) do
                sec.rows[#sec.rows + 1] = { tostring(r.level), pace_clock(r.secs), tostring(r.n) }
            end
            if #sec.rows > 0 then report.sections[#report.sections + 1] = sec end
        end
    end
    if #report.sections == 0 then return nil, "no finished runs on record yet." end
    return report
end

-- Open a new in-progress history row for the current character.
-- Cancels any existing in-progress row of the same type first so that
-- duplicate calls (e.g. replaying `gq info`) do not create orphaned rows.
-- unseen: it was already under way, so its duration will be recorded as unknown.
function history_start(history_type, unseen)
    history_type = tonumber(history_type)
    local char_id = get_current_char_id()
    if not char_id then
        DebugNote("SnD: history_start: no char_id yet, skipping")
        return
    end

    -- Before starting a new CP, check if the previous one timed out.
    if history_type == HISTORY_TYPE_CP then
        history_check_cp_timeout()
    end

    local level = tonumber(gmcp("char.status.level")) or 0
    local now   = os.time()

    local db = db_open()
    local ok, err = pcall(function()
        -- Cancel any previous in-progress row so re-runs don't orphan rows.
        dbcheck(db, db:exec(
            "UPDATE history SET status = " .. HISTORY_STATUS_RESET ..
            " WHERE char_id = " .. char_id ..
            " AND type = "      .. history_type ..
            " AND status = "    .. HISTORY_STATUS_IN_PROGRESS
        ), "history_start: cancel prior in-progress")

        dbcheck(db, db:exec(
            "INSERT INTO history (char_id, type, level_taken, start_time, status) VALUES (" ..
            char_id .. ", " ..
            history_type .. ", " ..
            level .. ", " ..
            tostring(now) .. ", " ..
            HISTORY_STATUS_IN_PROGRESS .. ")"
        ), "history_start")
        if unseen then SetVariable(PB_UNSEEN, tostring(db:last_insert_rowid())) end
    end)
    db_close(db)

    _pb_cache = {}
    if ok then
        _activity_start[history_type] = now
    else
        ErrorNote("SnD: history_start failed: " .. tostring(err))
    end
end

-- Close the most recent in-progress row of history_type with the given status
-- and reward values.
function history_end(history_type, status)
    history_type = tonumber(history_type)
    status       = tonumber(status)
    local char_id = get_current_char_id()
    if not char_id then return end

    local qp_base, qp_bonus, tp, trains, pracs, gold

    if history_type == HISTORY_TYPE_CP then
        qp_base  = _cp_qp_base
        qp_bonus = _cp_qp_bonus
        tp       = _cp_tp
        trains   = _cp_trains
        pracs    = _cp_pracs
        gold     = _cp_gold
        reset_cp_rewards()
    elseif history_type == HISTORY_TYPE_QUEST then
        qp_base  = _quest_qp
        qp_bonus = 0
        tp       = _quest_tp
        trains   = _quest_trains
        pracs    = _quest_pracs
        gold     = _quest_gold
        reset_quest_rewards()
    elseif history_type == HISTORY_TYPE_GQ then
        qp_base  = _gq_qp
        qp_bonus = 0
        tp       = _gq_tp
        trains   = _gq_trains
        pracs    = _gq_pracs
        gold     = _gq_gold
        reset_gq_rewards()
    else
        qp_base  = 0
        qp_bonus = 0
        tp       = 0
        trains   = 0
        pracs    = 0
        gold     = 0
    end

    local end_time       = os.time()
    local db             = db_open()
    local row_start_time = nil
    local row_id, row_level
    local ok, err = pcall(function()
        -- Find the most recent in-progress row for this type + character.
        local id = nil
        for row in db:nrows(
            "SELECT id, start_time, qp_bonus, level_taken FROM history " ..
            "WHERE char_id = " .. char_id ..
            " AND type = " .. history_type ..
            " AND status = " .. HISTORY_STATUS_IN_PROGRESS ..
            " ORDER BY start_time DESC LIMIT 1"
        ) do
            id             = row.id
            row_start_time = tonumber(row.start_time)
            row_id, row_level = id, tonumber(row.level_taken)
            -- A gquest's per-mob QP is already on the row.
            if history_type == HISTORY_TYPE_GQ then qp_bonus = tonumber(row.qp_bonus) or 0 end
        end

        if not id then
            -- No in-progress row: history_start() never ran for this activity,
            -- which is what happens when the plugin is installed or reloaded
            -- part way through one.
            if status ~= HISTORY_STATUS_COMPLETE then
                DebugNote("SnD: history_end: no in-progress row found for type " .. history_type)
                return
            end
            -- It completed and there are rewards to account for, so record it
            -- rather than dropping it. The start time is genuinely unknown, so
            -- use the end time and let the duration read as zero instead of
            -- inventing one.
            dbcheck(db, db:exec(
                "INSERT INTO history (char_id, type, level_taken, start_time, " ..
                "end_time, status, qp_base, qp_bonus, tp_rewards, train_rewards, " ..
                "prac_rewards, gold_rewards) VALUES (" ..
                char_id       .. ", " ..
                history_type  .. ", " ..
                (tonumber(gmcp("char.status.level")) or 0) .. ", " ..
                end_time      .. ", " ..
                end_time      .. ", " ..
                status        .. ", " ..
                qp_base       .. ", " ..
                qp_bonus      .. ", " ..
                tp            .. ", " ..
                trains        .. ", " ..
                pracs         .. ", " ..
                gold          .. ")"
            ), "history_end: record completion with no start row")
            InfoNote("SnD: Recorded a completed " .. type_to_string(history_type) ..
                     " that was already under way when S&D loaded (duration unknown).")
            return
        end

        -- A start that was not seen reads as zero seconds, like no row at all.
        if id == unseen_row() then row_start_time = nil end
        dbcheck(db, db:exec(
            "UPDATE history SET " ..
            (id == unseen_row() and ("start_time = " .. end_time .. ", ") or "") ..
            "end_time = "   .. end_time .. ", " ..
            "status = "     .. status    .. ", " ..
            "qp_base = "    .. qp_base   .. ", " ..
            "qp_bonus = "   .. qp_bonus  .. ", " ..
            "tp_rewards = " .. tp        .. ", " ..
            "train_rewards = " .. trains .. ", " ..
            "prac_rewards = "  .. pracs  .. ", " ..
            "gold_rewards = "  .. gold   ..
            " WHERE id = " .. id
        ), "history_end update")
    end)
    db_close(db)

    -- Update in-memory timing state.
    _activity_start[history_type] = nil
    if status == HISTORY_STATUS_COMPLETE then
        _last_complete[history_type] = end_time
        if row_start_time then
            _last_duration[history_type] = end_time - row_start_time
        end
    end

    if not ok then
        ErrorNote("SnD: history_end failed: " .. tostring(err))
    end
    -- Bust the quickstats cache so the window shows fresh totals next draw.
    if type(history_quickstats_invalidate) == "function" then
        history_quickstats_invalidate()
    end
    -- A first run at a level is not announced: there was nothing to beat.
    if ok and status == HISTORY_STATUS_COMPLETE and pb_on()
    and (history_type == HISTORY_TYPE_CP or history_type == HISTORY_TYPE_GQ)
    and row_start_time and end_time > row_start_time and (row_level or 0) > 0 then
        local secs, old = end_time - row_start_time, pb_best(history_type, row_level, row_id)
        if old and secs < old then
            InfoNote("SnD: New personal best! ", history_type == HISTORY_TYPE_CP and "Campaign" or "Global quest",
                     " at level ", row_level, " in ", pace_clock(secs), " (was ", pace_clock(old), ").")
        end
    end
    if ok and type(goals_check) == "function" then pcall(goals_check) end
    -- Notify the window to display the reward summary when activity completes.
    if ok and status == HISTORY_STATUS_COMPLETE
    and type(xg_show_reward) == "function" then
        local activity = (history_type == HISTORY_TYPE_CP)    and "cp"
                      or (history_type == HISTORY_TYPE_GQ)    and "gq"
                      or (history_type == HISTORY_TYPE_QUEST)  and "quest"
                      or nil
        if activity then
            xg_show_reward(activity, {
                qp            = qp_base,
                qp_bonus      = qp_bonus,
                tp            = tp,
                trains        = trains,
                pracs         = pracs,
                gold          = gold,
                duration_secs = row_start_time and (end_time - row_start_time) or 0,
            })
        end
    end
end

-- Convenience wrapper: capture quest rewards then close the quest row.
-- What the history table has no room for: the target and the QP breakdown.
-- A side table, so no schema migration and older modules are unaffected.
local QUEST_DETAILS_SQL =
    "CREATE TABLE IF NOT EXISTS quest_details (history_id INTEGER PRIMARY KEY, " ..
    "lucky_qp INTEGER, bonus_qp INTEGER, target TEXT, room TEXT, area TEXT)"

local function save_quest_details(d)
    local char_id = get_current_char_id()
    if not char_id then return end
    local function num(v) return tonumber(v) and tostring(tonumber(v)) or "NULL" end
    local function text(v) return v and fixsql(v) or "NULL" end
    local db = db_open()
    local ok, err = pcall(function()
        dbcheck(db, db:exec(QUEST_DETAILS_SQL), "quest_details: create")
        -- The row history_end() has just completed.
        dbcheck(db, db:exec(
            "INSERT OR REPLACE INTO quest_details " ..
            "SELECT id, " .. num(d.lucky) .. ", " .. num(d.bonus) .. ", " ..
            text(d.target) .. ", " .. text(d.room) .. ", " .. text(d.area) ..
            " FROM history WHERE char_id = " .. char_id ..
            " AND type = " .. HISTORY_TYPE_QUEST ..
            " AND status = " .. HISTORY_STATUS_COMPLETE ..
            " AND end_time >= " .. (os.time() - 5) ..
            " ORDER BY id DESC LIMIT 1"), "quest_details: insert")
    end)
    db_close(db)
    if not ok then ErrorNote("SnD: could not save quest details: " .. tostring(err)) end
    history_quickstats_invalidate()
end

function history_quest_end(status, qp, gold, pracs, trains, tp, details)
    if tonumber(status) == HISTORY_STATUS_COMPLETE then
        _quest_qp     = tonumber(qp)     or 0
        _quest_gold   = tonumber(gold)   or 0
        _quest_pracs  = tonumber(pracs)  or 0
        _quest_trains = tonumber(trains) or 0
        _quest_tp     = tonumber(tp)     or 0
    end
    history_end(HISTORY_TYPE_QUEST, status)
    if tonumber(status) == HISTORY_STATUS_COMPLETE and details then
        save_quest_details(details)
    end
end

-- ─── GQUEST LINES ─────────────────────────────────────────────────────────────
-- A gquest pays QP for each mob, then 'Reward of N ... added.' on finishing.

local _gq_kill_at, _gq_info_at = 0, 0

function history_gq_kill()
    _gq_kill_at = os.time()
end

-- "N quest points awarded.", just after a gquest mob dies. Written at once, so
-- it survives a reload and a gquest that is then lost.
function history_gq_mob_qp(name, line, wildcards)
    local qp, char_id = tonumber(wildcards.qp), get_current_char_id()
    if not qp or not char_id or os.time() - _gq_kill_at > 2 then return end
    _gq_kill_at = 0
    local db = db_open()
    local ok, err = pcall(function()
        dbcheck(db, db:exec(
            "UPDATE history SET qp_bonus = qp_bonus + " .. qp ..
            " WHERE char_id = " .. char_id .. " AND type = " .. HISTORY_TYPE_GQ ..
            " AND status = " .. HISTORY_STATUS_IN_PROGRESS), "history_gq_mob_qp")
    end)
    db_close(db)
    if not ok then ErrorNote("SnD: could not record gquest QP: " .. tostring(err)) end
    history_quickstats_invalidate()
    if type(goals_check) == "function" then pcall(goals_check) end
end

local _gq_reward_closed = false

-- A campaign's rewards share the wording and can follow in the same burst.
function history_gq_reward_stop()
    _gq_reward_closed = true
end

function history_gq_reward(name, line, wildcards)
    if not _gq_reward_mode or _gq_reward_closed then return end    -- a campaign's, say
    local n = tonumber((tostring(wildcards.amount):gsub(",", "")))
    local what = tostring(wildcards.what):lower()
    if not n then return end
    if     what:find("quest point")      then _gq_qp     = _gq_qp + n
    elseif what:find("gold")             then _gq_gold   = _gq_gold + n
    elseif what:find("trivia point")     then _gq_tp     = _gq_tp + n
    elseif what:find("training session") then _gq_trains = _gq_trains + n
    elseif what:find("practice")         then _gq_pracs  = _gq_pracs + n
    end
end

-- 'gq info' and 'cp info' print the same reward block; these tell them apart.
function history_gq_info_line() _gq_info_at = os.time() end
function history_cp_info_line() _gq_info_at = 0 end

local function in_gq_info()
    return not _gq_reward_mode and os.time() - _gq_info_at <= 2
end

-- ─── REWARD TRIGGERS ─────────────────────────────────────────────────────────
-- Called from XML trigger handlers; accumulate values for history_end().

-- GQ win and CP complete show the same reward output format.  When
-- _gq_reward_mode is true these functions route into the GQ accumulators so
-- both sets of rewards are tracked independently even if you are on a CP and
-- a GQ simultaneously.

function trigger_campaign_rewards_qp(name, line, wildcards, style)
    if in_gq_info() then return end
    if _gq_reward_mode then
        _gq_qp = tonumber(wildcards.qp) or 0
    else
        _cp_qp_base = tonumber(wildcards.qp) or 0
        snd_set_setting("cp_info_qp_reward", tostring(_cp_qp_base), false)
    end
end

function trigger_campaign_rewards_bonus_qp(name, line, wildcards, style)
    -- Bonus QP only applies to CP completion; ignore in GQ reward mode.
    if not _gq_reward_mode then
        _cp_qp_bonus = _cp_qp_bonus + (tonumber(wildcards.qp) or 0)
        snd_set_setting("cp_info_qp_reward",
            tostring(_cp_qp_base + _cp_qp_bonus), false)
    end
end

function trigger_campaign_rewards_gold(name, line, wildcards, style)
    if in_gq_info() then return end
    if _gq_reward_mode then
        _gq_gold = tonumber(wildcards.gold) or 0
    else
        _cp_gold = tonumber(wildcards.gold) or 0
        snd_set_setting("cp_info_gold_reward", tostring(_cp_gold), false)
    end
end

function trigger_campaign_rewards_trains(name, line, wildcards, style)
    if in_gq_info() then return end
    if _gq_reward_mode then
        _gq_trains = tonumber(wildcards.train) or 0
    else
        _cp_trains = tonumber(wildcards.train) or 0
        snd_set_setting("cp_info_train_reward", tostring(_cp_trains), false)
    end
end

function trigger_campaign_rewards_practices(name, line, wildcards, style)
    if in_gq_info() then return end
    if _gq_reward_mode then
        _gq_pracs = tonumber(wildcards.prac) or 0
    else
        _cp_pracs = tonumber(wildcards.prac) or 0
        snd_set_setting("cp_info_practices_reward", tostring(_cp_pracs), false)
    end
end

function trigger_campaign_rewards_tps(name, line, wildcards, style)
    if in_gq_info() then return end
    if _gq_reward_mode then
        _gq_tp = tonumber(wildcards.tp) or 0
    else
        _cp_tp = tonumber(wildcards.tp) or 0
        snd_set_setting("cp_info_tp_reward", tostring(_cp_tp), false)
    end
end

function trigger_quest_premonition(name, line, wildcards, style)
    -- GMCP fires before this text line: history_start() for the real quest has
    -- already reset the premonition row to RESET status and created a new
    -- in-progress row for the real quest.  Calling history_end(SKIPPED) here
    -- would incorrectly mark the real quest as skipped.  No action needed --
    -- history_start() cleanup is sufficient.
end

-- ─── DISPLAY ─────────────────────────────────────────────────────────────────

-- Print the last 20 history rows, optionally filtered by type.
-- history_type: HISTORY_TYPE_* constant or nil for all.
function history_print(history_type)
    local char_id = get_current_char_id()
    if not char_id then
        InfoNote("SnD: character not identified yet.")
        return
    end

    local where = "WHERE h.char_id = " .. char_id
    if history_type then
        where = where .. " AND h.type = " .. tostring(history_type)
    end

    local db  = db_open()
    local rows = {}
    for r in db:nrows(
        "SELECT h.type, h.level_taken, h.start_time, h.end_time, h.status, " ..
        "h.qp_base, h.qp_bonus, h.tp_rewards, h.train_rewards, " ..
        "h.prac_rewards, h.gold_rewards " ..
        "FROM history h " ..
        where ..
        " ORDER BY h.start_time DESC LIMIT 20"
    ) do
        local duration = (r.end_time and r.start_time)
            and (r.end_time - r.start_time) or 0

        local rewards = ""
        local total_qp = (r.qp_base or 0) + (r.qp_bonus or 0)
        if total_qp     > 0 then rewards = rewards .. total_qp      .. "qp " end
        if (r.tp_rewards    or 0) > 0 then rewards = rewards .. r.tp_rewards    .. "tp " end
        if (r.train_rewards or 0) > 0 then rewards = rewards .. r.train_rewards .. "tr " end
        if (r.prac_rewards  or 0) > 0 then rewards = rewards .. r.prac_rewards  .. "pr " end
        rewards = Trim(rewards)

        rows[#rows + 1] = {
            type        = type_to_string(r.type),
            level_taken = r.level_taken,
            started     = os.date("%Y-%m-%d %H:%M", r.start_time),
            duration    = duration,
            status      = status_to_string(r.status),
            rewards     = rewards,
        }
    end
    db_close(db)

    if #rows == 0 then
        InfoNote("SnD: No history to show.")
        return
    end

    local header = "| Type     | Level | Started          |    Duration | Status      | Rewards          |"
    local sep    = string.rep("-", #header)
    ColourNote("#E0E0E0", "", sep)
    ColourNote("#E0E0E0", "", header)
    ColourNote("#E0E0E0", "", sep)

    for i, v in ipairs(rows) do
        local dur_str = (v.status == "reset" or v.status == "skipped")
            and "N/A" or format_duration(v.duration)
        local bg   = (i % 2 == 0) and "#000040" or ""
        local line = string.format(
            "| %-8s | %5d | %-16s | %11s | %-11s | %-16s |",
            v.type, v.level_taken, v.started, dur_str, v.status, v.rewards
        )
        ColourNote("#E0E0E0", bg, line)
    end
    ColourNote("#E0E0E0", "", sep)
end

-- The tab a word on 'snd history' or 'snd stats' names, if any.
local WINDOW_TABS = {
    q = "quest", quest = "quest", cp = "cp", campaign = "cp", gq = "gq", gquest = "gq",
}

-- With 'win' among the words, opens the statistics window (on the tab named,
-- or the one the main window shows) and returns true: nothing is printed.
local function opened_in_window(...)
    local win, tab = false, nil
    for i = 1, select("#", ...) do
        local word = Trim(tostring(select(i, ...) or "")):lower()
        if word == "win" then win = true
        else tab = tab or WINDOW_TABS[word] end
    end
    if not win then return false end
    if type(hp_open) == "function" then
        hp_open(tab)
    else
        InfoNote("SnD: the statistics window needs the current plugin file; ",
                 "update Search_and_Destroy.xml and reload the plugin.")
    end
    return true
end

-- Alias handler: 'snd history [quest|gquest|campaign] [win]'
function alias_print_history(name, line, wildcards)
    if opened_in_window(wildcards.win1, wildcards.hist_type, wildcards.win) then return end
    local map = {
        q = HISTORY_TYPE_QUEST,  quest = HISTORY_TYPE_QUEST,
        gq = HISTORY_TYPE_GQ,    gquest = HISTORY_TYPE_GQ,
        cp = HISTORY_TYPE_CP,    campaign = HISTORY_TYPE_CP,
    }
    local arg = wildcards.hist_type
    arg = (arg and arg ~= "") and arg:gsub(" ", ""):lower() or nil
    history_print(arg and map[arg] or nil)
end

-- ─── TIMING PUBLIC API ───────────────────────────────────────────────────────

-- Seconds elapsed since the current in-progress activity of htype started,
-- or nil if no activity is in progress.  Works correctly after offline periods
-- because start_time is the original wall-clock timestamp.
function history_elapsed(htype)
    local st = _activity_start[tonumber(htype)]
    return st and (os.time() - st) or nil
end

-- Unix timestamp of the most recent COMPLETE row for htype, or nil.
function history_last_end(htype)
    return _last_complete[tonumber(htype)]
end

-- Duration in seconds of the most recent COMPLETE row for htype, or nil.
function history_last_duration(htype)
    return _last_duration[tonumber(htype)]
end

-- Mark any in-progress CP older than CP_TIMEOUT_SECS as FAILED.
-- Called on plugin load and before starting a new CP.
function history_check_cp_timeout()
    local char_id = get_current_char_id()
    if not char_id then return end
    local cutoff = os.time() - CP_TIMEOUT_SECS
    local db = db_open()
    pcall(function()
        db:exec(
            "UPDATE history SET status = " .. HISTORY_STATUS_FAILED ..
            " WHERE char_id = " .. char_id ..
            " AND type = "      .. HISTORY_TYPE_CP ..
            " AND status = "    .. HISTORY_STATUS_IN_PROGRESS ..
            " AND start_time <= " .. cutoff
        )
        if db:changes() > 0 then
            _activity_start[HISTORY_TYPE_CP] = nil
            InfoNote("SnD: In-progress campaign exceeded 7 days and was marked failed.")
            history_quickstats_invalidate()
        end
    end)
    db_close(db)
end

-- Start time of the latest campaign on record, if it was taken at this level and
-- never ended (still open, or timed out: a quit one has an end time), else nil.
function history_open_cp_start(level)
    local char_id = get_current_char_id()
    if not char_id then return nil end
    local start = nil
    local db = db_open()
    pcall(function()
        for row in db:nrows(
            "SELECT start_time, end_time, status, level_taken FROM history " ..
            "WHERE char_id = " .. char_id ..
            " AND type = " .. HISTORY_TYPE_CP ..
            " ORDER BY start_time DESC, id DESC LIMIT 1"
        ) do
            if row.level_taken == level and row.end_time == nil
            and (row.status == HISTORY_STATUS_IN_PROGRESS
                 or row.status == HISTORY_STATUS_FAILED) then
                start = tonumber(row.start_time)
            end
        end
    end)
    db_close(db)
    return start
end

-- Populate _activity_start and _last_complete from the DB on plugin load.
-- Must be called after the character is identified (get_current_char_id non-nil).
function history_init_timing()
    local char_id = get_current_char_id()
    if not char_id then return end

    -- First expire any timed-out CPs.
    history_check_cp_timeout()

    local db = db_open()
    pcall(function()
        -- Latest completion timestamp and duration per type. One pass: with a
        -- lone MAX(), SQLite takes the other columns from the row holding it.
        -- (A correlated subquery here froze every load on a long history.)
        for row in db:nrows(
            "SELECT type, MAX(end_time) AS last_end, " ..
            "(end_time - start_time) AS dur FROM history " ..
            "WHERE char_id = " .. char_id ..
            " AND status = "   .. HISTORY_STATUS_COMPLETE ..
            " AND end_time IS NOT NULL" ..
            " GROUP BY type"
        ) do
            local t = row.type
            _last_complete[t] = tonumber(row.last_end)
            if row.dur then _last_duration[t] = tonumber(row.dur) end
        end

        -- In-progress start times (one per type; latest wins).
        for row in db:nrows(
            "SELECT type, start_time FROM history " ..
            "WHERE char_id = " .. char_id ..
            " AND status = "   .. HISTORY_STATUS_IN_PROGRESS ..
            " GROUP BY type HAVING start_time = MAX(start_time)"
        ) do
            _activity_start[row.type] = tonumber(row.start_time)
        end
    end)
    db_close(db)
end

-- Return a lightweight summary for the window status bar.
-- Returns {total, avg_secs, min_secs} or nil when no data / DB unavailable.
-- Results are cached for STATS_CACHE_TTL seconds to avoid per-draw DB hits.
local _stats_cache     = {}
local STATS_CACHE_TTL  = 30

function history_quickstats(history_type)
    history_type = tonumber(history_type)
    if not history_type then return nil end

    local now   = os.time()
    local entry = _stats_cache[history_type]
    if entry and (now - entry.ts) < STATS_CACHE_TTL then
        return entry.data
    end

    local char_id = get_current_char_id()
    if not char_id then return nil end

    local result = nil
    local db = db_open()
    local ok = pcall(function()
        for r in db:nrows(
            "SELECT COUNT(*) AS total, " ..
            "ROUND(AVG(end_time - start_time)) AS avg_dur, " ..
            "MIN(end_time - start_time) AS min_dur " ..
            "FROM history WHERE char_id = " .. char_id ..
            " AND type = "   .. history_type ..
            " AND status = " .. HISTORY_STATUS_COMPLETE
        ) do
            result = r
        end
    end)
    db_close(db)

    local data = nil
    if ok and result and (result.total or 0) > 0 then
        data = {
            total    = result.total   or 0,
            avg_secs = result.avg_dur or 0,
            min_secs = result.min_dur or 0,
        }
    end
    _stats_cache[history_type] = { ts = now, data = data }
    return data
end

-- Invalidate the quickstats cache (call after history_end to ensure fresh data).
function history_quickstats_invalidate()
    _stats_cache = {}
    _panels = {}
    _pb_cache = {}
end

local STATS_SINCE = {
    [HISTORY_TYPE_QUEST] = "quest_stats_since",
    [HISTORY_TYPE_CP]    = "cp_stats_since",
    [HISTORY_TYPE_GQ]    = "gq_stats_since",
}

-- Everything the window's tiles show for one activity, for the current character:
--   { since = ts|nil, last = {...}|nil, totals = {...}, today = {...}, day = ts }
-- 'today' counts from local midnight ('day'), whatever has been reset.
-- Totals count from 'since': the last reset, or else the first quest on record.
-- The last quest is shown whether or not it predates a reset.
function history_activity_panel(htype)
    local char_id = get_current_char_id()
    if not char_id or not STATS_SINCE[htype] then return nil end
    local now = os.date("*t")
    local day = os.time({ year = now.year, month = now.month, day = now.day,
                          hour = 0, min = 0, sec = 0 })
    if _panels[htype] and _panels[htype].day == day then return _panels[htype] end

    local reset_at = tonumber(snd_get_setting(STATS_SINCE[htype], "")) or 0
    local mine     = " h.char_id = " .. char_id .. " AND h.type = " .. htype
    local done     = "h.status = " .. HISTORY_STATUS_COMPLETE
    local failed   = "h.status IN (" .. HISTORY_STATUS_FAILED .. ", " ..
                     HISTORY_STATUS_TIMEOUT .. ")"
    -- A zero duration means the start was never seen; leave it out of times.
    local timed    = done .. " AND h.end_time > h.start_time"

    local panel = { totals = {}, today = {}, day = day }
    local db = db_open()
    local ok, err = pcall(function()
        dbcheck(db, db:exec(QUEST_DETAILS_SQL), "quest_details: create")
        local from = " FROM history h LEFT JOIN quest_details d ON d.history_id = h.id WHERE" .. mine
        -- Fills 'into' with the figures from 'since' on, and returns when the
        -- earliest of them started.
        local function sum(into, since)
            -- An expired campaign is marked failed without an end time.
            local counted = from .. " AND COALESCE(h.end_time, h.start_time + " ..
                            CP_TIMEOUT_SECS .. ") >= " .. since ..
                            " AND (" .. done .. " OR " .. failed .. ")"
            local first
            for r in db:nrows(
                "SELECT MIN(h.start_time) AS first, " ..
                "TOTAL(" .. done .. ") AS done, TOTAL(" .. failed .. ") AS failed, " ..
                -- A lost gquest still paid for each mob killed.
                "TOTAL(CASE WHEN " .. done .. " OR h.type = " .. HISTORY_TYPE_GQ ..
                " THEN h.qp_base + h.qp_bonus END) AS qp, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.qp_base + h.qp_bonus END) AS done_qp, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.gold_rewards END) AS gold, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.train_rewards END) AS trains, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.prac_rewards END) AS pracs, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.tp_rewards END) AS tp, " ..
                "TOTAL(CASE WHEN " .. timed .. " THEN h.end_time - h.start_time END) AS total_secs, " ..
                "AVG(CASE WHEN " .. timed .. " THEN h.end_time - h.start_time END) AS avg_secs, " ..
                "MIN(CASE WHEN " .. timed .. " THEN h.end_time - h.start_time END) AS best_secs, " ..
                "TOTAL(CASE WHEN " .. done .. " THEN h.qp_bonus END) AS day_bonus, " ..
                "SUM(d.lucky_qp) AS lucky, SUM(d.bonus_qp) AS bonus, " ..
                "MIN(CASE WHEN d.history_id IS NOT NULL THEN h.end_time END) AS detail_since" ..
                counted
            ) do
                first = r.first
                for _, k in ipairs{ "done", "failed", "qp", "gold", "trains", "pracs", "tp",
                                    "total_secs", "avg_secs", "best_secs", "day_bonus",
                                    "lucky", "bonus", "detail_since", "done_qp" } do
                    into[k] = tonumber(r[k])
                end
                into.avg_qp = into.done > 0 and into.done_qp / into.done or nil
            end
            return first
        end
        local first = sum(panel.totals, reset_at)
        sum(panel.today, day)
        panel.since = reset_at > 0 and reset_at or tonumber(first)

        for r in db:nrows(
            "SELECT h.end_time, h.start_time, h.level_taken, " ..
            "h.qp_base + h.qp_bonus AS qp, " ..
            "h.gold_rewards AS gold, h.train_rewards AS trains, h.prac_rewards AS pracs, " ..
            "h.tp_rewards AS tp, d.target, d.room, d.area" ..
            from .. " AND " .. done .. " ORDER BY h.end_time DESC, h.id DESC LIMIT 1"
        ) do
            r.duration = r.end_time - r.start_time
            panel.last = r
        end
    end)
    db_close(db)

    if not ok then
        DebugNote("SnD: history_quest_panel failed: " .. tostring(err))
        return nil
    end
    _panels[htype] = panel
    return panel
end

function history_quest_panel()
    return history_activity_panel(HISTORY_TYPE_QUEST)
end

-- Start the totals again from now. No history is deleted.
function history_stats_reset(htype)
    if not STATS_SINCE[htype] then return end
    snd_set_setting(STATS_SINCE[htype], tostring(os.time()), false)
    history_quickstats_invalidate()
end

function history_quest_stats_reset()
    history_stats_reset(HISTORY_TYPE_QUEST)
end

-- Forget everything held for the current character: timings, cached stats and
-- rewards not yet written. history_init_timing() only ever adds to these.
function history_reset_state()
    for _, held in ipairs{ _activity_start, _last_complete, _last_duration } do
        for k in pairs(held) do held[k] = nil end
    end
    history_quickstats_invalidate()
    reset_cp_rewards()
    reset_quest_rewards()
    reset_gq_rewards()
end

-- ─── TIME RANGE PARSER ───────────────────────────────────────────────────────
-- Returns { since=ts, until_ts=ts_or_nil, label=string } or nil for all-time.
-- period   : "day" | "week" | "month" | "year"  (nil → all-time)
-- modifier : "last" | a number string | nil
local function parse_stats_range(period, modifier)
    if not period or period == "" then return nil end

    local now  = os.time()
    local t    = os.date("*t", now)
    local since, until_ts, label

    if period == "day" then
        local n = tonumber(modifier)
        if modifier == "last" then
            local today = os.time({year=t.year, month=t.month, day=t.day,   hour=0, min=0, sec=0})
            since    = today - 86400
            until_ts = today
            label    = "Yesterday"
        elseif n then
            since    = now - n * 86400
            until_ts = nil
            label    = "Last " .. n .. " day" .. (n == 1 and "" or "s")
        else
            since    = os.time({year=t.year, month=t.month, day=t.day, hour=0, min=0, sec=0})
            until_ts = nil
            label    = "Today"
        end

    elseif period == "week" then
        -- wday: 1=Sun … 7=Sat
        local days_back  = t.wday - 1
        local this_sun   = os.time({year=t.year, month=t.month, day=t.day - days_back,
                                    hour=0, min=0, sec=0})
        local n = tonumber(modifier)
        if modifier == "last" then
            since    = this_sun - 7 * 86400
            until_ts = this_sun
            label    = "Last week"
        elseif n then
            since    = now - n * 7 * 86400
            until_ts = nil
            label    = "Last " .. n .. " week" .. (n == 1 and "" or "s")
        else
            since    = this_sun
            until_ts = nil
            label    = "This week"
        end

    elseif period == "month" then
        local n = tonumber(modifier)
        if modifier == "last" then
            local pm = t.month - 1
            local py = t.year
            if pm < 1 then pm = 12; py = py - 1 end
            since    = os.time({year=py,    month=pm,      day=1, hour=0, min=0, sec=0})
            until_ts = os.time({year=t.year, month=t.month, day=1, hour=0, min=0, sec=0})
            label    = os.date("%B %Y", since)
        elseif n then
            -- Go back exactly n months from today; os.time normalizes month overflow
            local bt = os.date("*t", now)
            bt.month = bt.month - n
            since    = os.time(bt)
            until_ts = nil
            label    = "Last " .. n .. " month" .. (n == 1 and "" or "s")
        else
            since    = os.time({year=t.year, month=t.month, day=1, hour=0, min=0, sec=0})
            until_ts = nil
            label    = os.date("%B %Y")
        end

    elseif period == "year" then
        local n = tonumber(modifier)
        if n then
            local bt = os.date("*t", now)
            bt.year  = bt.year - n
            since    = os.time(bt)
            until_ts = nil
            label    = "Last " .. n .. " year" .. (n == 1 and "" or "s")
        elseif modifier == "last" then
            since    = os.time({year=t.year-1, month=1, day=1, hour=0, min=0, sec=0})
            until_ts = os.time({year=t.year,   month=1, day=1, hour=0, min=0, sec=0})
            label    = tostring(t.year - 1)
        else
            since    = os.time({year=t.year, month=1, day=1, hour=0, min=0, sec=0})
            until_ts = nil
            label    = tostring(t.year)
        end

    else
        return nil   -- unrecognized period → all-time
    end

    return { since = since, until_ts = until_ts, label = label }
end

-- ─── STATS BY LEVEL ──────────────────────────────────────────────────────────

-- Print per-level duration statistics for history_type (completed rows only).
-- Rows whose QP was really paid: completions, and lost gquests' mob kills.
local function pays_qp()
    return "(status = " .. HISTORY_STATUS_COMPLETE .. " OR (type = " .. HISTORY_TYPE_GQ ..
           " AND status IN (" .. HISTORY_STATUS_FAILED .. ", " .. HISTORY_STATUS_TIMEOUT .. ")))"
end

function history_stats(history_type, range)
    local PAYS_QP = pays_qp()
    local DONE = "CASE WHEN status = " .. HISTORY_STATUS_COMPLETE .. " THEN "
    history_type = tonumber(history_type)
    local char_id = get_current_char_id()
    if not char_id then
        InfoNote("SnD: character not identified yet.")
        return
    end

    -- Build optional time-window clause
    local time_clause = ""
    if range then
        time_clause = " AND start_time >= " .. range.since .. " "
        if range.until_ts then
            time_clause = time_clause .. " AND start_time < " .. range.until_ts .. " "
        end
    end

    local db   = db_open()
    local rows = {}
    for r in db:nrows(
        "SELECT level_taken, " ..
        "MIN(" .. DONE .. "end_time - start_time END) AS min_dur, " ..
        "ROUND(AVG(" .. DONE .. "end_time - start_time END)) AS avg_dur, " ..
        "MAX(" .. DONE .. "end_time - start_time END) AS max_dur, " ..
        "COUNT(" .. DONE .. "1 END) AS total, " ..
        "SUM(CASE WHEN " .. PAYS_QP .. " THEN qp_base + qp_bonus END) AS total_qp " ..
        "FROM history " ..
        "WHERE char_id = " .. char_id ..
        " AND type = " .. history_type ..
        " AND " .. PAYS_QP ..
        time_clause ..
        " GROUP BY level_taken " ..
        "ORDER BY level_taken"
    ) do
        rows[#rows + 1] = r
    end
    db_close(db)

    if #rows == 0 then
        InfoNote("SnD: No stats to show.")
        return
    end

    local type_name = (history_type == HISTORY_TYPE_QUEST)  and "Quest"
                   or (history_type == HISTORY_TYPE_CP)     and "Campaign"
                   or (history_type == HISTORY_TYPE_GQ)     and "Global Quest"
                   or "Activity"
    local period_label = range and range.label or "All time"

    local header = "| Level | Min Duration | Avg Duration | Max Duration | Count | Total QP |"
    local sep    = string.rep("-", #header)
    ColourNote("#E0E0E0", "", sep)
    ColourNote(NOTE_COLORS.INFO_HIGHLIGHT, "", string.format(
        " %s Stats  [%s]", type_name, period_label))
    ColourNote("#E0E0E0", "", header)
    ColourNote("#E0E0E0", "", sep)

    for i, v in ipairs(rows) do
        local bg   = (i % 2 == 0) and "#000040" or ""
        local line = string.format(
            "| %5d | %12s | %12s | %12s | %5d | %8d |",
            v.level_taken,
            format_duration(v.min_dur or 0),
            format_duration(v.avg_dur or 0),
            format_duration(v.max_dur or 0),
            v.total,
            v.total_qp or 0
        )
        ColourNote("#E0E0E0", bg, line)
    end
    ColourNote("#E0E0E0", "", sep)
end

-- Print a rolling 14-day daily summary across all characters.
function history_stats_over_time(range)
    -- Default to last 14 days when no range given
    local time_clause
    local period_label
    if range then
        time_clause  = " AND end_time >= " .. range.since .. " "
        if range.until_ts then
            time_clause = time_clause .. " AND end_time < " .. range.until_ts .. " "
        end
        period_label = range.label
    else
        time_clause  = " AND end_time >= STRFTIME('%s', DATE('now', '-14 day')) "
        period_label = "Last 14 days"
    end

    local PAYS_QP = pays_qp()
    local DONE = "CASE WHEN status = " .. HISTORY_STATUS_COMPLETE .. " THEN "
    local db   = db_open()
    local rows = {}
    for r in db:nrows(
        "SELECT " ..
        "DATE(end_time, 'unixepoch', 'localtime') AS day, " ..
        "COUNT(" .. DONE .. "CASE WHEN type = " .. HISTORY_TYPE_QUEST .. " THEN 1 END END) AS quests, " ..
        "COUNT(" .. DONE .. "CASE WHEN type = " .. HISTORY_TYPE_CP    .. " THEN 1 END END) AS campaigns, " ..
        "COUNT(" .. DONE .. "CASE WHEN type = " .. HISTORY_TYPE_GQ    .. " THEN 1 END END) AS gquests, " ..
        "SUM(qp_base + qp_bonus) AS total_qp, " ..
        "SUM(" .. DONE .. "tp_rewards END) AS total_tp, " ..
        "SUM(" .. DONE .. "train_rewards END) AS total_tr, " ..
        "SUM(" .. DONE .. "prac_rewards END) AS total_pr, " ..
        "SUM(" .. DONE .. "gold_rewards END) AS total_gold " ..
        "FROM history " ..
        "WHERE " .. PAYS_QP ..
        time_clause ..
        "GROUP BY day " ..
        "ORDER BY day DESC"
    ) do
        rows[#rows + 1] = r
    end
    db_close(db)

    if #rows == 0 then
        InfoNote("SnD: No stats to show.")
        return
    end

    local header = "| Day        | Quests | Campaigns | GQuests |   QP |  TP |  TR |  PR |    Gold |"
    local sep    = string.rep("-", #header)
    ColourNote("#E0E0E0", "", sep)
    ColourNote(NOTE_COLORS.INFO_HIGHLIGHT, "", string.format(
        " Activity Over Time  [%s]", period_label))
    ColourNote("#E0E0E0", "", header)
    ColourNote("#E0E0E0", "", sep)

    for i, v in ipairs(rows) do
        local bg   = (i % 2 == 0) and "#000040" or ""
        local line = string.format(
            "| %10s | %6d | %9d | %7d | %4d | %3d | %3d | %3d | %7d |",
            v.day, v.quests, v.campaigns, v.gquests or 0,
            v.total_qp or 0, v.total_tp or 0,
            v.total_tr or 0, v.total_pr or 0,
            v.total_gold or 0
        )
        ColourNote("#E0E0E0", bg, line)
    end
    ColourNote("#E0E0E0", "", sep)
end

-- Alias handler: 'snd stats quest|campaign|gquest|overtime|areas [period [N|last]]'
function alias_print_stats(name, line, wildcards)
    if opened_in_window(wildcards.arg1, wildcards.arg2, wildcards.arg3, wildcards.arg4) then
        return
    end
    local arg1 = Trim(wildcards.arg1 or ""):lower()
    local arg2 = Trim(wildcards.arg2 or ""):lower()
    local arg3 = Trim(wildcards.arg3 or ""):lower()

    if arg1 == "overtime" then
        local range = parse_stats_range(arg2 ~= "" and arg2 or nil,
                                        arg3 ~= "" and arg3 or nil)
        history_stats_over_time(range)
        return
    elseif arg1 == "areas" then
        history_stats_areas()
        return
    end

    local history_type
    if     arg1 == "quest"    then history_type = HISTORY_TYPE_QUEST
    elseif arg1 == "campaign" then history_type = HISTORY_TYPE_CP
    elseif arg1 == "gquest"   then history_type = HISTORY_TYPE_GQ
    else
        UsageNote("SnD: Usage: snd stats <quest|campaign|gquest|overtime|areas> [day|week|month|year [N|last]]")
        return
    end

    local range = parse_stats_range(arg2 ~= "" and arg2 or nil,
                                    arg3 ~= "" and arg3 or nil)
    history_stats(history_type, range)
end

-- ─── SESSION SUMMARY ─────────────────────────────────────────────────────────

-- Print a summary of activity since the plugin loaded (snd_session_start).
function session_summary()
    local char_id = get_current_char_id()
    if not char_id then
        InfoNote("SnD: Character not identified yet.")
        return
    end

    local start_time = snd_session_start or 0

    local db  = db_open()
    local row = nil
    for r in db:nrows(
        "SELECT " ..
        "COUNT(CASE WHEN type=" .. HISTORY_TYPE_QUEST ..
            " AND status=" .. HISTORY_STATUS_COMPLETE .. " THEN 1 END) AS quests, " ..
        "COUNT(CASE WHEN type=" .. HISTORY_TYPE_CP ..
            " AND status=" .. HISTORY_STATUS_COMPLETE .. " THEN 1 END) AS campaigns, " ..
        "COUNT(CASE WHEN type=" .. HISTORY_TYPE_GQ ..
            " AND status=" .. HISTORY_STATUS_COMPLETE .. " THEN 1 END) AS gquests_won, " ..
        "COUNT(CASE WHEN type=" .. HISTORY_TYPE_GQ .. " THEN 1 END) AS gquests_total, " ..
        "SUM(CASE WHEN " .. pays_qp() .. " THEN qp_base+qp_bonus ELSE 0 END) AS total_qp, " ..
        "SUM(CASE WHEN status=" .. HISTORY_STATUS_COMPLETE ..
            " THEN tp_rewards ELSE 0 END) AS total_tp, " ..
        "SUM(CASE WHEN status=" .. HISTORY_STATUS_COMPLETE ..
            " THEN train_rewards ELSE 0 END) AS total_tr, " ..
        "SUM(CASE WHEN status=" .. HISTORY_STATUS_COMPLETE ..
            " THEN prac_rewards ELSE 0 END) AS total_pr, " ..
        "SUM(CASE WHEN status=" .. HISTORY_STATUS_COMPLETE ..
            " THEN gold_rewards ELSE 0 END) AS total_gold " ..
        "FROM history " ..
        "WHERE char_id=" .. char_id ..
        " AND start_time >= " .. start_time
    ) do
        row = r
    end
    db_close(db)

    local none = not row or
        ((row.quests or 0) == 0 and (row.campaigns or 0) == 0 and (row.gquests_total or 0) == 0)
    if none then
        InfoNote("SnD: No activity recorded this session.")
        return
    end

    local dur = os.time() - start_time
    local sep = string.rep("-", 52)
    ColourNote("#E0E0E0", "", sep)
    ColourNote(NOTE_COLORS.INFO_HIGHLIGHT, "", " Search & Destroy — Session Summary")
    ColourNote("#E0E0E0", "", sep)
    ColourNote("#E0E0E0", "", string.format(" Session time  : %s",  format_duration(dur)))
    ColourNote("#E0E0E0", "", string.format(" Campaigns     : %d",  row.campaigns    or 0))
    ColourNote("#E0E0E0", "", string.format(" Quests        : %d",  row.quests       or 0))
    ColourNote("#E0E0E0", "", string.format(" Global Quests : %d won / %d entered",
        row.gquests_won or 0, row.gquests_total or 0))
    ColourNote("#E0E0E0", "", sep)
    ColourNote("#E0E0E0", "", string.format(" Quest Points  : %d",  row.total_qp  or 0))
    ColourNote("#E0E0E0", "", string.format(" Trivia Points : %d",  row.total_tp  or 0))
    ColourNote("#E0E0E0", "", string.format(" Trains        : %d",  row.total_tr  or 0))
    ColourNote("#E0E0E0", "", string.format(" Practices     : %d",  row.total_pr  or 0))
    ColourNote("#E0E0E0", "", string.format(" Gold          : %d",  row.total_gold or 0))
    ColourNote("#E0E0E0", "", sep)
end

function alias_session_summary(name, line, wildcards)
    session_summary()
end

-- ─── AREA KILL HEATMAP ────────────────────────────────────────────────────────

-- Print the top 30 areas by accumulated kill count (global across all chars).
function history_stats_areas()
    local db   = db_open()
    local rows = {}
    for r in db:nrows(
        "SELECT zone, SUM(kill_count) AS kills, COUNT(*) AS mobs " ..
        "FROM mob_kills " ..
        "GROUP BY zone " ..
        "ORDER BY kills DESC " ..
        "LIMIT 30"
    ) do
        rows[#rows + 1] = r
    end
    db_close(db)

    if #rows == 0 then
        InfoNote("SnD: No area kill data to show yet.")
        return
    end

    local header = "| Area                     | Total Kills | Distinct Mobs |"
    local sep    = string.rep("-", #header)
    ColourNote("#E0E0E0", "", sep)
    ColourNote(NOTE_COLORS.INFO_HIGHLIGHT, "", " Most-visited areas by kill count (all characters)")
    ColourNote("#E0E0E0", "", sep)
    ColourNote("#E0E0E0", "", header)
    ColourNote("#E0E0E0", "", sep)

    for i, v in ipairs(rows) do
        local bg   = (i % 2 == 0) and "#000040" or ""
        local line = string.format(
            "| %-24s | %11d | %13d |",
            ellipsify(tostring(v.zone), 24),
            v.kills or 0,
            v.mobs  or 0
        )
        ColourNote("#E0E0E0", bg, line)
    end
    ColourNote("#E0E0E0", "", sep)
end

-- ─── CP DIFFICULTY PREDICTION ─────────────────────────────────────────────────

-- Print an estimated duration for the current campaign based on history,
-- if enough data exists (minimum 3 completed CPs at this level).
-- Called from cp_check_end in targets.lua after the target list is built.
function print_cp_prediction()
    local char_id = get_current_char_id()
    if not char_id then return end

    -- cp_info_level is a NUMBER initialised to 0, and 0 is truthy in Lua, so
    -- `tonumber(cp_info_level) or <fallback>` never reaches the fallback --
    -- it returns 0 and the guard below then silently skipped the prediction
    -- in exactly the case the fallback existed for. Test the value, not nil.
    local level = tonumber(cp_info_level) or 0
    if level <= 0 then
        level = tonumber(gmcp("char.status.level")) or 0
    end
    if level <= 0 then return end

    local db  = db_open()
    local row = nil
    for r in db:nrows(
        "SELECT COUNT(*) AS n, " ..
        "ROUND(AVG(end_time - start_time)) AS avg_dur, " ..
        "MIN(end_time - start_time) AS min_dur, " ..
        "MAX(end_time - start_time) AS max_dur " ..
        "FROM history " ..
        "WHERE char_id = " .. char_id ..
        " AND type = "     .. HISTORY_TYPE_CP ..
        " AND status = "   .. HISTORY_STATUS_COMPLETE ..
        " AND level_taken = " .. level
    ) do
        row = r
    end
    db_close(db)

    if not row or (row.n or 0) < 3 then return end

    InfoNote(string.format(
        "SnD: Level %d CP history — Avg: %s  Best: %s  Worst: %s  (%d CPs)",
        level,
        format_duration(row.avg_dur or 0),
        format_duration(row.min_dur or 0),
        format_duration(row.max_dur or 0),
        row.n
    ))
end

-- ─── PACE ─────────────────────────────────────────────────────────────────────
--
-- How long targets take. Every target finished on a campaign or global quest
-- is stored with the seconds since the one before it, and 'snd pace' shows the
-- average overall and by area. The first kill after a break (more than ten
-- minutes since the last) only starts the clock: it was not the previous
-- target's doing.

local PACE_MAX_GAP = 600
local PACE_KEEP    = 5000
local PACE_TARGETS_SHOWN = 8
local _pace_last   = {}     -- activity -> time of its last kill
local _pace_writes = 0

-- zone is the target's main area and alts its other candidates: the kill is
-- filed under the one you are in.
function pace_record_kill(activity, zone, mob, alts)
    local kind = activity == "gq" and "gq" or (activity == "cp" and "cp" or nil)
    if not kind or not zone or not mob then return end
    local here = current_room and current_room.arid
    if here and here ~= "" then
        if zone == "-1" then zone = here end
        for _, a in ipairs(alts or {}) do
            if a.arid == here then zone = here end
        end
    end
    -- Taken even when no row is written, so it cannot pass to a later kill.
    local fight = type(grind_target_fight) == "function" and grind_target_fight(mob) or nil
    local now, prev = os.time(), _pace_last[kind]
    _pace_last[kind] = now
    if not prev then return end
    local secs = now - prev
    if secs < 1 or secs > PACE_MAX_GAP then return end
    local char_id = get_current_char_id and get_current_char_id()
    local db = db_open()
    db:exec(string.format(
        "INSERT INTO target_pace (char_id, kind, zone, mob, secs, at%s) VALUES (%s, %s, %s, %s, %d, %d%s)",
        fight and ", fight" or "", char_id and tostring(tonumber(char_id)) or "NULL",
        fixsql(kind), fixsql(zone), fixsql(mob), secs, now, fight and string.format(", %d", fight) or ""))
    _pace_writes = _pace_writes + 1
    if _pace_writes % 200 == 0 then
        db:exec("DELETE FROM target_pace WHERE id NOT IN (SELECT id FROM target_pace ORDER BY id DESC LIMIT " ..
                PACE_KEEP .. ")")
    end
    db_close(db)
    if type(eta_reset) == "function" then eta_reset() end
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

function pace_clock(secs)
    secs = math.floor((secs or 0) + 0.5)
    return string.format("%d:%02d", math.floor(secs / 60), secs % 60)
end

-- The pace figures as a report (see stats_report_lines in util.lua), or nil
-- and a reason.  arg: "", "cp", "gq" or "areas".
-- Start the pace figures again from now; nothing is deleted.
function pace_reset()
    SetVariable("snd_pace_reset_at", tostring(os.time()))
    if type(eta_reset) == "function" then eta_reset() end
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

-- opts (optional): { full = every area, limit = the N slowest, current = an
-- area to always show }.
function pace_report(arg, opts)
    if opts == true then opts = { full = true } end
    opts = opts or {}
    local full = opts.full
    arg = tostring(arg or ""):lower()
    local kind = (arg == "cp" or arg == "gq") and arg or nil
    local char_id = get_current_char_id and get_current_char_id()
    local who = char_id and (" AND char_id = " .. tonumber(char_id)) or ""
    who = who .. " AND at >= " .. (tonumber(GetVariable and GetVariable("snd_pace_reset_at")) or 0)
    local db = db_open()
    local totals = {}
    for r in db:nrows("SELECT kind, COUNT(*) AS n, AVG(secs) AS avg, MIN(secs) AS lo, MAX(secs) AS hi " ..
                      "FROM target_pace WHERE 1=1" .. who .. " GROUP BY kind ORDER BY kind") do
        totals[#totals + 1] = r
    end
    local etas = {}
    if type(eta_text) == "function" then
        for _, k in ipairs{ "cp", "gq" } do
            local eta = (not kind or kind == k) and eta_text(k)
            if eta then etas[#etas + 1] = { k, eta } end
        end
    end
    local bests = {}
    for _, k in ipairs{ "cp", "gq" } do
        local text = (not kind or kind == k) and pb_line(k)
        if text then bests[#bests + 1] = (k == "cp" and "Campaigns. " or "Global quests. ") .. text end
    end
    if #totals == 0 and #etas == 0 and #bests == 0 then
        db_close(db)
        return nil, "no pace data yet. It builds up as you finish targets on campaigns and global quests."
    end
    local report = { title = "Pace: time between finished targets", sections = {} }
    local sec = { head = { "Kind", "Targets", "Average", "Fastest", "Slowest", "Per hour" },
                  align = { "l", "r", "r", "r", "r", "r" }, rows = {} }
    for _, t in ipairs(totals) do
        local per_hour = (t.avg or 0) > 0 and (3600 / t.avg) or 0
        sec.rows[#sec.rows + 1] = { t.kind == "cp" and "cp" or "gq", tostring(t.n), pace_clock(t.avg),
                                    pace_clock(t.lo), pace_clock(t.hi), string.format("~%d", per_hour) }
    end
    if #totals > 0 then report.sections[1] = sec end
    for _, text in ipairs(bests) do
        report.sections[#report.sections + 1] = { rows = {}, heading = text }
    end
    for _, e in ipairs(etas) do
        local k = e[1]
        report.sections[#report.sections + 1] = { rows = {},
            heading = (k == "cp" and "This campaign: " or "This global quest: ") .. e[2] }
        -- Only targets with fight times of their own: an area or overall
        -- average repeated down the list would say nothing.
        local s3 = { head = { "Target", "Area", "Fight" }, align = { "l", "l", "r" }, rows = {} }
        local seen = {}
        for _, t in ipairs(eta_targets(k)) do
            local secs, source = eta_combat(t.mob, t.arid, t.alts)
            local name = tostring(t.mob)
            if source == "mob" and not seen[name] and #s3.rows < PACE_TARGETS_SHOWN then
                seen[name] = true
                local area = (t.arid and t.arid ~= "-1") and tostring(t.arid) or "?"
                s3.rows[#s3.rows + 1] = { ellipsify(name, 30), ellipsify(area, 16), pace_clock(secs) }
            end
        end
        if #s3.rows > 0 then report.sections[#report.sections + 1] = s3 end
    end
    local kind_sql = kind and (" AND kind = " .. fixsql(kind)) or ""
    local rows = {}
    for r in db:nrows("SELECT zone, COUNT(*) AS n, AVG(secs) AS avg FROM target_pace WHERE 1=1" ..
                      who .. kind_sql .. " GROUP BY zone HAVING n >= 3 ORDER BY avg DESC") do
        rows[#rows + 1] = r
    end
    local here_row
    if opts.current then
        for r in db:nrows("SELECT zone, COUNT(*) AS n, AVG(secs) AS avg FROM target_pace WHERE zone = " ..
                          fixsql(opts.current) .. who .. kind_sql .. " GROUP BY zone") do
            here_row = r
        end
    end
    db_close(db)
    if #totals == 0 then return report end
    if #rows == 0 and not here_row then
        report.footer = "areas appear here once you have three targets in them."
        return report
    end
    local function area_section(heading, list)
        local s2 = { heading = heading, head = { "Area", "Targets", "Time per target" },
                     align = { "l", "r", "r" }, rows = {}, keys = {} }
        for _, r in ipairs(list) do
            local here = opts.current and r.zone == opts.current
            s2.keys[#s2.keys + 1] = r.zone
            s2.rows[#s2.rows + 1] = { ellipsify(tostring(r.zone), 24) .. (here and " (here)" or ""),
                                      tostring(r.n), pace_clock(r.avg) }
        end
        return s2
    end
    local suffix = kind and (" (" .. kind .. ")") or ""
    if opts.limit and not full then
        local slow, present = {}, false
        for i = 1, math.min(opts.limit, #rows) do
            slow[#slow + 1] = rows[i]
            present = present or rows[i].zone == opts.current
        end
        if here_row and not present then slow[#slow + 1] = here_row end
        report.sections[#report.sections + 1] = area_section("Slowest " .. opts.limit .. " areas" .. suffix, slow)
    elseif arg == "areas" or full then
        report.sections[#report.sections + 1] = area_section("Every area, slowest first" .. suffix, rows)
    else
        local show, slow, fast = 8, {}, {}
        for i = 1, math.min(show, #rows) do slow[#slow + 1] = rows[i] end
        report.sections[#report.sections + 1] = area_section("Slowest areas" .. suffix, slow)
        if #rows > show then
            for i = #rows, math.max(show + 1, #rows - 4), -1 do fast[#fast + 1] = rows[i] end
            report.sections[#report.sections + 1] = area_section("Fastest areas" .. suffix, fast)
        end
    end
    report.footer = "'snd pace areas' lists them all; 'snd pace cp' or 'snd pace gq' narrows it; " ..
                    "'snd pace window' opens it in a window. Gaps over ten minutes are left out."
    return report
end

-- 'snd pace [cp|gq|areas|window]'
function snd_pace(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower()
    local win = arg == "window" or arg == "win"
    if win then arg = "" end
    if arg == "reset" then
        pace_reset()
        InfoNote("SnD: pace figures start again from now. The targets so far are kept, just not counted.")
        return
    end
    local best = arg:match("^best%s*(%a*)$")
    if best and (best == "" or best == "cp" or best == "gq") then
        local report, why = pb_report(best)
        if report then stats_report_print(report) else InfoNote("SnD: " .. why) end
        return
    end
    if arg ~= "" and arg ~= "areas" and arg ~= "cp" and arg ~= "gq" then
        UsageNote("SnD: Usage: snd pace [cp|gq|areas|best [cp|gq]|window|reset]")
        return
    end
    if win and type(stats_popup_show) == "function" then
        stats_popup_show("pace", arg)
        return
    end
    local report, why = pace_report(arg)
    if not report then InfoNote("SnD: " .. why) return end
    stats_report_print(report)
end
