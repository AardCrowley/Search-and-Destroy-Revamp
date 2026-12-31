-- util.lua
-- Pure utility functions. No DB access. No game state. Safe to call from anywhere.
-- Depends on: constants.lua (NOTE_COLORS, PLUGIN_ID_GMCP_HANDLER, PLUGIN_ID_REPAINT_BUFFER,
--             PLUGIN_ID_Z_ORDER_MONITOR)

-- ─── SQL ──────────────────────────────────────────────────────────────────────

-- Escape s for safe embedding in a SQL string literal.
-- Returns the value wrapped in single quotes with internal quotes doubled.
-- Returns the string NULL (unquoted) if s is nil/false.
function fixsql(s)
    if s then
        return "'" .. (string.gsub(tostring(s), "'", "''")) .. "'"
    else
        return "NULL"
    end
end

-- ─── GMCP ─────────────────────────────────────────────────────────────────────

-- gmcp(s) is loaded via 'require "gmcphelper"' in the plugin script block.
-- We only define send_gmcp_packet here because it is not in the package.

function send_gmcp_packet(s)
    CallPlugin(PLUGIN_ID_GMCP_HANDLER, "Send_GMCP_Packet", s)
end

-- ─── CONDITIONALS ─────────────────────────────────────────────────────────────

function ifc(condition, ctrue, cfalse)
    if condition then
        return ctrue
    else
        return cfalse
    end
end

-- ─── STRING UTILITIES ─────────────────────────────────────────────────────────

-- Truncate str to max_length characters, appending "..." if truncated.
function ellipsify(str, max_length)
    if #str <= max_length then
        return str
    else
        -- Reserve 3 chars for "..." so the result is exactly max_length chars.
        return str:sub(1, math.max(0, max_length - 3)) .. "..."
    end
end

-- Strip Aardwolf @-style color codes from a string.
function strip_colours(s)
    s = s:gsub("@@", "\0")          -- protect escaped @
    s = s:gsub("@%-", "~")          -- fix tildes (historical)
    s = s:gsub("@x%d?%d?%d?", "")  -- strip xterm color codes
    s = s:gsub("@.([^@]*)", "%1")   -- strip normal color codes and hidden garbage
    s = s:gsub("%z", "@")           -- restore escaped @ (%z: plain Lua 5.1 too)
    return s
end

-- Word-wrap str to limit columns with optional indentation.
-- indent  = prefix applied to all continuation lines (default "")
-- indent1 = prefix applied to the first line (default = indent)
function helpWrap(str, limit, indent, indent1)
    indent  = indent  or ""
    indent1 = indent1 or indent
    limit   = limit   or 76
    local here = 1 - #indent1
    return indent1 ..
        str:gsub(
            "(%s+)()(%S+)()",
            function(sp, st, word, fi)
                if fi - here > limit then
                    here = st - #indent
                    return "\n" .. indent .. word
                end
            end
        )
end

