-- notices.lua (Search & Destroy)
-- Three small notices, each with its own switch:
--   * the campaign's time running out ('xset cpwarn');
--   * live targets in the area you have just entered ('xset herenote');
--   * how long the campaign or gquest has left at your pace ('xset eta').
-- Dependencies: constants.lua, util.lua, db.lua, settings.lua; targets.lua
-- (cp_shown_level, quest_warn_list, the target lists) at run time.

local CP_WARN_DEFAULT = "60,15"
local SAME_DEADLINE   = 600     -- 'cp info' gives the time left, so the end moves a little
local HERE_REPEAT     = 300     -- seconds before the same note is given again
local HERE_MAX        = 8
local ETA_MIN_SAMPLES = 5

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

local _rates = {}      -- kind|char|reset -> average seconds per target, or false

-- A new kill or 'snd pace reset' changes the averages.
function eta_reset()
    _rates = {}
end

local function rate(kind)
    local char_id = get_current_char_id and get_current_char_id()
    if not char_id then return nil end
    local since = tonumber(GetVariable and GetVariable("snd_pace_reset_at")) or 0
    local key = kind .. "|" .. tostring(char_id) .. "|" .. since
    if _rates[key] == nil then
        local db = db_open()
        local avg = false
        pcall(function()
            for r in db:nrows(string.format(
                "SELECT COUNT(*) AS n, AVG(secs) AS avg FROM target_pace " ..
                "WHERE char_id = %d AND kind = %s AND at >= %d", tonumber(char_id), fixsql(kind), since)) do
                if tonumber(r.n) >= ETA_MIN_SAMPLES then avg = tonumber(r.avg) end
            end
        end)
        db_close(db)
        _rates[key] = avg
    end
    return _rates[key] or nil
end

-- "about 12 min left" for the campaign ("cp") or gquest ("gq") under way, or
-- nil when it is off, not under way, or there is too little to go on.
function eta_text(kind)
    if snd_get_setting("eta", "on") ~= "on" then return nil end
    local on, list
    if kind == "cp" then on, list = player_on_cp == "yes", cp_check_list
    elseif kind == "gq" then on, list = player_on_gq == "yes", gq_check_list end
    if not on then return nil end
    local left = 0
    for _, v in ipairs(list or {}) do left = left + (tonumber(v.qty) or 1) end
    local avg = left > 0 and rate(kind)
    if not avg then return nil end
    local mins = math.floor(left * avg / 60 + 0.5)
    if mins < 1 then return "under a minute left" end
    if mins < 60 then return "about " .. mins .. " min left" end
    return string.format("about %d h %d min left", math.floor(mins / 60), mins % 60)
end

function xset_eta(name, line, wildcards)
    if not set_switch("eta", "on", arg_of(wildcards), "finish estimate is") then
        UsageNote("SnD: Usage: xset eta [on|off]")
    end
end
