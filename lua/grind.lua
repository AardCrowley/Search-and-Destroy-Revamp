-- grind.lua (Search & Destroy)
-- Grinding statistics: every kill is stored with the exp and gold it gave and
-- how long the fight and the wait since the last kill took.  'snd grind'
-- shows totals and rates, 'snd grind areas' ranks areas by exp/hour,
-- 'snd grind gold' by gold/hour, and 'snd grind <area>' gives the spread
-- (average, deviation, shortest, longest, a histogram of fight times).
-- Add 'window' to any of them to see it in the stats window.
-- Dependencies: util.lua (stats_report_*), history.lua (pace_clock),
-- db.lua (grind_kills table), characters.lua (get_current_char_id).

local GRIND_MAX_GAP = 600      -- a longer wait is a break, not part of the pace
local GRIND_KEEP    = 20000
local GRIND_GOLD_WINDOW = 5    -- gold from a corpse belongs to a kill this recent
local GRIND_FIGHT_IDLE  = 30   -- no damage for this long ends a fight

local _fight_start = nil
local _fight_hit   = nil     -- time of the last damage line
local _fight_room  = nil
local _last_kill   = nil
local _last_id     = nil
local _last_at     = 0
local _writes      = 0

-- A fight that ended without an exp line (fled, died, someone else finished
-- it) must not lend its start time to the next one. The mob name is not
-- compared: area attacks hit several mobs in one fight.
local function fight_over(now)
    return not _fight_start or now - _fight_hit > GRIND_FIGHT_IDLE
        or _fight_room ~= (current_room and current_room.rmid)
end

-- One clock per mob name, for the campaign and gquest target times: gquest
-- kills give no exp line, so the fight's clock above can span several of them.
local _mob_fights = {}

local function mob_over(f, now)
    return now - f.hit > GRIND_FIGHT_IDLE or f.room ~= (current_room and current_room.rmid)
        or (f.done and now - f.done > GRIND_GOLD_WINDOW)
end

-- Seconds the fight with this target took, or nil when none was seen. Works
-- whether the exp line has arrived yet or not; each fight is handed out once.
function grind_target_fight(mob)
    local name, now = tostring(mob):lower(), os.time()
    local f = _mob_fights[name]
    _mob_fights[name] = nil
    if not f or mob_over(f, now) then return nil end
    return math.max(0, (f.done or now) - f.start)
end

-- Called on every damage line: the first one of a fight starts its clock.
function grind_fight_begin(mob)
    local now = os.time()
    if mob then
        local name = tostring(mob):lower()
        local f = _mob_fights[name]
        if not f or f.done or mob_over(f, now) then
            f = { start = now, room = current_room and current_room.rmid }
            _mob_fights[name] = f
        end
        f.hit = now
    end
    if fight_over(now) then
        _fight_start, _fight_room = now, current_room and current_room.rmid
    end
    _fight_hit = now
end

-- "You receive 120+30 experience points.": 120 is the mob's exp, the rest is
-- the double-exp part.  Returns the total and that part.  Rare-kill and
-- daily-blessing exp arrive on lines of their own (grind_bonus_exp), so each
-- kind of exp is kept apart: they come and go (rare only when an area has been
-- left alone, double only while it is on, blessing only while kills remain)
-- and would otherwise skew every average.
local function exp_parts(line)
    if tostring(line):find("^You don't receive") then return 0, 0 end
    local first, bonus = true, 0
    local base = 0
    for n in tostring(line):gmatch("%d+") do
        if first then base, first = tonumber(n), false else bonus = bonus + tonumber(n) end
    end
    return base + bonus, bonus
end

