-- hunting.lua
-- Hunt trick, quick where, quick scan, quick kill, auto-hunt, roomchars.
-- Depends on: constants.lua, util.lua, settings.lua, targets.lua, navigation.lua

-- ─── STATE ────────────────────────────────────────────────────────────────────

-- Hunt-trick state.
ht  = {index=1, first_target=true}

-- Upper bound on hunt-trick / quick-where iterations. Neither loop is
-- self-terminating: each continues until a trigger matches the game's "found"
-- or "failed" line, so unrecognised output would otherwise spam the MUD
-- forever. 101 covers any realistic number of same-named mobs.
HUNT_INDEX_LIMIT = 101

-- Quick-where state.
qw  = {index=1, exact=false, match=nil}

-- Set to true by smart_scan when performing a target-aware scan.
running_smart_scan = false

-- ─── QUICK WHERE ─────────────────────────────────────────────────────────────

function qw_reset(exact)
    EnableTrigger("trg_quick_where_match",    false)
    EnableTrigger("trg_quick_where_no_match", false)
    -- active=false is what actually stops the sequence. Disabling the triggers
    -- does not retract the lines MUSHclient has already taken off the socket:
    -- every line after the one that matched still reaches this handler, where
    -- it must be ignored. ('where <mob>' itself answers with one mob only.)
    --
    -- No 'stop' here or in ht_reset(): each query is sent only after a reply,
    -- so there is nothing of ours to cancel. It produced "There are no
    -- commands in your queue to cancel" and could throw away what the player
    -- had typed ahead.
    qw = {index=1, exact=exact or false, active=false}
end

-- A 'where' that is never answered (stopped by the player, or refused in words
-- no trigger knows) would leave the matcher armed for good, and the 30-column
-- pattern matches plenty of ordinary lines.
local QW_REPLY_SECS = 10

local function qw_expired()
    if not qw.sent or os.time() - qw.sent <= QW_REPLY_SECS then return false end
    DebugNote("SnD: quick-where got no reply in time; dropped.")
    qw_reset(qw.exact)
    return true
end

-- 'qw' with no argument: re-run quick-where on the current target.
function qw_noarg()
    qw_expired()          -- an old, unanswered search starts again at 1
    if not has_target() then
        InfoNote("\nSnD: Quick-where has no target. Use 'xcp', 'qw <mob>', or 'ht <mob>'.\n")
        return
    end
    -- By what is targeted now, not by how the last search was run.
    if has_activity_target() then
        qw_exact(qw.index)
    else
        qw.exact = false          -- or the old target's name is still matched
        do_quick_where(qw.index or 1, current_target.keyword)
    end
end

-- 'qw <mob>' alias handler.
function qw_arg_alias(name, line, wildcards)
    qw_arg(tonumber(wildcards.index) or 1, wildcards.mob)
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

function qw_arg(index, mob)
    set_adhoc_target(mob)
    qw.index = index
    qw.exact = false
    do_quick_where(index, mob)
end

-- "a triton cleric" -> "triton cleric".
local function without_article(name)
    return (name:gsub("^an? ", ""):gsub("^the ", ""):gsub("^some ", ""))
end

-- 'qwx <mob>' alias handler: only a mob of exactly that name, with or without
-- its article, counts.
function qw_exact_arg_alias(name, line, wildcards)
    local mob = Trim((Trim(wildcards.mob):gsub("^['\"]", ""):gsub("['\"]$", "")))
    if mob == "" then return end
    local ix = tonumber(wildcards.index) or 1
    set_adhoc_target(mob)
    qw.exact, qw.typed, qw.match = true, true, mob
    do_quick_where(ix, mob)
    if type(xg_draw_window) == "function" then xg_draw_window() end
end

-- Called by xcp when the target is an activity mob (exact name match).
-- ix: which same-keyword mob to start from. Anything but a number means 1 --
-- never whatever index an earlier, unanswered search stopped at.
function qw_exact(ix, line, wildcards)
    if not has_activity_target() then
        InfoNote("\nSnD: qw exact: no activity target.\n")
        return
    end

    -- Skip where for mobs tagged nowhere — the server returns no results for them.
    if mob_has_tag(current_target.name, current_target.area, "nowhere") then
        InfoNote("SnD: Mob tagged nowhere — skipping where (not visible in where output).")
        return
    end

    -- qw_match() compares this against the raw, unstripped mob-name text
    -- captured from the actual 'where' output line, which always includes
    -- the mob's full name (article included, e.g. "the rabbit hound") --
    -- so the target must be the verbatim name, not stripped of stop-words.
    qw.exact, qw.typed = true, nil
    qw.match = current_target.name
    do_quick_where(tonumber(ix) or 1, current_target.keyword)