-- Split line into tokens matching delim (a gmatch pattern).
-- Default delim captures non-whitespace runs.
function split(line, delim)
    delim = delim or "%S+"
    local result = {}
    for token in string.gmatch(line, delim) do
        result[#result + 1] = token
    end
    return result
end

-- Sorted pairs iterator. f is an optional comparator for table.sort.
function spairs(t, f)
    local keys = {}
    for k in pairs(t) do
        keys[#keys + 1] = k
    end
    table.sort(keys, f)
    local i = 0
    return function()
        i = i + 1
        if keys[i] ~= nil then
            return keys[i], t[keys[i]]
        end
    end
end

-- Banker's rounding: round half to nearest even (avoids consistent upward bias).
function round_banker(x)
    if (x + 0.5) % 2 == 0 then
        return math.floor(x + 0.5)
    else
        return math.ceil(x - 0.5)
    end
end

function rtrim(s)
    local n = #s
    while n > 0 and s:sub(n, n):match("%s") do
        n = n - 1
    end
    return s:sub(1, n)
end

-- Strip leading Aardwolf mob/player status flags from a raw mob name.
-- Handles parenthesized flags (single or multi-word) like (R), (Red Aura),
-- (Golden Aura), (Animated), (Wounded), etc., and bracket tags like [AFK].
-- Player detection must be done on the raw name before calling this.
function strip_mob_flags(raw)
    local s = raw
    while true do
        local rest = s:match("^%([A-Za-z][A-Za-z ]*%)%s*(.+)$")
                  or s:match("^%(!%)%s*(.+)$")             -- Aimed, rendered as bare "(!)"
                  or s:match("^%[[A-Za-z%-]+%]%s*(.+)$")
        if rest then s = rest else break end
    end
    return s
end

-- Remove characters that are unsafe in filenames, leaving alphanumerics,
-- spaces, parentheses, underscores, and hyphens.
function sanitize_filename(str)
    return string.gsub(str, "[^%w%s()_-]", "")
end

-- Return the player's effective level for area-range comparisons.
-- Adds 10 * tier to the current level so higher-tier characters can access
-- appropriately-levelled areas.
function tier_level()
    local l = tonumber(gmcp("char.status.level")) or 0
    local t = tonumber(gmcp("char.base.tier"))    or 0
    return l + 10 * t
end

-- Format a duration in seconds as a compact human-readable string.
-- Returns "N/A" if duration is nil; returns "0s" for zero duration.
function format_duration(duration)
    if duration ~= nil then
        local days    = math.floor(duration / 86400)
        local hours   = math.floor(math.fmod(duration, 86400) / 3600)
        local minutes = math.floor(math.fmod(duration, 3600) / 60)
        local seconds = math.floor(math.fmod(duration, 60))
        if days > 0 then
            return string.format("%dd%dh%dm%ds", days, hours, minutes, seconds)
        elseif hours > 0 then
            return string.format("%dh%dm%ds", hours, minutes, seconds)
        elseif minutes > 0 then
            return string.format("%dm%ds", minutes, seconds)
        else
            return string.format("%ds", seconds)
        end
    end
    return "N/A"
end

-- ─── DEBUG LOG FILE ──────────────────────────────────────────────────────────

local _debug_log_fh = nil

-- ─── NOTE OUTPUT ──────────────────────────────────────────────────────────────

-- Print alternating-color message segments to the output window.
-- messages       : array of strings printed consecutively
-- regular_color  : hex foreground color for odd-indexed segments
-- highlight_color: hex foreground color for even-indexed segments
-- background     : optional hex background color (default "" = transparent)
-- Plain-ASCII stand-ins for the few non-ASCII characters S&D prints. A font
-- without the glyphs shows boxes in their place; 'xset ascii on' swaps them.
local ASCII_SWAPS = {
    { "\226\148\128", "-" },    -- light horizontal rule
    { "\226\149\144", "=" },    -- heavy horizontal rule
    { "\226\128\148", "-" },    -- em dash
    { "\226\128\147", "-" },    -- en dash
    { "\226\134\146", "->" },   -- right arrow
    { "\226\128\166", "..." },  -- ellipsis
    { "\194\183",     "." },     -- middle dot
    { "\194\177",     "+/-" },   -- plus-minus
    { "\226\128\162", "*" },    -- bullet
    { "\226\128\152", "'" }, { "\226\128\153", "'" },
    { "\226\128\156", '"' }, { "\226\128\157", '"' },
}

function snd_ascii(s)
    s = tostring(s)
    if not s:find("[\128-\255]") then return s end
    for _, p in ipairs(ASCII_SWAPS) do s = s:gsub(p[1], p[2]) end
    return s
end

-- The text as the player has asked to see it.
function snd_text(s)
    if type(snd_get_setting) == "function" and snd_get_setting("ascii_text", "off") == "on" then
        return snd_ascii(s)
    end
    return s
end

function print_alternating_note(messages, regular_color, highlight_color, background)
    local current_color, other_color = regular_color, highlight_color
    background = background or ""
    for _, message in ipairs(messages) do
        ColourTell(current_color, background, snd_text(message))
        current_color, other_color = other_color, current_color
    end
    print("")
end

-- ─── ALWAYS-ON TRACE BUFFER ──────────────────────────────────────────────────
--
-- Debug logging only helps if it was already on, and it never is the first time
-- something goes wrong. So every DebugNote and ErrorNote is recorded here
-- regardless of the debug setting, in a fixed-size ring in memory, and written
-- out only when it is worth reading: on an error, or when asked.
--
-- The cost is one table slot per note and no file I/O, so it can stay on
-- permanently. Nothing is written to disk during ordinary play.
local TRACE_MAX   = 250          -- notes kept; a few minutes of active play
local _trace      = {}           -- ring buffer
local _trace_head = 0            -- count of notes ever recorded
local _trace_dumping = false     -- guards against recursion through ErrorNote

local function trace_record(level, parts)
    local msg = ""
    for i = 1, #parts do
        msg = msg .. (i > 1 and " " or "") .. tostring(parts[i])
    end
    _trace_head = _trace_head + 1
    _trace[(_trace_head - 1) % TRACE_MAX + 1] = {
        t = os.date("%H:%M:%S"), lvl = level, msg = msg,
    }
end

-- The buffer in chronological order.
function trace_entries()
    local out = {}
    local n   = math.min(_trace_head, TRACE_MAX)
    local start = (_trace_head > TRACE_MAX) and (_trace_head % TRACE_MAX) or 0
    for i = 1, n do
        out[#out + 1] = _trace[(start + i - 1) % TRACE_MAX + 1]
    end
    return out
end

function trace_count()
    return math.min(_trace_head, TRACE_MAX), _trace_head
end

function InfoNote(...)
    print_alternating_note({...}, NOTE_COLORS.INFO, NOTE_COLORS.INFO_HIGHLIGHT)
end

-- Error note in white/yellow on dark red background.
-- Always logged to the debug log file when debug mode is on.
function ErrorNote(...)
    print_alternating_note(
        {...},
        NOTE_COLORS.ERROR,
        NOTE_COLORS.ERROR_HIGHLIGHT,
        NOTE_COLORS.ERROR_BACKGROUND
    )
    trace_record("ERROR", {...})
    if type(snd_get_setting) == "function"
    and snd_get_setting("debug_mode", "off") == "on" then
        if not _debug_log_fh then debug_log_open() end
        debug_log_write("ERROR", ...)
    end
    -- An error is the moment the preceding notes become worth having. Written
    -- out even with debug mode off, which is the whole point: nobody turns it
    -- on until after the thing they wanted to see has happened.
    trace_dump("error")
end

-- "That is not a thing you can type" — same red as an error, no trace dump.
--
-- ErrorNote writes the whole trace buffer to disk, on the reasoning that an
-- error is the moment the preceding notes become worth having. That reasoning
-- does not hold for a mistyped command: nothing went wrong, the plugin did
-- exactly what it should, and the resulting file records a typo surrounded by
-- whatever happened to be in the buffer. Four of them inside ten seconds is
-- what a player gets for guessing at an option name, and every one of them
-- makes a real error harder to find.
--
-- Use this for anything the player could reach by typing the command wrong,
-- or by naming something that does not exist. Keep ErrorNote for what was not
-- supposed to be possible: a caught exception, a failed write, a subsystem
-- that did not answer.
function UsageNote(...)
    print_alternating_note(
        {...},
        NOTE_COLORS.ERROR,
        NOTE_COLORS.ERROR_HIGHLIGHT,
        NOTE_COLORS.ERROR_BACKGROUND
    )
    -- Still recorded: it belongs in the trace as context for a real error
    -- later on ("they typed this, then that broke"). It just is not one.
    trace_record("USAGE", {...})
    if type(snd_get_setting) == "function"
    and snd_get_setting("debug_mode", "off") == "on" then
        if not _debug_log_fh then debug_log_open() end
        debug_log_write("USAGE", ...)
    end
end

function ImportantNote(...)
    print_alternating_note(
        {...},
        NOTE_COLORS.IMPORTANT,
        NOTE_COLORS.IMPORTANT_HIGHLIGHT,
        NOTE_COLORS.IMPORTANT_BACKGROUND
    )
end

-- ─── DEBUG LOG FILE ──────────────────────────────────────────────────────────

function debug_log_path()
    local base = (type(GetInfo) == "function" and GetInfo(66)) or ""
    return base .. "SnD_debug.log"
end

-- Open (or no-op if already open) the log for appending and write a header.
function debug_log_open()
    if _debug_log_fh then return end
    pcall(function()
        local fh = io.open(debug_log_path(), "a")
        if not fh then return end
        _debug_log_fh = fh
        local ts  = os.date("%Y-%m-%d %H:%M:%S")
        local ver = snd_version()
        local chr = (type(gmcp) == "function" and gmcp("char.base.name")) or "?"
        fh:write(string.format(
            "\n=== S&D Debug Log  v%s  char:%s  %s ===\n",
            ver, chr, ts
        ))
        -- Silent when there is nothing set: the header of a log opened before
        -- the database is ready should not read like a failure, and a session
        -- with no settings changed has nothing here worth a heading.
        local settings, n_settings = debug_settings_lines()
        if n_settings > 0 then
            fh:write(string.format(
                "----- settings changed from default (%d) -----\n", n_settings))
            for _, l in ipairs(settings) do fh:write(l .. "\n") end
            fh:write("-----\n")
        end
        fh:flush()
    end)
end

function debug_log_close()
    if not _debug_log_fh then return end
    pcall(function()
        _debug_log_fh:write(string.format(
            "[%s] [INFO ] Debug logging stopped.\n", os.date("%H:%M:%S")
        ))
        _debug_log_fh:flush()
        _debug_log_fh:close()
    end)
    _debug_log_fh = nil
end

-- Append one timestamped line to the log (silently no-ops when not open).
-- level: short tag such as "DEBUG", "ERROR", "INFO".
function debug_log_write(level, ...)
    if not _debug_log_fh then return end
    local parts = {...}
    local msg   = ""
    for i, v in ipairs(parts) do
        msg = msg .. (i > 1 and " " or "") .. tostring(v)
    end
    pcall(function()
        _debug_log_fh:write(string.format(
            "[%s] [%-5s] %s\n", os.date("%H:%M:%S"), level, msg
        ))
        _debug_log_fh:flush()
    end)
end

-- Roll the log over once it passes LOG_MAX_BYTES, keeping one generation.
--
-- Without this an always-on trace grows without limit on a machine nobody is
-- watching. One previous generation is enough to cover "it broke, and the
-- interesting part scrolled past".
local LOG_MAX_BYTES = 512 * 1024

function debug_log_rotate_if_large()
    local path = debug_log_path()
    local size = nil
    pcall(function()
        local fh = io.open(path, "rb")
        if fh then size = fh:seek("end"); fh:close() end
    end)
    if not size or size < LOG_MAX_BYTES then return false end

    local was_open = _debug_log_fh ~= nil
    debug_log_close()
    pcall(function() os.remove(path .. ".1") end)
    pcall(function() os.rename(path, path .. ".1") end)
    if was_open then debug_log_open() end
    return true
end

-- ─── SETTINGS SNAPSHOT ───────────────────────────────────────────────────────

-- Colors and fonts are the bulk of the rows and change no behaviour, so they
-- would only bury the settings that do.
local function setting_is_cosmetic(name)
    return name:find("^color_") ~= nil or name:find("font") ~= nil
end

-- The settings this character is actually running under.
--
-- Returns the lines to write, and how many settings they describe -- which is
-- not #lines, since a failure or an untouched install has something to say and
-- no settings to say it about.
--
-- Only what has been written to the settings table -- a setting still at its
-- default reads the same for everyone, so it can never be the reason two
-- people see different behaviour, and listing all of them would hide the few
-- that can. Per-character rows shadow global ones, so where both exist the
-- effective value is shown with the global it is overriding.
function debug_settings_lines()
    local lines = {}

    if type(db_open) ~= "function" then
        return { "  (settings unavailable -- the database module is not loaded)" }, 0
    end

    local globals, chars, names = {}, {}, {}
    local ok = pcall(function()
        local db = db_open()
        if not db then return end
        local char_id = (type(get_current_char_id) == "function")
            and get_current_char_id() or nil
        for row in db:nrows(
            "SELECT name, value, char_id FROM settings " ..
            "WHERE char_id IS NULL OR char_id=" .. tostring(char_id or -1)
        ) do
            local n = tostring(row.name or "")
            if n ~= "" and not setting_is_cosmetic(n) then
                if row.char_id == nil then
                    globals[n] = tostring(row.value)
                else
                    chars[n] = tostring(row.value)
                end
                names[n] = true
            end
        end
        db_close(db)
    end)

    if not ok then
        return { "  (settings could not be read)" }, 0
    end

    local sorted = {}
    for n in pairs(names) do sorted[#sorted + 1] = n end
    table.sort(sorted)

    for _, n in ipairs(sorted) do
        local per_char = chars[n] ~= nil
        local value    = per_char and chars[n] or globals[n]
        local scope    = per_char and "char" or "global"
        -- A per-character value hiding a different global one is worth seeing:
        -- it is how the same command reports two answers on two characters.
        if per_char and globals[n] ~= nil and globals[n] ~= value then
            scope = scope .. ", global=" .. globals[n]
        end
        lines[#lines + 1] = string.format("  %-32s %-16s (%s)", n, value, scope)
    end

    local count = #lines
    if count == 0 then
        lines[1] = "  (nothing set -- every setting is at its default)"
    end
    return lines, count
end

-- Write the trace buffer to the log.
--
-- reason: what prompted it, recorded at the top so the file explains itself.
-- Returns the number of entries written.
function trace_dump(reason)
    if _trace_dumping then return 0 end
    _trace_dumping = true

    local entries = trace_entries()
    local kept, total = trace_count()
    local ok = pcall(function()
        debug_log_rotate_if_large()
        local fh = io.open(debug_log_path(), "a")
        if not fh then return end
        fh:write(string.format(
            "\n===== SnD trace (%s) - %s - v%s - %d of %d note(s) =====\n",
            tostring(reason or "on request"),
            os.date("%Y-%m-%d %H:%M:%S"),
            (type(snd_version) == "function" and snd_version()) or "?",
            kept, total))
        -- Before the notes rather than after: "which settings was this run
        -- under" is the first question asked of a report that cannot be
        -- reproduced, and the notes below can be thousands of lines.
        local settings, n_settings = debug_settings_lines()
        fh:write(string.format(
            "----- settings changed from default (%d) -----\n", n_settings))
        for _, l in ipairs(settings) do fh:write(l .. "\n") end
        fh:write("----- notes -----\n")

        for _, e in ipairs(entries) do
            fh:write(string.format("[%s] [%-5s] %s\n", e.t, e.lvl, e.msg))
        end
        fh:write("===== end of trace =====\n")
        fh:flush(); fh:close()
    end)

    _trace_dumping = false
    return ok and #entries or 0
end

-- Truncate the log file (re-opens if logging was active).
function debug_log_clear()
    local was_open = _debug_log_fh ~= nil
    debug_log_close()
    pcall(function()
        local f = io.open(debug_log_path(), "w")
        if f then f:close() end
    end)
    if was_open then debug_log_open() end
    InfoNote("SnD: Debug log cleared — " .. debug_log_path())
end

-- ─── XSET DEBUG / SND DEBUG COMMANDS ─────────────────────────────────────────

-- Alias handler: 'xset debug [on|off]'
function xset_debug(name, line, wildcards)
    local opt = ((wildcards and (wildcards.option or wildcards[1])) or ""):lower()
    if opt == "on" then
        snd_set_setting("debug_mode", "on", true)
        debug_mode = "on"   -- sync module-level variable used by legacy inline code
        debug_log_open()
        debug_log_write("INFO", "Debug mode enabled.")
        InfoNote("SnD: Debug mode ON — logging to:")
        InfoNote("  " .. debug_log_path())
        InfoNote("SnD: Type 'snd debug clear' to clear the log.")
    elseif opt == "off" then
        debug_log_write("INFO", "Debug mode disabled.")
        debug_log_close()
        snd_set_setting("debug_mode", "off", true)
        debug_mode = "off"
        InfoNote("SnD: Debug mode OFF.")
    else
        local cur = snd_get_setting("debug_mode", "off")
        local state = (cur == "on") and "ON" or "OFF"
        InfoNote("SnD: Debug mode is " .. state .. ".")
        InfoNote("SnD: Log file: " .. debug_log_path())
        if cur ~= "on" then
            InfoNote("SnD: Use 'xset debug on' to enable debug logging.")
        else
            InfoNote("SnD: Use 'snd debug clear' to clear the log.")
            InfoNote("SnD: Use 'xset debug off' to disable debug logging.")
        end
    end
end

-- Alias handler: 'snd debug [clear]'
-- ─── PLUGIN FILE SELF-UPGRADE (retired) ─────────────────────────────────────
--
-- This used to fetch VERSION from main on every load and, when it differed
-- from the running plugin, download and install the plugin file by itself --
-- an update nobody asked for, taken from the branch where unreleased work
-- sits. Checking for updates is the update banner's job (it follows published
-- releases and only tells the player); installing one is 'snd update'.
--
-- The function stays so an older plugin file or module that still calls it
-- does not raise. It does nothing.
function snd_upgrade_plugin_file_if_stale()
    return
end

function snd_debug_cmd(name, line, wildcards)
    local action = ((wildcards and wildcards.action) or ""):lower()
    if action == "clear" then
        debug_log_clear()
    elseif action == "settings" then
        -- The same block the dump writes, on screen, for pasting into a report
        -- when the log file is more than the question deserves.
        local lines, n = debug_settings_lines()
        InfoNote("SnD: settings changed from default (" .. n .. "):")
        for _, l in ipairs(lines) do InfoNote(l) end
        InfoNote("SnD: anything not listed is at its default. Colors and " ..
                 "fonts are left out.")
    elseif action == "dump" then
        -- For when behaviour is wrong but nothing errored, which is most
        -- reports. Notes are recorded continuously but never written during
        -- ordinary play, so this is the only way to capture such a run.
        local kept, total = trace_count()
        local n = trace_dump("requested")
        if n > 0 then
            InfoNote("SnD: wrote " .. n .. " of " .. total ..
                     " recorded note(s) to:")
            InfoNote("  " .. debug_log_path())
            InfoNote("SnD: send that file along with what you were doing.")
        else
            InfoNote("SnD: nothing recorded yet.")
        end
    else
        local cur = snd_get_setting("debug_mode", "off")
        local kept, total = trace_count()
        InfoNote("SnD: Debug mode is " .. ((cur == "on") and "ON" or "OFF") .. ".")
        InfoNote("SnD: Log file: " .. debug_log_path())
        InfoNote("SnD: Trace buffer holds " .. kept .. " of the last " ..
                 total .. " note(s), recorded whether or not debug mode is on.")
        InfoNote("SnD: 'snd debug dump' writes them out; it happens by itself " ..
                 "on an error.")
        InfoNote("SnD: 'snd debug settings' lists what you have changed from " ..
                 "the defaults — the dump records it too.")
        if cur ~= "on" then
            InfoNote("SnD: Use 'xset debug on' to also show them as they happen.")
        end
    end
end

-- ─── NOTE FUNCTIONS ──────────────────────────────────────────────────────────

-- Debug note: only prints when the debug_mode setting is "on".
-- Also writes to the log file.  Safe to call before settings.lua is loaded.
function DebugNote(...)
    -- Recorded whether or not debug mode is on; only *shown* when it is.
    trace_record("DEBUG", {...})
    if type(snd_get_setting) == "function" and
       snd_get_setting("debug_mode", "off") == "on" then
        if not _debug_log_fh then debug_log_open() end
        ColourTell(NOTE_COLORS.DEBUG_HIGHLIGHT, "", "DEBUG: ")
        print_alternating_note({...}, NOTE_COLORS.DEBUG, NOTE_COLORS.DEBUG_HIGHLIGHT)
        debug_log_write("DEBUG", ...)
    end
end

-- ─── MINIWINDOW HELPERS ───────────────────────────────────────────────────────

-- Trigger a rate-limited display repaint via the Aardwolf repaint buffer plugin.
-- Call after every miniwindow draw operation instead of raw Repaint().
function buffered_repaint()
    CallPlugin(PLUGIN_ID_REPAINT_BUFFER, "BufferedRepaint")
end

-- Where the player last put each window with Send To Back / Bring To Front,
-- kept in the plugin's saved state so it survives a reload.
local function z_key(win_id) return "snd_z_" .. tostring(win_id):gsub("[^%w_]", "_") end

local function z_choice(win_id) return GetVariable and GetVariable(z_key(win_id)) end

function z_order_drop(win_id)
    if CallPlugin then CallPlugin(PLUGIN_ID_Z_ORDER_MONITOR, "dropMe", win_id) end
end

-- A window appearing comes to the front, unless the player sent it to the back.
function z_order_boost(win_id)
    if z_choice(win_id) == "back" then return z_order_drop(win_id) end
    if CallPlugin then CallPlugin(PLUGIN_ID_Z_ORDER_MONITOR, "boostMe", win_id) end
end

function snd_window_to_front(win_id)
    SetVariable(z_key(win_id), "front")
    z_order_boost(win_id)
end

function snd_window_to_back(win_id)
    SetVariable(z_key(win_id), "back")
    z_order_drop(win_id)
end

-- Puts windows back where the player left them. Needed once everything has
-- loaded: plugins loading after S&D stack their windows above ours, and the
-- z-order plugin forgets the stack when it is reinstalled.
local function all_windows()
    return { win, "snd_hp", "snd_sp", "snd_rl", "snd_sc", "snd_rr", "snd_pw", "snd_stats" }
end

function snd_window_z_restore()
    for _, id in ipairs(all_windows()) do
        if z_choice(id) and WindowInfo(id, 1) then z_order_boost(id) end
    end
end

-- For 'xset winreset': a window sent behind a larger one cannot be
-- right-clicked, so this is the way back to it.
function snd_window_z_reset()
    for _, id in ipairs(all_windows()) do
        DeleteVariable(z_key(id))
        if WindowInfo(id, 1) then z_order_boost(id) end
    end
end

-- The right-click menu every S&D window has: its own entries (label, function),
-- then Bring To Front and Send To Back. False when it was not a right click.
function snd_window_rclick(win_id, flags, own)
    if bit.band(flags or 0, miniwin.hotspot_got_rh_mouse or 0x20) == 0 then return false end
    local parts, run = {}, {}
    for _, it in ipairs(own or {}) do
        parts[#parts + 1], run[it[1]] = it[1], it[2]
    end
    if #parts > 0 then parts[#parts + 1] = "-" end
    parts[#parts + 1], run["Bring To Front"] = "Bring To Front", function() snd_window_to_front(win_id) end
    parts[#parts + 1], run["Send To Back"] = "Send To Back", function() snd_window_to_back(win_id) end
    local pick = WindowMenu(win_id, WindowInfo(win_id, 14), WindowInfo(win_id, 15), table.concat(parts, "|"))
    if run[pick] then run[pick]() end
    return true
end

-- ─── SETTINGS SHIM ────────────────────────────────────────────────────────────

-- Compatibility wrapper that writes to the settings DB table AND to the legacy
-- MUSHclient plugin variable store.  Exists for the transition period while
-- any code still uses GetVariable/SetVariable.  Remove in v8.
--
-- NOTE: snd_set_setting is defined in settings.lua (loaded after util.lua).
--       This function is only invoked at game-event time, so snd_set_setting
--       is always available by the time it is called.
function set_variable(name, value)
    snd_set_setting(name, value, false)
    SetVariable(name, tostring(value))
end

-- ─── STATS REPORTS ───────────────────────────────────────────────────────────
-- A report is plain data, shown as columns in the output and in a window:
--   { title = "...", footer = "...",
--     sections = { { heading = "...", head = { "Area", "Targets" },
--                    align = { "l", "r" }, rows = { { "x", "3" }, ... } }, ... } }
-- Every column is as wide as its widest cell, so the rules and the text agree.

local function pad_cell(s, w, align)
    s = tostring(s or "")
    local fill = string.rep(" ", math.max(0, w - #s))
    if align == "r" then return fill .. s end
    return s .. fill
end

function stats_section_widths(section)
    local w = {}
    local function take(cells)
        for i, c in ipairs(cells or {}) do w[i] = math.max(w[i] or 0, #tostring(c)) end
    end
    take(section.head)
    for _, r in ipairs(section.rows or {}) do take(r) end
    return w
end

-- The report as lines of text: { text, kind } with kind title|rule|heading|head|row.
function stats_report_lines(report)
    local lines, width = {}, #(" " .. tostring(report.title or ""))
    local body = {}
    for _, sec in ipairs(report.sections or {}) do
        local w = stats_section_widths(sec)
        local function row(cells)
            local out = {}
            for i = 1, #w do out[i] = pad_cell(cells[i], w[i], (sec.align or {})[i]) end
            return " " .. table.concat(out, "   ")
        end
        local sec_lines = {}
        if sec.heading and sec.heading ~= "" then
            sec_lines[#sec_lines + 1] = { text = " " .. sec.heading, kind = "heading" }
        end
        if sec.head then sec_lines[#sec_lines + 1] = { text = row(sec.head), kind = "head" } end
        for _, r in ipairs(sec.rows or {}) do sec_lines[#sec_lines + 1] = { text = row(r), kind = "row" } end
        for _, l in ipairs(sec_lines) do width = math.max(width, #l.text) end
        body[#body + 1] = sec_lines
    end
    local rule = { text = string.rep("-", width), kind = "rule" }
    lines[#lines + 1] = rule
    lines[#lines + 1] = { text = " " .. tostring(report.title or ""), kind = "title" }
    for _, sec_lines in ipairs(body) do
        lines[#lines + 1] = rule
        for _, l in ipairs(sec_lines) do lines[#lines + 1] = l end
    end
    lines[#lines + 1] = rule
    return lines
end

function stats_report_print(report)
    local row_n = 0
    for _, l in ipairs(stats_report_lines(report)) do
        local fore, back = "#E0E0E0", ""
        if l.kind == "title" then fore = (NOTE_COLORS and NOTE_COLORS.INFO_HIGHLIGHT) or "white"
        elseif l.kind == "head" or l.kind == "heading" then fore = "#A0C0FF"
        elseif l.kind == "row" then
            row_n = row_n + 1
            if row_n % 2 == 0 then back = "#000040" end
        end
        ColourNote(fore, back, l.text)
    end
    if report.footer and report.footer ~= "" then InfoNote(report.footer) end
end