-- A kill: the exp line arrived.  mob is who you were last fighting.
function grind_record_kill(line, mob)
    local now = os.time()
    local started = not fight_over(now) and _fight_start or now
    _fight_start = nil
    if not mob or mob == "" then return end
    local f = _mob_fights[tostring(mob):lower()]
    if f and not f.done then f.done = now end
    local zone = current_room and current_room.arid
    if not zone or zone == "" then return end
    local exp_total, bonus = exp_parts(line)
    local gap = _last_kill and (now - _last_kill) or nil
    if gap and (gap < 0 or gap > GRIND_MAX_GAP) then gap = nil end
    _last_kill = now
    local char_id = get_current_char_id and get_current_char_id()
    local level = tonumber(gmcp and gmcp("char.status.level") or nil) or tonumber(gmcp and gmcp("char.base.level") or nil)
    local align = tonumber(gmcp and gmcp("char.status.align") or nil)
    local db = db_open()
    db:exec(string.format(
        "INSERT INTO grind_kills (char_id, zone, mob, level, align, exp, bonus, dbl, gold, secs, gap, at) VALUES (%s, %s, %s, %s, %s, %d, %d, %d, 0, %d, %s, %d)",
        char_id and tostring(tonumber(char_id)) or "NULL", fixsql(zone), fixsql(mob),
        level and tostring(level) or "NULL", align and tostring(align) or "NULL", exp_total, bonus, bonus, math.max(0, now - started),
        gap and tostring(gap) or "NULL", now))
    _last_id = db:last_insert_rowid()
    _last_at = now
    _writes = _writes + 1
    if _writes % 500 == 1 then    -- the first kill of a session, too
        db:exec("DELETE FROM grind_kills WHERE id NOT IN (SELECT id FROM grind_kills ORDER BY id DESC LIMIT " ..
                GRIND_KEEP .. ")")
    end
    db_close(db)
    if type(eta_reset) == "function" then eta_reset() end
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

-- Gold that follows a kill, all counted toward it:
--   You get 2,191 gold coins from the shunned corpse of a fruit fly.
--   The Revolution gives you 103 gold coins for the shunned corpse of a fruit fly.
--   Dunder splits 120 gold coins. Your share is 40 gold.
-- The amount is the first capture of each trigger.
function grind_gold(name, line, wildcards)
    if not _last_id or os.time() - _last_at > GRIND_GOLD_WINDOW then return end
    local amount = tonumber((tostring(wildcards and wildcards[1] or ""):gsub(",", "")))
    if not amount then return end
    local db = db_open()
    db:exec(string.format("UPDATE grind_kills SET gold = gold + %d WHERE id = %d", amount, _last_id))
    db_close(db)
    if type(goals_check) == "function" then pcall(goals_check) end
end

-- Daily-blessing gold is added to the corpse, so the autoloot line already
-- includes it; it is only noted here so the gold rates can leave it out:
--   Your daily blessing added 40 gold to the corpse.
function grind_gold_bonus(name, line, wildcards)
    if not _last_id or os.time() - _last_at > GRIND_GOLD_WINDOW then return end
    local amount = tonumber((tostring(wildcards and wildcards[1] or ""):gsub(",", "")))
    if not amount then return end
    local db = db_open()
    db:exec(string.format("UPDATE grind_kills SET gold_bonus = gold_bonus + %d WHERE id = %d",
        amount, _last_id))
    db_close(db)
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

-- Exp that follows the exp line, all of it bonus, each kind kept apart:
--   You receive 22 'rare kill' experience bonus.                    (rare)
--   You receive 15 bonus experience points from your daily blessing. (blessing)
--   You receive 40 bonus experience points.                         (double)
function grind_bonus_exp(name, line, wildcards)
    if not _last_id or os.time() - _last_at > GRIND_GOLD_WINDOW then return end
    local amount = tonumber((tostring(wildcards and wildcards[1] or ""):gsub(",", "")))
    if not amount then return end
    local l = tostring(line):lower()
    local col = l:find("rare kill", 1, true) and "rare" or (l:find("daily blessing", 1, true) and "blessing" or "dbl")
    local db = db_open()
    db:exec(string.format("UPDATE grind_kills SET exp = exp + %d, bonus = bonus + %d, %s = %s + %d WHERE id = %d",
        amount, amount, col, col, amount, _last_id))
    db_close(db)
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