end

-- The reply trigger ("30 characters, a space, text") also fits room
-- descriptions, maps, prompts and channels. Counting one as "a different mob"
-- sends one more 'where', and a few lines of that fill the game's queue. Two
-- guards: each query is preceded by a numbered echo marker, and nothing before
-- it is a reply; and a reply has to be shaped like one (qw_is_reply).
local _qw_seq = 0

-- The marker's trigger is in the plugin file, which updates separately from
-- this one. Without it, or for immortals (whose 'echo' goes to others), ask
-- without a marker.
local function qw_can_mark()
    if type(IsTrigger) == "function"
    and IsTrigger("trg_quick_where_marker") ~= 0 then return false end
    local level = tonumber(gmcp and gmcp("char.status.level"))
    return not (level and level >= 202)
end

local function qw_send(send, command)
    _qw_seq = _qw_seq + 1
    qw.seq = _qw_seq
    qw.marked = not qw_can_mark()
    if not qw.marked then SendNoEcho("echo {sndwhere" .. _qw_seq .. "}") end
    send(command)
end

-- Trigger handler: a marker came back. Only the latest query's counts.
function qw_marker(name, line, wildcards)
    if wildcards and tonumber(wildcards.seq) ~= qw.seq then return end
    qw.marked = true
end

-- A reply is a name starting in column 1, with no gap inside it, padded out to
-- 30 characters. A name that fills all 30 has no padding, so it must also be
-- the one searched for or hold part of the keyword.
local function qw_is_reply(column)
    if column:sub(1, 1) == " " then return false end
    local name = Trim(column)
    if name:find("  ", 1, true) then return false end
    if column:sub(-1) == " " then return true end
    local lower = name:lower()
    if qw.exact and lower == Trim((qw.match or ""):lower():sub(1, 30)) then
        return true
    end
    for part in (snd_target_keyword() or ""):lower():gmatch("[^ ]+") do
        if lower:find(part, 1, true) then return true end
    end
    return false
end

function do_quick_where(ix, s)
    EnableTrigger("trg_quick_where_match",    true)
    EnableTrigger("trg_quick_where_no_match", true)
    qw.active = true
    qw.index  = ix
    qw.sent   = os.time()
    if ix == 1 then
        qw_send(Send, string.format("where %s", s))
    else
        qw_send(Send, string.format("where %s.%s", ix, s))
    end
end

