-- scanning.lua
-- Scan/consider output processing, smart scan, roomchars, mob activity tags.
-- Depends on: constants.lua, util.lua, db.lua, mobs.lua, targets.lua,
--             settings.lua, hunting.lua

-- ─── SCAN STATE ───────────────────────────────────────────────────────────────

-- Built during a scan sequence; flushed in scan_end().
local scan_full_display        = {}
local mobs_in_scanned_room     = {}
local doors_in_scanned_room    = {}
local scanned_mobs_here        = {}
local players_here             = 0   -- roomchars counts these lines too

-- Flags set during scan processing.
local scanning_current_room    = false
local activity_target_found_here = false
local quest_target_found_here  = false
local target_found_nearby      = false
local other_target_found_here  = false

-- Set by roomchars triggers; used by smart_scan to detect noscan mobs.
mob_count_here = 0

-- True after scan_end when consider should follow (noscan mob suspected).
local con_after_scan = false


-- Where this scan saw a target, for the scan window.
local scan_hits  = {}   -- every mob and player seen, for the scan window
local scan_where = ""

-- ─── A TYPED TARGET ───────────────────────────────────────────────────────────

local NOT_A_MOB = {}
for w in ("n s e w u d north south east west up down here"):gmatch("%a+") do NOT_A_MOB[w] = true end

local typed_word, typed_at   -- sent, its output not yet seen
local scan_word              -- the word the current scan was asked for
local scan_bare              -- 'scan' alone: no particular target
local remembered             -- the last name typed ('xset scanremember on')

-- Every command sent to the game passes through here.
function scan_typed(text)
    local cmd = tostring(text):lower():match("^%s*(.-)%s*$")
    local word = cmd:match("^scan%s+(.+)$")
    if not word and cmd ~= "scan" then return end
    word = word and word:gsub("^%d+%.", "")
    typed_word = false                  -- false: sent without a name
    if word and not NOT_A_MOB[word] then typed_word = word end
    typed_at = os.time()
end

-- What 'smartscan target' narrows a scan to: nil for a normal scan.
function scan_target_keyword()
    if scan_mode() ~= "target" or not current_target then return nil end
    -- A noscan mob never shows, so narrowing to it would show nothing at all.
    if has_activity_target()
    and mob_has_tag(current_target.name, current_target.area, "noscan") then
        return nil
    end
    return snd_target_keyword()
end

-- Alias handler: 'scan' on its own.
function scan_command()
    if remembered and snd_get_setting("scan_remember", "off") == "on" then
        Send("scan " .. remembered)
        return
    end
    local kw = scan_target_keyword()
    Send(kw and ("scan " .. kw) or "scan")
    -- After Send: the target's keyword is not a name the player typed.
    if kw then scan_sent_by_snd(kw) end
end

-- Alias handler: 'scanclear'
function scan_clear()
    InfoNote(remembered and ("SnD: forgot the scan target '" .. remembered .. "'.")
             or "SnD: no scan target to forget.")
    remembered = nil
end