-- Start the figures again from now.  Nothing is deleted: kills before the
-- moment of the reset are just left out.
function grind_reset()
    SetVariable("snd_grind_reset_at", tostring(os.time()))
    if type(stats_popup_refresh) == "function" then pcall(stats_popup_refresh) end
end

local function reset_at()
    return tonumber(GetVariable and GetVariable("snd_grind_reset_at")) or 0
end

-- ─── The arithmetic (pure, so it can be tested) ──────────────────────────────

local function mean(list)
    if #list == 0 then return 0 end
    local s = 0
    for _, v in ipairs(list) do s = s + v end
    return s / #list
end

local function stddev(list)
    if #list < 2 then return 0 end
    local m, s = mean(list), 0
    for _, v in ipairs(list) do s = s + (v - m) ^ 2 end
    return math.sqrt(s / (#list - 1))
end

local function median(list)
    if #list == 0 then return 0 end
    local c = {}
    for i, v in ipairs(list) do c[i] = v end
    table.sort(c)
    local n = #c
    return n % 2 == 1 and c[(n + 1) / 2] or (c[n / 2] + c[n / 2 + 1]) / 2
end

-- rows: { exp=, bonus=, gold=, secs=, gap= }.  Rates use only the kills that
-- have a gap, so time spent away is never counted.  The hourly exp excludes
-- bonus (double exp), so areas compare fairly whenever they were ground;
-- exp_hr_bonus is what you actually earned.
function grind_summarize(rows)
    local s = { kills = #rows, exp = 0, gold = 0, gold_bonus = 0, secs = {}, exps = {}, golds = {},
                paced_exp = 0, paced_gold = 0, paced_time = 0, bonus = 0, paced_bonus = 0,
                rare = 0, dbl = 0, blessing = 0, rare_n = 0, dbl_n = 0, blessing_n = 0 }
    for _, r in ipairs(rows) do
        r.bonus = r.bonus or 0
        r.gold_bonus = r.gold_bonus or 0
        local base_gold = r.gold - r.gold_bonus      -- base gold only; bonus gold is kept apart
        for _, k in ipairs({ "rare", "dbl", "blessing" }) do
            local v = r[k] or 0
            s[k] = s[k] + v
            if v > 0 then s[k .. "_n"] = s[k .. "_n"] + 1 end
        end
        s.exp, s.gold, s.bonus = s.exp + r.exp, s.gold + base_gold, s.bonus + r.bonus
        s.gold_bonus = s.gold_bonus + r.gold_bonus
        s.secs[#s.secs + 1], s.exps[#s.exps + 1], s.golds[#s.golds + 1] = r.secs, r.exp, base_gold
        if r.gap and r.gap > 0 then
            s.paced_exp, s.paced_gold, s.paced_time = s.paced_exp + r.exp, s.paced_gold + base_gold, s.paced_time + r.gap
            s.paced_bonus = s.paced_bonus + r.bonus
        end
    end
    s.exp_avg, s.gold_avg, s.secs_avg = mean(s.exps), mean(s.golds), mean(s.secs)
    s.secs_sd, s.exp_sd, s.secs_med = stddev(s.secs), stddev(s.exps), median(s.secs)
    s.secs_min, s.secs_max = math.huge, 0
    for _, v in ipairs(s.secs) do s.secs_min, s.secs_max = math.min(s.secs_min, v), math.max(s.secs_max, v) end
    if #s.secs == 0 then s.secs_min = 0 end
    s.exp_hr  = s.paced_time > 0 and (s.paced_exp - s.paced_bonus) / s.paced_time * 3600 or 0
    s.exp_hr_bonus = s.paced_time > 0 and s.paced_exp / s.paced_time * 3600 or 0
    s.base = s.exp - s.bonus
    s.exp_base_avg = s.kills > 0 and s.base / s.kills or 0
    s.gold_hr = s.paced_time > 0 and s.paced_gold / s.paced_time * 3600 or 0
    return s
end

-- Buckets of fight time, as { label, count }.
function grind_histogram(secs, buckets)
    buckets = buckets or 6
    local out = {}
    if #secs == 0 then return out end
    local lo, hi = math.huge, 0
    for _, v in ipairs(secs) do lo, hi = math.min(lo, v), math.max(hi, v) end
    local width = math.max(1, math.ceil((hi - lo + 1) / buckets))
    for b = 0, buckets - 1 do out[#out + 1] = { from = lo + b * width, to = lo + (b + 1) * width - 1, n = 0 } end
    for _, v in ipairs(secs) do
        local b = math.min(buckets - 1, math.floor((v - lo) / width))
        out[b + 1].n = out[b + 1].n + 1
    end
    return out
end

local function commas(n)
    local s = tostring(math.floor((n or 0) + 0.5))
    local k
    repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
    return s
end

local function load_rows(zone)
    local char_id = get_current_char_id and get_current_char_id()
    local who = char_id and (" AND char_id = " .. tonumber(char_id)) or ""
    local z = zone and (" AND zone = " .. fixsql(zone)) or ""
    local db = db_open()
    local rows, by_zone = {}, {}
    for r in db:nrows("SELECT zone, level, align, exp, bonus, rare, dbl, blessing, gold, gold_bonus, secs, gap FROM grind_kills WHERE at >= " ..
                      reset_at() .. who .. z .. " ORDER BY id") do
        local row = { exp = r.exp, bonus = r.bonus, rare = r.rare, dbl = r.dbl, blessing = r.blessing,
                      gold = r.gold, gold_bonus = r.gold_bonus, secs = r.secs, gap = r.gap,
                      level = r.level, align = r.align }
        rows[#rows + 1] = row
        by_zone[r.zone] = by_zone[r.zone] or {}
        table.insert(by_zone[r.zone], row)
    end
    db_close(db)
    return rows, by_zone
end

function grind_current_zone()
    local z = current_room and current_room.arid
    return (z and z ~= "") and z or nil
end

-- One area's figures (see grind_summarize), or nil when it has no kills.
function grind_area_stats(zone)
    local rows = load_rows(zone)
    if #rows == 0 then return nil end
    return grind_summarize(rows), zone
end

local TOP_LEVEL = 201

-- "About N kills, M minutes to level" from TNL and an area's figures (see
-- grind_summarize), or nil: top level, no TNL, or no normal exp on record.
function grind_time_to_level(s)
    if not s or not gmcp then return nil end
    local level = tonumber(gmcp("char.status.level"))
    local tnl = tonumber(gmcp("char.status.tnl"))
    if not level or level >= TOP_LEVEL or not tnl or tnl <= 0 or (s.exp_base_avg or 0) <= 0 then
        return nil
    end
    local function plural(n, word) return commas(n) .. " " .. word .. (n == 1 and "" or "s") end
    local out = "About " .. plural(math.ceil(tnl / s.exp_base_avg), "kill")
    -- Minutes need a pace: two kills close enough together to time.
    if (s.exp_hr or 0) > 0 then
        out = out .. ", " .. plural(math.max(1, math.ceil(tnl / s.exp_hr * 60)), "minute")
    end
    return out .. " to level"
end

local function types_section(s)
    return { heading = "Exp by type", head = { "Type", "Kills", "Exp", "Per kill" },
             align = { "l", "r", "r", "r" }, rows = {
        { "Normal", commas(s.kills), commas(s.base), commas(s.exp_base_avg) },
        { "Rare kill", commas(s.rare_n), commas(s.rare), commas(s.rare_n > 0 and s.rare / s.rare_n or 0) },
        { "Double", commas(s.dbl_n), commas(s.dbl), commas(s.dbl_n > 0 and s.dbl / s.dbl_n or 0) },
        { "Daily blessing", commas(s.blessing_n), commas(s.blessing), commas(s.blessing_n > 0 and s.blessing / s.blessing_n or 0) },
    } }
end

-- arg: "", "areas", "gold" or an area key.  opts (optional): { full = every
-- area, limit = N best, current = the area to always show }.
-- Returns a report, or nil and why.
function grind_report(arg, opts)
    if opts == true then opts = { full = true } end
    opts = opts or {}
    arg = Trim(tostring(arg or "")):lower()
    local zone = (arg ~= "" and arg ~= "areas" and arg ~= "gold") and arg or nil
    local rows, by_zone = load_rows(zone)
    if #rows == 0 then
        if zone then return nil, "no grinding data for '" .. zone .. "' yet." end
        return nil, "no grinding data yet. It builds up as you kill mobs: exp, gold and fight times are kept for each kill."
    end
    local all = grind_summarize(rows)
    local report = { title = zone and ("Grinding in " .. zone) or "Grinding: exp, gold and time", sections = {} }
    report.sections[1] = {
        head = { "Kills", "Gold", "Exp/kill", "Gold/kill", "Fight", "Shortest", "Longest", "Exp/hour", "Gold/hour" },
        align = { "r", "r", "r", "r", "r", "r", "r", "r", "r" },
        rows = { { commas(all.kills), commas(all.gold), commas(all.exp_base_avg), commas(all.gold_avg),
                   pace_clock(all.secs_avg), pace_clock(all.secs_min), pace_clock(all.secs_max),
                   commas(all.exp_hr), commas(all.gold_hr) } },
    }
    report.sections[2] = types_section(all)
    -- Time to level goes by one area: the one asked about, or the one you are in.
    local here_zone = zone or grind_current_zone()
    local here_rows = zone and rows or (here_zone and by_zone[here_zone])
    if here_rows then
        local line = grind_time_to_level(grind_summarize(here_rows))
        if line then report.level_line = line .. " in " .. here_zone .. "." end
    end
    if zone then
        report.sections[3] = { heading = "Spread (" .. all.kills .. " kills)", head = { "Measure", "Average", "Deviation", "Median" },
                      align = { "l", "r", "r", "r" }, rows = {
            { "Fight time", pace_clock(all.secs_avg), "+/- " .. pace_clock(all.secs_sd), pace_clock(all.secs_med) },
            { "Exp per kill (all types)", commas(all.exp_avg), "+/- " .. commas(all.exp_sd), commas(median(all.exps)) },
            { "Gold per kill", commas(all.gold_avg), "+/- " .. commas(stddev(all.golds)), commas(median(all.golds)) },
        } }
        local hist = { heading = "Fight times", head = { "From", "To", "Kills", "" }, align = { "r", "r", "r", "l" }, rows = {} }
        local buckets = grind_histogram(all.secs, 6)
        local top = 1
        for _, b in ipairs(buckets) do top = math.max(top, b.n) end
        for _, b in ipairs(buckets) do
            hist.rows[#hist.rows + 1] = { pace_clock(b.from), pace_clock(b.to), tostring(b.n),
                                          string.rep("#", math.floor(b.n / top * 24 + 0.5)) }
        end
        report.sections[4] = hist
        return report
    end
    local here = opts.current
    local list = {}
    for z, zr in pairs(by_zone) do
        if #zr >= 5 or z == here then list[#list + 1] = { zone = z, s = grind_summarize(zr), here = (z == here) } end
    end
    local by_gold = arg == "gold"
    table.sort(list, function(a, b)
        local x, y = by_gold and a.s.gold_hr or a.s.exp_hr, by_gold and b.s.gold_hr or b.s.exp_hr
        if x ~= y then return x > y end
        return a.zone < b.zone
    end)
    -- Ranked areas need five kills; the one you are in is shown whatever it has.
    local ranked = {}
    for _, it in ipairs(list) do if #by_zone[it.zone] >= 5 then ranked[#ranked + 1] = it end end
    local shown = {}
    if opts.limit and not opts.full then
        for i = 1, math.min(opts.limit, #ranked) do shown[#shown + 1] = ranked[i] end
        local present = false
        for _, it in ipairs(shown) do present = present or it.here end
        if here and not present then
            for _, it in ipairs(list) do if it.here then shown[#shown + 1] = it end end
        end
    elseif opts.full or arg == "areas" or by_gold then
        shown = list
    else
        for i = 1, math.min(8, #ranked) do shown[#shown + 1] = ranked[i] end
    end
    if #shown == 0 then
        report.footer = "areas appear here once you have five kills in them."
        return report
    end
    local function area_section(heading, items)
        local sec = { heading = heading, head = { "Area", "Kills", "Exp/kill", "Gold/kill", "Fight", "Exp/hour", "Gold/hour" },
                      align = { "l", "r", "r", "r", "r", "r", "r" }, rows = {}, keys = {}, here = {} }
        for _, it in ipairs(items) do
            sec.keys[#sec.keys + 1] = it.zone
            sec.here[#sec.rows + 1] = it.here or nil
            sec.rows[#sec.rows + 1] = { ellipsify(it.zone, 24) .. (it.here and " (here)" or ""), commas(it.s.kills),
                commas(it.s.exp_base_avg), commas(it.s.gold_avg), pace_clock(it.s.secs_avg),
                commas(it.s.exp_hr), commas(it.s.gold_hr) }
        end
        return sec
    end
    local label = by_gold and "gold per hour" or "exp per hour"
    if opts.limit and not opts.full then
        report.sections[3] = area_section("Top " .. opts.limit .. " by " .. label, shown)
    elseif arg == "areas" or by_gold or opts.full then
        report.sections[3] = area_section("Every area, best " .. label .. " first", shown)
    else
        report.sections[3] = area_section("Best areas by " .. label, shown)
        if #ranked > 8 then
            local worst = {}
            for i = #ranked, math.max(9, #ranked - 3), -1 do worst[#worst + 1] = ranked[i] end
            report.sections[4] = area_section("Slowest areas by " .. label, worst)
        end
    end
    report.footer = "Exp per kill and per hour count normal exp only; rare-kill, double and daily-blessing exp are listed " ..
                    "apart so they do not skew the averages. 'snd grind gold' ranks by gold; 'snd grind <area>' shows the spread; " ..
                    "'snd grind reset' starts the figures again. Waits over ten minutes are left out of the hourly rates."
    return report
end

-- ─── Best level and alignment for an area ────────────────────────────────────
-- Every kill remembers the player's level and alignment.  Fixed bands would
-- cut the data in arbitrary places, so a window of a few levels (or a stretch
-- of alignment) slides over the values actually seen in the area and the
-- hourly exp and gold of the kills inside it are worked out at each position
-- (base figures only).  With enough kills the result is a curve: it climbs to
-- a peak where the area pays best and tapers off either side.  Windows need
-- enough kills, so a lucky streak cannot make a peak.

local FIT_MIN_KILLS    = 8
local FIT_LEVEL_WIDTH  = 8      -- levels in the window
local FIT_ALIGN_WIDTH  = 800    -- alignment points in the window (the range is -2500..2500)
local FIT_MAX_ROWS     = 14

-- rows: kills of one area.  field: "level" or "align".  Returns the windows in
-- order, each { lo, hi, s }, with lo/hi the lowest and highest value seen in
-- it, and the apexes: exp, gold and both (each figure as a share of its own
-- best, so neither dominates).  edge is true when an apex sits at an end of
-- the curve, meaning the data does not yet show it tapering that side.
function grind_fit_curve(rows, field, width, min_kills)
    min_kills = min_kills or FIT_MIN_KILLS
    local pts = {}
    for _, r in ipairs(rows) do
        local v = tonumber(r[field])
        if v then pts[#pts + 1] = { v = v, r = r } end
    end
    table.sort(pts, function(a, b) return a.v < b.v end)
    -- One pass: both ends of the window only move forward, with running totals
    -- (as grind_summarize counts them), so a large area does not stall.
    local n, exp, gold, time = 0, 0, 0, 0
    local function count(r, sign)
        n = n + sign
        if r.gap and r.gap > 0 then
            exp  = exp  + sign * (r.exp - (r.bonus or 0))
            gold = gold + sign * (r.gold - (r.gold_bonus or 0))
            time = time + sign * r.gap
        end
    end
    local out, last_key = {}, nil
    local first, after = 1, 1      -- the window is pts[first] .. pts[after - 1]
    while first <= #pts do
        local st = pts[first].v
        while after <= #pts and pts[after].v < st + width do
            count(pts[after].r, 1)
            after = after + 1
        end
        local lo, hi = st, pts[after - 1].v
        local key = lo .. ":" .. hi .. ":" .. n
        if n >= min_kills and key ~= last_key then
            if time > 0 then
                out[#out + 1] = { lo = lo, hi = hi,
                    s = { kills = n, exp_hr = exp / time * 3600, gold_hr = gold / time * 3600 } }
            end
            last_key = key
        end
        while first <= #pts and pts[first].v == st do
            count(pts[first].r, -1)
            first = first + 1
        end
    end
    local res = { windows = out, points = #pts, min_kills = min_kills }
    if #out == 0 then return res end
    local max_exp, max_gold = 0, 0
    for _, w in ipairs(out) do
        max_exp, max_gold = math.max(max_exp, w.s.exp_hr), math.max(max_gold, w.s.gold_hr)
    end
    local function share(v, m) return m > 0 and v / m or 0 end
    local function apex(score)
        local bi, bv = 1, -1
        for i, w in ipairs(out) do
            local v = score(w)
            if v > bv then bi, bv = i, v end
        end
        return bi
    end
    res.exp  = apex(function(w) return w.s.exp_hr end)
    res.gold = apex(function(w) return w.s.gold_hr end)
    res.both = apex(function(w) return share(w.s.exp_hr, max_exp) + share(w.s.gold_hr, max_gold) end)
    res.max_exp, res.max_gold = max_exp, max_gold
    res.edge = {}
    for _, k in ipairs({ "exp", "gold", "both" }) do
        res.edge[k] = #out < 3 or res[k] == 1 or res[k] == #out
    end
    return res
end

local function fit_label(field, lo, hi)
    if lo == hi then return commas(lo) end
    if field == "level" then return lo .. "-" .. hi end
    return commas(lo) .. " to " .. commas(hi)
end

local function fit_section(heading, first, field, curve)
    local sec = { heading = heading, head = { first, "Kills", "Exp/hour", "Gold/hour", "Exp curve", "Peak" },
                  align = { "l", "r", "r", "r", "l", "l" }, rows = {},
                  tips = {
                      field == "level" and "The range of your own levels in this window (the lowest and highest level you killed at inside it)."
                          or "The range of your own alignment in this window (the lowest and highest you killed at inside it).",
                      "Kills made while your " .. field .. " was in this window.",
                      "Normal exp per hour for those kills. Bonus exp (double, rare, blessing) is left out.",
                      "Gold per hour for those kills. Bonus gold (daily blessing) is left out.",
                      "A bar for exp per hour: the longest bar is the best window.",
                      "Where this window is best: exp, gold, or both (the best mix of the two).",
                  } }
    local keep, n = {}, #curve.windows
    if n <= FIT_MAX_ROWS then
        for i = 1, n do keep[i] = true end
    else
        for j = 0, FIT_MAX_ROWS - 1 do keep[1 + math.floor(j * (n - 1) / (FIT_MAX_ROWS - 1) + 0.5)] = true end
        keep[curve.exp], keep[curve.gold], keep[curve.both] = true, true, true
    end
    for i, w in ipairs(curve.windows) do
        if keep[i] then
            local tag = {}
            if i == curve.exp then tag[#tag + 1] = "exp" end
            if i == curve.gold then tag[#tag + 1] = "gold" end
            if i == curve.both and i ~= curve.exp and i ~= curve.gold then tag[#tag + 1] = "both" end
            local bar = string.rep("#", math.floor((curve.max_exp > 0 and w.s.exp_hr / curve.max_exp or 0) * 20 + 0.5))
            sec.rows[#sec.rows + 1] = { fit_label(field, w.lo, w.hi), tostring(w.s.kills), commas(w.s.exp_hr),
                                        commas(w.s.gold_hr), bar, table.concat(tag, "+") }
        end
    end
    return sec
end

-- The analysis as a report (see stats_report_print) for one area.
function grind_fit_report(zone)
    zone = zone and zone ~= "" and zone or grind_current_zone()
    if not zone then return nil, "not in an area yet. Name one: 'snd grind fit <area>'." end
    local rows = load_rows(zone)
    if #rows == 0 then return nil, "no grinding data for '" .. zone .. "' yet." end
    local report = { title = "Best level and alignment in " .. zone, sections = {}, notes = {} }
    local notes = report.notes
    local function describe(what, field, curve)
        if #curve.windows == 0 then
            notes[#notes + 1] = string.format("%s: not enough data yet (a window needs %d kills).", what, curve.min_kills)
            return
        end
        local function line(kind, i, word)
            local w = curve.windows[i]
            return string.format("%s %s %s: %s/hour exp, %s/hour gold over %d kills%s.", what, word, fit_label(field, w.lo, w.hi),
                commas(w.s.exp_hr), commas(w.s.gold_hr), w.s.kills,
                curve.edge[kind] and " (at the edge of what you have played: it may be better further out)" or " (a real peak)")
        end
        if curve.both == curve.exp and curve.both == curve.gold then
            notes[#notes + 1] = line("both", curve.both, "best for exp and gold is")
        else
            notes[#notes + 1] = line("exp", curve.exp, "best for exp is")
            notes[#notes + 1] = line("gold", curve.gold, "best for gold is")
        end
    end
    local lvl = grind_fit_curve(rows, "level", FIT_LEVEL_WIDTH)
    local ali = grind_fit_curve(rows, "align", FIT_ALIGN_WIDTH)
    if #lvl.windows > 0 then
        report.sections[#report.sections + 1] = fit_section("By your level (a sliding window of " .. FIT_LEVEL_WIDTH .. " levels)", "Your level", "level", lvl)
    end
    if #ali.windows > 0 then
        report.sections[#report.sections + 1] = fit_section("By your alignment (a sliding window of " .. FIT_ALIGN_WIDTH .. " points)", "Your alignment", "align", ali)
    end
    describe("Level", "level", lvl)
    describe("Alignment", "align", ali)
    if lvl.points > 0 and #lvl.windows < 3 and #ali.windows < 3 then
        notes[#notes + 1] = "The curve fills in as you grind the area at different levels and alignments."
    end
    if ali.points < #rows then notes[#notes + 1] = "Older kills have no alignment." end
    report.footer = table.concat(notes, " ")
    return report
end

-- 'snd grind [areas|gold|<area>|reset] [window]'
function snd_grind(name, line, wildcards)
    local arg = Trim(tostring(wildcards and wildcards.arg or "")):lower()
    local win = false
    local rest = arg:gsub("%s*%f[%w]window%f[%W]%s*", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if rest ~= arg then win, arg = true, rest end
    if arg == "reset" then
        grind_reset()
        InfoNote("SnD: grind statistics start again from now. The kills so far are kept, just not counted.")
        return
    end
    if win and type(stats_popup_show) == "function" then
        stats_popup_show("grind", arg)
        return
    end
    local fit_zone = arg:match("^fit%s*(.*)$") or arg:match("^best%s*(.*)$")
    local report, why
    if fit_zone then report, why = grind_fit_report(fit_zone) else report, why = grind_report(arg) end
    if not report then InfoNote("SnD: " .. why) return end
    stats_report_print(report)
    if report.level_line then InfoNote("SnD: " .. report.level_line) end
end