-- Trigger handler: a 'where' line matched.
function qw_match(name, line, wildcards)
    -- A line from a sequence that has already finished. See qw_reset.
    if not qw.active or qw_expired() then return end
    if not qw.marked or not has_target() then return end
    if not qw_is_reply(wildcards.mobname) then return end

    local mob_lower = Trim(wildcards.mobname):lower()
    local room      = wildcards.roomname
    local found     = false

    if qw.exact then
        -- Aardwolf WHERE truncates mob names to 30 chars; compare against the
        -- verbatim target name (qw.match), not a stop-word-stripped version.
        -- Trimmed like the captured name: character 30 can be a space.
        local wanted = Trim((qw.match or ""):lower():sub(1, 30))
        if mob_lower == wanted
        or (qw.typed and without_article(mob_lower) == wanted) then
            found = true
        end
    else
        -- gmkw() can have no keyword for a mob it has never seen, and a nil
        -- here throws inside a trigger -- which MUSHclient then disables for
        -- the rest of the session.
        local parts = split((snd_target_keyword() or ""):lower(), "[^ ]+")
        for _, p in ipairs(parts) do
            if string.find(mob_lower, p, 1, true) then
                found = true; break
            end
        end
    end

    if not found then
        qw.index = (qw.index or 1) + 1
        if qw.index < HUNT_INDEX_LIMIT then
            local kw = snd_target_keyword()
            if not kw then
                InfoNote("SnD: no keyword for the current target -- set one with 'xset kw'.")
                qw_reset(qw.exact)
                return
            end
            -- With 'snd debug' on, a report shows what was counted.
            DebugNote("SnD: qw: not the target: '", Trim(wildcards.mobname), "' in '",
                      room, "' -- asking ", qw.index, ".", kw)
            qw.sent = os.time()
            qw_send(SendNoEcho, string.format("where %s.%s", qw.index, kw))
        else
            DebugNote("SnD: qw: too many iterations, giving up.")
            qw_reset(qw.exact)
        end
        return
    end

    -- The reply cuts names at 30 characters; use the full one where known.
    local full_name = qw.exact and not qw.typed and qw.match
                      or Trim(wildcards.mobname)
    local function is_this(candidate)
        return mob_lower == Trim(tostring(candidate):lower():sub(1, 30))
    end

    qw_reset(qw.exact)
    if type(gq_repop_found) == "function" then gq_repop_found() end

    -- Update target from quest or main list.
    if quest_target and quest_target.mob
    and gmcp("room.info.zone") == quest_target.arid
    and is_this(quest_target.mob) then
        full_name = quest_target.mob
        set_target_from_quest(quest_target)
    else
        -- Two long names can share 30 characters, so look for the searched
        -- name itself first.
        local zone, chosen = gmcp("room.info.zone"), nil
        if full_name then
            for i, target in ipairs(main_target_list) do
                if target.arid == zone and tostring(target.mob):lower() == full_name:lower() then
                    chosen = i
                    break
                end
            end
        end
        if not chosen then
            for i, target in ipairs(main_target_list) do
                if target.arid == zone and is_this(target.mob) then chosen = i; break end
            end
        end
        if not chosen then
            -- One row per mob: this area may be among its other candidates.
            for i, target in ipairs(main_target_list) do
                for k, alt in ipairs(target.alts or {}) do
                    if alt.arid == zone and is_this(target.mob)
                    and type(target_use_alt) == "function" and target_use_alt(i, k) then
                        chosen = i
                        break
                    end
                end
                if chosen then break end
            end
        end
        if chosen then
            full_name = main_target_list[chosen].mob
            if type(mob_seen_alive) == "function" then mob_seen_alive(chosen) end
            set_target_from_main_target_list(chosen, current_target and current_target.keyword)
        end
    end

    if type(xg_draw_window) == "function" then xg_draw_window() end
    -- search_rooms_exact -> search_rooms_results handles autonav (xset autonav)
    -- itself once the room list is built, since it's the only place that
    -- knows whether the search resolved to exactly one room.
    qw_room_notes = true
    search_rooms_exact(room, gmcp("room.info.zone"), full_name)
    qw_room_notes = nil
end

-- Trigger handler: Aardwolf refused to run 'where' at all because the
-- current room's area is too complex ("There are too many doors and fences
-- to see who is in this area." -- the manor, notably). Neither qw_match nor
-- qw_no_match's regex matches this sentence, so without an explicit handler
-- the QuickWhere trigger group is left enabled and the next unrelated line
-- of output gets misread as a failed match, incrementing qw.index and
-- resending 'where N.mob' forever.
function qw_area_too_complex()
    if not qw.active or qw_expired() or not qw.marked then return end
    qw_reset(qw.exact)
    InfoNote("SnD: Quick-where stopped -- too many doors and fences to see who is in this area.")
end

-- Trigger handler: 'where' returned no match.
function qw_no_match()
    -- One that arrives before the marker answers an earlier query.
    if not qw.active or qw_expired() or not qw.marked then return end
    qw_reset(qw.exact)
    if has_activity_target() then
        if type(gq_repop_wait_start) == "function" then
            local waiting, tries = gq_repop_wait_start()
            -- The suggestions were shown the first time.
            if waiting and tries > 0 then return end
        end
        if type(gq_keeps_room_list) == "function" and gq_keeps_room_list() then
            InfoNote("SnD: not seen by 'where'. 'nx' tries the next room it has been in.")
            return
        end
        -- Show DB-backed room suggestions.
        local rows = lookup_not_found_mob(
            snd_target_label():lower(),
            current_target.area or gmcp("room.info.zone") or ""
        )
        if #rows == 0 then return end

        local total = 0
        for _, r in ipairs(rows) do total = total + r.seen_count end
        for _, r in ipairs(rows) do
            r.percentage = total > 0 and (r.seen_count / total) or 0
        end
        table.sort(rows, function(a,b) return a.seen_count > b.seen_count end)

        InfoNote("\nSnD: Mob not found in current room.  Previous sightings:")
        search_rooms_results(rows)
    end
