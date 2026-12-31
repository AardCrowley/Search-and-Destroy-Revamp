-- notices.lua (Search & Destroy)
-- Three small notices, each with its own switch:
--   * the campaign's time running out ('xset cpwarn');
--   * live targets in the area you have just entered ('xset herenote');
--   * how long the campaign or gquest has left ('xset eta'): for each target
--     left, its usual fight time plus the usual travel time.
-- Dependencies: constants.lua, util.lua, db.lua, settings.lua; targets.lua
-- (cp_shown_level, quest_warn_list, the target lists) at run time.

local CP_WARN_DEFAULT = "60,15"
local SAME_DEADLINE   = 600     -- 'cp info' gives the time left, so the end moves a little
local HERE_REPEAT     = 300     -- seconds before the same note is given again
local HERE_MAX        = 8

local function redraw()
    if type(sp_draw_if_open) == "function" then sp_draw_if_open() end
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- "on", "off" or "" (flip). Returns false when the word was none of these.
local function set_switch(key, default, arg, what)
    if arg == "" then
        arg = snd_get_setting(key, default) == "on" and "off" or "on"
    end
    if arg ~= "on" and arg ~= "off" then return false end
    snd_set_setting(key, arg, true)
    InfoNote("SnD: ", what, " ", arg == "on" and "ON" or "OFF", ".")
    redraw()
    return true
end

local function arg_of(wildcards)
    return Trim(tostring(wildcards and wildcards.arg or "")):lower()
end

-- ─── CAMPAIGN TIME LEFT ──────────────────────────────────────────────────────