-- Alias handler: 'xset scanremember [on|off]'
function xset_scan_remember(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state ~= "on" and state ~= "off" then
        state = snd_get_setting("scan_remember", "off") == "on" and "off" or "on"
    end
    snd_set_setting("scan_remember", state, false)
    if state == "off" then remembered = nil end
    InfoNote("SnD: remember the scan target " .. state:upper())
end

local sent_name, sent_at     -- S&D's own scan went out with a name
local targeted               -- this scan was sent for a name

-- S&D's own scans pass through there too, and are not the player asking.
function scan_sent_by_snd(keyword)
    typed_word = nil
    sent_name, sent_at = keyword and true or false, os.time()
end

-- Every word asked for starts a word of the name: 'shu' finds 'Shuazi'.
local function name_matches(mob_name, keyword)
    local words, matched = " " .. mob_name:lower():gsub("[^%w]+", " "), false
    for word in keyword:lower():gsub("^%d+%.", ""):gmatch("%w+") do
        matched = words:find(" " .. word, 1, true) ~= nil
        if not matched then break end
    end
    return matched
end

local function is_asked(mob_name)
    return scan_word ~= nil and scan_mode() ~= "none" and name_matches(mob_name, scan_word)
end

-- ─── SCAN MODE ────────────────────────────────────────────────────────────────

local SCAN_MODES = {
    target    = "scan for your current target only.",
    highlight = "scan everything and highlight your targets.",
    none      = "scan normally; S&D changes nothing.",
}

function scan_mode()
    local m = snd_get_setting("scan_mode", "highlight")
    if m == "window" then    -- once a mode of its own
        snd_set_setting("scan_mode", "highlight", false)
        snd_set_setting("scan_window", "on", false)
        return "highlight"
    end
    return SCAN_MODES[m] and m or "highlight"
end

-- Alias handler: 'xset smartscan [target|highlight|window|none]'
function xset_smartscan(name, line, wildcards)
    local m = tostring(wildcards and wildcards.mode or ""):lower()
    if m == "window" then
        xset_scan_window("", "", { state = "on" })
        return
    end
    if SCAN_MODES[m] then
        snd_set_setting("scan_mode", m, false)
    elseif m ~= "" then
        UsageNote("SnD: xset smartscan: use target, highlight or none.")
        return
    end
    InfoNote("SnD: smartscan is '" .. scan_mode() .. "': " .. SCAN_MODES[scan_mode()])
    if m == "" then InfoNote("SnD: Usage: xset smartscan <target|highlight|none>") end
end

function scan_window_on()
    scan_mode()    -- converts the old 'window' mode first
    return snd_get_setting("scan_window", "off") == "on"
end

-- Alias handler: 'xset scanwin [on|off]'
function xset_scan_window(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state ~= "on" and state ~= "off" then
        state = scan_window_on() and "off" or "on"
    end
    scan_mode()
    snd_set_setting("scan_window", state, false)
    if state == "off" and type(scan_popup_hide) == "function" then scan_popup_hide() end
    InfoNote("SnD: scan window " .. state:upper())
end

-- Only while the window is on, so a scan is never shown nowhere.
local function scan_hidden()
    return scan_window_on() and snd_get_setting("scan_hide", "off") == "on"
end

-- Alias handler: 'xset scanhide [on|off]'
function xset_scan_hide(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state ~= "on" and state ~= "off" then
        state = snd_get_setting("scan_hide", "off") == "on" and "off" or "on"
    end
    snd_set_setting("scan_hide", state, false)
    InfoNote("SnD: hide scans from the main window " .. state:upper())
    if state == "on" and not scan_window_on() then
        InfoNote("SnD: takes effect with 'xset scanwin on'.")
    end
end

local DEFAULT_HIGHLIGHT = "#5C4A00"

-- The background behind a target, or nil when highlighting is off.
function scan_highlight()
    local c = snd_get_setting("color_scan_target", DEFAULT_HIGHLIGHT)
    if c == "off" then return nil end
    return c ~= "" and c or DEFAULT_HIGHLIGHT
end

-- Alias handler: 'xset scancolor [<colour>|default|off]'
function xset_scan_colour(name, line, wildcards)
    local c = tostring(wildcards and wildcards.colour or ""):lower():match("^%s*(.-)%s*$")
    if c == "" then
        InfoNote("SnD: scan highlight color is " .. (scan_highlight() or "off") ..
                 ".  Usage: xset scancolor <name|#RRGGBB|default|off>")
        return
    end
    if c == "default" then c = DEFAULT_HIGHLIGHT:lower() end
    if c ~= "off" and ColourNameToRGB(c) == -1 then
        UsageNote("SnD: '" .. c .. "' is not a color. Use a name or #RRGGBB.")
        return
    end
    if c:sub(1, 1) == "#" then c = c:upper() end
    snd_set_setting("color_scan_target", c, true)
    InfoNote("SnD: scan highlight color set to " .. c)
end

-- Alias handler: 'xset scanplayers [on|off]'
function xset_scan_players(name, line, wildcards)
    local state = tostring(wildcards and wildcards.state or ""):lower()
    if state ~= "on" and state ~= "off" then
        state = snd_get_setting("scan_players", "on") == "on" and "off" or "on"
    end
    snd_set_setting("scan_players", state, false)
    InfoNote("SnD: show players on scan " .. state:upper())
end

-- ─── STYLE HELPERS ────────────────────────────────────────────────────────────

local function convert_one_style(s)
    return {
        style  = s.style  or 0,
        color  = RGBColourToName(s.textcolour),
        bcolor = RGBColourToName(s.backcolour),
        text   = s.text,
    }
end

local function convert_full_styles(styles)
    local out = {}
    for _, s in ipairs(styles) do out[#out+1] = convert_one_style(s) end
    return out
end

-- ─── SCAN TRIGGER HANDLERS ────────────────────────────────────────────────────

function scan_start()
    EnableTriggerGroup("scan", true)
    doors_in_scanned_room = {}
    scanned_mobs_here     = {}
    players_here          = 0
    scan_full_display     = {{doors = doors_in_scanned_room}}
    scan_hits, scan_where = {}, ""
    -- A word left over from a scan the game refused is forgotten.
    local fresh = typed_word ~= nil and os.time() - typed_at <= 10
    scan_word = fresh and typed_word or nil
    scan_bare = fresh and typed_word == false
    -- 'smartscan target' applies to these only; any other scan is a normal one.
    targeted = scan_word ~= nil or (sent_name == true and os.time() - sent_at <= 10)
    sent_name = nil
    -- Here, not when sent: S&D's own scans have been struck out by now.
    if scan_word and snd_get_setting("scan_remember", "off") == "on" then remembered = scan_word end
    typed_word = nil
end

-- ─── THE ARRIVAL 'WHERE' ─────────────────────────────────────────────────────
-- On arrival the automatic 'where' waits for the arrival scan or consider, and
-- is dropped when that already showed the target in the room.
local held_where, held_seq = nil, 0
local held_for                  -- the target the held 'where' is about
local HOLD_SECS = 3     -- a scan refused (asleep, fighting) never ends

function look_done(found)
    local ask = held_where
    held_where = nil
    -- Another target since: the question is no longer the one that was held.
    if not ask or held_for ~= (current_target and current_target.name) then return end
    if found then
        InfoNote("SnD: ", snd_target_label(), " is here -- no 'where' needed ('qw' asks anyway).")
    else
        ask()
    end
end

-- A new walk: whatever was held belonged to the room being left.
function drop_held_where()
    held_where = nil
end

function where_hold_expired(seq)
    if seq == held_seq then look_done(false) end
end

function hold_where_for_look(ask)
    held_where, held_seq = ask, held_seq + 1
    held_for = current_target and current_target.name
    local rc = DoAfterSpecial(HOLD_SECS, "where_hold_expired(" .. held_seq .. ")", sendto.script)
    if rc ~= nil and rc ~= 0 then look_done(false) end
end

local function target_seen_here()
    if activity_target_found_here then return true end
    return quest_target_found_here and current_target ~= nil
        and current_target.activity == "quest" or false
end

function scan_end()
    EnableTriggerGroup("scan", false)

    local hidden = scan_hidden()
    for _, room in ipairs(hidden and {} or scan_full_display) do
        if room.mobs and (#room.mobs > 0 or #room.doors > 0) then
            if room.header then
                for _, s in ipairs(room.header) do
                    NoteStyle(s.style)
                    ColourTell(s.color, s.bcolor, s.text)
                end
                print("")
            end
            for _, mob in ipairs(room.mobs) do
                for _, s in ipairs(mob) do
                    NoteStyle(s.style)
                    ColourTell(s.color, s.bcolor, s.text)
                end
                print("")
            end
        end
        if #room.doors > 0 then
            for _, door in ipairs(room.doors) do
                for _, s in ipairs(door) do
                    NoteStyle(s.style)
                    ColourTell(s.color, s.bcolor, s.text)
                end
                print("")
            end
        end
    end

    local anyone, found = false, false
    for _, h in ipairs(scan_hits) do
        anyone = anyone or not h.door
        found  = found or h.lit or false
    end
    local looking = running_smart_scan or scan_word
                    or (scan_mode() == "target" and current_target and targeted)
    if not hidden and scan_mode() ~= "none" and (not anyone or (looking and not found)) then
        ColourNote(RGBColourToName(GetNormalColour(8)), "", "No targets visible.")
    end

    write_mob_list_to_db(scanned_mobs_here)

    if scan_window_on() and type(scan_popup_show) == "function" then
        local rows = scan_hits
        if scan_mode() == "target" and targeted then
            -- With a target, its locations only; without, every target seen.
            rows = {}
            for _, h in ipairs(scan_hits) do
                local wanted = h.asked
                if not scan_word then
                    wanted = h.lit and (h.current or scan_bare or not current_target)
                end
                if h.door or wanted then rows[#rows+1] = h end
            end
        end
        scan_popup_show(rows)
    end

    local seen_here, considering = target_seen_here(), false

    if scan_mode() ~= "none" and not quest_target_found_here then
        if activity_target_found_here then
            play_target_found_sound()
        else
            -- A narrowed scan cannot be counted against the room.
            if running_smart_scan and not (scan_mode() == "target" and targeted)
            and #scanned_mobs_here + players_here < mob_count_here then
                InfoNote("SnD: Potential noscan mob. Running consider.")
                considering = true    -- it reports instead
                consider_begin(true)
                SendNoEcho("con")
            end
            if target_found_nearby   then play_target_nearby_sound()     end
            if other_target_found_here then play_other_target_here_sound() end
        end
    end

    scanning_current_room      = false
    activity_target_found_here = false
    quest_target_found_here    = false
    target_found_nearby        = false
    other_target_found_here    = false
    running_smart_scan         = false
    if not considering then look_done(seen_here) end
end

function scan_location_current_room(name, line, wildcards, style)
    scanning_current_room = true
    scanned_mobs_here     = {}
    players_here          = 0
    scan_where            = "Right here"
    _setup_scan_room(style)
end

function scan_location_nearby_room(name, line, wildcards, style)
    scanning_current_room = false
    local header = {}
    for _, s in ipairs(style or {}) do header[#header+1] = s.text end
    scan_where = table.concat(header):match("^(.-) from here") or "Nearby"
    _setup_scan_room(style)
end

function _setup_scan_room(style)
    mobs_in_scanned_room  = {}
    doors_in_scanned_room = {}
    scan_full_display[#scan_full_display+1] = {
        header = convert_full_styles(style),
        mobs   = mobs_in_scanned_room,
        doors  = doors_in_scanned_room,
    }
end

function scan_door_nearby(name, line, wildcards, style)
    doors_in_scanned_room[#doors_in_scanned_room+1] = convert_full_styles(style)
    local text = {}
    for _, s in ipairs(style) do text[#text+1] = s.text end
    text = table.concat(text):match("^%s*(.-)%s*$")
    scan_hits[#scan_hits+1] = { where = scan_where, mob = text, text = text, door = true }
end


-- The (flags) that lead a scan line, each run in the color the game sent.
local function flag_runs(style, shown_as)
    local n = 0
    while true do
        local _, e = shown_as:find("^%s*%b()%s*", n + 1)
        if not e then _, e = shown_as:find("^%s*%b[]%s*", n + 1) end
        if not e then break end
        n = e
    end
    local full = {}
    for _, s in ipairs(style or {}) do full[#full+1] = s.text end
    local from = table.concat(full):find(shown_as, 1, true)
    if n == 0 or not from then return nil end
    local runs, at, to = {}, 1, from + n - 1
    for _, s in ipairs(style) do
        local part = s.text:sub(math.max(1, from - at + 1), math.max(0, to - at + 1))
        if part ~= "" then runs[#runs+1] = { text = part, colour = s.textcolour } end
        at = at + #s.text
    end
    return runs
end

function scan_mob(name, line, wildcards, style)
    -- Players are shown as sent, but are not mobs to record or match.
    -- (Player) can appear in flags or mob_name; check all three patterns.
    -- The line as the window lists it: every flag, then the name.
    local shown_as = (tostring(wildcards.flags or "") .. " " .. wildcards.mob_name)
                     :match("^%s*(.-)%s*$")
    -- Taken now: the lines are re-padded for the main window further down.
    local runs = flag_runs(style, shown_as)
    local function show_player()
        -- Counted even when hidden: the noscan check compares with the room.
        if scanning_current_room then players_here = players_here + 1 end
        if snd_get_setting("scan_players", "on") == "on" then
            local drawn = convert_full_styles(style)
            local asked = is_asked((shown_as:gsub("%b()", ""):gsub("%b[]", ""))) or nil
            if asked and scan_mode() == "highlight" and scan_highlight() then
                for _, run in ipairs(drawn) do run.bcolor = scan_highlight() end
            end
            mobs_in_scanned_room[#mobs_in_scanned_room+1] = drawn
            scan_hits[#scan_hits+1] = { where = scan_where, mob = shown_as, text = shown_as, runs = runs,
                                        asked = asked, lit = asked }
        end
    end
    local mob_name_raw = wildcards.mob_name
    -- The short form '(P)' is not among the trigger's flags, so it arrives at
    -- the front of the name, among any other leading (flags).
    local rest = mob_name_raw
    while true do
        local flag, after = rest:match("^%s*(%b())(.*)$")
        if not flag then break end
        if flag == "(P)" then
            show_player()
            return
        end
        rest = after
    end
    if string.match(wildcards.flags or "", "%(Player%)") or
       string.find(wildcards.flags  or "", "(P)", 1, true) or
       string.match(mob_name_raw,          "%(Player%)") then
        show_player()
        return
    end
    -- Strip flags (R)(I)(H) etc. for storage and activity matching;
    -- keep raw for display (flags are informational in scan output).
    local mob_name = strip_mob_flags(mob_name_raw)
    DebugNote(string.format("SnD: scan_mob raw=|%s| clean=|%s|", mob_name_raw, mob_name))
    local tags     = mob_activity_tags(mob_name, scanning_current_room)

    if scanning_current_room then
        scanned_mobs_here[#scanned_mobs_here+1] = mob_name
    end

    local mode = scan_mode()
    -- 'none' leaves the line as the game sent it.
    if mode == "none" then tags = {} end
    local row = { where = scan_where, mob = mob_name, text = shown_as, runs = runs }
    if #tags > 0 then
        local label = {}
        for i = 2, #tags - 1 do label[#label+1] = tags[i].text end
        local t = current_target
        row.current = t and (named_target_matches(mob_name)
            or tostring(t.name):lower() == mob_name:lower()) or false
        row.tag, row.lit = table.concat(label):match("^[^%]]*"), true
    end
    if is_asked(mob_name) then row.asked, row.lit = true, true end
    scan_hits[#scan_hits+1] = row

    local padding      = 5
    local mob_styled   = {}
    for _, tag in ipairs(tags) do
        mob_styled[#mob_styled+1] = {style=0, color=tag.colour, bcolor="", text=tag.text}
        padding = padding - #tag.text
    end
    padding = math.max(0, padding)
    -- A tagged mob is a target: light up its line.
    local highlight = row.lit and mode == "highlight" and scan_highlight()
    for i, s in ipairs(style) do
        if i == 1 and #tags > 0 then
            s.text = string.gsub(s.text, "^     ", string.rep(" ", padding))
        end
        local run = convert_one_style(s)
        if highlight then run.bcolor = highlight end
        mob_styled[#mob_styled+1] = run
    end
    mobs_in_scanned_room[#mobs_in_scanned_room+1] = mob_styled
end

function scan_empty(name, line, wildcards, style)
    -- scan_end says it in S&D's own words, except in 'none'.
    if scan_hidden() or scan_mode() ~= "none" then return end
    for _, s in ipairs(style) do
        ColourTell(RGBColourToName(s.textcolour),
                   RGBColourToName(s.backcolour), s.text)
    end
    print("")
end

-- ─── ROOMCHARS ────────────────────────────────────────────────────────────────

function roomchars_start()
    mob_count_here = 0
    EnableTrigger("roomchars", true)
end

function roomchars_end()
    EnableTrigger("roomchars", false)
end

function roomchars()
    mob_count_here = mob_count_here + 1
end

-- ─── MOB ACTIVITY TAGS ───────────────────────────────────────────────────────

-- Returns a list of {text, color} tag entries to prepend to a mob's scan line.
-- Tags: [CP], [GQ], [Q] for activity targets.
-- Side-effect: sets activity_target_found_here / target_found_nearby / other_target_found_here.
function named_target_matches(mob_name)
    local t = current_target
    if scan_bare or not t or t.activity or not t.keyword then return false end
    return name_matches(mob_name, t.keyword)
end

function mob_activity_tags(mob_name, in_current_room)
    local lower_name = mob_name:lower()
    local tags       = {}
    local cur_zone   = gmcp("room.info.zone") or ""

    -- Check main target list (CP/GQ).
    local on_list = false
    for _, target in ipairs(main_target_list) do
        -- Skip the ones already killed. Without this a completed target keeps
        -- being tagged and sounded on every scan, so the scan goes on pointing
        -- at the mob you have just finished with rather than the one you moved
        -- on to -- which reads as the scan being stuck on the old target.
        local here = cur_zone == target.arid or target.link_type == "unknown"
        -- One row per mob: this may be another of its candidate areas.
        for _, alt in ipairs(target.alts or {}) do
            here = here or alt.arid == cur_zone
        end
        if target.is_dead ~= "yes" and here
        and target.mob:lower() == lower_name then
            on_list = true
            break
        end
    end

    if on_list then
        if in_current_room then
            if has_activity_target()
            and snd_target_label():lower() == lower_name then
                activity_target_found_here = true
            else
                other_target_found_here = true
            end
        else
            target_found_nearby = true
        end
        tags[#tags+1] = {text="[",                       colour="gold"}
        tags[#tags+1] = {text=current_activity:upper(),  colour="magenta"}
        tags[#tags+1] = {text="] ",                      colour="gold"}
    end

    -- Check quest target.
    if quest_target and quest_target.mob
    and quest_target.mob:lower() == lower_name
    and quest_target.arid == cur_zone
    and quest_target.qstat ~= "3" then   -- 3: already killed
        if in_current_room then
            quest_target_found_here = true
        else
            target_found_nearby = true
        end
        tags[#tags+1] = {text="[",  colour="gold"}
        tags[#tags+1] = {text="Q",  colour="magenta"}
        tags[#tags+1] = {text="] ", colour="gold"}
    end

    -- A mob the player named ('qw', 'ht'): matched the way the game matches
    -- keywords, each word typed starting a word of the name.
    if #tags == 0 then
        if named_target_matches(mob_name) then
            tags = { {text="[", colour="gold"}, {text="T", colour="magenta"},
                     {text="] ", colour="gold"} }
        end
    end

    return tags
end

-- ─── CONSIDER ─────────────────────────────────────────────────────────────────

-- Called by triggers consider_mob_1 … consider_mob_13 (one per CONSIDER_OUTCOMES
-- entry).  The trigger name encodes the 1-based difficulty index so we can look
-- up the matching CON_DETAILS entry without running a string comparison against
-- all 13 patterns at runtime.
--
-- Original MUD line is omitted by the trigger (omit_from_output="y"); this
-- function always reprints with difficulty coloring and activity tags.
-- Print one span of a line in the colours the MUD sent it in.
--
-- MUSHclient hands a trigger the whole line's styles, so a piece of that line
-- has to be cut out of the runs. TruncateStyles does exactly that; it comes
-- from aardwolf_colors.lua, which the plugin already loads and already leans
-- on for strip_colours.
--
-- Returns true when it printed something coloured, false when the span could
-- not be located.
local function tell_span(line, style, text, bcolor)
    if type(line) ~= "string" or type(text) ~= "string" or text == "" then
        return false
    end
    if type(style) ~= "table" or type(TruncateStyles) ~= "function" then
        return false
    end
    local from = line:find(text, 1, true)
    if not from then return false end
    local runs = TruncateStyles(style, from, from + #text - 1)
    if type(runs) ~= "table" or not runs[1] then return false end
    for _, r in ipairs(runs) do
        ColourTell(RGBColourToName(r.textcolour),
                   bcolor or RGBColourToName(r.backcolour), r.text or "")
    end
    return true
end

-- Print a mob's flags and name in the colours they arrived in.
--
-- Located separately, because they are not next to each other in every
-- message. "A killer bee would be easy..." puts the name right after the
-- flags, so the two together are one contiguous span -- but "(F)(R) Best run
-- away from A vila while you can!" does not, and looking for the reassembled
-- "(F)(R) A vila" in that line finds nothing. Searching for one string only
-- meant the sentence-first messages silently fell back to flat silver, which
-- is why some mobs in a 'con all' came out coloured and others did not.
function snd_tell_mob_name(line, style, mob_flags, mob_name, bcolor)
    mob_flags = mob_flags or ""
    mob_name  = mob_name  or ""

    local ok_flags = (mob_flags ~= "") and tell_span(line, style, mob_flags, bcolor)
    if mob_flags ~= "" and not ok_flags then
        ColourTell("silver", bcolor or "", mob_flags)
    end
    -- The separator the flags capture swallowed, so the two do not run
    -- together when they are printed from different parts of the line.
    if mob_flags ~= "" and mob_name ~= "" and not mob_flags:match("%s$") then
        ColourTell("silver", "", " ")
    end
    if mob_name ~= "" and not tell_span(line, style, mob_name, bcolor) then
        ColourTell("silver", bcolor or "", mob_name)
    end
end

function consider_mob_line(name, line, wildcards, style)
    EnableTrigger("consider_end", true)

    -- Parse difficulty index from trigger name: "consider_mob_3" → 3.
    local con_index = tonumber(string.match(name, "consider_mob_(%d+)"))
    if not con_index then return end

    local details = CON_DETAILS[con_index]
    if not details then return end

    -- Flags captured separately and put back on the front. Every one of these
    -- triggers was anchored at ^, so a line that opens with "(G) " matched
    -- none of them -- and where the mob name came first instead, the flag was
    -- swallowed into the name. Reported by Obyron, whose fix this is.
    local mob_name_raw = Trim((wildcards.mob_flags or "") ..
                              (wildcards.mob_name  or ""))
    if mob_name_raw == "" then return end
    -- Strip leading flags for storage and activity matching; keep raw for display.
    local mob_name = strip_mob_flags(mob_name_raw)

    consider_note_sighting(mob_name)

    -- Check activity membership; sets activity_target_found_here side-effect.
    local tags = mob_activity_tags(mob_name, true)

    local cur_arid    = gmcp("room.info.zone") or ""
    local level_guess = mob_guess_level(mob_name:lower(), cur_arid, details)

    -- ── Print line: [TAGS] mob_name   <level range>  [Lv N] ─────────────────
    local tag_len = 0
    for _, tag in ipairs(tags) do
        ColourTell(tag.colour, "", tag.text)
        tag_len = tag_len + #tag.text
    end
    -- Left pad to column 5 (aligns mob name with untagged lines).
    local pad = string.rep(" ", math.max(0, 5 - tag_len))
    ColourTell("silver", "", pad)
    snd_tell_mob_name(line, style, Trim(wildcards.mob_flags or ""),
                      Trim(wildcards.mob_name or ""),
                      #tags > 0 and scan_highlight() or nil)
    -- Pad to column 32 (at least 2 spaces) before the level range.
    local spacer = string.rep(" ", math.max(2, 32 - #mob_name_raw))
    local con_color = snd_get_setting("color_con_" .. con_index, details.color)
    ColourTell(con_color, "", spacer .. details.level_range)
    if level_guess then
        ColourNote("silver", "", "  [Lv " .. level_guess .. "]")
    else
        print("")
    end
end

-- Called before sending a consider, so the run reports on itself.
--
-- activity_target_found_here is set by mob_activity_tags and cleared at the
-- end of a SCAN. A consider neither set nor cleared it, so it read whatever
-- the last scan had left there: after killing the target the flag stayed true
-- until something else reset it, and a consider then said nothing when it
-- should have, or said "target not visible here" about a target that no
-- longer existed. Running 'consider all' appeared to fix it because that
-- happened to write the flag afresh.
-- Sightings from one consider are written together when it ends: a write per
-- line is a transaction, and a disk sync, inside every trigger.
local _con_seen, _con_room = {}, nil

local function consider_flush()
    if #_con_seen > 0 then write_mob_list_to_db(_con_seen, _con_room) end
    _con_seen, _con_room = {}, nil
    if type(mob_duplicates_cache_clear) == "function" then mob_duplicates_cache_clear() end
end

function consider_note_sighting(mob_name)
    local rmid = gmcp("room.info.num")
    if _con_room and _con_room.rmid ~= rmid then consider_flush() end
    _con_room = _con_room or { rmid = rmid, name = gmcp("room.info.name"), zone = gmcp("room.info.zone") }
    _con_seen[#_con_seen + 1] = mob_name
end

function consider_begin(smart)
    consider_flush()
    activity_target_found_here = false
    quest_target_found_here    = false
    con_after_scan             = smart and true or false
end

function consider_end()
    consider_flush()
    local was_smart = con_after_scan
    con_after_scan  = false
    if was_smart and not activity_target_found_here then
        -- Only worth saying when there is a target it could have been about.
        -- With none -- killed, or the campaign over -- "target not visible
        -- here" describes nothing, which is what made it look like a stale
        -- target had been left behind.
        if type(has_activity_target) == "function" and has_activity_target() then
            InfoNote("SnD: Consider finished; ", snd_target_label(),
                     " is not visible here.")
        end
    end
    local seen_here = target_seen_here()
    activity_target_found_here = false
    quest_target_found_here    = false
    EnableTrigger("consider_end", false)
    EnableTrigger("consider_end_empty", false)
    look_done(seen_here)
end

function xset_con_overwrite(name, line, wildcards)
    local cur = snd_get_setting("con_overwrite", "on")
    local new = (cur == "on") and "off" or "on"
    snd_set_setting("con_overwrite", new, false)
    toggle_con_overwrite_triggers()
    InfoNote("SnD: Consider overwrite is now " .. string.upper(new) .. ".")
end

function toggle_con_overwrite_triggers()
    local on = snd_get_setting("con_overwrite", "on") == "on"
    -- "consider" is the group the XML actually defines for the 15 triggers
    -- that capture and re-render consider output.  The previous name here,
    -- "consider_overwrite", matches no trigger, and EnableTriggerGroup is
    -- silent about that -- so the setting saved, announced itself, and did
    -- nothing.  Turning it off now lets the game's own output through.
    EnableTriggerGroup("consider", on)
end

-- ─── SOUND ────────────────────────────────────────────────────────────────────
--
-- The sound files ship with the plugin, in a sounds/ folder.  They used to be
-- expected loose in the MUSHclient base directory and fetched at runtime by a
-- download_sounds() that was never called -- and could not have worked if it
-- had been, since it built its file list from two variables that were never
-- assigned and wrote to a different directory than playback read from.  So
-- sound was a documented, help-indexed feature that could not work on any
-- install.  That code is gone; these resolve against what is actually shipped.

-- Where the plugin itself lives, then the bootstrap's module directory.  A
-- manual install keeps sounds/ beside the .xml; a bootstrap install has them
-- under snd_modules/.  Resolved once and remembered.
local _sound_dir = nil

local function sound_path(filename)
    if _sound_dir then return _sound_dir .. filename end
    local candidates = {
        GetPluginInfo(GetPluginID(), 20) .. "sounds/",
        GetInfo(60) .. "snd_modules/sounds/",
        GetInfo(60) .. "sounds/",
    }
    for _, dir in ipairs(candidates) do
        local f = io.open(dir .. filename, "rb")
        if f then
            f:close()
            _sound_dir = dir
            return dir .. filename
        end
    end
    return nil
end

-- Plays a shipped sound, or says why it cannot -- once, not on every scan.
local _sound_warned = false
local function play_sound(filename)
    if snd_get_setting("sound_onoff", "off") ~= "on" then return end
    local path = sound_path(filename)
    if not path then
        if not _sound_warned then
            _sound_warned = true
            ErrorNote("SnD: cannot find ", filename, " -- the sounds/ folder ",
                      "is missing from your install. Turn sound off with ",
                      "'xset sound' or reinstall to restore it.")
        end
        return
    end
    PlaySound(0, path)
end

function play_target_found_sound()
    play_sound("target_nearby.wav")
end

function play_target_nearby_sound()
    play_sound("target_nearby.wav")
end

function play_other_target_here_sound()
    play_sound("other_target_here.wav")
end

-- The player's own file if one is chosen and still there, else a shipped one.
function play_quest_warning_sound()
    if snd_get_setting("sound_onoff", "off") ~= "on" then return end
    local own = snd_get_setting("quest_warn_sound", "")
    if own ~= "" then
        local f = io.open(own, "rb")
        if f then
            f:close()
            PlaySound(0, own)
            return
        end
        ErrorNote("SnD: cannot find your quest warning sound: ", own)
    end
    play_sound("target_nearby.wav")
end

function xset_sound(name, line, wildcards)
    local cur = snd_get_setting("sound_onoff", "off")
    local new = (cur == "on") and "off" or "on"
    snd_set_setting("sound_onoff", new, true)
    InfoNote("SnD: Sounds are now " .. string.upper(new) .. ".")
end

-- ─── TRIGGER / ALIAS SETUP ───────────────────────────────────────────────────

function setup_scan_con_triggers()
    toggle_con_overwrite_triggers()
end