end

-- ─── HUNT TRICK ──────────────────────────────────────────────────────────────

function ht_reset()
    EnableTriggerGroup("HuntTrick", false)
    ht = {index=1, first_target=true, active=false}
end

-- 'ht' with no argument.
function ht_noarg()
    if not has_target() then
        InfoNote("\nSnD: Hunt trick has no target. Use 'xcp', 'ht <mob>', or 'qw <mob>'.\n")
        return
    end
    do_hunt_trick(ht.index or 1, current_target.keyword)
end

-- 'ht [<index>] <mob>' alias handler.
function ht_arg(name, line, wildcards)
    local ix = tonumber(wildcards.index) or 1
    set_adhoc_target(wildcards.mob)
    if type(xg_draw_window) == "function" then xg_draw_window() end
    do_hunt_trick(ix, current_target.keyword)
end

function do_hunt_trick(ix, s)
    ht.index = ix or 1

    -- Skip hunt entirely for mobs tagged nohunt.
    if has_activity_target() and
       mob_has_tag(current_target.name, current_target.area, "nohunt") then
        if mob_has_tag(current_target.name, current_target.area, "nowhere") then
            InfoNote("SnD: Mob tagged nohunt+nowhere — skipping both hunt and where.")
        else
            InfoNote("SnD: Mob tagged nohunt — mob cannot be hunted, using quick where.")
            qw_exact()
        end
        return
    end

    EnableTriggerGroup("AutoHunt", false)
    EnableTriggerGroup("HuntTrick", true)
    ht.active = true
    if ix == 1 then
        Send(string.format("hunt %s", s))
    else
        Send(string.format("hunt %s.%s", ix, s))
    end
end

-- Trigger: hunt found a mob — continue to next index.
function ht_continue()
    ht.first_target = false
    if not has_target() then return end

    local nxt = (ht.index or 1) + 1
    -- Bounded for the same reason quick-where is (see the 101 cap above, and
    -- the doors-and-fences fix in 3aef39b): this loop only ends when ht_complete
    -- or ht_fail matches a line, and when that output is not recognised there is
    -- nothing else to stop it sending 'hunt N.mob' indefinitely.
    if nxt >= HUNT_INDEX_LIMIT then
        DebugNote("SnD: hunt trick: too many iterations, giving up.")
        ht_reset()
        return
    end
    do_hunt_trick(nxt, current_target.keyword)
end

-- Trigger: hunt arrived at target — run qw to pin-point room.
--
-- The hunt index is captured before ht_reset() clears it, and handed on to the
-- quick-where that pins the room.
function ht_complete(name, line, wildcards)
    EnableTriggerGroup("AutoHunt", false)
    local ix = ht.index or 1
    ht_reset()
    if has_activity_target() then
        qw_exact(ix)
    elseif has_target() then
        qw_arg(ix, current_target.keyword)
    end
end

-- Trigger: "<mob> is here!" -- the Nth mob of that name is in this room.
-- Hunt answers this before it checks whether the mob is a campaign or gquest
-- target, so a target standing here looks like its namesakes. Keep walking the
-- indexes, and count these for ht_fail.
function ht_here()
    ht.here = (ht.here or 0) + 1
    ht_continue()
end

-- Trigger: hunt failed.
function ht_fail()
    local was_first, here = ht.first_target, ht.here
    ht_reset()
    -- Every mob of the name elsewhere answered hunt, so none of them is a
    -- campaign or gquest target (those cannot be hunted): it is one of the
    -- mobs standing here. Not certain, but by far the likeliest.
    if here and has_target()
    and (current_target.activity == "cp" or current_target.activity == "gq") then
        InfoNote(string.format("SnD: The target is very likely in this room: one of the %d here named '%s'.",
            here, tostring(current_target.name)))
    elseif was_first and has_activity_target() then
        InfoNote("SnD: Hunt trick failed — trying quick where.")
        qw_exact()
    else
        InfoNote("SnD: Hunt trick failed.")
    end