-- Called every second (cp_expiry_tick). The times already warned about are
-- saved with the campaign's end, so a reload does not say them again.
function cp_warning_tick()
    if snd_get_setting("cp_warn", "on") ~= "on" then return end
    if not get_current_char_id() then return end
    if type(cp_shown_level) ~= "function" or cp_shown_level() <= 0 then return end
    local deadline = tonumber(snd_get_setting("cp_deadline", "0")) or 0
    local mins = math.ceil((deadline - os.time()) / 60)
    if deadline <= 0 or mins <= 0 then return end

    local at, list = snd_get_setting("cp_warned", ""):match("^(%d+)|([%d,]*)$")
    local told, kept = {}, {}
    if at and math.abs(tonumber(at) - deadline) <= SAME_DEADLINE then
        for n in list:gmatch("%d+") do told[n] = true; kept[#kept + 1] = n end
    end
    local due = false
    for n in snd_get_setting("cp_warn_minutes", CP_WARN_DEFAULT):gmatch("%d+") do
        if mins <= tonumber(n) and not told[n] then
            told[n], due = true, true
            kept[#kept + 1] = n
        end
    end
    if not due then return end
    snd_set_setting("cp_warned", math.floor(deadline) .. "|" .. table.concat(kept, ","), false)
    ColourNote("orange", "", string.format("SnD: %d minute%s left on your campaign.",
        mins, mins == 1 and "" or "s"))
    if type(play_quest_warning_sound) == "function" then play_quest_warning_sound() end
end

-- 'xset cpwarn [on|off|<minutes,...>]'
function xset_cpwarn(name, line, wildcards)
    local arg = arg_of(wildcards)
    if set_switch("cp_warn", "on", arg, "campaign time-left warning is") then return end
    local list = arg:match("^[%d%s,]+$") and type(quest_warn_list) == "function"
                 and quest_warn_list(arg) or ""
    if list == "" then
        UsageNote("SnD: Usage: xset cpwarn [on|off|<minutes left, such as 60,15>]")
        return
    end
    snd_set_setting("cp_warn_minutes", list, true)
    InfoNote("SnD: campaign warnings at ", list, " minutes left.")
    redraw()
end

-- ─── TARGETS IN THIS AREA ────────────────────────────────────────────────────

local _here_told = {}

-- Called when the area changes. One line, each target a link.
function targets_here_note(arid)
    if snd_get_setting("here_note", "off") ~= "on" then return end
    if current_activity ~= "cp" and current_activity ~= "gq" then return end
    if not arid or arid == "" then return end
    local found, sig = {}, {}
    for _, e in ipairs(main_target_list or {}) do
        if e.arid == arid and e.is_dead ~= "yes" and not e.player_killed and not e.unlikely then
            found[#found + 1] = { mob = tostring(e.mob) }
            sig[#sig + 1] = tostring(e.mob)
        end
    end
    if #found == 0 then return end
    local key = table.concat(sig, "\1")
    local last = _here_told[arid]
    if last and last.key == key and os.time() - last.at < HERE_REPEAT then return end
    _here_told[arid] = { key = key, at = os.time() }

    ColourTell("orange", "", "SnD: targets here: ")
    for n = 1, math.min(#found, HERE_MAX) do
        local t = found[n]
        -- By name: row numbers move as targets die, long before the line scrolls away.
        local cmd = "snd herexcp " .. arid .. " " .. t.mob
        Hyperlink(cmd, "[" .. t.mob .. "]", "go to " .. t.mob, "#00B4E0", "", false, true)
        ColourTell("orange", "", " ")
    end
    if #found > HERE_MAX then ColourTell("orange", "", "and " .. (#found - HERE_MAX) .. " more") end
    print("")
end

-- 'snd herexcp <area> <mob>', sent by the links above.
function snd_herexcp(name, line, wildcards)
    local arid, mob = tostring(wildcards.arid), tostring(wildcards.mob)
    for i, e in ipairs(main_target_list or {}) do
        if e.arid == arid and tostring(e.mob):lower() == mob:lower() and e.is_dead ~= "yes" then
            Execute("xcp " .. i)
            return
        end
    end
    InfoNote("SnD: ", mob, " is no longer on your target list.")
end

function xset_herenote(name, line, wildcards)
    if not set_switch("here_note", "off", arg_of(wildcards), "targets-here note is") then
        UsageNote("SnD: Usage: xset herenote [on|off]")
    end
end

-- ─── FINISH ESTIMATE ─────────────────────────────────────────────────────────

-- Used only until there is something measured to go on.
local ETA_FIGHT_DEFAULT  = 15     -- seconds of combat per target
local ETA_TRAVEL_DEFAULT = 45     -- seconds getting to it
local ETA_AREA_SAMPLES   = 3      -- timed targets before an area's travel time counts
local ETA_KIND_SAMPLES   = 5      -- the same, for all campaigns or all gquests
local ETA_ROUGH_SHARE    = 1 / 3  -- this much resting on fallbacks reads 'roughly'

local _data, _data_key = nil, nil

-- A new kill or 'snd pace reset' changes the averages.
function eta_reset()
    _data = nil
end

local function add(t, key, sum, n)
    local a = t[key]
    if not a then a = { sum = 0, n = 0 }; t[key] = a end
    a.sum, a.n = a.sum + sum, a.n + n
end

local function mean_of(a, need)
    if a and a.n >= (need or 1) then return a.sum / a.n end
end

-- Every average the estimate needs, read once and kept until something changes:
-- the estimate is drawn on every window redraw.
local function eta_data()
    local char_id = tonumber(get_current_char_id and get_current_char_id())
    local since = tonumber(GetVariable and GetVariable("snd_pace_reset_at")) or 0
    local key = tostring(char_id) .. "|" .. since
    if _data and _data_key == key then return _data end

    local d = { mob = {}, name = {}, area = {}, all = {}, area_travel = {}, kind_travel = {}, old = {} }
    local where = " WHERE at >= " .. since .. (char_id and (" AND char_id = " .. char_id) or "")
    local function fight(zone, mob, sum, n)
        add(d.mob, zone .. "\0" .. mob, sum, n)
        add(d.name, mob, sum, n)
        add(d.area, zone, sum, n)
        add(d.all, 1, sum, n)
    end
    local db = db_open()
    -- Kills with no damage line are stored as 0 seconds: not a measurement.
    pcall(function()
        for r in db:nrows("SELECT zone, LOWER(mob) AS m, SUM(secs) AS s, COUNT(*) AS n FROM grind_kills" ..
                          where .. " AND secs > 0 GROUP BY zone, m") do
            fight(tostring(r.zone), tostring(r.m), r.s, r.n)
        end
    end)
    -- Target fights are kept with the pace rows, which outlast the kill log.
    pcall(function()
        for r in db:nrows("SELECT kind, zone, LOWER(mob) AS m, COUNT(fight) AS n, TOTAL(fight) AS s, " ..
                          "TOTAL(MAX(0, secs - fight)) AS travel, COUNT(*) - COUNT(fight) AS old_n, " ..
                          "TOTAL(CASE WHEN fight IS NULL THEN secs END) AS old_s FROM target_pace" ..
                          where .. " GROUP BY kind, zone, m") do
            if r.n > 0 then
                fight(tostring(r.zone), tostring(r.m), r.s, r.n)
                add(d.area_travel, tostring(r.zone), r.travel, r.n)
                add(d.kind_travel, r.kind, r.travel, r.n)
            end
            if r.old_n > 0 then add(d.old, r.kind, r.old_s, r.old_n) end
        end
    end)
    db_close(db)
    _data, _data_key = d, key
    return d
end

-- Seconds a fight with this mob takes, and where that comes from: "mob" (in its
-- area, or another it may be in; anywhere when no area is known), "area",
-- "all" or "default".
function eta_combat(mob, arid, alts)
    local d = eta_data()
    local name = tostring(mob):lower()
    local areas = { arid }
    for _, a in ipairs(alts or {}) do areas[#areas + 1] = a.arid end
    for _, z in ipairs(areas) do
        local v = mean_of(d.mob[tostring(z) .. "\0" .. name])
        if v then return v, "mob" end
    end
    if not arid or arid == "-1" then
        local v = mean_of(d.name[name])
        if v then return v, "mob" end
    end
    local v = mean_of(d.area[tostring(arid)])
    if v then return v, "area" end
    v = mean_of(d.all[1])
    if v then return v, "all" end
    return ETA_FIGHT_DEFAULT, "default"
end

-- Seconds getting to a target, and whether that is a fallback.
local function eta_travel(kind, arid)
    local d = eta_data()
    local v = mean_of(d.area_travel[tostring(arid)], ETA_AREA_SAMPLES)
              or mean_of(d.kind_travel[kind], ETA_KIND_SAMPLES)
    if v then return v, false end
    -- Rows from before fight times were kept cover the fight as well.
    v = mean_of(d.old[kind], ETA_KIND_SAMPLES)
    if v then return math.max(0, v - (mean_of(d.all[1]) or ETA_FIGHT_DEFAULT)), true end
    return ETA_TRAVEL_DEFAULT, true
end

-- The targets still to kill. S&D's own list knows their areas and is current
-- without a check; the game's check list serves when that list is for the
-- other activity.
function eta_targets(kind)
    local on, list
    if kind == "cp" then on, list = player_on_cp == "yes", cp_check_list
    elseif kind == "gq" then on, list = player_on_gq == "yes", gq_check_list end
    if not on then return {} end
    if current_activity == kind then
        local wanted = {}
        for _, v in ipairs(list or {}) do wanted[tostring(v.mob):lower()] = true end
        local ours, matched = {}, false
        for _, e in ipairs(main_target_list or {}) do
            if wanted[tostring(e.mob):lower()] then
                matched = true
                -- Dead but not by you still has to be killed once it is back.
                if not e.player_killed then ours[#ours + 1] = e end
            end
        end
        if matched then return ours end
    end
    return list or {}
end

-- Seconds the campaign ("cp") or gquest ("gq") under way still needs, and
-- how many of them are guesswork; nil when nothing is left.
function eta_seconds(kind)
    local total, guessed = 0, 0
    for _, e in ipairs(eta_targets(kind)) do
        local qty = tonumber(e.qty) or 1
        local fight, source = eta_combat(e.mob, e.arid, e.alts)
        local travel, fallback = eta_travel(kind, e.arid)
        total = total + qty * (fight + travel)
        if source == "all" or source == "default" then guessed = guessed + qty * fight end
        if fallback then guessed = guessed + qty * travel end
    end
    if total <= 0 then return nil end
    return total, guessed
end

-- "about 12 min left", or "roughly ..." when much of it is guesswork; nil
-- when it is off or there is nothing to estimate.
function eta_text(kind)
    if snd_get_setting("eta", "on") ~= "on" then return nil end
    local total, guessed = eta_seconds(kind)
    if not total then return nil end
    local word = guessed > total * ETA_ROUGH_SHARE and "roughly " or "about "
    local mins = math.floor(total / 60 + 0.5)
    if mins < 1 then return "under a minute left" end
    if mins < 60 then return word .. mins .. " min left" end
    return string.format("%s%d h %d min left", word, math.floor(mins / 60), mins % 60)
end

function xset_eta(name, line, wildcards)
    if not set_switch("eta", "on", arg_of(wildcards), "finish estimate is") then
        UsageNote("SnD: Usage: xset eta [on|off]")
    end
end

function xset_pb(name, line, wildcards)
    if not set_switch("personal_best", "on", arg_of(wildcards), "personal best is") then
        UsageNote("SnD: Usage: xset pb [on|off]")
    end
end
