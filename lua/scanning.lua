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
local scan_hits  = {}
local scan_where = ""

-- ─── SCAN MODE ────────────────────────────────────────────────────────────────

local SCAN_MODES = {
    target    = "scan for your current target only.",
    highlight = "scan everything and highlight your targets.",
    window    = "scan everything and list where your target is in a window.",
    none      = "scan normally; S&D changes nothing.",
}

function scan_mode()
    local m = snd_get_setting("scan_mode", "highlight")
    return SCAN_MODES[m] and m or "highlight"
end

-- Alias handler: 'xset smartscan [target|highlight|window|none]'
function xset_smartscan(name, line, wildcards)
    local m = tostring(wildcards and wildcards.mode or ""):lower()
    if SCAN_MODES[m] then
        snd_set_setting("scan_mode", m, false)
        if m ~= "window" and type(scan_popup_hide) == "function" then scan_popup_hide() end
    elseif m ~= "" then
        UsageNote("SnD: xset smartscan: use target, highlight, window or none.")
        return
    end
    InfoNote("SnD: smartscan is '" .. scan_mode() .. "': " .. SCAN_MODES[scan_mode()])
    if m == "" then InfoNote("SnD: Usage: xset smartscan <target|highlight|window|none>") end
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
end

function scan_end()
    EnableTriggerGroup("scan", false)

    for _, room in ipairs(scan_full_display) do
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

    if running_smart_scan and not (activity_target_found_here
    or quest_target_found_here or target_found_nearby or other_target_found_here) then
        ColourNote(RGBColourToName(GetNormalColour(8)), "", "You see no targets around.")
    end

    write_mob_list_to_db(scanned_mobs_here)

    if scan_mode() == "window" and type(scan_popup_show) == "function" then
        -- With a target, its locations only; without, every target seen.
        local hits = scan_hits
        if current_target then
            hits = {}
            for _, h in ipairs(scan_hits) do
                if h.current then hits[#hits+1] = h end
            end
        end
        scan_popup_show(hits)
    end

    if scan_mode() ~= "none" and not quest_target_found_here then
        if activity_target_found_here then
            play_target_found_sound()
        else
            -- A narrowed scan cannot be counted against the room.
            if running_smart_scan and scan_mode() ~= "target"
            and #scanned_mobs_here + players_here < mob_count_here then
                InfoNote("SnD: Potential noscan mob. Running consider.")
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
end


function scan_mob(name, line, wildcards, style)
    -- Players are shown as sent, but are not mobs to record or match.
    -- (Player) can appear in flags or mob_name; check all three patterns.
    local function show_player()
        -- Counted even when hidden: the noscan check compares with the room.
        if scanning_current_room then players_here = players_here + 1 end
        if snd_get_setting("scan_players", "on") == "on" then
            mobs_in_scanned_room[#mobs_in_scanned_room+1] = convert_full_styles(style)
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
    if #tags > 0 then
        local label = {}
        for i = 2, #tags - 1 do label[#label+1] = tags[i].text end
        local t = current_target
        local current = t and (not t.activity
            and tags[2].text == "T"
            or tostring(t.name):lower() == mob_name:lower()) or false
        scan_hits[#scan_hits+1] = { where = scan_where, mob = mob_name, current = current,
                                    tag = table.concat(label):match("^[^%]]*") }
    end
    -- 'window' and 'none' print the line as the game sent it.
    if mode == "window" or mode == "none" then tags = {} end

    local padding      = 5
    local mob_styled   = {}
    for _, tag in ipairs(tags) do
        mob_styled[#mob_styled+1] = {style=0, color=tag.colour, bcolor="", text=tag.text}
        padding = padding - #tag.text
    end
    padding = math.max(0, padding)
    -- A tagged mob is a target: light up its line.
    local highlight = #tags > 0 and snd_get_setting("color_scan_target", "#5C4A00")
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
        if target.is_dead ~= "yes"
        and (cur_zone == target.arid or target.link_type == "unknown")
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
    local t = current_target
    if #tags == 0 and t and not t.activity and t.keyword then
        local words, matched = " " .. lower_name:gsub("[^%w]+", " "), false
        for word in t.keyword:lower():gsub("^%d+%.", ""):gmatch("%w+") do
            matched = words:find(" " .. word, 1, true) ~= nil
            if not matched then break end
        end
        if matched then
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

    write_mob_list_to_db({ mob_name })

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
                      #tags > 0 and snd_get_setting("color_scan_target", "#5C4A00") or nil)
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
function consider_begin(smart)
    activity_target_found_here = false
    quest_target_found_here    = false
    con_after_scan             = smart and true or false
end

function consider_end()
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
    activity_target_found_here = false
    quest_target_found_here    = false
    EnableTrigger("consider_end", false)
    EnableTrigger("consider_end_empty", false)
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