end

-- Trigger: 'abort' or similar canceled hunt.
function ht_abort(name, line, wildcards)
    ht_reset()
    InfoNote("SnD: Hunt trick canceled.")
end

-- ─── QUICK SCAN / QUICK KILL / SMART SCAN ────────────────────────────────────

function quick_scan()
    -- Skip scan for mobs tagged noscan (they don't appear in scan output).
    if has_activity_target() and
       mob_has_tag(current_target.name, current_target.area, "noscan") then
        InfoNote("SnD: Mob tagged noscan — mob not visible in scan output, skipping scan.")
        return
    end
    if has_target() then
        sound_not_played = true  -- suppress "target nearby" beep when scan fires as part of a deliberate search
    end
    local kw = scan_mode() == "target" and has_target() and snd_target_keyword()
    Send(kw and ("scan " .. kw) or "scan")
    if type(scan_sent_by_snd) == "function" then scan_sent_by_snd(kw) end
    return true
end

function smart_scan()
    if has_activity_target() then
        if mob_has_tag(current_target.name, current_target.area, "noscan") then
            InfoNote("SnD: Skipping scan — mob is tagged noscan.")
            return
        end
        local mode = scan_mode()
        local kw = mode == "target" and snd_target_keyword()
        running_smart_scan = mode ~= "none"
        SendNoEcho(kw and ("scan " .. kw) or "scan")
        if type(scan_sent_by_snd) == "function" then scan_sent_by_snd(kw) end
        return true
    else
        return quick_scan()
    end
end

function quick_kill(name, line, wildcards)
    if not has_target() then
        InfoNote("\nSnD: Quick-kill has no target. Use 'ht', 'qw', or 'xcp'.\n")
        return
    end
    local kw = snd_target_keyword()
    if not kw then
        InfoNote("\nSnD: Quick-kill has no keyword for the current target. " ..
                 "Set one with 'xset kw'.\n")
        return
    end
    -- Quoted because gmkw returns up to two words, and a combat command takes
    -- only the first one: 'kill bleeding warrior' attacks whatever 'bleeding'
    -- matches. Quoting single-word keywords too is harmless and keeps this to
    -- one rule.
    --
    -- This is the only send that needs it. 'hunt', 'scan <kw>' and 'where'
    -- take the rest of the line, so a two-word keyword already reaches them
    -- whole -- 'where 3.garden eel' comes back as "There is no 3.garden eel
    -- around here.", the argument echoed intact. Quoting those would send the
    -- quotes as part of the name. (If a numbered target is ever wanted here,
    -- the game's form is 2.'bleeding warrior', index outside the quotes.)
    local targ_name = " '" .. kw .. "'"
    local cmd_str   = snd_get_setting("quick_kill_command", "k")
    for cmd in cmd_str:gmatch("[^;]+") do
        cmd = Trim(cmd)
        if cmd:find("%t", 1, true) then
            -- %t: the keyword exactly where the player put it, no quotes
            -- added, for an alias of their own that quotes its argument.
            Execute((cmd:gsub("%%t", function() return kw end)))
        elseif cmd:match("%s+notarg$") then
            Execute((cmd:gsub("%s+notarg$", "")))  -- "notarg" suffix = send command without target name
        else
            Execute(cmd .. targ_name)
        end
    end
end

function xset_quick_kill_command(name, line, wildcards)
    local arg = Trim(wildcards.arg or "")
    if arg == "" then
        InfoNote("SnD: Quick-kill command: '" ..
            snd_get_setting("quick_kill_command", "k") .. "'")
    else
        snd_set_setting("quick_kill_command", arg, false)
        InfoNote("SnD: Quick-kill command set to: '" .. arg .. "'")
    end
end

function xset_silent_mode(name, line, wildcards)
    local opt = Trim(wildcards[1] or ""):lower()
    if opt == "" then
        InfoNote("SnD: Silent mode: " ..
            string.upper(snd_get_setting("silent_mode", "off")))
    elseif opt == "on" or opt == "off" then
        snd_set_setting("silent_mode", opt, false)
        InfoNote("SnD: Silent mode is now " .. string.upper(opt) .. ".")
    else
        UsageNote("SnD: xset silent [on|off]")
    end
end

-- ─── NEAR (hunt a mob close to a target that cannot be hunted) ───────────────
--
-- Campaign mobs refuse to be hunted.  'xnear' looks for another mob S&D has
-- seen in the target's room, one whose keyword would not also pick the target,
-- and failing that the mob seen closest to the target's room, so that hunting
-- it brings the player as near the target as it can.

local near_list = {}     -- what 'xnear' last showed, for 'xnear <n>'
local NEAR_MAX  = 8

local function near_words(s)
    local t = {}
    for w in tostring(s or ""):lower():gmatch("[%w%-']+") do t[#t + 1] = w end
    return t
end

-- Would 'hunt <kw>' pick this name?  Every word of the keyword has to begin a
-- word of the name, which is how the game matches them.
function near_kw_matches(kw, name)
    local kws, nws = near_words(kw), near_words(name)
    if #kws == 0 then return false end
    for _, k in ipairs(kws) do
        local hit = false
        for _, n in ipairs(nws) do
            if n:sub(1, #k) == k then hit = true; break end
        end
        if not hit then return false end
    end
    return true
end

-- The mobs worth hunting for a target standing in room 'troom' of 'zone'.
-- Returns a list { mob, kw, roomid, room_name, hops, rooms } (hops 0 = the same
-- room), and a flag that says whether the room-by-room distances were usable.
function near_candidates(db, tname, zone, troom, hops_fn, kw_fn, skip_fn)
    local best = {}      -- mob (lower) -> row; the room nearest the target wins
    local rooms_of = {}  -- mob -> { roomid = true }
    local all = {}
    local verdict = {}   -- mob -> keyword, or false when it is not worth hunting
    for r in db:nrows("SELECT mob, room_name, roomid, seen_count FROM mob_sightings " ..
                      "WHERE zone = " .. fixsql(zone) .. " AND mob != " .. fixsql(tname) .. " COLLATE NOCASE") do
        local m = r.mob:lower()
        if m ~= tostring(tname):lower() then
            local ok = verdict[m]
            if ok == nil then
                local kw = kw_fn(r.mob, zone)
                ok = (kw and kw ~= "" and not near_kw_matches(kw, tname) and not skip_fn(r.mob, zone)) and kw or false
                verdict[m] = ok
            end
            local kw = ok
            if kw then
                all[#all + 1] = { mob = r.mob, kw = kw, roomid = tonumber(r.roomid), room_name = r.room_name,
                                  seen = tonumber(r.seen_count) or 0 }
                rooms_of[m] = rooms_of[m] or {}
                rooms_of[m][tonumber(r.roomid)] = true
            end
        end
    end
    local function count(m) local n = 0; for _ in pairs(rooms_of[m]) do n = n + 1 end; return n end

    local out = {}
    for _, c in ipairs(all) do
        if c.roomid == troom then
            local m = c.mob:lower()
            if not best[m] or c.seen > best[m].seen then
                best[m] = c; c.hops = 0; c.rooms = count(m)
            end
        end
    end
    for _, c in pairs(best) do out[#out + 1] = c end
    local usable = true
    if #out == 0 then
        local ids, seen = {}, {}
        for _, c in ipairs(all) do
            if not seen[c.roomid] then seen[c.roomid] = true; ids[#ids + 1] = c.roomid end
        end
        local dist = hops_fn(troom, ids) or {}
        usable = false      -- true only if some candidate room is reachable
        for _, id in ipairs(ids) do if dist[tostring(id)] then usable = true; break end end
        for _, c in ipairs(all) do
            local h = dist[tostring(c.roomid)]
            if h then
                local m = c.mob:lower()
                local b = best[m]
                if not b or h < b.hops or (h == b.hops and c.seen > b.seen) then
                    c.hops = h; c.rooms = count(m); best[m] = c
                end
            end
        end
        for _, c in pairs(best) do out[#out + 1] = c end
    end
    table.sort(out, function(a, b)
        if a.hops ~= b.hops then return a.hops < b.hops end
        if a.seen ~= b.seen then return a.seen > b.seen end
        return a.mob:lower() < b.mob:lower()
    end)
    return out, usable
end

-- The room S&D believes the current target is in.
local function near_target_room(db)
    local ix = current_target.index
    local e = ix and main_target_list and main_target_list[ix]
    -- The list may have been rebuilt since the target was picked.
    if e and tostring(e.mob or ""):lower() ~= tostring(current_target.name or ""):lower() then e = nil end
    local rid = e and tonumber(e.roomid)
    if rid and rid > 0 then return rid, e.roomName end
    rid = tonumber(current_target.roomid)
    if rid and rid > 0 then return rid, current_target.room_name end
    local zone = current_target.area or ""
    for r in db:nrows("SELECT roomid, room_name FROM mob_sightings WHERE mob = " ..
                      fixsql(tostring(current_target.name or ""):lower()) .. " AND zone = " .. fixsql(zone) ..
                      " ORDER BY seen_count DESC LIMIT 1") do
        return tonumber(r.roomid), r.room_name
    end
    return nil
end

function snd_near_cmd(name, line, wildcards)
    local arg = tonumber(Trim(tostring(wildcards and wildcards.n or "")))
    if not has_target() then
        InfoNote("SnD: xnear has no target. Pick one with 'xcp' first.")
        return
    end
    if arg then
        local c = near_list.target == snd_target_label() and near_list[arg] or nil
        if not c then
            InfoNote("SnD: no item " .. arg .. " in the last 'xnear' list. Type 'xnear' to make one.")
            return
        end
        InfoNote(string.format("SnD: hunting %s (%s) -- %s.", c.mob, c.kw,
            c.hops == 0 and "in the target's room" or (c.hops .. " room(s) from it")))
        auto_hunt(nil, nil, { arg = c.kw })
        return
    end

    local db = db_open()
    local troom, troom_name = near_target_room(db)
    if not troom then
        db_close(db)
        InfoNote("SnD: S&D has no known room for " .. snd_target_label() .. ", so it cannot look for mobs near it.")
        return
    end
    local zone = current_target.area or ""
    -- Keywords the player set and nohunt tags are read once for the zone, not
    -- with a database opened for every mob.
    local override, nohunt = {}, {}
    local cid = type(get_current_char_id) == "function" and get_current_char_id() or nil
    pcall(function()
        for r in db:nrows("SELECT mob_name, keyword, char_id FROM mob_keywords WHERE zone = " .. fixsql(zone) ..
                          " AND (char_id IS NULL" .. (cid and (" OR char_id = " .. cid) or "") .. ")") do
            local m = tostring(r.mob_name):lower()
            if r.char_id ~= nil or override[m] == nil then override[m] = r.keyword end
        end
        for r in db:nrows("SELECT mob FROM mob_tags WHERE zone = " .. fixsql(zone) .. " AND nohunt = 1") do
            nohunt[tostring(r.mob):lower()] = true
        end
    end)
    local ok, list, usable = pcall(near_candidates, db, tostring(current_target.name or ""), zone, troom,
        function(from, rooms) return pathing_distances(from, rooms) end,
        function(mob, z) return override[mob:lower()] or gmkw_algorithm(mob, z) end,
        function(mob) return nohunt[mob:lower()] == true end)
    db_close(db)
    if not ok then
        InfoNote("SnD: xnear failed: " .. tostring(list))
        return
    end

    near_list = { target = snd_target_label() }
    if #list == 0 then
        InfoNote("SnD: no other mob is known " .. (usable and "near" or "or reachable from") .. " " .. snd_target_label() ..
                 " (room " .. troom .. ") in this area. Scan and hunt around the area to teach S&D more.")
        return
    end
    InfoNote(string.format("SnD: mobs near %s (room %d%s), hunt one to get close:", snd_target_label(), troom,
        troom_name and (", " .. troom_name) or ""))
    for i, c in ipairs(list) do
        if i > NEAR_MAX then break end
        near_list[i] = c
        InfoNote(string.format("  %d. %-28s hunt %-14s %s%s", i, c.mob, c.kw,
            c.hops == 0 and "same room" or (c.hops .. " room(s) away"),
            c.rooms > 1 and (", seen in " .. c.rooms .. " rooms") or ""))
    end
    InfoNote("SnD: 'xnear <n>' auto-hunts that mob.")
end
