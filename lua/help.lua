-- help.lua
-- Attractive, hyperlinked help system for Search & Destroy.
-- Replaces the monolithic onHelp() if/elseif chain in the XML script block.
-- Depends on: util.lua (helpWrap)
--
-- Content is stored as a plain Lua table (TOPICS) rather than a separate JSON
-- file.  Help content is tightly coupled to the code and changes with it;
-- external JSON makes more sense for shared/authored data like areas.json.
-- If you want to edit help text, just edit the TOPICS table below.

-- ─── DISPLAY CONSTANTS ───────────────────────────────────────────────────────

-- Output goes through snd_text, so 'xset ascii on' reaches every line.
local _env = getfenv(1)
local function ColourNote(fg, bg, text) return _env.ColourNote(fg, bg, _env.snd_text(text)) end
local function ColourTell(fg, bg, text) return _env.ColourTell(fg, bg, _env.snd_text(text)) end

local COL          = 76     -- content column width (fits 80-col terminal)

-- Color palette (hex strings for ColourTell / ColourNote)
local C_SEP        = "#404040"    -- dim separator lines
local C_HDR_LABEL  = "#808080"    -- "SEARCH & DESTROY" prefix
local C_HDR_TOPIC  = "#00D4FF"    -- topic name in header
local C_SYNTAX_LBL = "#A0A0A0"    -- "Syntax" label
local C_SYNTAX     = "#FFD700"    -- syntax text
local C_SECTION    = "#7CFC00"    -- section headings
local C_BODY       = "#D0D0D0"    -- body text
local C_LINK       = "#00E5FF"    -- hyperlink text
local C_NEW        = "#FF6030"    -- "NEW" badge
local C_CAT        = "#FF8C00"    -- category headers on index page

local C_SUMMARY    = "#909090"    -- one-line summary on index page

local HR   = string.rep("─", COL)
local HR2  = string.rep("═", COL)

-- ─── TOPIC DATA ──────────────────────────────────────────────────────────────
-- Each topic is a table with:
--   key      : primary lookup key  (required)
--   aliases  : alternative keys that also match this topic  (optional)
--   category : group label shown on the index page  (required)
--   syntax   : array of syntax line strings  (optional)
--   summary  : one-line description used on the index page  (required)
--   new_in   : version string shown as a badge, e.g. "v6"  (optional)
--   sections : array of { heading=, text= } paragraphs  (required)
--   see_also : array of topic keys for clickable cross-references  (optional)

local TOPICS = {

    -- ── WINDOW & DISPLAY ────────────────────────────────────────────────────

    {
        key      = "win",
        aliases  = { "xset window", "xset fontsize", "xset linespace", "xset win tabs", "xset window tabs" },
        category = "Window & Display",
        syntax   = {
            "xset win <on|off|show|hide>",
            "xset win <max[imize]|min[imize]|expand|collapse>",
            "xset win tabs [single|multi]",
            "xset winreset",
        },
        summary  = "Show, hide, resize, or reset the S&D miniwindow.",
        sections = {
            {
                heading = "xset win  on/off/show/hide",
                text    = "Toggles the Search & Destroy miniwindow. 'on' and 'show' are synonyms; 'off' and 'hide' are synonyms.",
            },
            {
                heading = "xset win  max / expand  |  min / collapse",
                text    = "'min'/'collapse' rolls the window up to just beneath the tab and TNL bar -- the target list and status bar are hidden, tabs and TNL/NX status stay visible -- and remembers the height it was at. 'max'/'expand' restores that height. This is not the 'Auto-Expand List' setting from the right-click menu, which controls whether the target list itself grows to fit its content or scrolls at a fixed height; the two are independent.",
            },
            {
                heading = "xset win tabs [single|multi]",
                text    = "'single' collapses quest/CP/GQ down to one tab that always shows whichever is currently active, instead of three you click between -- run with no argument, it reports which mode you're in. Bare 'xset win tabs' shows the current setting without changing it. Finishing a campaign or gquest while the other is still running moves the tab (single or not) to what's still active rather than leaving it on a blank one; with neither running, it falls back to the quest tab. The quest cooldown becoming ready again while a campaign or gquest has the tab still flashes it -- with no separate quest tab to point at in single mode, the one tab you have flashes instead. Requesting a quest yourself switches the one tab to show it outright, the same as in multi-tab mode.",
            },
            {
                heading = "Bring To Front / Send To Back",
                text    = "Right-click any S&D window.  The choice is remembered for that window, through redraws and reloads.  A window sent to the back stays there even when you open it, until you choose Bring To Front.  If it is completely covered, 'xset winreset' forgets every choice and brings the windows forward.  Otherwise a window comes to the front when it appears.",
            },
            {
                heading = "xset winreset",
                text    = "If the window disappears off-screen or becomes unresponsive to 'xset win on', this command resets it to a default position in the center of your screen.",
            },
            {
                heading = "xset fontsize  |  xset linespace",
                text    = "Both are reminders rather than settings. Font size in the targets window is controlled by MUSHclient itself: right-click the window's title bar and choose 'Change Font'. Line spacing follows from the font you pick and is not separately adjustable.",
            },
            {
                heading = "Title bar buttons",
                text    = "[x] hides the window, same as 'xset win off'. [R], shown on the CP and GQ tabs only, re-fetches that tab's info from the game -- the same as 'xg reload' as a click. There is nothing to re-fetch on the quest tab, which stays current on its own, so no button is shown there.",
            },
            {
                heading = "Right-clicking a target list row",
                text    = "Opens a menu of that row's own settings -- nohunt, nowhere, noscan, levelok, difficulty, and (when the row has a known room) express -- scoped to that mob and its area, not wherever you are currently standing. A campaign row also offers 'Reroll This Target (Premonition)', which does the same translation 'cp reroll <n>' does. An area-level row (no specific room known yet) also offers setting the area's own difficulty rating.",
            },
            {
                heading = "The quest tab flashing",
                text    = "The quest cooldown becoming ready again no longer switches you away from an in-progress campaign or gquest -- the quest tab briefly flashes a configurable color ('Quest Ready Flash' in 'snd settings') for about 5 seconds instead, so it isn't missed. A new quest target, a kill, or the quest ending are all just data updates with nothing new to look at yet, so none of those flash or switch -- only the tab becoming available to quest again does. Switching to the quest tab yourself, by click or by command, stops the flash immediately.",
            },
            {
                heading = "Requesting a quest mid-campaign/gquest",
                text    = "Unlike a passive quest event, typing the quest-request command yourself is a deliberate action -- it switches straight to the quest tab, the same way 'xcp' earns the tab by navigating there, rather than merely flashing. It stays on the quest tab until you switch back yourself, or 'cp check'/'gq check' does -- both are a deliberate look back at the campaign or gquest, so both return the tab to it.",
            },
        },
        see_also = { "silent", "sound", "xg" },
    },

    {
        key      = "cols",
        aliases  = { "xset columns", "xset col" },
        category = "Window & Display",
        syntax   = {
            "xset cols",
            "xset cols <hops|diff|kw|type> [on|off]",
            "xset cols <on|off> [column]",
            "xset cols <characters>",
            "xset cols mob <25-75>   (the mob name's share against the destination)",
        },
        summary  = "Choose which columns the target list shows.",
        sections = {
            {
                text = "Bare 'xset cols' lists every column, whether it is on, and what it is for. Naming a column with no on/off flips it. The two arguments go in either order, so 'xset cols off hops' and 'xset cols hops off' both work.\n\n'xset cols off' hides every optional column at once and 'xset cols on' brings them all back. A bare number is a keyword width -- 'xset cols 20' -- and shows the column if it was hidden, since setting a width and being shown nothing answers nothing.\n\nThe number, mob and destination columns cannot be hidden: without them a row cannot be read or clicked.",
            },
            {
                heading = "hops",
                text    = "Hops from the previous stop on the route. Only populated when route optimization is on ('xset pathing'), so it is dead space if you leave that off.",
            },
            {
                heading = "diff",
                text    = "How hard the mob is to reach, 1-5. This is your own rating of getting there, set with 'xset mob difficulty <0-5> [mob]' (0 clears) or inherited from the area's rating.",
            },
            {
                heading = "kw",
                text    = "Off by default. Shows the keyword that would actually be sent for each target -- what 'scan', 'hunt' and the quick-kill commands will use. Turn it on when a target is not being found: a wrong keyword is visible here rather than having to be guessed from a command that quietly does nothing. Correct it with 'xset kw'. It is fifteen characters wide by default; 'xset cols 20' changes that, between 4 and 40. The width is in characters rather than a share of the window, because a keyword is short and does not need more room just because the window has it.",
            },
            {
                heading = "type",
                text    = "Whether 'go' routes to the mob's own kill room ('Mob ') or only to the area entrance ('Area'). Express targets are the ones that route to a room.",
            },
        },
        see_also = { "win", "kw", "pathing" },
    },

    {
        key      = "silent",
        category = "Window & Display",
        syntax   = { "xset silent <on|off>" },
        summary  = "Toggle printing the target list in the main MUD window.",
        sections = {
            {
                text = "When silent mode is on, campaign and global-quest target lists are only shown in the miniwindow and are suppressed from the main output window. Useful if you find the main-window list redundant.",
            },
        },
        see_also = { "win", "cp|gq" },
    },

    {
        key      = "sound",
        category = "Window & Display",
        syntax   = { "xset sound" },
        summary  = "Toggle audible alerts when a target enters your vicinity.",
        sections = {
            {
                text = "Toggles sound alerts.  A sound fires when a scanned mob is found in a nearby room (determined by scan output), or when a non-current target from your campaign or gquest list is in the same room as you.  The soundpack plugin must also be enabled for full functionality.",
            },
            {
                heading = "Where the sounds live",
                text    = "The two sound files ship with the plugin in a 'sounds' folder next to Search_and_Destroy.xml. Nothing is downloaded at runtime. If that folder is missing, the first alert says so once and then stays quiet rather than complaining on every scan -- reinstall to restore it, or turn sound back off."
            },
        },
        see_also = { "qs", "win" },
    },

    {
        key      = "xset table notes",
        aliases  = { "table notes" },
        category = "Window & Display",
        syntax   = { "xset table notes" },
        summary  = "Show room notes inline in the room results table.",
        sections = {
            {
                text = "When enabled, room notes are shown directly in the room-search results table, up to the available column width.  Use 'xset table width' to control how wide that column is.",
            },
        },
        see_also = { "xset table width", "xm|xmall|rlh" },
    },

    {
        key      = "xset table width",
        aliases  = { "table width" },
        category = "Window & Display",
        syntax   = { "xset table width <number>" },
        summary  = "Set the width of the room-search results table (80–150).",
        sections = {
            {
                text = "Sets the column width for room-search result tables to the given number, which must be between 80 and 150.  Wider tables show more of room notes when 'xset table notes' is enabled.",
            },
        },
        see_also = { "xset table notes" },
    },

    {
        key      = "xset rlink",
        aliases  = { "rlink" },
        category = "Window & Display",
        syntax   = {
            "xset rlink",
            "xset rlink <room1> <room2>",
            "xset rlink <room1> <room2> {note}",
        },
        summary  = "Configure room links that annotate the CP/GQ target list.",
        sections = {
            {
                heading = "When you need one",
                text    = "Most areas need no rlink at all, including most maze areas — only when a campaign or gquest names a SPECIFIC room the mapper cannot route to (most often one behind or inside a maze; see 'xset maze') does routing need help. Without a link, S&D falls all the way back to the area's start room for that target. The link can be anywhere on the way: S&D walks to one side, tells you to get across, and carries on when you enter the other; a hop count marked * goes through links. A link just pairs two rooms — order does not matter, and either one can be typed first. Whichever room S&D is actually trying to reach at the time, it looks up the other side of the pair and routes to that one by mapper distance first, then treats you as arrived at the target from there, on foot.",
            },
            {
                heading = "xset rlink",
                text    = "Lists all configured room links.",
            },
            {
                heading = "xset rlink <room1> <room2>",
                text    = "Toggles a link between two room IDs.  If the link already exists it is removed; if it does not exist it is added.  Room IDs come from the mapper — use 'mapper thisroom' or 'xm <name>' to find them.",
            },
            {
                heading = "xset rlink <room1> <room2> {note}",
                text    = "Adds or updates a link with an annotation note.  The note appears in curly braces next to any CP/GQ target whose shortest path passes through this link — useful for marking maze entrances, portal rooms, or other notable traversals.",
            },
        },
        see_also = { "xm|xmall|rlh", "xcp", "xset maze" },
    },

    {
        key      = "window stats",
        category = "Window & Display",
        syntax   = {
            "snd settings  (Main Window Statistics)",
        },
        summary  = "Choose which statistics the main window shows.",
        sections = {
            {
                text = "The quest tab, and the campaign and gquest tabs while nothing is under way, show Last, Today and Since sections.  During a campaign or gquest those two tabs show the target list instead.",
            },
            {
                text = "Show Last Section, Show Today Section and Show Since Section remove a whole section.  The other four switches (Wins and Failures, Quest Points, Gold and Rewards, Times) remove those figures from Today and Since.  Wins and Failures includes the success rate and the game's campaign counts.  All are on by default.  Clicking a section name still rolls that one up.  The statistics window ('snd stats win') always shows everything, and has the Reset button if Since is switched off here.",
            },
        },
        see_also = { "stats window", "snd settings" },
    },

    {
        key      = "tab status",
        aliases  = { "status colors", "turn in", "quest warning" },
        category = "Window & Display",
        syntax   = { "snd settings  (Status, Quest Warning)" },
        summary  = "Tab colors for what you can take, and quest time warnings.",
        sections = {
            {
                text = "A tab takes the 'Can Take' color when you may take a quest or campaign, or join an announced gquest in your level range, and the 'Cannot Take' color when you may not.  A tab for something under way has neither.  The campaign tab stays plain until the game has said whether you can take one ('cp check'), and only gquests announced while S&D is loaded are known.",
            },
            {
                text = "Once the quest mob is dead the tab reads 'Turn in quest!' with the time left.  'Tab Fade Over Last Minutes' fades it toward a warning color.  'Warn At Minutes Left' (such as 10,5) warns in the output, with a sound if 'xset sound' is on.",
            },
        },
        see_also = { "snd settings", "window stats" },
    },

    {
        key      = "stats window",
        aliases  = { "snd stats win", "snd history win", "history window", "hist" },
        category = "Window & Display",
        syntax   = {
            "snd stats win                (open the statistics window)",
            "snd history win              (the same)",
            "snd stats <quest|cp|gq> win  (open it on that tab; 'snd history ... win' too)",
        },
        summary  = "A window with all your statistics tiles.",
        sections = {
            {
                text = "Tabs for Quest, CP and GQ, matching the tabs the main window offers.  Each shows the Last, Today and Since sections in full, even during a campaign or gquest.  Scroll with the mouse wheel if they do not all fit; close it with [x].  The 'hist' button opens and closes it, and 'History...' on the main window's right-click menu opens it.  Without 'win', 'snd stats' and 'snd history' print text to the game window.",
            },
        },
        see_also = { "window stats", "snd history", "snd stats" },
    },

    {
        key      = "cp timer",
        aliases  = { "next cp" },
        category = "Window & Display",
        syntax   = { "snd settings  (Next CP Timer)" },
        summary  = "Superheroes: the time until the next campaign can be requested.",
        sections = {
            {
                text = "Off by default; 'Next CP Timer (Superhero)' in the settings window.  At Superhero (level 201) the first 10 campaigns of a day have no wait.  Once the 10th has been requested, the next can be requested two hours after the last one, and so on, provided the previous campaign is completed.  With the timer on, the Today section of the CP tab shows a 'Next CP' tile: '-h --m' for the first 10, then the time left in hours and minutes as '2h 00m', '1h 59m', '0h 59m' and so on, the seconds ('45s') in the last minute, and 'Ready' when it is up.  'Check CP on Login' (also off by default) asks the game for 'cp check' a few seconds after you log in, quietly, so the counts and the wait are right straight away: the game's 'You cannot take another campaign for 1 hour, 59 minutes and 27 seconds.' sets the timer, however the time is worded.  The timer starts at the request, which S&D sees as it happens; if you requested campaigns before S&D was running, it counts from the game's own number of campaigns completed today, and shows '?h ??m' for the time until it has seen a request.  Only shown at level 201, and kept for each character.",
            },
        },
        see_also = { "window buttons", "snd settings" },
    },

    {
        key      = "window buttons",
        aliases  = { "xset buttons", "buttons" },
        category = "Window & Display",
        syntax   = { "xset buttons [on|off]" },
        summary  = "The row of command buttons under the title bar.",
        sections = {
            {
                text = "On by default.  Left-click / right-click:  xcp (next target / clear it), go (first room / area start), kk (quick kill), nx (next / previous room), qs (quick scan), qw (quick where / exact name), ht (hunt trick / stop it), ref (cp or gq check / info), hist (statistics window).  Turn them off with 'xset buttons off' or 'Command Buttons' in the settings window.",
            },
        },
        see_also = { "win", "snd settings" },
    },

    {
        key      = "autoexpand",
        aliases  = { "auto-expand" },
        category = "Window & Display",
        syntax   = { "snd settings  (Auto-Expand List)" },
        summary  = "Whether the window grows to fit its list.",
        sections = {
            {
                text = "'Auto-Expand List (CP/GQ)' in the settings window.  On (the default): the window grows to show the whole campaign or gquest list, and the statistics sections on an idle tab, as far as the screen allows.  Off: the window keeps the height you gave it, and a long list scrolls.",
            },
        },
        see_also = { "win", "snd settings" },
    },

    {
        key      = "show tabs",
        category = "Window & Display",
        syntax   = { "snd settings  (Show CP Tab / Show GQ Tab)" },
        summary  = "Hide the campaign or gquest tab.",
        sections = {
            {
                text = "'Show CP Tab' and 'Show GQ Tab' in the settings window.  Each is on by default and saved for each character.  Turn one off if you never use it.  To show only the tab for what you are doing, use 'xset win tabs single' instead.",
            },
        },
        see_also = { "win", "snd settings" },
    },

    -- ── NAVIGATION ──────────────────────────────────────────────────────────

    {
        key      = "xrt|xrun",
        aliases  = { "xrt", "xrun",
            "xrunto",
        },
        category = "Navigation",
        syntax   = {
            "xrt <mark or area>",
            "xrun <mark or area>",
            "xrt                 (go to your quest target)",
            "xrt start           (walk to this area's start room)",
        },
        summary  = "Run to the start room of an area by keyword.",
        sections = {
            {
                text = "Runs you to a mark of that name if there is one, otherwise to the start room of the area (by area key or part of its name).  If the area has no start room, S&D says so and goes nowhere; set one with 'xset mark' while standing there.  'xrunto' is the same as 'xrt'.",
            },
        },
        see_also = { "xset mark", "xset speed", "xcp" },
    },

    {
        key      = "xback",
        category = "Navigation",
        syntax   = { "xback" },
        summary  = "Return to the room you were in before the last walk.",
        sections = {
            {
                text = "Walks back to where you were when you last used xrt, xcp, go or nx to go somewhere.  Using 'xback' does not change that room, so you can repeat it.  It is kept until the plugin reloads.",
            },
        },
        see_also = { "xrt|xrun", "go", "nx" },
    },

    {
        key      = "xmob",
        category = "Navigation",
        syntax   = { "xmob <mob name>" },
        summary  = "List the areas and rooms where you have seen or killed a mob.",
        sections = {
            {
                text = "Works with or without a campaign.  Give the whole name or part of it; an exact name is preferred.  Each room shows how often the mob was seen and killed there, and is a link to walk there.  The rooms also become the 'go <n>' and 'nx' list.  At most 40 rooms are shown.",
            },
        },
        see_also = { "go", "nx" },
    },

    {
        key      = "xset speed",
        aliases  = { "speed" },
        category = "Navigation",
        syntax   = { "xset speed <walk|run>", "xset speed          (switch between walk and run)" },
        summary  = "Walk (no portals) or run for the trips S&D sends you on.",
        sections = {
            {
                text = "'run' (the default) sends trips with the mapper's 'goto', which may use portals and recall.  'walk' sends them with 'walkto', so every trip is on foot.  With no argument it switches between the two.  The choice is saved for the character.  A trip that asks for a speed itself, such as 'xmap <roomID> walk', keeps it.",
            },
        },
        see_also = { "xrt|xrun", "nx" },
    },

    {
        key      = "nx",
        category = "Navigation",
        syntax   = {
            "nx        (next room in list)",
            "nx-       (previous room in list)",
        },
        summary  = "Step to the next or previous room in the current search results.",
        sections = {
            {
                text = "Moves you to the next (or with '-', the previous) room in the active room search result list.  The action taken on arrival is controlled by 'xset nx'.",
            },
            {
                text = "If the target you 'xcp'd to is express, that xcp never auto-fired your 'xcp mode' action on arrival — but 'nx' does, once it moves you to one of the other rooms sharing that name, since reaching for 'nx' at all means the mob was not where express expected it.",
            },
        },
        see_also = { "go", "xset nx", "xm|xmall|rlh" },
    },

    {
        key      = "go",
        category = "Navigation",
        aliases  = { "goto" },
        syntax   = {
            "go          (first room in list)",
            "go <index>  (jump to index number)",
        },
        summary  = "Jump to a specific room in the current search results by index.",
        sections = {
            {
                text = "Runs you to room #1 in the active result list, or to the room at the specified index number.  The action taken on arrival is controlled by 'xset nx'.",
            },
        },
        see_also = { "nx", "xset nx" },
    },

    {
        key      = "xset nx",
        category = "Navigation",
        syntax   = { "xset nx <smartscan|con|scan|scanhere|qs|none>" },
        summary  = "Set the action taken automatically when you arrive via 'nx' or 'go'.",
        sections = {
            {
                text = "Sets the behavior triggered when you arrive at a room via nx or go.  Without an argument, displays the current setting.  Options:",
            },
            {
                heading = "smartscan",
                text    = "Scan as 'xset smartscan' says, and say so when no target is in sight.  Falls back to 'con' when a potential noscan target is detected in the room.",
            },
            {
                heading = "con",
                text    = "Run the 'consider' command on everything in the room.",
            },
            {
                heading = "scan",
                text    = "Scan the surrounding rooms; only for your target when 'xset smartscan' is 'target'.  Skipped for a mob tagged noscan.",
            },
            {
                heading = "scanhere",
                text    = "Scan only the current room (no adjacent rooms).  Skipped for a mob tagged noscan.",
            },
            {
                heading = "qs",
                text    = "Quick-scan: scan as 'xset smartscan' says.  Skipped for a mob tagged noscan.  This is the default.",
            },
            {
                heading = "none",
                text    = "Do nothing on arrival.",
            },
        },
        see_also = { "nx", "go", "qs" },
    },

    {
        key      = "xmap",
        aliases  = { "xmapper", "xmapper move", "xmapper rlh", "xmap rlh", "xmap keys", "xmap cexits", "xmapper keys", "xmapper cexits" },
        category = "Navigation",
        syntax   = {
            "xmap [move] <roomID> [walk|run]",
            "xmap keys [here]     (locked doors, their keys and who has them)",
            "xmap cexits [here]   (custom exits, such as 'enter grate')",
        },
        summary  = "Move directly between rooms by room ID, or list the area's keys and custom exits.",
        sections = {
            {
                text = "Runs you to the given room ID.  'walk' moves without portals; 'run', the default, uses them.",
            },
            {
                heading = "xmap keys",
                text    = "Looks up the area you are in in the Gaardian Map Archives (maps.gaardian.com) and lists every locked door it records: the room, which way the door is, the door's name, the key that opens it, what the mapper wrote about who has it, and the room it is found in when they gave one. 'xmap keys here' lists only the doors of the room you are standing in. If the archives have no map for the area, or list no locked doors, it says so.",
            },
            {
                heading = "xmap cexits",
                text    = "Lists the custom exits the Gaardian map records for the area: the exits that are not a compass direction, up or down, with what you type to take each ('enter grate', 'say glass', 'pool') and the room it leads to when the map has it. 'xmap cexits here' lists only this room's. If there is no map, or no custom exits, it says so.",
            },
            {
                text = "The area's page is fetched the first time, kept in S&D's database and refreshed after 90 days. Nothing is bundled. Credit for the maps belongs to their mappers and the Gaardian Map Archives.",
            },
        },
        see_also = { "xset speed", "xrt|xrun", "xkey" },
    },

    {
        key      = "xm|xmall|rlh",
        aliases  = { "xm", "xmall", "rlh" },
        category = "Navigation",
        syntax   = {
            "xm <room name>       (search in current area)",
            "xmall <room name>    (search across all areas)",
            "xm rlh <roomID>      (show rooms that link to a room)",
        },
        summary  = "Search for rooms by name, or list rooms linking to a given room.",
        sections = {
            {
                heading = "xm <room name>",
                text    = "Searches for rooms by name within the current area.  Partial names are matched.  Use '%' as a wildcard to list every room in the area.",
            },
            {
                heading = "xmall <room name>",
                text    = "As above, but searches across all mapped areas.  Avoid using '%' here — it will return every room in your mapper database.",
            },
            {
                heading = "xm rlh <roomID>",
                text    = "Without an argument, shows all rooms that contain an exit leading to your current room.  With a room ID, shows the same for that room.  Output includes room ID, room name, and zone.",
            },
        },
        see_also = { "nx", "go", "xset table notes" },
    },

    -- ── SCANNING & HUNTING ───────────────────────────────────────────────────

    {
        key      = "qw",
        category = "Scanning & Hunting",
        syntax   = {
            "qw           (where current target)",
            "qwx          (exact match; campaign, gquest or quest target only)",
            "qw <mob>     (where supplied mob name)",
            "qwx <mob>    (where supplied mob name, exact match)",
            "qw <n>.<mob> / qwx <n>.<mob>   (start from the nth match)",
        },
        summary  = "Send the 'where' command for your current target or a named mob.",
        sections = {
            {
                text = "qw sends the game 'where' command for your current target, or for the name you give.  qwx only accepts a mob whose name matches exactly: your target's full name, or the name you typed, where a leading a, an, the or some may be left off.  Capitals do not matter and no quotes are needed: 'qwx triton cleric'.  If the first reply is a different mob, 2.name, 3.name and so on are tried.  Start at a later match with a number: 'qw 2.guard'.",
            },
        },
        see_also = { "ht", "qs", "xcp mode" },
    },

    {
        key      = "ht",
        aliases  = { "ht abort", "ht0", "hta", "hunt", "hunt trick" },
        category = "Scanning & Hunting",
        syntax   = {
            "ht          (hunt current target)",
            "ht <mob>    (hunt named mob)",
            "ht <n>.<mob>   (hunt the nth mob of that name)",
            "ht stop     (stop hunt trick; also 'ht abort', 'hta', 'ht0')",
        },
        summary  = "Perform the 'hunt trick' for your current target or a named mob.",
        sections = {
            {
                text = "Executes the hunt trick on your current campaign target, or on the mob name supplied as an argument.  The hunt trick uses successive 'hunt' commands to move toward the mob.  Type 'ht stop' to abort — note that this may not work if the mob has a keyword of 'stop'.",
            },
        },
        see_also = { "ah|aha", "qw", "xcp mode" },
    },

    {
        key      = "ah|aha",
        aliases  = { "ah", "aha",
            "ah0", "ah 0", "auto hunt",
        },
        category = "Scanning & Hunting",
        syntax   = {
            "ah       (start auto-hunt on current target)",
            "ah <mob> (start auto-hunt on a named mob)",
            "aha      (abort auto-hunt; also 'ah0', 'ah 0' and 'ah abort')",
        },
        summary  = "Automatically follow hunt directions until you find the target.",
        sections = {
            {
                text = "Repeatedly sends 'hunt' and follows the indicated direction until the target is reached or hunting is aborted with 'aha'.  Useful for chasing mobs through mazes.  Requires the 'hunt' skill to be practiced.",
            },
        },
        see_also = { "ht", "qw" },
    },

    {
        key      = "ak|kk|qk",
        aliases  = { "ak", "kk", "qk",
            "quick kill",
            "xset qkill",
            "xset kk",
            "xset ak",
            "xset qk",
        },
        category = "Scanning & Hunting",
        syntax   = {
            "ak / kk / qk               (execute quick-kill sequence)",
            "xset kk <cmd1>;;cmd2;;...  (set the kill sequence)",
        },
        summary  = "Set or execute a quick-kill command sequence on your current target.",
        sections = {
            {
                text = "The 'xset kk' command stores a sequence of combat commands that can be fired instantly with 'ak', 'kk', or 'qk'.  Separate commands with ';;' (or start the line with ';' and use single semicolons).  Example:  xset kk backstab;;bash;;slap",
            },
            {
                heading = "notarg",
                text    = "Append 'notarg' to any individual command to execute it without appending the target keyword.  Example: 'xset kk backstab;;spiral notarg' becomes 'backstab guard;spiral' when your target is 'guard'.",
            },
            {
                heading = "%t",
                text    = "Put %t in a command to place the target keyword there yourself, with no quotes added. S&D normally sends the keyword in single quotes after each command, so an alias of your own that quotes its argument ('13' = cast 'web' '%1') ended up with the target quoted twice. With the target 'missionary elven', 'xset kk 13 %t' sends 13 missionary elven, and 'xset kk cast 'web' '%t'' sends cast 'web' 'missionary elven'.",
            },
        },
        see_also = { "ht", "qw" },
    },

    {
        key      = "qs",
        aliases  = { "scan", "quick scan" },
        category = "Scanning & Hunting",
        syntax   = { "qs" },
        summary  = "Scan for your target, as 'xset smartscan' says.",
        sections = {
            {
                text = "Scans according to 'xset smartscan'.  By default it shows everything the game sends: campaign, gquest and quest mobs are tagged and highlighted, as is a mob you named with 'qw <mob>' or 'ht <mob>' (tagged [T]).  Results are stored in the mob database for future room lookups.",
            },
        },
        see_also = { "xset smartscan", "xset nx", "qw" },
    },

    {
        key      = "ms",
        aliases  = { "mobsearch", "xms", "xmobsearch", "mob search" },
        category = "Scanning & Hunting",
        syntax   = {
            "ms <mob>                   search all areas",
            "ms here <mob>              search current area",
            "ms <areakey> <mob>         search a specific area by key",
            "ms <mob> <level>           filter results by level proximity",
            "ms <areakey> <mob> <level> combine area and level filters",
            "xmgo <#>                   navigate to result #",
        },
        summary  = "Search the mob database by name, area, and level.",
        new_in   = "v6",
        sections = {
            {
                text = "Searches mobs you have previously seen while scanning rooms.  Results include the room name, area key, area level range, and kill count, ordered by how closely the name matches (shorter names first), then by kills and sightings.  At most 50 are shown.",
            },
            {
                heading = "Location filter",
                text    = "Use 'here' to limit results to the current area.  Use an exact area key (e.g. 'galadon') to limit to a specific area.  If the first word you type is not 'here' and does not exactly match a known area key, the entire input is treated as the mob name.",
            },
            {
                heading = "Level filter",
                text    = "Append a number to filter by level.  S&D accepts areas whose level range overlaps ±5 of the number you give.  For example, 'ms hawk 120' returns hawks in areas that include level 115–125.",
            },
            {
                heading = "Navigating results",
                text    = "After a search the row numbers are clickable — clicking any row navigates directly to that room.  You can also type 'xmgo <#>' to go to result number N.",
            },
            {
                heading = "Why no results?",
                text    = "Mob data is recorded passively when you scan rooms.  If you have never scanned an area, its mobs will not appear.  Explore and scan new areas to populate the database.",
            },
        },
        see_also = { "qs", "xmobdeaths", "xwhere", "xset mob" },
    },

    {
        key      = "xset con_overwrite",
        category = "Scanning & Hunting",
        syntax   = { "xset con_overwrite" },
        summary  = "Toggle whether S&D replaces the standard 'consider' output.",
        sections = {
            {
                text = "By default, S&D replaces the game's 'consider' output with richer information including target flags.  Toggle this off if you have another plugin that needs to process consider output undisturbed.",
            },
        },
        see_also = { "xset nx" },
    },

    -- ── CAMPAIGN & QUEST ─────────────────────────────────────────────────────

    {
        key      = "cp|gq",
        aliases  = { "cp", "gq", "cpi", "gqi", "cpc", "gqc" },
        category = "Campaign & Quest",
        syntax   = {
            "cp i / cp info    (load campaign info into window)",
            "gq i / gq info    (load gquest info into window)",
            "cp c / cp check   (run 'campaign check'; also 'cp ch')",
            "gq c / gq check   (run 'gquest check')",
        },
        summary  = "Display campaign or global-quest info and load targets into the window.",
        sections = {
            {
                text = "These commands delegate to the game's 'campaign' and 'gquest' commands, while also loading the resulting target list into the S&D miniwindow.  The 'info'/'i' variants load the list; the 'check'/'c' variants run a check.",
            },
        },
        see_also = { "xcp", "xcp mode", "xset gqalias", "xset gqrefresh" },
    },

    {
        key      = "xcp",
        category = "Campaign & Quest",
        syntax   = {
            "xcp          (go to first target in list)",
            "xcp <index>  (go to target at index number)",
            "xcp 0        (clear the current target)",
        },
        summary  = "Navigate to a campaign or gquest target by index.",
        sections = {
            {
                text = "Without an argument, navigates to the first un-killed mob in the miniwindow list.  With an index number, goes to that specific target.  The action taken after arriving (hunt, where, nothing) is set by 'xcp mode'.",
            },
            {
                heading = "On both a campaign and a gquest",
                text    = "'xcp' handles both, but there is only the one command -- it acts on whichever you last ran a check or info command for.  If you are running both at once and that isn't the one you meant, switch to its tab in the miniwindow first (or click a target row there); S&D notices the mismatch and switches to match before acting.",
            },
        },
        see_also = { "xcp mode", "xcp override", "xcp quest", "cp|gq" },
    },

    {
        key      = "xcp override",
        category = "Campaign & Quest",
        syntax   = { "xcp override [on|off]" },
        summary  = "Whether 'xcp <n>' may go to a target that is dead.",
        sections = {
            {
                text = "'xcp' is lazy: it only goes after targets that are still alive, and bare 'xcp' always picks the first live one.  A target is DEAD when the list shows it dead but the campaign or global quest still wants it (someone else got it, or it has not repopped).  It is KILLED when you finished it off yourself.  Without an argument, 'xcp override' shows the setting.",
            },
            {
                heading = "off",
                text    = "The default.  'xcp <n>' on a dead row goes to the first live target after row n, and says so.  If no live target follows, it says that instead.",
            },
            {
                heading = "on",
                text    = "'xcp <n>' goes to row n even when it is dead.  On a gquest a dead mob is approached as 'xset gqdead' always has: the closest recorded room, then 'where', and again when its area repops.  Bare 'xcp' still goes to live targets only.",
            },
            {
                text = "Either way, 'xcp <n>' never goes back to a target you killed yourself: it goes to the first live target after it.  'xset gqdead on' is the same switch as 'xcp override on'.  Also in the settings window under Behavior.",
            },
        },
        see_also = { "xcp", "xcp mode", "xset gqdead", "express" },
    },

    {
        key      = "xcp mode",
        category = "Campaign & Quest",
        syntax   = { "xcp mode <ht|qw|off>" },
        summary  = "Set the action taken after arriving at an xcp target location.",
        sections = {
            {
                text = "Without an argument, shows your current mode.  With an argument, sets the default action after 'xcp' navigation completes:",
            },
            {
                heading = "ht",
                text    = "Automatically start a hunt trick (see 'xhelp ht').  Hunt only answers for campaign targets, so on a gquest this uses 'where' instead -- the mode is not changed, and S&D says so the first time it substitutes in a gquest.",
            },
            {
                heading = "qw",
                text    = "Automatically run 'where' on the mob (see 'xhelp qw').",
            },
            {
                heading = "off",
                text    = "Do nothing — just arrive, and find the mob yourself.",
            },
            {
                text = "This fires automatically on arrival at a room-CP target (the room the campaign named) or an area-CP target (the area entrance).  Both aim at where the mob was rather than where it necessarily is, so this is what looks for it if it has moved.",
            },
            {
                text = "An express target is different: the room is already a specific, remembered kill spot, so nothing fires automatically on arrival there.  If the mob is not in that room, run 'ht' or 'qw' yourself, or use 'nx' to check the other rooms sharing that name — 'nx' fires this same mode automatically once it moves you to one of them.",
            },
        },
        see_also = { "xcp", "ht", "qw" },
    },

    {
        key      = "cp reroll",
        category = "Campaign & Quest",
        syntax   = { "cp reroll <n>", "campaign reroll <n>" },
        summary  = "Reroll one campaign target using the Oracle premonition skill.",
        sections = {
            {
                text = "'<n>' means the target's position in S&D's displayed list, which is reordered for route efficiency -- not the game's own original numbering, which is what 'campaign reroll' actually understands. 'cp reroll <n>' translates automatically, using the numbered list Oracles are shown on taking a new campaign (the premonition text). If S&D can't confirm the translation for a target, it refuses rather than guessing, and shows you the original numbered list so you can read the right number off yourself.",
            },
            {
                text = "'campaign reroll <n>' (the full word) is a deliberate escape hatch: it is never translated, and always sends exactly the number you type. Use it once you already know the game's own number for a target.",
            },
        },
        see_also = { "xcp", "cp|gq", "xreroll" },
    },

    {
        key      = "quest|xcp quest",
        aliases  = { "xcp q", "quest", "xcp quest" },
        category = "Campaign & Quest",
        syntax   = { "xcp quest" },
        summary  = "Toggle targeting your quest mob when xcp is used with no argument.",
        sections = {
            {
                text = "When enabled, 'xcp' with no argument will target your active quest mob rather than the first campaign/gquest entry.  Useful if you want to do quests and campaigns together.",
            },
        },
        see_also = { "xcp", "xq", "xqt" },
    },

    {
        key      = "xq",
        aliases  = { "xq1" },
        category = "Campaign & Quest",
        syntax   = { "xq" },
        summary  = "Reload and display current quest information.",
        sections = {
            {
                text = "Forces a refresh of the current quest data from GMCP and displays it.  Useful if you changed quests or the display seems stale.",
            },
        },
        see_also = { "xqt", "quest|xcp quest" },
    },

    {
        key      = "xqt",
        category = "Campaign & Quest",
        syntax   = { "xqt" },
        summary  = "Retarget the current quest mob (e.g. after using xcp or qw).",
        sections = {
            {
                text = "Re-applies the quest mob as the active target after it may have been displaced by a campaign or gquest navigation command.",
            },
        },
        see_also = { "xq", "quest|xcp quest" },
    },

    {
        key      = "noexp",
        category = "Campaign & Quest",
        syntax   = {
            "xset noexp off     (disable noexp monitoring)",
            "xset noexp <#>     (set TNL threshold to trigger noexp)",
        },
        summary  = "Prevent accidental levelling during campaign levelling.",
        sections = {
            {
                text = "Without an argument, shows the current setting.  With 'off', disables noexp monitoring.  With a number, S&D will automatically toggle 'noexp' on when your TNL drops below that number — preventing accidental level-ups when grinding campaigns.  The info bar's - and + buttons change the threshold by 100, and Off turns it off.",
            },
        },
        see_also = { "cp|gq" },
    },

    {
        key      = "xset roomwin",
        category = "Navigation",
        aliases  = { "roomwin", "room list window" },
        syntax   = { "xset roomwin [on|off]" },
        summary  = "A small window listing the rooms 'go N' and 'nx' walk.",
        sections = {
            {
                text = "Off by default.  When on, every room search (xcp, qw, go) fills a window with the rooms in 'go N' order, so you do not have to scroll back for them.  '>' marks the room you are headed to and '+' the rooms you have already been in; a kill forgets the visits for that mob.  Each row shows the room, its area and number.  Drag the lower right corner to resize the window; the size is remembered.  Click a room to go there.  [x] closes it until the next search, and it closes by itself when the campaign, gquest or quest the list was for is over.  Rooms are listed most likely first; equally likely rooms are ordered to walk the least.  The setting is per character.",
            },
        },
        see_also = { "xcp", "xset maze" },
    },

    {
        key      = "xset smartscan",
        category = "Scanning & Hunting",
        aliases  = { "smartscan", "scan mode" },
        syntax   = { "xset smartscan [target|highlight|none]" },
        summary  = "Choose what S&D does with a scan.",
        sections = {
            {
                text = "highlight (default): scan everything; targets are tagged and highlighted.  target: while you have a target, 'scan', 'qs' and the arrival scans look for that target only, with no 'con' check for hidden mobs; with no target they are normal scans.  'scan <name>' looks for that name instead.  none: no tags, highlight, sounds or 'con' check.  The setting is per character.",
            },
        },
        see_also = { "qs", "xset nx" },
    },

    {
        key      = "xset scanhide",
        category = "Scanning & Hunting",
        aliases  = { "scanhide", "hide scan" },
        syntax   = { "xset scanhide [on|off]" },
        summary  = "Show scans only in the scan window.",
        sections = {
            {
                text = "Off by default.  Keeps scan results out of the main window.  It applies only while 'xset scanwin' is on, so a scan is never shown nowhere.  The setting is per character.",
            },
        },
        see_also = { "xset scanwin" },
    },
    {
        key      = "xset scanremember",
        category = "Scanning & Hunting",
        aliases  = { "scanremember", "scanclear" },
        syntax   = { "xset scanremember [on|off]", "scanclear" },
        summary  = "Make 'scan' repeat the last name you scanned for.",
        sections = {
            {
                text = "Off by default.  With it on, after 'scan shu' a plain 'scan' sends 'scan shu' again, until you scan for another name or type 'scanclear'.  Directions such as 'scan north' are not remembered, nor is the name after a reload.  The setting is per character.",
            },
        },
        see_also = { "xset scanwin", "xset smartscan" },
    },
    {
        key      = "xset scanwin",
        category = "Scanning & Hunting",
        aliases  = { "scanwin", "scan window" },
        syntax   = { "xset scanwin [on|off]" },
        summary  = "Show each scan in a small window.",
        sections = {
            {
                text = "Off by default.  It lists each direction with what is there underneath, counting like entries ('x2'), with flags in the colors the game sends, and can be resized from its corner and scrolled with the wheel.  Every scan opens it, and it clears when you leave the room you scanned from.  A word you type, as in 'scan shu', is the target for that scan: any word of a name that starts with it matches, whatever the capitals.  'scan' on its own looks for no particular one.  The window follows 'xset smartscan': with 'target' it lists only the target scanned for, and everything when there is none; with 'highlight' it lists everything, targets highlighted; with 'none' it lists everything plainly.  The setting is per character.",
            },
        },
        see_also = { "xset smartscan", "xset scancolor", "xset scanhide" },
    },
    {
        key      = "xset scancolor",
        category = "Scanning & Hunting",
        aliases  = { "scancolor", "scancolour", "highlight color" },
        syntax   = { "xset scancolor [<name|#RRGGBB>|default|off]" },
        summary  = "Change the highlight behind your targets.",
        sections = {
            {
                text = "Takes a color name such as 'navy' or a value such as #003366.  'off' leaves targets tagged but not highlighted.  Also in settings, with a color picker.",
            },
        },
        see_also = { "xset smartscan", "xset scanwin" },
    },
    {
        key      = "xset scanplayers",
        category = "Scanning & Hunting",
        aliases  = { "scanplayers", "show players on scan" },
        syntax   = { "xset scanplayers [on|off]" },
        summary  = "Show or hide players in scan output.",
        sections = {
            {
                text = "On by default.  Players are the lines flagged (P) or (Player).  When off they are left out of every scan, in every smartscan mode.  The setting is per character.",
            },
        },
        see_also = { "xset smartscan", "qs" },
    },

    {
        key      = "xkey",
        aliases  = { "xset doorkeys" },
        category = "Navigation",
        syntax   = {
            "xkey [direction]      (which key opens a locked door in this room)",
            "xset doorkeys [on|off]  (look the key up when the game says you have none; on by default)",
        },
        summary  = "Says which key opens a locked door, and where to find it.",
        sections = {
            {
                text = "When a door answers 'You do not have a key for ...', S&D looks the door up in the Gaardian Map Archives (maps.gaardian.com), where mappers record the locked doors of most areas, and tells you the key's name and what is known about where to find it.  The first lookup in an area fetches that area's page once and keeps its locked doors in S&D's own database, so the next time costs nothing; the list of maps is fetched once too.  Nothing else is sent, and nothing is fetched unless a locked door is met or you type 'xkey'.",
            },
            {
                heading = "Finding the door",
                text    = "The map is found by the area's name and the room by its name.  When more than one locked door is in the room, the direction you last tried (a move, or open, unlock or pick toward it) narrows them, then the door's name from the message, then the names of the rooms the mapper has beside you.  Each clue is used only when it leaves something; if several doors still fit, all are listed.  'xkey' does the same by hand, and 'xkey north' names the direction.",
            },
            {
                heading = "What it says",
                text    = "The key's name, the mapper's note in their own words (who carries it, whether the mob can be scanned or hunted, and so on) and, when they gave one, the room it is found in.  Some doors have no key named: it says so.  A door the mappers did not record gets a plain message.  The credit belongs to the Gaardian Map Archives and the mappers of each map.",
            },
        },
        see_also = { "xmap", "snd settings", "xset maze" },
    },

    {
        key      = "xset killcheck",
        category = "Campaign & Quest",
        syntax   = { "xset killcheck [on|off]" },
        summary  = "Run 'campaign check' / 'gquest check' after every kill, or not.",
        sections = {
            {
                text = "On by default.  After each kill S&D sends 'campaign check' or 'gquest check' a moment later, to resync its list with the game's own.  Turn it off to send nothing; the list then updates from kill messages alone, so type 'cp check' / 'gq check' (or click the ref button) if it drifts.  The setting is per character.",
            },
        },
        see_also = { "xcp", "xset gqnearest", "xset gqdead" },
    },

    {
        key      = "xset gqnearest",
        category = "Campaign & Quest",
        syntax   = { "xset gqnearest [on|off]" },
        summary  = "On a gquest, run to the closest room the mob has been recorded in.",
        sections = {
            {
                text = "Off by default.  When on, xcp on a global quest goes to the nearest room (by map distance) where the mob has been seen or killed, then runs your 'xcp mode' action.  If the gquest names a room, only recorded rooms of that name count.  'nx' tries the others.  Express mobs behave as before, and so does a mob with no recorded room.  Campaigns are not affected.",
            },
        },
        see_also = { "xcp", "xcp override", "xset gqnearest", "xset gqdead", "xset area" },
    },

    {
        key      = "xset favorites",
        category = "Campaign & Quest",
        syntax   = {
            "xset favorites [on|off]",
            "xset area edit <key> favorite <on|off>",
        },
        summary  = "List the targets in your favorite areas first, whatever the route says.",
        sections = {
            {
                text = "Mark the areas you like to work with 'xset area edit <key> favorite on' (off to unmark).  While 'xset favorites on', every target in a favorite area is listed ahead of all the others in your campaign or global quest, and 'xcp' therefore goes to those first.  The route is still worked out as usual: the favorites keep the order the route gave them among themselves, the rest follow in theirs, and the hop counts shown follow the order you see.  Off by default.  Without 'on' the marks are only remembered.  Which areas are favorites is kept for all your characters; the on/off switch is per character, and is also in the settings window under Pathing.",
            },
        },
        see_also = { "pathing", "xset area", "xcp" },
    },

    {
        key      = "xset favstar",
        category = "Campaign & Quest",
        syntax   = { "xset favstar [on|off]" },
        summary  = "Mark the rows of favorite areas with a star.",
        sections = {
            {
                text = "Rows whose area is a favorite ('xset area edit <key> favorite on') carry a star in the window, and '[*]' in the printed list.  It does not depend on 'xset favorites', which only decides whether those rows are listed first.  On by default; it is also in the settings window under Pathing.  The star is a single character: turn this off if your window font draws it as a box.",
            },
        },
        see_also = { "xset favorites", "xset area" },
    },

    {
        key      = "xset feedback",
        category = "Campaign & Quest",
        syntax   = { "xset feedback [on|off]" },
        summary  = "Say why xcp went somewhere other than where you pointed it.",
        sections = {
            {
                text = "With feedback on (the default), S&D tells you when 'xcp' skips targets ('xcp skipped 2 dead, 1 killed -- going to ...') and when 'xcp <n>' on a dead or killed row goes to the next live one instead.  Turn it off for a quiet window.  A failure, such as no live target to go to, is always said.  Also in the settings window under Behavior ('Explain What xcp Skips').",
            },
        },
        see_also = { "xcp", "xcp override" },
    },

    {
        key      = "snd doctor",
        category = "System",
        syntax   = { "snd doctor" },
        summary  = "Check that this install is sound, and say what is wrong.",
        sections = {
            {
                text = "Checks, in one screen: that the modules are the plugin file's version, that every module is present and loaded, that the database passes SQLite's quick check, has no rows pointing at missing areas and no duplicate area rows, that the areas list and the Aardwolf mapper database are there, and what 'snd revert' would restore.  It also lists every setting that is not at its default, which is usually the quickest way to see why two people's S&D act differently.  Each failure says what to do about it.  Paste the output when you report a problem.  It works even when a module failed to load, because it lives in the plugin file.",
            },
        },
        see_also = { "snd repair", "snd version", "snd update", "snd reload", "snd revert" },
    },

    {
        key      = "snd pace",
        category = "System",
        syntax   = {
            "snd pace            (overall, plus the slowest and fastest areas)",
            "snd pace cp|gq      (campaigns or global quests only)",
            "snd pace areas      (every area with three or more targets)",
            "snd pace best       (your fastest time at each level; 'best cp' or 'best gq')",
            "snd pace window     (the same, in a window)",
            "snd pace reset      (count the figures from now)",
        },
        summary  = "How long your targets take, overall and by area.",
        sections = {
            {
                text = "Each target you finish on a campaign or global quest is stored with the time since the one before it and how long the fight took.  'snd pace' shows the average, fastest and slowest, and targets per hour, then the areas that cost you the most time per target.  An area needs three targets to appear.  The first kill after a break of more than ten minutes only starts the clock, so time away is not counted.  The last 5000 targets are kept.",
            },
        },
        see_also = { "snd stats", "snd history", "snd grind" },
    },

    {
        key      = "snd grind",
        category = "System",
        syntax   = {
            "snd grind               (totals and rates, best areas by exp/hour)",
            "snd grind areas         (every area with five or more kills)",
            "snd grind gold          (areas ranked by gold/hour)",
            "snd grind <area>        (the spread for one area)",
            "snd grind fit [area]    (best level and alignment for an area)",
            "snd grind ... window    (any of these in the statistics window)",
            "snd grind reset         (count the figures from now)",
        },
        summary  = "Exp, gold and time per kill, by area, to see where you grind best.",
        new_in   = "v6.2.2.23",
        sections = {
            {
                text = "Every kill is stored with the exp and gold it gave, how long the fight lasted and how long you waited since the last kill.  'snd grind' shows kills, exp, gold, the average and the shortest and longest fight, and exp and gold per hour, then your best areas.  'snd grind <area>' adds the average with its deviation, the median, and a histogram of fight times, so you can see how even your kills are.  The last 20000 kills are kept.",
            },
            {
                heading = "Exp by type",
                text    = "Exp is kept in four kinds: normal, rare kill (only when an area has been left alone a while), double (only while double exp is on; the 30 in '120+30 experience points') and daily blessing (only while blessing kills remain).  Exp per kill and exp per hour count normal exp only, so none of the others can make an area look better or worse than it is.  'snd grind' lists each kind with how many kills had it.",
            },
            {
                heading = "Best level and alignment",
                text    = "Each kill also remembers your level and alignment.  Fixed bands would cut the data in arbitrary places, so 'snd grind fit' (or 'snd grind fit <area>', or the Best tab) slides a window of eight levels, and another of 800 alignment points, over the values you have really played in the area, and works out base exp per hour and gold per hour for the kills inside it at each position.  Over time that draws a curve: it climbs to a peak where the area pays best and tapers off either side.  The report lists the curve with a bar for exp, marks the peak for exp, for gold and for both, and says whether it is a real peak or sits at the edge of what you have played (so it may be better further out).  A window needs eight kills, so one lucky streak cannot make a peak.  Kills from before this version have no alignment; the curve fills in as you grind the area at different levels and alignments.",
            },
            {
                heading = "The window",
                text    = "'snd pace window' and 'snd grind window' open a small Statistics window with four tabs.  Current shows tiles for the area you are in (kills, exp and gold per kill and per hour, fight times, exp by type).  Top lists your best three areas by exp per hour (or gold per hour) with the area you are in added; 'All areas' shows the rest, and clicking an area opens it on Current, with '< Here' to come back.  Best is the level and alignment analysis for the area.  Pace shows the time between targets, slowest three areas plus yours.  Reset starts the figures again from now (nothing is deleted).  Scroll with the mouse wheel, drag the bottom-right corner to resize (remembered), and Fit sizes the window to what it shows.  It refreshes after each kill or finished target.",
            },
            {
                heading = "Gold and bonus exp",
                text    = "Gold is counted from the autoloot line, the Revolution's share, and your share of a split.  Rare-kill and daily-blessing exp are counted as bonus on the kill they follow, and halved exp is counted too.  Daily-blessing gold (the 'added N gold to the corpse' line) is part of the corpse gold, so it is noted apart and left out of the gold figures, just as bonus exp is left out of exp per hour, so the numbers show what you would earn with no bonuses.",
            },
            {
                heading = "Time to level",
                text    = "'snd grind' and the Current tab estimate how many more kills and minutes it takes to level in the area, from your experience still needed and the area's normal exp per kill and per hour.  Nothing is shown at level 201 or with no kills there; minutes need at least two kills close together.",
            },
            {
                heading = "Rates",
                text    = "Hourly figures use the time between kills and skip waits over ten minutes, so a break does not drag them down.  An area needs five kills to be listed.  Gold is counted when it comes from the corpse of the kill.",
            },
        },
        see_also = { "snd pace", "snd stats" },
    },

    {
        key      = "snd goal",
        aliases  = { "snd goals", "goals" },
        category = "System",
        syntax   = {
            "snd goal                              (progress so far)",
            "snd goal daily|weekly <what> <number> (set a goal: qp, cp, gq or gold)",
            "snd goal daily|weekly <what> off      (remove one)",
            "snd goal clear [daily|weekly]         (remove them all)",
            "snd goal window                       (progress bars)",
        },
        summary  = "Daily and weekly targets, with a note when you reach one.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "For example 'snd goal daily qp 200' or 'snd goal weekly cp 30'.  The Goals tab of the statistics window shows a bar for each, and you are told once when a goal is reached.  A day starts at your midnight and a week on Sunday.  Goals are kept for each character.",
            },
            {
                heading = "What is counted",
                text    = "Quest points from the quests, campaigns and global quests SnD has recorded, including the points for gquest mobs.  Campaigns and global quests completed.  Gold from those rewards plus the gold from your kills, as 'snd grind' records it; gold from selling loot is not counted.",
            },
        },
        see_also = { "snd stats", "snd grind" },
    },

    {
        key      = "snd backup",
        category = "System",
        syntax   = {
            "snd backup                     (back up the database now)",
            "snd backup list                (show the backups)",
            "snd backup restore <number>    (then: snd backup restore confirm)",
        },
        summary  = "Dated copies of your SnD database, and how to put one back.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "Backups sit beside the database as SnDdb.db.backup-<date>-<time>.bak and are complete and checked, even while the database is in use.  Automatic backup is ON by default: one a day, a few seconds after S&D loads ('xset dbbackup off' stops it).  Manual and automatic ones share the limits: no more than 'keep', none older than 'days', and the newest is never removed.  The limits are applied when a backup is made and each time S&D loads.  A restore asks you to confirm, backs up the current database first, and reloads.  These are not the plugin-file copies that 'snd restore' and 'snd revert' use.",
            },
        },
        see_also = { "xset dbbackup", "snd revert" },
    },

    {
        key      = "xset dbbackup",
        category = "System",
        syntax   = {
            "xset dbbackup                  (show the settings)",
            "xset dbbackup on|off           (the daily automatic backup)",
            "xset dbbackup keep <number>    (how many are kept, 5 by default)",
            "xset dbbackup days <number>    (how old they may get, 30 by default)",
        },
        summary  = "Automatic database backup and how many are kept.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "The limits apply to every backup, manual or automatic, and the newest is never removed.  They are applied when a backup is made and each time S&D loads, even with the automatic backup off.",
            },
        },
        see_also = { "snd backup" },
    },

    {
        key      = "xset cpwarn",
        category = "Campaign & Quest",
        syntax   = {
            "xset cpwarn            (turn on or off)",
            "xset cpwarn on|off",
            "xset cpwarn 60,15      (minutes left to warn at)",
        },
        summary  = "A warning as your campaign's time runs out.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "ON by default, at 60 and 15 minutes left.  Each time is warned once, also across a reload.  The sound is the one for quest warnings and plays only with 'xset sound' on.  The end time comes from 'cp info' or from when you took the campaign.",
            },
        },
        see_also = { "snd pace" },
    },

    {
        key      = "xset herenote",
        category = "Campaign & Quest",
        syntax   = {
            "xset herenote [on|off]",
            "snd herexcp <area> <mob>        (what the links send)",
        },
        summary  = "One line naming the targets in an area you enter.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "OFF by default.  On entering an area with live campaign or global quest targets, one line lists them as links that run xcp for that mob, wherever it now is on the list.  The same note is not repeated for five minutes.  It uses the list S&D is showing.",
            },
        },
        see_also = { "xcp" },
    },

    {
        key      = "xset eta",
        category = "Campaign & Quest",
        syntax   = {
            "xset eta [on|off]",
        },
        summary  = "How long your campaign or global quest has left.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "ON by default.  The CP and GQ tabs and 'snd pace' show an estimate such as 'about 12 min left'.  For each target left it adds your usual fight time with that mob to the usual travel time, times the number needed.  A mob you have not timed takes the average for its area, then for all your kills, then 15 seconds.  Travel is the time between targets less the fight, for the area (three timed targets), else for campaigns or global quests (five), else worked out from older pace figures, else 45 seconds.  When much of it rests on those last guesses it says 'roughly'.  'snd pace' also lists the fight times of your current targets, and 'snd pace reset' starts the estimate's figures again.",
            },
        },
        see_also = { "snd pace" },
    },

    {
        key      = "xset pb",
        category = "Campaign & Quest",
        syntax   = {
            "xset pb [on|off]",
            "snd pace best [cp|gq]",
        },
        summary  = "Your fastest campaign and global quest at each level.",
        new_in   = "v6.2.2.25",
        sections = {
            {
                text = "ON by default.  The CP and GQ tabs and 'snd pace' show the best time at the level the campaign or global quest was taken (or your level, when you are not on one).  While one is under way it says whether the finish estimate puts you on course to beat it, or that the time has passed.  Beating a best is announced when you finish.  'snd pace best' lists every level, as does the Bests button on the Pace tab of the statistics window.  Times come from your history, for this character, so earlier runs count.  Quit, failed and timed out ones do not, and neither does a run whose start S&D did not see.  A global quest counts when you finish your targets and are rewarded.",
            },
        },
        see_also = { "snd pace", "xset eta" },
    },

    {
        key      = "xset doorwarn",
        category = "Navigation",
        syntax   = {
            "xset doorwarn [on|off]",
        },
        summary  = "Names the keys needed before you walk to an area with locked doors.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "ON by default.  Before an xcp or go walk, the keys for the locked doors of the destination area are listed with where each is found.  Only maps already looked up (a locked door met, or 'xmap keys') are used; nothing is fetched.  Said at most once in ten minutes for an area.  Not every door listed is necessarily on your way.",
            },
        },
        see_also = { "xkey" },
    },

    {
        key      = "snd export",
        category = "System",
        syntax   = {
            "snd export history   (quests, campaigns and global quests)",
            "snd export grind     (every kill kept)",
        },
        summary  = "Write your records to a CSV file for a spreadsheet.",
        new_in   = "v6.2.2.24",
        sections = {
            {
                text = "The file is written to the plugin folder, with your character name and the time in its name, and the full path is shown.  It holds everything kept for this character, including what a 'reset' leaves out of the figures.",
            },
        },
        see_also = { "snd history", "snd grind" },
    },

    {
        key      = "xpreview",
        category = "Navigation",
        syntax   = {
            "xpreview        (the current target)",
            "xpreview <n>    (row n of the campaign or global quest list)",
        },
        summary  = "Show how S&D would get you to a target, without moving.",
        sections = {
            {
                text = "Prints the room the trip would head for (the target's room, or the start of its area), where you are now, how many steps the route is, whether it starts with a portal or a recall, which areas it crosses, and whether it runs through a maze or a Vidblain stretch.  A room link you set with 'xset rlink' is shown too: the trip goes to its near side first.  Nothing is sent to the game.  The route is S&D's own reading of the mapper's exits, which is what it uses to order a campaign, so the mapper may choose a different path when you do go.",
            },
        },
        see_also = { "go", "xcp", "xset rlink", "xset speed" },
    },

    {
        key      = "xset export",
        category = "System",
        syntax   = {
            "xset export [name]     (write your setup to <name>.txt in the plugin folder)",
            "xset import <name>     (read it back, on this or another install; the name is required)",
        },
        summary  = "Share your area settings, keywords and favorites between characters or players.",
        sections = {
            {
                text = "'xset export' writes a plain text file (snd_export.txt, or the name you give; letters, digits, - and _ only) with the areas you have edited, your favorite areas, long-repop areas, mob keywords and level rooms.  Kill history and sightings are not included.  Copy the file to the plugin folder of another install and run 'xset import' there.  Importing only adds and updates: nothing is removed, a keyword you already have is kept, a base area from areas.json takes only its difficulty rating, and a favorite or long-repop area is added to your list.  An area the file mentions that you do not have is created.  Keywords and level rooms for areas you lack are skipped.",
            },
        },
        see_also = { "xset area", "xset favorites", "kw|keyword", "xset mob", "xset import" },
    },

    {
        key      = "xset gqdead",
        category = "Campaign & Quest",
        syntax   = { "xset gqdead [on|off]" },
        summary  = "On a gquest, let xcp go after dead mobs and wait for them to repop (same as xcp override on).",
        sections = {
            {
                text = "Off by default.  The same switch as 'xcp override': when on, 'xcp <n>' goes to row n even when it is dead (it never returns for one you have finished off); bare 'xcp' always stays with live targets.  A dead, non-express mob is approached like 'xset gqnearest': the closest recorded room, or its area if none is recorded, then 'where'.  If 'where' does not find a gquest mob, it is flagged 'repop'.  Stay in its area and 'where' is asked once more when the game says the area repopped.  With this on or off, a mob a gq check shows as dead is also tagged 'repop'.  Leave the area and the next tick lists a repop mob alive again, unless its area is set with 'xset area edit <key> longrepop on'.  While you are in the area it waits for the area to repop.",
            },
        },
        see_also = { "xcp", "xcp override", "xset gqnearest", "xset gqdead", "xset area" },
    },

    {
        key      = "xset gqrefresh",
        aliases  = { "xset gqr" },
        category = "Campaign & Quest",
        syntax   = { "xset gqrefresh <command>", "xset gqrefresh off", "xset gqrefresh" },
        summary  = "Reload the gquest list whenever you send a command of your choosing.",
        sections = {
            {
                text = "Choose any command, such as an in-game alias 'gqi' made with the game's own 'alias' command.  The command still goes to the game; when S&D sees it sent, it also reloads the gquest list in the background.  S&D does not create the alias for you.  It must reach the game exactly as you type it: a MUSHclient alias replaces what you typed before S&D can see it.  Commands starting 'gq' or 'gquest' followed by a space can't be used, because S&D sends those itself.  With no argument, shows the current command.",
            },
        },
        see_also = { "cp|gq" },
    },

    {
        key      = "xset gqalias",
        category = "Campaign & Quest",
        syntax   = { "xset gqalias" },
        summary  = "Enable or disable the shortcut 'qq' and 'gg' aliases.",
        sections = {
            {
                text = "Toggles extra convenience aliases: both 'qq' and 'gg' run 'gquest check'.  Disable if these conflict with other plugins or your own aliases.",
            },
        },
        see_also = { "cp|gq" },
    },

    {
        key      = "xset cpalias",
        category = "Campaign & Quest",
        syntax   = { "xset cpalias <word>", "xset cpalias off" },
        summary  = "Give 'cp check' your own short command.",
        sections = {
            {
                text = "'xset cpalias cpc' makes typing cpc run a campaign check.",
            },
        },
        see_also = { "cp|gq" },
    },

    {
        key      = "xset qwnotes",
        category = "Campaign & Quest",
        syntax   = { "xset qwnotes [on|off]" },
        summary  = "Print the notes of the rooms a qw lists, in full.",
        sections = {
            {
                text = "Off by default.  When on, each room with a mapper note has it printed in full under the qw results.  Also in the settings window.",
            },
        },
        see_also = { "xset cpalias" },
    },

    -- ── DATA & KEYWORDS ──────────────────────────────────────────────────────

    {
        key      = "mgo|mgoto",
        aliases  = { "mgo", "mgoto", "xmgo", "xmgoto" },
        category = "Data & Keywords",
        syntax   = {
            "mgo <index>   (go to mob-search result #index)",
            "xmgo / xmgoto (same, 'x' prefix is optional)",
        },
        summary  = "Navigate to a room from the last mob-search results by index.",
        sections = {
            {
                text = "After running 'ms' or 'msearch', use this command to navigate to the room at the supplied index number from that result list.",
            },
        },
        see_also = { "ms" },
    },

    {
        key      = "kw|keyword",
        aliases  = { "kw", "keyword" },
        category = "Data & Keywords",
        syntax   = {
            "xset kw <keyword>   (set keyword while on target)",
            "xset kw             (interactive keyword dialog)",
            "xset kw list [<area>]  (show the keywords you have stored)",
            "xset kw fix         (retired)",
            "xset kw restore     (put back missing built-in keywords; yours are kept)",
        },
        summary  = "Override a mob's target keyword when the default does not work.",
        sections = {
            {
                text = "S&D automatically guesses a keyword for each target mob.  When the guess is wrong (e.g. the mob is 'a yummy beef pot pie' but you need to target 'beef pie'), use 'xset kw beef pie' while that mob is your active target to store the correct keyword.",
            },
            {
                heading = "Interactive mode",
                text    = "Typing 'xset kw' with no argument opens a step-by-step dialog that walks you through selecting the mob and entering the keyword.",
            },
            {
                heading = "list",
                text    = "'xset kw list' shows every keyword override you have, grouped by area, with 'xset kw list <area>' for one of them. Keywords set in an earlier version of S&D are carried over automatically when the database upgrades itself on first run -- they are not part of 'xset import', which covers area level ranges, start rooms and marks only. If you brought keywords forward and this list is empty, that is worth reporting.",
            },
            {
                heading = "fix",
                text    = "Retired. Whether a keyword needs a hyphen or apostrophe depends on how the area's builder keyworded each mob ('half-griffon' or 'half griffon'), so S&D no longer rewrites stored keywords; for a guessed keyword it uses the part of the word before the hyphen or apostrophe, which matches every spelling. If a keyword does not work, set one with 'xset kw <keyword>' while the mob is your target.",
            },
            {
                heading = "Who a keyword applies to",
                text    = "A keyword you set applies to all your characters. Ones carried over from an older version do too. The list marks any that apply to the current character alone, and shows the shared keyword they are overriding.",
            },
        },
        see_also = { "ms", "xset mob", "xset import" },
    },

    {
        key      = "express",
        category = "Data & Keywords",
        syntax   = {
            "xset express <on|off>",
            "xset express <min_kill_count>",
        },
        summary  = "Skip the area start room for mobs you reliably find in the same room.",
        sections = {
            {
                text = "Express mode scans your campaign or gquest targets for mobs you have killed in the same room enough times to be confident of their location.  When an 'express' mob is selected, S&D navigates directly to the mob's room instead of the area start room first.",
            },
            {
                heading = "min_kill_count",
                text    = "The minimum number of kills in a single room before a mob is flagged as 'express'.  Increasing this makes the feature more conservative; lowering it makes it more aggressive.",
            },
        },
        see_also = { "xcp", "xset mark", "xset mob" },
    },

    -- ── AREA MANAGEMENT ──────────────────────────────────────────────────────

    {
        key      = "xset mark",
        aliases  = { "mark", "xmark", "xset mark list", "mark list", "xmark list", "xmark near" },
        category = "Area Management",
        syntax   = {
            "xset mark                        (save current room as a mark for this area)",
            "xset mark <name> <roomid>        (save a named room shortcut remotely)",
            "xset start [<areakey> <roomid>]  (set an area's start_room in the area table)",
            "xmark list [filter]              (list area start rooms, optional filter)",
            "xmark near                       (named marks, nearest first)",
        },
        summary  = "Save named room shortcuts (marks) used by xrt/xrun for navigation.",
        sections = {
            {
                text = "Marks are named room shortcuts stored in the S&D database.  'xset mark' with no arguments saves your current room under your current area's zone key.  'xset mark <name> <roomid>' stores any room by number under a custom name.  Either way, 'xrt <name>' navigates to that room.",
            },
            {
                heading = "xset start",
                text    = "Sets the start_room column directly in the areas table (the older interface).  Used when S&D knows an area from the JSON index but you want to override its entry point without creating a separate named mark.  'xset start' with no arguments uses your current area and room.",
            },
            {
                heading = "xmark near",
                text    = "Lists your named marks sorted by walking distance from the room you are in, each a link to go there.  Marks with no path are listed last.  The list also becomes the 'go <n>' and 'nx' list.",
            },
            {
                heading = "xmark list [filter]",
                text    = "Lists the start room of every area that has one.  Pass part of an area key or name to narrow it: 'xmark list haunt'.  For your saved marks, use 'xset marks'.",
            },
        },
        see_also = { "xset marks", "xrt|xrun", "xset area", "xset maze" },
    },

    {
        key      = "xset marks",
        aliases  = { "marks" },
        category = "Area Management",
        syntax   = {
            "xset marks                  (list all saved marks; 'xset marks list' does the same)",
            "xset marks <keyword>        (search marks by name, area, or room)",
            "xset marks edit <#>         (edit the name or room ID of mark #)",
            "xset marks delete <#>       (delete mark #)",
            "xset marks del <#>          (same as delete)",
        },
        summary  = "Browse, search, edit, and delete saved marks.",
        new_in   = "v6",
        sections = {
            {
                text = "Manage the full list of saved marks.  'xset marks' lists every mark with an index number.  Use the index numbers with the edit and delete sub-commands.",
            },
            {
                heading = "Marks from before v6",
                text    = "Before v6 a mark was an area's start room, set with 'xset mark' while standing in it.  Those are still kept, as the areas' start rooms, and 'xmark list' shows them; they do not appear in 'xset marks', which lists only the named marks made with 'xset mark <name> <roomid>'.  'xset import' reports them as already in place.",
            },
            {
                heading = "Searching",
                text    = "Typing a keyword after 'xset marks' filters by mark name, area name, room name, or room ID — all case-insensitive.  The index numbers shown in filtered results are global (same as in the full list), so they work correctly with edit and delete.",
            },
            {
                heading = "Editing",
                text    = "Opens two input dialogs to update the mark's name and room ID.  If you are standing in the room when you edit, the area and room name are refreshed automatically from GMCP.",
            },
        },
        see_also = { "xset mark", "xrt|xrun" },
    },

    {
        key      = "xset alink",
        aliases  = { "alink", "xset alink delete" },
        category = "Area Management",
        syntax   = {
            "xset alink <command>[;;<command>]  (do it now, and link where it takes you)",
            "xset alink                         (show the links from this room)",
            "xset alink delete                  (cancel, or forget a wrong link)",
        },
        summary  = "One-way links through a step you have to do yourself, such as a kill.",
        sections = {
            {
                heading = "Recording",
                text    = "Stand where the action is done and type it after 'xset alink', for example 'xset alink kill bob'.  S&D sends the command this one time, and the next room you reach is linked to the one you were in.  Separate several commands with ';;' (MUSHclient splits a single ';' before S&D sees it), as in 'xset alink open gate;;kill bob'.  Links are one-way.  The recording is dropped if you start another walk, type 'mstop', land in a room with no number, or reach no new room within three minutes.",
            },
            {
                heading = "Using",
                text    = "When the mapper has no path to where S&D is taking you and a link leads there, S&D walks to the link's room and tells you what to do.  It does not send the command again: you do it.  Once you reach the linked room the walk carries on.  Ending up anywhere else, or 'mstop', gives the walk up.",
            },
            {
                heading = "When it went wrong",
                text    = "If you died, fled or were moved some other way while recording, type 'xset alink delete'.  It cancels a recording still waiting.  Otherwise it removes the link recorded or used in the last three minutes (or whose far room you are still in); failing that, the links starting in this room.",
            },
        },
        see_also = { "xset maze", "xset rlink" },
    },

    {
        key      = "maze guide",
        aliases  = { "mstep", "mstep exit", "mstep explore", "mstop", "xset maze express", "xset mstep auto", "xset maze guide", "xset maze links", "xset maze export", "xset maze import", "xset maze forget" },
        category = "Area Management",
        syntax   = {
            "mstep                      (move one room through a maze)",
            "mstep exit                 (automatic: walk until you are out of the maze)",
            "mstep explore              (automatic: learn every room, then walk out)",
            "mstop                      (stop the guidance, or an automatic run)",
            "xset mstep auto [on|off]   (mstep walks the whole maze; off by default)",
            "xset maze guide [on|off]   (taking over walks; on by default)",
            "xset maze express [off]    (Partroxis: mark all its mobs express, each pinned to its room)",
            "xset maze links            (what has been learned, by area)",
            "xset maze export [file]    (save what has been learned to a text file)",
            "xset maze import [file]    (add connections from such a file)",
            "xset maze forget           (drop what was learned in this area)",
        },
        summary  = "Learns mazes as you walk them, and guides you through.",
        sections = {
            {
                heading = "Learning",
                text    = "A maze room always leads to the same rooms; only which direction goes where changes when the area repops.  When you move one step out of a maze room, S&D saves that connection for good, and remembers its direction until the area repops.  It learns nothing from a move it cannot be sure of: several moves typed at once, fleeing, recalling, speedwalking and the like.  Connections are one-way until walked the other way.",
            },
            {
                heading = "Guidance",
                text    = "When S&D is about to walk somewhere the mapper has no path to, and what it has learned shows a way through a maze, it runs you to the maze and then tells you the next room at each step: 'go e' when the direction is known since the last repop, otherwise the directions not yet ruled out.  A custom exit in your mapper that continues the way comes first, and S&D sends that one for you (once per room, only while you are standing and out of combat).  A wrong turn is not a problem: it works out the way again from where you are.  Once you are out the other side it carries on to the target.",
            },
            {
                heading = "Sharing",
                text    = "'xset maze export' writes everything learned to SnD_maze_links.txt in MUSHclient's folder, one connection per line.  Someone else puts that file in their own MUSHclient folder and runs 'xset maze import' to add it to theirs; connections they already have are not duplicated.  Give a plain file name after either command to use another file ('xset maze export hell' writes hell.txt).",
            },
            {
                heading = "mstep",
                text    = "Moves you exactly one room each time you use it: the known direction, or one not yet tried.  S&D does not walk a maze by itself unless you turn on automatic mstep (below), apart from sending a custom exit during guidance.  Click [mstep] under the guidance, or give mstep a macro key in MUSHclient.  With no guidance running, mstep explores the maze you are in, trying exits not yet tried.  S&D keeps how many exits each maze room has; when a room leads to that many different rooms, all its exits are linked, and mstep walks on through it to the nearest room that still has exits to learn.  If a move along a known direction lands in a different room than it did before, S&D takes it that the area repopped: it forgets every direction (the connections between rooms stay) and says so.  Each move says which two rooms it linked and how many of the room's exits are linked so far.  When every room it can reach is fully linked, S&D says so as soon as the move that links the last exit arrives (once per repop), and mstep then stays put until the area repops.",
            },
            {
                heading = "Automatic mstep",
                text    = "Off by default.  The first time you turn it on, 'xset mstep auto' shows a notice and asks you to type 'xset mstep auto agree'; after that it turns on and off freely, and 'xset mstep auto off' turns it off.  With it on, typing 'mstep' once makes S&D keep stepping, one room at a time, until you are through the maze or have learned all of it.  'mstop' ends a run, and it also stops when you are in combat or not standing, after a move that never lands, or after 300 moves.  It is meant to take the tedium out of play you are taking part in, not for unattended or bot play.  You are responsible for how you use it and for keeping to Aardwolf's rules on automation; the author accepts no responsibility for misuse.",
            },
            {
                heading = "mstep exit and mstep explore",
                text    = "Two ways to use automatic mstep when you have no target room to run to, such as while you are exping or exploring.  They need automatic mstep turned on ('xset mstep auto'), and start only from inside a maze.  'mstep exit' walks the maze until it reaches a room that is not part of it and does not just lead back to the start of the maze (the rooms you mark with 'xset maze'), or a custom exit that leads out of it, and stops there.  If a step takes it out to a room that only leads back to the start, it goes back in and carries on.  'mstep explore' learns every connection in the maze: whenever a step leaves the maze early, it goes back in by the exit the room shows to the maze room, until every room has been linked.  It then says that all the rooms have been explored and carries on as 'mstep exit'.  'mstop' ends either one, and they stop for combat, when you are not standing, after a move that never lands, or after 300 moves.  When S&D is walking you to a target room, plain 'mstep' follows that walk instead.  Recall, 'home' and the mapper's own walks fail from a room the mapper cannot leave: a norecall room stops recall and 'home', a noportal room stops portals, and a prison is both.  With automatic mstep on, in a maze the mapper knows as norecall (or the Partroxis and Prosper mazes), typing 'recall' or 'home' is held: S&D walks you out as 'mstep exit' does, then sends it.  S&D also reads the mapper's own search output.  When a 'mapper goto' finds no path ('There was 1 match which I could not find a path to'), S&D steps in: a room behind a maze is taken over as a walk of its own ('xset maze guide' must be on), and from inside a maze that cannot be left the command is held, the maze walked out of, and the command sent again.  Nothing you type is read or changed, and the mapper is left alone.  'mstop' drops a held command.  In Partroxis nothing is walked: it says to hunt a mob instead, and the command is not sent.",
            },
            {
                heading = "Mazes with named rooms (Partroxis and Prosper's Island)",
                text    = "The Partroxis New World and the Superhero area on Prosper's Island are real mazes: many rooms, several exits each, some leading back.  Unlike most mazes their rooms have different names, so a way through can be found by name: to reach room A, find the exit whose room is named B, and so on.  S&D knows how the rooms link in both (Partroxis has 40 rooms after the start; the gates, 'enter gate', are taken for you), so a walk to a room or mob there needs nothing learned first.  It runs you to the maze and tells you the next room at each step.  At each room it asks the game for the exit list ('exits', sent and read quietly) and tries first the exit whose room name is the next room's.  An exit behind a closed door shows no name, so it is tried after the exits that match and before those known to lead elsewhere.  A few names appear more than once ('Behind the Stage' has two rooms): if the exit tried was the wrong one, the next with that name is tried, and what is learned is kept.  Which direction an exit lies in changes at a repop, so directions are never taken for granted.  S&D reads the exits the same way in any other maze whose rooms have different names, when the way is not already known.  In Partroxis the only way out of the maze is to hunt a mob that lives in the area (a cherub or grax, for example): that puts you out, in the room before the maze.  If the room you want is behind you, the way back is the same, 'hunt cheryb'.  'xset maze express' (stand in Partroxis) marks every mob of the maze as an express mob, pinned to its room, so a campaign sends you straight to it; 'xset maze express off' clears them.  In Prosper's Island the Imaginarium (2010) is both the landing and the way out, since the whole area is no-portal: from it the way in is always east, to the start of the maze, but the exit from there back to it moves at every repop and is found by its name.  'mstep exit' there walks to the Imaginarium, learning any link the map lacks on the way; the exit to it is found by its name, so it works after a repop too.  In Partroxis it learns the links as usual and then says that no way out is found by walking, and what to hunt.  'mstep explore' ends the same way once every room is linked.  Automatic mstep follows the same way when a walk to a target is on.",
            },
            {
                heading = "A word on automation",
                text    = "Automatic mstep is a convenience for play you are taking part in, and it is off unless you turn it on.  Nothing about it is against the rules in itself; what matters is how it is used.  Using it for unattended or bot play, or changing it to do so, is on you and is yours to answer for, and the author of Search and Destroy accepts no responsibility for misuse.  If you would rather play by hand, leave it off and 'mstep' moves one room at a time.",
            },
        },
        see_also = { "xset maze", "xset rlink", "snd settings" },
    },

    {
        key      = "mobarea",
        aliases  = { "xset mobarea", "xset mobarea strike", "xset mobarea restore", "xset mobarea list", "xset mobarea use" },
        category = "Campaign & Quest",
        syntax   = {
            "xset mobarea strike <row> [<n>]      (never this area for that mob; n = its number in the list)",
            "xset mobarea strike <area> <mob>     (the same, by name)",
            "xset mobarea restore <area>|all <mob>",
            "xset mobarea list [<mob>]            (what has been struck off)",
            "xset mobarea use <row> <n>            (go to another area on the list)",
        },
        summary  = "Which area a campaign or global quest mob is in, when several fit.",
        sections = {
            {
                heading = "How the area is chosen",
                text    = "A target gives a room or an area name, and several areas may have it.  S&D takes every area that fits, then looks for the mob itself in them, in whatever room: areas where you have seen it, killed it or given it a keyword are the likely ones, and with no record anywhere every area is.  The best one is the row; the others wait behind a [+] in front of its destination (click it to open the list), and in the printed list as 'also in' links.  Ranking: seen in a room of that name, then kills, then sightings, then a keyword, then whether your level fits.",
            },
            {
                heading = "Striking an area off",
                text    = "Right-click a row (or an area under it) and choose 'Not this area (never)', or use 'xset mobarea strike'.  That area is never offered for that mob again, even if you meet the mob there; 'xset mobarea restore' undoes it.  Strike every area and the mob shows as unknown.",
            },
            {
                heading = "Choosing another area",
                text    = "Click an area in the open list, or use 'xset mobarea use <row> <n>': it becomes the row, and S&D goes there.",
            },
        },
        see_also = { "xcp", "xset mob" },
    },

    {
        key      = "xset maze",
        aliases  = { "maze", "xset maze list", "maze list", "xset maze del", "maze del" },
        category = "Area Management",
        syntax   = {
            "xset maze            (toggle current room as a maze entrance)",
            "xset maze list       (list all saved maze entrances)",
            "xset maze del <id>   (remove maze entrance by room ID)",
        },
        summary  = "Mark where a maze starts, so xcp and go run you there.",
        sections = {
            {
                text = "Toggles the current room as the start of a maze.  Stand where you want to begin navigating and type it once.  That room is sorted to the top of search results of the same name.",
            },
            {
                heading = "xcp, go and nx run you to it",
                text    = "When a target is in that maze, one command takes you to the marked start and you navigate from there.  A target counts as in the maze when its room has the same name as the marked start, or the mapper has no path to it (in an area with a marked start).  If S&D has learned a way through (see 'mstep'), it guides you instead.  It does not redirect you once you are at the start or inside the maze.  A configured 'xset rlink' still takes precedence.",
            },
            {
                heading = "xset maze list",
                text    = "Prints all saved maze entrances with their room ID, zone key, and area name.",
            },
            {
                heading = "xset maze del <roomID>",
                text    = "Removes the maze entrance record for the given room ID from the database.",
            },
        },
        see_also = { "xset mark", "xset area", "xset rlink" },
        new_in   = "v6",
    },

    {
        key      = "xset area",
        category = "Area Management",
        syntax   = {
            "xset area list                           (list user-added/imported areas)",
            "xset area list unset                     (list areas missing a start room)",
            "xset area del <key>                      (remove a custom area entry)",
            "xset area edit <key> start <roomid>      (set start room)",
            "xset area edit <key> min <level>         (set minimum level)",
            "xset area edit <key> include <level|min-max>  (also search this area at these levels)",
            "xset area edit <key> include clear       (remove your extra levels)",
            "xset area edit <key> lock <level>        (set lock level)",
            "xset area edit <key> difficulty <0-5>    (set area difficulty rating, 0 clears)",
            "xset area edit <key> noquest <on|off>    (mark area as no-quest)",
            "xset area edit <key> vidblain <on|off>   (mark area as vidblain-style)",
            "xset area edit <key> longrepop <on|off>  (gquest mobs take longer than a tick to repop)",
            "xset area edit <key> favorite <on|off>   (list its targets first while 'xset favorites on')",
            "xset area edit <key> name <text>         (rename the area)",
        },
        summary  = "View and edit area records you have added or customized.",
        sections = {
            {
                text = "Manages area entries that you have created or imported (source = 'scrape' or 'stub').  Areas seeded from the official areas.json are read-only and cannot be deleted or renamed here. Their difficulty rating is yours to set.",
            },
            {
                heading = "xset area list",
                text    = "Shows all non-JSON area entries with their key, name, level range, lock level, and current start room.",
            },
            {
                heading = "xset area list unset",
                text    = "Lists areas of any source that have no start room set (start room = -1 or unset), excluding clan areas (210-210) and non-player areas (0-0) which do not have accessible entry points.  Scrape-added areas appear in blue; stub entries (auto-created from mob data) appear in orange.  Use 'xset mark' after visiting an area to set its start room.",
            },
            {
                heading = "xset area del <key>",
                text    = "Permanently removes the area entry with that key.  Refuses to delete a JSON-seeded area, or one that still has mob, keyword, tag or maze data.",
            },
            {
                heading = "xset area edit <key> ...",
                text    = "Edits one field of a custom area record.  'start' sets the preferred start room by room ID.  'min' sets the lowest level of the range used for area matching.  'include' adds a level or range (e.g. 'include 200-201') at which the area's rooms are also searched, without widening the levels in between; it works on any area, base areas too.  Prosper's Island already includes 200-201.  'difficulty' sets a 1–5 rating used to prioritize this area during CP route planning — lower numbers are visited first.  'noquest on' marks the area as ineligible for campaign/GQ targets.  'vidblain on' marks it as a Vidblain-style area.",
            },
        },
        see_also = { "xset mark", "xset index", "xset maze", "xset favorites" },
        new_in   = "v6",
    },

    {
        key      = "xset mob",
        aliases  = {
            "mob",
            "mob noaction",   "xset mob noaction",
            "mob nowhere",    "xset mob nowhere",
            "mob nohunt",     "xset mob nohunt",
            "mob noscan",     "xset mob noscan",
            "mob unique",     "xset mob unique",
            "mob express",    "xset mob express",
            "mob levelroom",  "xset mob levelroom",
            "mob unexpress",  "xset mob unexpress",
            "mob gq",         "xset mob gq",        "xset mob ungq",
            "mob cp",         "xset mob cp",        "xset mob uncp",
            "mob tags",       "xset mob tags",
            "mob clearflags", "xset mob clearflags",
            "mob difficulty", "xset mob difficulty",
            "mob levelok",    "xset mob levelok",
        },
        category = "Area Management",
        syntax   = {
            "xset mob noaction <mob>           (toggle: set nowhere + nohunt + noscan all at once)",
            "xset mob nowhere <mob>            (toggle: mob can't be found via 'where')",
            "xset mob nohunt <mob>             (toggle: mob can't be hunted)",
            "xset mob noscan <mob>             (toggle: mob not visible in scan output)",
            "xset mob unique <mob>             (toggle: mark a mob with no similarly named one)",
            "xset mob express                         (toggle express for current target in this room)",
            "xset mob express <mob>                   (toggle express for named mob in current zone)",
            "xset mob express <mob> here              (same as above — explicit current room)",
            "xset mob express <mob> <roomid>          (toggle express for named mob in specific room)",
            "xset mob unexpress <mob>          (force express off and clear its room, without touching other flags)",
            "xset mob gq [<mob> [here|roomid]]        (toggle: this mob's room on global quests only)",
            "xset mob cp [<mob> [here|roomid]]        (toggle: this mob's room on campaigns only)",
            "xset mob ungq <mob>    |    xset mob uncp <mob>   (force the mark off)",
            "xset mob levelroom <mob> <min>-<max> [here|roomid]   (a room for this mob at those campaign levels)",
            "xset mob levelroom <mob> clear    |    xset mob levelroom list",
            "xset mob difficulty                      (show current target's rating)",
            "xset mob difficulty <0-5>                (rate current target; 0 clears)",
            "xset mob difficulty <0-5> <mob>          (rate a named mob in current zone)",
            "xset mob levelok <mob>            (toggle: mob is valid here despite zone level range)",
            "xset mob tags [zone]              (list all mob flags in current/named zone)",
            "xset mob clearflags <mob>         (remove all flags for a mob)",
        },
        summary  = "Tag mobs with behavior flags: hide them, skip hunt, or pin their room.",
        sections = {
            {
                heading = "noaction",
                text    = "Convenience toggle that sets the nowhere, nohunt, and noscan flags all at once.  Useful for mobs that share a name across many room IDs and cannot be located by any of the three methods — for example, a mob with six different key IDs all spawning in rooms named 'Battlefields of Faith'.  If all three flags are already on, the command turns them all off.  To toggle the flags individually, use the separate nowhere, nohunt, and noscan subcommands.",
            },
            {
                heading = "nowhere",
                text    = "Marks this mob as 'nowhere' in the current zone.  Mobs tagged nowhere do not appear in 'where <mob>' output — the server returns no results for them.  The mob is still a valid target and stays in the target list; S&D simply skips the where step and routes to the area normally.  Use this to prevent endless where cycling for mobs that must be found by scan or con on arrival.",
            },
            {
                heading = "nohunt",
                text    = "Marks this mob as 'nohunt' in the current zone.  Mobs tagged nohunt cannot be hunted by any means — the hunt command returns no results for them.  S&D skips hunt entirely and falls back to where instead.",
            },
            {
                heading = "difficulty",
                text    = "Your assessment of how hard a mob is to GET TO, on the same 1-5 scale as an area's difficulty -- awkward to reach, buried behind a maze, needs a key, wanders, whatever makes it a chore. It is not a measure of how dangerous the mob is in a fight. Defaults to whatever you are currently targeting.\n\nRun it bare to see the current target's rating, give a number to set one, and give 0 to clear it so the mob goes back to inheriting its area's rating. Ratings are per mob per zone, so the same mob name in two areas is rated separately -- one may be trivial to reach and the other a long detour.\n\nA rating affects routing in two ways. An area is rated by the average of its targets, and only ever upward: an unrated mob counts as its area's own rating, so an area with nothing rated averages exactly to itself and does not move, while rating mobs pulls the average toward their numbers. An area rated 3 with four targets, one of them rated 5, averages (5+3+3+3)/4 = 3.5 and sorts between plain-3 and plain-4 areas; rate three of those four and it becomes 4.5. Averaging below the area's own rating never demotes it. Difficulty outranks hop distance entirely. Within an area the easiest-to-reach mobs are listed first, so you pick up the quick ones on the way in and leave the awkward one for last. Express mobs are still listed before non-express ones regardless of rating, because that ordering is about having a known kill room to navigate to rather than about how awkward the mob is to reach.\n\nThe Diff column in the CP/GQ window shows the mob's own rating where it has one and its area's otherwise. Note that 'xset mob clearflags' removes the rating along with the flags, and that a rating only affects a route while that mob is actually one of your targets.",
            },
            {
                heading = "unique <mob>",
                text    = "Marks a mob that no other is named like, as a cue to go for it first.  It does not change the route.  The window and the printed list show UQ beside it; NS, NW and NH show noscan, nowhere and nohunt the same way.  Hover a window row to read what its marks mean.  Also on the row's right-click menu.",
            },
            {
                heading = "noscan",
                text    = "Marks this mob as 'noscan' in the current zone.  Mobs tagged noscan do not appear in scan output at all — the server simply does not report them.  S&D skips the scan for them and says so; use 'con' yourself, or set 'xset nx con'.",
            },
            {
                heading = "express",
                text    = "Forces this mob to always use express navigation in the current zone, regardless of kill count or the global express threshold.  Use this when you already know exactly where a mob spawns but haven't killed it enough times for the automatic express threshold to kick in.\n\nWith no arguments, uses your currently targeted mob and sets the express room to the room you are in.  With a mob name only (or with 'here' appended), sets the express room to your current location.  With a mob name and a room ID, sets the express room to that specific room — useful for scripting or setting rooms you are not currently in.  Running it again on an already-express mob toggles it off, as long as you are in the same zone it was set in; 'unexpress' below is the reliable way to clear it from anywhere.\n\n'xcp' on an express mob only walks you to its known room and loads it as your target — it never auto-hunts or auto-'where's on arrival, since the room is already known.  If the mob is not there, run 'ht' or 'qw' yourself, or use 'nx' to cycle the other rooms sharing that name, which does fire your 'xcp mode' action automatically.",
            },
            {
                heading = "gq and cp",
                text    = "For different mobs with similar names, when you know which room holds the one a global quest (or campaign) asks for.  'xset mob gq' works like express, but only counts on a global quest: xcp goes straight to the marked room, and it shows in the list as express.  'xset mob cp' is the same for campaigns.  The arguments are those of express; running it again turns the mark off, and 'ungq' or 'uncp' always turns it off.  A mark wins over an express room and a level room.  One room per mob per area for each of the two.  Marks are not part of 'xset export'.",
            },
            {
                heading = "unexpress <mob>",
                text    = "Forces the express flag off for the named mob in the current zone and clears its pinned room, without touching any of its other flags or its difficulty rating.  Unlike running 'xset mob express' again, this always turns it off — it is not a toggle, so it cannot accidentally turn express back on.",
            },
            {
                heading = "tags [zone]",
                text    = "Lists every mob in the current area (or a named zone) that has at least one active flag: nowhere, nohunt, noscan, express, or a priority room assignment.",
            },
            {
                heading = "levelroom <mob> <min>-<max> [here|roomid]",
                text    = "For two different mobs that share a name in one area -- a level 18 roc in one part of Autumn and a superhero roc in another.  The level that tells them apart is the one your campaign or global quest was taken at (the 'level' of 'cp info').  'xset mob levelroom roc 1-100' while standing in the roc's room sends every campaign taken at levels 1 to 100 there; 'xset mob levelroom roc 201+' from the other room covers superheroes.  Give a room ID instead of standing there, if you like.  A matching level room is used as an express room would be: xcp goes straight to it, and it shows in the list as express.  When ranges overlap, the narrowest one wins; at a level no range covers, the usual room for the mob is used.  'xset mob levelroom <mob> clear' removes them for that mob in this area, and 'xset mob levelroom list' shows them.  Per mob per area, so stand in the area to set or list them.",
            },
            {
                heading = "levelok <mob>",
                text    = "Toggles the 'levelok' flag, which marks a mob as a legitimate resident of a zone that sits outside the zone's normal level range. Room-name campaign targets are normally matched only against mobs whose level fits the area, so a genuine out-of-range resident is skipped; a mob flagged levelok is looked for here regardless. Use it for the odd mob that really does live in an area despite its level -- a low-level shopkeeper in a high-level zone, or a boss well above everything around it -- when S&D keeps failing to find a target it should be finding. The flag is per mob per zone and clears with 'xset mob clearflags'.",
            },
            {
                heading = "clearflags <mob>",
                text    = "Removes all nowhere, nohunt, noscan, express, and priority-room data for the named mob in the current zone.",
            },
        },
        see_also = { "kw|keyword", "xset area", "express" },
        new_in   = "v6",
    },

    {
        key      = "vidblain",
        category = "Area Management",
        syntax   = {
            "xset vidblain               (toggle Vidblain routing fix)",
            "xset vidblain level <#>     (set lowest portal level to Vidblain area)",
        },
        summary  = "Fix navigation to areas inside Vidblain.",
        sections = {
            {
                heading = "xset vidblain",
                text    = "Toggles a workaround for Vidblain's random-drop entry rooms.  When enabled, S&D uses an alternate routing strategy to reach areas within Vidblain reliably.",
            },
            {
                heading = "xset vidblain level <#>",
                text    = "Sets the level of the lowest-level portal you own to a Vidblain area.  For example, if you have a level 1 portal to Sendhia, type 'xset vidblain level 1'.  S&D uses this to decide when it can portal directly versus needing the alternate routing.",
            },
        },
        see_also = { "xrt|xrun", "xset mark" },
    },

    {
        key      = "index areas",
        aliases  = { "xset index", "xset index areas" },
        category = "Area Management",
        syntax   = {
            "xset index areas          (index all areas, range 0–300)",
            "xset index <zone>         (index one area by keyword)",
            "xset index areas resetlevels  (put level ranges back to the game's)",
        },
        summary  = "Import area data from the MUD into the S&D database.",
        sections = {
            {
                text = "Sends 'areas keywords 0 300' (or 'areas keywords <zone>' for a single area) to the MUD and inserts any areas not yet in the S&D database.  Newly added areas get a start room of -1; use 'xset mark' once you visit the area to set the correct start room.  An area already in the database is left alone unless its level range is missing (a placeholder, or 1-201), in which case the game's range is filled in.",
            },
            {
                heading = "Fixing a wrong level range",
                text    = "Mob or keyword data brought in from an earlier version can reference an area before it has ever been indexed. When that happens a placeholder row is created just to hold the area's key and name, with no real level range -- which defaults to 1-201, wide enough to never filter anything out. Room-name matches then can't tell your area apart from every other one sharing that room name. Running this command fills the real range in for any such placeholder; areas that already have real data (from areas.json or a previous run) are left as they are.",
            },
            {
                heading = "xset index areas resetlevels",
                text    = "Asks the game for every area and replaces the stored level ranges with its answer, base areas included, undoing 'xset area edit <key> min'. It also removes your 'xset level' overrides and 'include' levels, and lists what it removed. Start rooms, difficulty and other area settings are kept, as are the built-in extras (Prosper's Island 200-201, Outer Space up to 201). Areas the game does not list are left alone.",
            },
            {
                heading = "Auto-detection",
                text    = "S&D also auto-indexes unknown zones as you move through the world — no manual command needed.  Use 'xset index areas' for a bulk import when you first install, or after a game update adds new areas, or to fix placeholder ranges left behind by a version upgrade.",
            },
        },
        see_also = { "xset mark", "xset area", "ms" },
    },

    {
        key      = "roomnote",
        aliases  = { "rn", "rn a", "roomnote a" },
        category = "Area Management",
        syntax   = {
            "roomnote           (notes for the current room)",
            "roomnote area      (notes for the current area)",
            "roomnote area <key> (notes for a specific area)",
            "roomnote <roomID>   (notes for that room; 'rn' works for 'roomnote')",
        },
        summary  = "Display mapper room notes for the current room or an area.",
        sections = {
            {
                text = "Displays any room notes stored in the mapper database.  With 'area', shows notes for all rooms in the current area.  With 'area <key>', shows notes for the named area.",
            },
        },
        see_also = { "xset table notes", "xm|xmall|rlh" },
    },

    -- ── SYSTEM ───────────────────────────────────────────────────────────────

    {
        key      = "snd update",
        category = "System",
        aliases  = { "snd force update" },
        syntax   = {
            "snd update              (update to the latest release)",
            "snd force update        (re-download every module regardless)",
        },
        summary  = "Update Search & Destroy to the latest version.",
        sections = {
            {
                heading = "Your own code changes",
                text    = "Changes you made to a module or to the plugin file are kept.  The updater saves your copy as <file>.backup, then merges your changes into the new version.  A function it cannot merge is taken from the update, your whole version of it is saved in <file>.user.lua, and it tells you which one.  An older backup is renamed with the date, not overwritten.",
            },
            {
                text = "Looks up the latest published GitHub release. If its version is greater than yours, everything is downloaded from that release: the modules that actually changed first, then the plugin file. If it is not greater, nothing happens. Work the author has pushed but not released never reaches you.\n\nWhen only modules changed, type 'snd reload' afterwards to apply them. When the plugin file is replaced it reloads on its own. Your database and settings are never touched by an update.",
            },
            {
                heading = "snd force update",
                text    = "Re-downloads every module of the latest release whether or not it already matches -- for when an update looks wrong, or a file has been damaged. Your own code changes are merged here too, as with 'snd update'. For a clean copy of one file, delete it and run this.",
            },
        },
        see_also = { "snd repair", "snd revert", "snd reload", "snd version", "snd changelog", "snd check_update" },
    },

    {
        key      = "snd repair",
        category = "System",
        syntax   = {
            "snd repair              (says what it will do)",
            "snd repair confirm      (reinstall every plugin file clean)",
        },
        summary  = "Reinstall every plugin file when this install is broken.",
        sections = {
            {
                text = "For a damaged or mixed-up install: errors about missing functions, 'not found or had a previous error', or a module that will not load.  Every module and the plugin file are downloaded again from the latest release (or your version's, if GitHub cannot name the latest) and checked before anything is written; if a download or a write fails, nothing is changed.  Then S&D reloads.  Your settings and database are not touched.",
            },
            {
                heading = "Your own code changes",
                text    = "They are NOT carried into the new files.  Every file that is replaced, and any old <file>.user.lua report, is first saved in a folder named snd_repair_<date>-<time> beside the plugin.",
            },
        },
        see_also = { "snd doctor", "snd update", "snd revert" },
    },

    {
        key      = "snd revert",
        category = "System",
        aliases  = { "snd restore" },
        syntax   = {
            "snd revert              (go back to the version before your last update)",
            "snd restore             (put the saved copy back, whatever state S&D is in)",
        },
        summary  = "Go back to the version you had before the last update.",
        sections = {
            {
                heading = "What is kept",
                text    = "Each update saves just the files it is about to replace: modules as <file>.bak in snd_modules, and the plugin file as Search_and_Destroy.xml.bak. Files it leaves alone are the same in both versions, so there is nothing to save. A file you edited yourself is saved like any other. One earlier version is kept, and it is replaced only by an update that moves you to a different version, so 'snd force update' on the version you run does not touch it.",
            },
            {
                heading = "snd revert",
                text    = "For when the new version runs but is not better. It puts the saved files back and reloads. 'snd update' brings the newer release back whenever you want it.",
            },
            {
                heading = "snd restore",
                text    = "For when the new version is broken. It puts the saved files back and reloads, and it works even when a module will not load, because the command lives in the plugin file, not in a module. Unlike 'snd revert' it does not stop when the saved copy is the version you already run, so it also repairs a file that has been damaged.",
            },
        },
        see_also = { "snd update", "snd reload", "snd version" },
    },

    {
        key      = "xset ascii",
        aliases  = { "ascii" },
        category = "System",
        syntax   = {
            "xset ascii            (show the current setting)",
            "xset ascii on|off     (turn it on or off)",
        },
        summary  = "Plain ASCII instead of rules, long dashes and arrows.",
        sections = {
            {
                text    = "Help, the changelog and some messages draw lines and dashes with characters that not every font has. If yours shows boxes or question marks in their place, turn this on and S&D prints plain ASCII instead: - and = for rules, - for dashes, -> for arrows. It is off by default.",
            },
        },
        see_also = { "xset autoreload", "snd changelog" },
    },

    {
        key      = "xset autoreload",
        aliases  = { "autoreload" },
        category = "System",
        syntax   = {
            "xset autoreload            (show the current setting)",
            "xset autoreload on|off     (turn it on or off)",
        },
        summary  = "Reload automatically after an update, when it is safe to.",
        sections = {
            {
                text    = "After 'snd update' fetches new modules they do not take effect until the plugin reloads. With this on -- the default -- it reloads for you, but only when nothing is in progress: no campaign or quest target loaded, no route running, and you are not in combat. Otherwise it says so and leaves the moment to you.",
            },
            {
                text    = "A reload empties the in-memory campaign state: the target list, the current target and the route. Nothing is lost -- settings, marks, keywords and history live in the database -- but you would need 'cp info' again to rebuild the list, which is why it waits. Turn it off to always be told rather than reloaded.",
            },
        },
        see_also = { "snd reload", "snd update", "snd version" },
    },

    {
        key      = "snd reload",
        category = "System",
        syntax   = { "snd reload" },
        summary  = "Reload the Search & Destroy plugin.",
        sections = {
            {
                text = "Reloads S&D without requiring you to open the plugin manager.  Try this first if something stops working.  If a reload does not fix the problem, open the plugin manager (Ctrl+Shift+P) and manually reinstall.",
            },
        },
        see_also = { "snd update" },
    },

    {
        key      = "snd check_update",
        category = "System",
        syntax   = { "snd check_update" },
        summary  = "Toggle automatic update checks at login.",
        sections = {
            {
                text = "Turns automatic version checking on or off.  When enabled, S&D silently checks for a newer version once per hour and notifies you if one is available.",
            },
        },
        see_also = { "snd update" },
    },

    {
        key      = "snd version",
        aliases  = { "version" },
        category = "System",
        syntax   = { "snd version" },
        summary  = "Show which version is installed, and where it loaded from.",
        sections = {
            {
                text    = "Reports the installed version, the plugin file it is running from, and how many modules loaded and out of which folder. That last part is usually the answer when an update appears not to have taken effect -- modules loaded from a developer folder are deliberately never replaced by 'snd update'.",
            },
            {
                text    = "If any module failed to load it is named here, and if the changelog was last shown for an older version it says so. Worth pasting in full when reporting a problem.",
            },
        },
        see_also = { "snd update", "snd changelog", "snd reload" },
    },

    {
        key      = "snd changelog",
        aliases  = { "changelog", "snd changelog all", "snd changelog since", "snd changelog auto" },
        category = "System",
        syntax   = {
            "snd changelog                  (what changed since your version)",
            "snd changelog all              (the complete history)",
            "snd changelog since <version>  (everything newer than <version>)",
            "snd changelog auto [on|off]    (show it automatically on update?)",
        },
        summary  = "See what changed, since your version or in full.",
        sections = {
            {
                text = "Run bare, this shows only the releases newer than the version you were last running -- not the whole file. If you are already on the newest release it says so rather than printing nothing, since silence is hard to tell apart from a broken command.",
            },
            {
                text = "The same summary appears by itself the first time you load S&D after an update, so you generally do not have to ask. If the download fails, nothing is recorded as seen and the notice comes back on the next load rather than being lost.",
            },
            {
                heading = "snd changelog all",
                text    = "Every release, newest first. This is what plain 'snd changelog' used to do.",
            },
            {
                heading = "snd changelog since <version>",
                text    = "Everything newer than the version you name, e.g. 'snd changelog since 6.0'. Useful when helping someone else work out what changed between their install and yours. The version must be a dotted number.",
            },
            {
                heading = "snd changelog auto [on|off]",
                text    = "Whether the automatic notice on update happens at all. On by default. Turning it off does not lose anything -- 'snd changelog' still shows everything since the version you actually last saw, whenever you ask for it, even after several updates went by unannounced.",
            },
        },
        see_also = { "snd update", "snd reload", "snd check_update" },
    },

    {
        key      = "snd migrate",
        aliases  = { "mergePwar",
            "mergePwar confirm",
            "snd migrate confirm",
        },
        category = "System",
        syntax   = { "snd migrate" },
        summary  = "Import mob sighting data from Pwar's Search & Destroy.",
        sections = {
            {
                text = "Replaces your mob sightings and shared keywords with those from the original Pwar S&D database, and imports its area start rooms. Your kill history is kept, and your current database is backed up first (SnDdb.db.pre-migrate.bak; a later run saves a dated copy instead, and only the newest five dated copies are kept). If anything cannot be read, nothing is changed.  The source file must be named 'WinkleGold_Database.db' and located in your MUSHclient plugins folder.  Run this once after switching from Pwar's version.",
            },
        },
        see_also = { "ms" },
    },

    {
        key      = "summary",
        category = "System",
        syntax   = { "xhelp summary" },
        summary  = "Quick-reference list of every S&D command.",
        sections = {}, -- rendered dynamically below
    },

    {
        key      = "snd history",
        aliases  = { "history" },
        category = "System",
        syntax   = {
            "snd history                 (last 20 rows, all types)",
            "snd history campaign",
            "snd history quest",
            "snd history gquest",
            "snd history [type] win      (open the statistics window instead)",
        },
        summary  = "Show the last 20 campaign, quest, or gquest history rows.",
        sections = {
            {
                text = "Displays a table of your most recent activity — start time, duration, status, and rewards for each campaign, quest, or global quest.  Optionally filter to one activity type; 'cp', 'q' and 'gq' work as short forms.",
            },
        },
        see_also = { "snd stats", "snd summary" },
    },

    {
        key      = "snd stats",
        aliases  = { "stats" },
        category = "System",
        syntax   = {
            "snd stats quest|campaign|gquest [<period> [<N>|last]]",
            "snd stats overtime [<period> [<N>|last]]",
            "snd stats areas",
            "snd stats [type] win        (open the statistics window instead)",
        },
        summary  = "Display per-level stats with optional time range, a daily summary, or area kill counts.",
        sections = {
            {
                heading = "snd stats quest | campaign | gquest",
                text    = "Shows per-level aggregate statistics (min/avg/max duration, count, total QP) for completed activities. Add a time period to narrow the window:\n" ..
                          "  snd stats quest             — all time\n" ..
                          "  snd stats quest day         — today\n" ..
                          "  snd stats quest day 45      — last 45 days\n" ..
                          "  snd stats quest day last    — yesterday\n" ..
                          "  snd stats quest week        — this week (Sun–now)\n" ..
                          "  snd stats quest week last   — previous full week\n" ..
                          "  snd stats quest month       — this calendar month\n" ..
                          "  snd stats quest month 3     — last 3 months\n" ..
                          "  snd stats quest month last  — previous calendar month\n" ..
                          "  snd stats quest year        — this calendar year\n" ..
                          "  snd stats quest year last   — previous calendar year",
            },
            {
                heading = "snd stats overtime",
                text    = "Shows a daily breakdown across all characters, the last 14 days by default: quests, campaigns, global quests won, and total rewards earned each day.  The periods above work too, e.g. 'snd stats overtime month last'.",
            },
            {
                heading = "snd stats areas",
                text    = "Shows the 30 areas where you have the most accumulated kills, with total kill count and the number of distinct mob types seen.  Useful for knowing which areas to prioritize learning.",
            },
        },
        see_also = { "snd history", "snd summary" },
    },

    {
        key      = "snd summary",
        category = "System",
        syntax   = { "snd summary" },
        summary  = "Show a summary of QP, TP, and activity counts for this session.",
        new_in   = "v6",
        sections = {
            {
                text = "Prints a compact summary of everything completed since S&D was loaded: number of campaigns, quests, and global quests; total QP, TP, trains, practices, and gold earned.  Useful for a quick end-of-session overview.",
            },
        },
        see_also = { "snd history", "snd stats" },
    },

    {
        key      = "pathing",
        aliases  = { "xset pathing", "xset pathing express" },
        category = "System",
        syntax   = {
            "xset pathing                          (show current status)",
            "xset pathing on|off                   (toggle route optimization)",
            "xset pathing express off|first|last   (control express mob grouping)",
        },
        summary  = "Control campaign route optimization and express mob ordering.",
        new_in   = "v6",
        sections = {
            {
                text = "When enabled (the default), S&D reorders your campaign or GQ target list after each 'cp check' or 'gq check' to minimize total travel distance.  Express mobs are routed to their specific kill room; all other mobs are routed to their area start room.  Mobs in the same area are always kept consecutive.",
            },
            {
                heading = "xset pathing express",
                text    = "Controls whether express mobs are grouped together and where in the route they appear:\n\n'off' (default) — express and non-express areas are interleaved; the entire list is ordered by area difficulty then hop count.\n\n'first' — area groups containing at least one express mob are placed before all non-express area groups.  Within each half, groups are sorted by difficulty then hop count.\n\n'last' — express area groups are placed after non-express groups.\n\nWhen an area contains both express and non-express mobs, the group is treated as an express group (for 'first'/'last' purposes) and the express mobs within the group are listed first.",
            },
        },
        see_also = { "level buffer", "xcp", "express", "xset favorites" },
    },

    {
        key      = "level buffer",
        aliases  = { "xset level buffer" },
        category = "System",
        syntax   = {
            "xset level buffer         (show current value)",
            "xset level buffer <n>     (set to n levels above area max)",
        },
        summary  = "Set how far above an area's max level a room CP target is still accepted.",
        new_in   = "v6",
        sections = {
            {
                text = "Room-type campaigns and global quests include a level check: only rooms from areas whose level range overlaps your effective level are accepted.  The level buffer adds N levels above the area's stated maximum before filtering.  Default is 25.  Increase this if legitimate CP or GQ rooms are being filtered out; decrease it if you are seeing too many out-of-range results.",
            },
        },
        see_also = { "pathing", "xcp", "xset level" },
    },

    {
        key      = "xset level",
        aliases  = { "xset level area" },
        category = "System",
        syntax   = {
            "xset level <areakey> <min> <max>   (set per-area level override)",
            "xset level <areakey> reset          (remove per-area override)",
        },
        summary  = "Override the level range for a specific area used in CP/GQ filtering.",
        new_in   = "v6",
        sections = {
            {
                text = "Stores a per-area level override that replaces the area's normal level range when S&D decides whether to accept a CP or GQ target.  Useful when an area's stated levels differ from where you actually hunt (e.g. an area listed as 1–201 but you only go there at level 201).",
            },
            {
                heading = "Level buffer interaction",
                text    = "The level buffer is still added on top of the overridden max, so if you set a max of 200 and the buffer is 25, targets up to level 225 in that area will be accepted.",
            },
        },
        see_also = { "level buffer", "pathing", "xcp" },
    },

    {
        key      = "xdb clean",
        aliases  = { "xdb" },
        category = "Area Management",
        syntax   = { "xdb clean" },
        summary  = "Strip mob flags and merge case duplicates from the mob database.",
        new_in   = "v6",
        sections = {
            {
                text = "Cleans up the mob sightings and kills database in two passes.  First, any mob names that were stored with leading status flags (such as '(Red Aura) a wizard' or '(R) a wizard') have the flags stripped.  If a clean version of the name already exists in the same room, the counts are merged.  Second, mobs with the same lowercased name in the same room but different capitalisation (e.g. 'an elephant' vs 'An Elephant') are merged into the variant with the most uppercase letters, with counts summed.",
            },
        },
        see_also = { "ms", "xset mob" },
    },

    {
        key      = "xmobdeaths",
        aliases  = { "mobdeaths", "mob deaths" },
        category = "Area Management",
        syntax   = {
            "xmobdeaths     (scan deaths for mobs in current room's area)",
        },
        summary  = "Query mob death counts for the current area and store duplicate-level data.",
        new_in   = "v6",
        sections = {
            {
                text = "Sends the MUD command 'mobdeaths here' and parses the response.  For every mob name listed, the plugin records how many entries it has and at which levels.  Names listed more than once are same-named mobs at different levels.",
            },
            {
                heading = "When to use",
                text    = "Run xmobdeaths after entering a new area or when the hunt window shows unexpected duplicate mob names.  The data persists in the session database.",
            },
        },
        see_also = { "xset mob", "mob" },
    },

    {
        key      = "xwhere",
        aliases  = { "xw", "xwh", "xw mob", "xwhere mob" },
        category = "Scanning & Hunting",
        syntax   = {
            "xw <mob>             (send 'where 1.mob' through 'where 12.mob')",
            "xw <n1> <mob>        (send 'where 1.mob' through 'where n1.mob')",
            "xw <n1> <n2> <mob>   (send 'where n1.mob' through 'where n2.mob')",
        },
        summary  = "Send a series of 'where N.mob' commands to locate all instances of a mob.",
        new_in   = "v6",
        sections = {
            {
                text = "Sequentially sends 'where N.mob' for each N in the requested range.  Useful when a mob has multiple instances across zones and a single 'where 1.mob' would only reveal the first.",
            },
            {
                heading = "Examples",
                text    = "xw gnoll        — checks where 1 through 12 gnoll\nxw 3 gnoll      — checks where 1 through 3 gnoll\nxw 2 4 gnoll    — checks where 2 through 4 gnoll",
            },
        },
        see_also = { "xmobdeaths", "xset mob", "ms" },
    },

    {
        key      = "xg",
        aliases  = { "xg refresh", "xg reload",
            "xgui",
            "xgui ref",
            "xgui refresh",
            "xgui rel",
            "xgui reload",
            "xg ref",
            "xg rel",
        },
        category = "Window & Display",
        syntax   = {
            "xg refresh    (re-run 'campaign check' / 'gquest check')",
            "xg reload     (re-fetch 'cp info' / 'gq info' from the game)",
        },
        summary  = "Re-run a campaign or gquest check/info, whichever is active.",
        new_in   = "v6",
        sections = {
            {
                text = "Both act on whichever of campaign or global quest is currently running (current_activity), so there is one command either way rather than a separate cp/gq version to remember.  'xg refresh' re-sends the check (what you would get from 'cp check' / 'gquest check').  'xg reload' re-sends the fuller info request (what you would get from 'cp info' / 'gq info'), which is the one worth reaching for when the target list itself looks stale or wrong.  The [R] button in the miniwindow's title bar is the same 'reload' action as a click, for whichever tab is showing.",
            },
        },
        see_also = { "win", "xset rlink" },
    },

    {
        key      = "xset autonav",
        aliases  = { "autonav" },
        category = "Navigation",
        syntax   = {
            "xset autonav              (show the current setting)",
            "xset autonav on|off       (turn it on or off)",
        },
        summary  = "Walk there automatically when a search finds exactly one room.",
        sections = {
            {
                text    = "When a campaign lookup or a quick-where narrows down to exactly one room -- no ambiguity about where the mob is -- autonav starts walking you there without waiting for an 'xrt'. If the search returns several candidate rooms it does nothing, because there is no single obvious destination to pick.",
            },
            {
                text    = "It is off by default. Leave it off if you like reading the candidate list before committing to a route, or if you are somewhere that walking off unprompted is expensive. The setting persists across reloads.",
            },
        },
        see_also = { "xrt|xrun", "qw", "xcp", "xset speed" },
    },

    {
        key      = "snd settings",
        aliases  = { "settings", "snd setting" },
        category = "System",
        syntax   = {
            "snd settings     (open or close the settings window)",
        },
        summary  = "Open the point-and-click settings window.",
        sections = {
            {
                text    = "Opens a window listing S&D's settings with their current values, so you can see and change them without remembering the 'xset' command for each one. Running it again closes the window; it is a toggle, not two separate commands.",
            },
            {
                text    = "Everything in the window is also reachable from the command line, and changes made either way are the same setting -- the window is a convenience, not a separate configuration. Its position and size are remembered between sessions.",
            },
            {
                heading = "Categories",
                text    = "The settings are grouped under category names.  Click a category name to fold it shut or open it again; a folded category shows as [+] and an open one as [-].  Right-click a category name for 'Fold all categories shut' and 'Open all categories'.  Which are folded is remembered between sessions.",
            },
            {
                heading = "Help links",
                text    = "Every on/off and cycling setting has a 'help' link at the right of its row.  Clicking it shows the help topic for that setting and changes nothing.  Examples: Maze Guidance and Automatic mstep link to 'maze guide'; Smartscan to 'xset smartscan'; Route Optimization to 'pathing'.",
            },
        },
        see_also = { "win", "xset level", "xset speed", "maze guide" },
    },

    {
        key      = "xset debug",
        aliases  = { "debug", "snd debug" },
        category = "System",
        syntax   = {
            "xset debug            (show whether logging is on, and the log path)",
            "xset debug on|off     (start or stop logging)",
            "snd debug clear       (empty the log file)",
            "snd debug dump        (write the recorded notes to the log now)",
            "snd debug settings    (list what you have changed from the defaults)",
        },
        summary  = "Log S&D's internal activity to a file for bug reports.",
        sections = {
            {
                text    = "Turns on a running log of what S&D is doing internally -- what it captured, what it decided, and where it gave up. It is meant for chasing a problem you can reproduce: turn it on, do the thing that misbehaves, turn it off, and attach the log to a bug report.",
            },
            {
                text    = "Run it bare to see whether logging is currently on and where the file lives. 'snd debug clear' empties the log, which is worth doing right before reproducing a problem so the file contains only the relevant run. Leave debug off for normal play -- the log grows steadily and is never truncated on its own.",
            },
            {
                text    = "'snd debug dump' writes out the notes S&D records continuously whether or not debug mode is on, so a run that misbehaved once can still be reported. Every dump begins with the settings you have changed from their defaults -- the usual reason two people running the same version see different behavior. 'snd debug settings' shows that list on its own. Colors and fonts are left out of both.",
            },
        },
        see_also = { "snd reload", "snd stats" },
    },

    {
        key      = "xset import",
        aliases  = { "import" },
        category = "Area Management",
        syntax   = {
            "xset import     (one-time import from a pre-v6 installation)",
            "xset import <name>   (read a file made by 'xset export'; see 'xset export')",
        },
        summary  = "Import area ranges and marks from an older S&D install.",
        sections = {
            {
                text    = "Older versions of S&D kept area level ranges, area start rooms, and marks in MUSHclient plugin variables rather than in the database. This reads those variables once and writes what it finds into the current database: area ranges, start rooms, and marks, resolving room and area names through the mapper database as it goes.",
            },
            {
                text    = "It reports how many entries it imported, updated, and skipped. If you have no prior installation the variables are simply absent and it says so and stops, which is harmless -- add marks by hand with 'xset mark' instead. There is no reason to run this more than once, and nothing to import back the other way.",
            },
        },
        see_also = { "xset mark", "xset marks", "xset area", "snd migrate", "snd import mobber" },
    },

    {
        key      = "xnear",
        category = "Scanning & Hunting",
        syntax   = {
            "xnear        (mobs to hunt near your target)",
            "xnear <n>    (auto-hunt item n of that list)",
        },
        summary  = "Find a mob to hunt close to a target that cannot be hunted.",
        sections = {
            {
                text = "Campaign mobs cannot be hunted, but another mob nearby can, and hunting it walks you toward them.  'xnear' looks in the rooms S&D has seen mobs in, in your target's area.  First it lists the other mobs seen in the target's own room, leaving out any whose keyword would also pick the target.  If there are none it lists the mobs seen closest to the target's room, nearest first, counting rooms along the map's own paths.  'xnear 2' then auto-hunts item 2 of the list; your target stays as it was.",
            },
            {
                text = "It only knows what S&D has seen, so a new area gives short lists; scanning and hunting around fills them in.  A mob seen in several rooms is listed once, at the room nearest the target, with how many rooms it has been seen in, since a hunt leads to whichever one is nearest to you.  Mobs tagged nohunt are left out.",
            },
        },
        see_also = { "ah", "ht", "ms", "xcp" },
    },

    {
        key      = "snd pwhere",
        category = "Area Management",
        syntax   = {
            "snd pwhere                 (open the Maze Rooms window for the maze you are in)",
            "snd pwhere <area>          (a listed maze by area key, such as partroxis)",
        },
        summary  = "Show a named-room maze in walking order, with the mob that lives in each room.",
        sections = {
            {
                text = "Partroxis is a maze of rooms in a fixed order with a fixed mob in each; only the direction of each exit changes when the area repops.  S&D knows every room and its mob, so a Partroxis campaign target needs no search: the campaign list puts those mobs in the order you meet them, each pinned to its own room (shown as 'Room name (area key)'), and 'xcp' takes you to the maze and guides you through.  The window lists the rooms in that order, in two columns (one when it is narrow), with the mobs on your campaign or gquest in green, your current target in gold, finished ones gray, and a '>' on the room you are standing in.  Click a mob's name to go to its room.  Drag the lower right corner to resize the window; the size is remembered.  Scroll with the mouse wheel when the rooms do not all fit.  'xset winreset' puts back the default size.  Every Partroxis mob counts as an express mob, since none of them ever leaves its room.",
            },
            {
                text = "'mstep' with a target in the maze guides you toward that mob's room rather than exploring every exit.  A room you marked as the start of a maze ('xset maze') counts as part of the maze even if the mapper does not flag it.",
            },
        },
        see_also = { "maze guide", "xcp", "xset maze" },
    },

    {
        key      = "xreroll",
        aliases  = { "xset rerollwin", "xset rerollcolor", "reroll window", "campaign reroll window" },
        category = "Campaign & Quest",
        syntax   = {
            "xreroll                                 (open the Campaign Reroll window)",
            "xset rerollwin [on|off]                 (open it automatically for an Oracle)",
            "xset rerollcolor <1-5|unrated> <color|default>",
        },
        summary  = "Show an Oracle's campaign targets in the game's own order, colored by difficulty.",
        sections = {
            {
                text = "An Oracle can reroll one campaign target.  The game numbers the targets in the order its premonition listed them, which is not the order S&D's window shows them in (that one is sorted for the route).  The Campaign Reroll window lists them in the game's order, each with its area key, difficulty and, once S&D has timed three targets in that area, how long you usually take there.  It opens by itself when the premonition appears.  The game allows one reroll per campaign, so the window closes the moment you reroll ('You reroll your campaign to:') and stays shut for that campaign, and it also closes when the campaign ends.  It does not know how long the game gives you to reroll, so decide early.",
            },
            {
                text = "Click a row to choose it and the Reroll button to send 'cp reroll <n>' with the game's own number, so one stray click never spends the reroll.  Click the row again to unchoose it.  After a reroll the list is replaced by the game's new one.",
            },
            {
                heading = "Difficulty",
                text    = "The color comes from the mob's own rating when it has one ('xset mob difficulty'), else its area's ('xset area edit <key> difficulty').  Targets nobody has rated show as 'unrated'.  The defaults are the same scale as the Diff column in the main window; change any in the settings window under 'Colors -- Campaign Reroll', or with 'xset rerollcolor 5 magenta'.  'default' puts one back.",
            },
        },
        see_also = { "cp reroll", "xset mob difficulty", "snd pace" },
    },

    {
        key      = "snd zones",
        category = "Area Management",
        syntax   = {
            "snd zones                  (every area, by key)",
            "snd zones mobs|rooms|level (sort by mobs on record, rooms on record, or level)",
            "snd zones <text>           (only areas whose key or name has the text)",
        },
        summary  = "List every area S&D knows, with how many mobs and rooms it has on record.",
        sections = {
            {
                text = "Shows each area's key, level range, how many different mobs and rooms S&D has seen there, whether it has a start room, and its name.  The mob and room counts come from what S&D has scanned, hunted and imported, so a low count means the area is little explored, not that it is small.  Words can be combined: 'snd zones mobs fire' lists areas with 'fire' in the name, busiest first.",
            },
        },
        see_also = { "xset area", "ms", "snd import mobber" },
    },

    {
        key      = "snd import mobber",
        aliases  = { "snd import mobs" },
        category = "Area Management",
        syntax   = {
            "snd import mobber [file]",
            "snd import loot [file]",
        },
        summary  = "Bring in the data from mobber or the Mob Logger.",
        sections = {
            {
                text    = "Reads a mobber.db, the older mobs.db, or the Mob Logger's loot.db and adds what it holds to S&D: where each mob was seen, the level range of each area, and the keywords you set.  Give the path to the file, or just its name if you put it in the plugin folder.  With no file it looks for mobber.db, mobs.db and loot.db in the plugin folder and the MUSHclient folders, and for Rauru's mobber.db (and its db_backups copy) in its own plugin folder.  Both the old and the current Rauru_Mobber work.",
            },
            {
                text    = "It only adds.  Mobs and areas S&D already has are left as they are, a keyword you already have is kept, and the file you name is only read.  Mobber wrote a keyword for every mob; the ones it simply guessed (and the ones S&D would guess too) are not carried over, so only keywords somebody changed arrive.  Running it twice adds nothing the second time.",
            },
        },
        see_also = { "xset import", "xset export", "kw|keyword" },
    },

}

-- ─── TOPIC LOOKUP MAP ────────────────────────────────────────────────────────

local TOPIC_MAP = {}
for _, t in ipairs(TOPICS) do
    TOPIC_MAP[t.key:lower()] = t
    for _, alias in ipairs(t.aliases or {}) do
        TOPIC_MAP[alias:lower()] = t
    end
end

-- ─── CATEGORY ORDER ──────────────────────────────────────────────────────────
-- Controls the left-to-right order of categories on the index page.

local CATEGORY_ORDER = {
    "Navigation",
    "Campaign & Quest",
    "Scanning & Hunting",
    "Window & Display",
    "Area Management",
    "Data & Keywords",
    "System",
}

-- ─── RENDERER HELPERS ────────────────────────────────────────────────────────

-- Print a horizontal rule in the given style.
local function hr(heavy)
    ColourNote(C_SEP, "", heavy and HR2 or HR)
end

-- Print a clickable hyperlink that runs "xhelp <topic>" when clicked.
local function help_link(topic_key, label)
    Hyperlink(
        "xhelp " .. topic_key,
        "[" .. (label or topic_key) .. "]",
        "Type: xhelp " .. topic_key,
        C_LINK, "", false
    )
end

-- Wrap and print a body paragraph with consistent left indent.
local function body(text, extra_indent)
    local indent = "  " .. (extra_indent or "")
    local wrapped = helpWrap(text, COL - #indent, indent)
    ColourNote(C_BODY, "", wrapped)
end

-- ─── INDEX PAGE ──────────────────────────────────────────────────────────────

-- Build category → topics map.
local function build_category_map()
    local cats = {}
    for _, cat in ipairs(CATEGORY_ORDER) do
        cats[cat] = {}
    end
    for _, t in ipairs(TOPICS) do
        local bucket = cats[t.category]
        if bucket then
            bucket[#bucket + 1] = t
        end
    end
    return cats
end

local function show_help_index()
    hr(true)
    ColourTell(C_HDR_LABEL, "", "  SEARCH & DESTROY ")
    ColourTell(C_SEP,       "", "v" .. snd_version() .. "  ·  ")
    ColourNote(C_HDR_TOPIC, "", "Type  xhelp <topic>  for full details")
    hr(true)
    Note("")

    -- Introduction
    body("Search & Destroy is a quality-of-life plugin for Aardwolf.  It tracks campaign, global-quest, and quest targets, maintains a mob-sighting database, and integrates with the mapper to navigate you directly to your goals.")
    Note("")
    body("All commands start with  xhelp <keyword>.  Each entry below is a clickable link.")
    Note("")

    local cats = build_category_map()

    for _, cat_name in ipairs(CATEGORY_ORDER) do
        local topics = cats[cat_name]
        if topics and #topics > 0 then
            hr(false)
            ColourNote(C_CAT, "", "  " .. cat_name:upper())
            Note("")
            for _, t in ipairs(topics) do
                -- Left-pad with two spaces, then hyperlinked key, then summary
                ColourTell("", "", "  ")
                help_link(t.key)
                if t.new_in then
                    ColourTell(C_NEW, "", " " .. t.new_in)
                end
                local pad = math.max(1, 26 - #t.key - (t.new_in and #t.new_in + 1 or 0))
                ColourTell(C_SEP, "", string.rep(" ", pad))
                ColourNote(C_SUMMARY, "", t.summary)
            end
            Note("")
        end
    end

    hr(true)
    ColourTell(C_HDR_LABEL, "", "  Also try: ")
    help_link("summary")
    ColourTell(C_HDR_LABEL, "", "   ")
    help_link("history")
    ColourTell(C_HDR_LABEL, "", "   ")
    help_link("stats")
    Note("")
    hr(true)
end

-- ─── TOPIC PAGE ──────────────────────────────────────────────────────────────

-- Render the summary pseudo-topic (all commands at a glance).
-- Layout: syntax left-column (max 36 visible chars), summary right-column
-- starting at col 40 (2 indent + 36 + 2 gap), wrapping at 78.
local function show_help_summary()
    local SYN_MAX   = 36   -- max chars for syntax column
    local SUM_COL   = 40   -- column where summary starts (0-based offset in line)
    local TOTAL_COL = 78   -- total line width

    -- Word-wrap a string to fit within `width` chars, with `indent` on continuation lines.
    local function wrap_at(text, width, indent)
        local lines = {}
        local line  = ""
        for word in text:gmatch("%S+") do
            if #line == 0 then
                line = word
            elseif #line + 1 + #word <= width then
                line = line .. " " .. word
            else
                lines[#lines + 1] = line
                line = word
            end
        end
        if #line > 0 then lines[#lines + 1] = line end
        local sep = "\n" .. indent
        return table.concat(lines, sep)
    end

    hr(true)
    ColourTell(C_HDR_LABEL, "", "  SEARCH & DESTROY  ·  ")
    ColourNote(C_HDR_TOPIC, "", "Command Quick Reference")
    hr(true)
    Note("")

    local last_cat = nil
    for _, t in ipairs(TOPICS) do
        if t.key ~= "summary" and t.syntax and #t.syntax > 0 then
            -- Category divider between groups
            if t.category ~= last_cat then
                if last_cat then Note("") end
                ColourNote(C_CAT, "", "  " .. (t.category or ""):upper())
                last_cat = t.category
            end

            local syn = "  " .. t.syntax[1]

            if #syn <= SYN_MAX + 2 then
                -- Fits in left column: print syntax + pad + summary on same line.
                local pad = SUM_COL - #syn
                local sum_width = TOTAL_COL - SUM_COL
                local sum_lines = {}
                local line = ""
                for word in t.summary:gmatch("%S+") do
                    if #line == 0 then
                        line = word
                    elseif #line + 1 + #word <= sum_width then
                        line = line .. " " .. word
                    else
                        sum_lines[#sum_lines + 1] = line
                        line = word
                    end
                end
                if #line > 0 then sum_lines[#sum_lines + 1] = line end

                ColourTell(C_SYNTAX,  "", syn)
                ColourTell(C_SEP,     "", string.rep(" ", math.max(1, pad)))
                ColourNote(C_SUMMARY, "", sum_lines[1] or "")
                for i = 2, #sum_lines do
                    ColourNote(C_SUMMARY, "", string.rep(" ", SUM_COL) .. sum_lines[i])
                end
            else
                -- Syntax too long: syntax on its own line, summary indented below.
                ColourNote(C_SYNTAX, "", syn)
                local sum_indent = string.rep(" ", SUM_COL)
                local sum_width  = TOTAL_COL - SUM_COL
                local wrapped    = wrap_at(t.summary, sum_width, sum_indent)
                ColourNote(C_SUMMARY, "", sum_indent .. wrapped)
            end
        end
    end

    Note("")
    hr(true)
end

local function show_help_topic(t)
    -- Header
    hr(true)
    ColourTell(C_HDR_LABEL, "", "  SEARCH & DESTROY  ·  xhelp ")
    ColourTell(C_HDR_TOPIC, "", t.key)
    if t.new_in then
        ColourTell(C_NEW, "", "  (" .. t.new_in .. ")")
    end
    Note("")
    hr(true)

    -- Syntax block
    if t.syntax and #t.syntax > 0 then
        Note("")
        ColourTell(C_SYNTAX_LBL, "", "  Syntax  ")
        for i, line in ipairs(t.syntax) do
            if i == 1 then
                ColourNote(C_SYNTAX, "", line)
            else
                ColourNote(C_SYNTAX, "", "          " .. line)
            end
        end
    end

    -- Sections
    if #(t.sections or {}) > 0 then
        for _, section in ipairs(t.sections) do
            Note("")
            if section.heading then
                ColourNote(C_SECTION, "", "  " .. section.heading)
                Note("")
            end
            body(section.text, section.heading and "  " or "")
        end
    end

    -- See also
    if t.see_also and #t.see_also > 0 then
        Note("")
        hr(false)
        Note("")
        ColourTell(C_SYNTAX_LBL, "", "  See also  ")
        for i, ref in ipairs(t.see_also) do
            if i > 1 then ColourTell(C_SEP, "", "   ") end
            help_link(ref)
        end
        Note("")
    end

    Note("")
    hr(true)
end

-- ─── CONTENT SEARCH ──────────────────────────────────────────────────────────

-- Search topic text/summaries/syntax for `query` (plain string, case-insensitive).
-- Returns a list of { topic=t, context="matched snippet" } tables, deduplicated.
local function search_topic_content(query)
    local results = {}
    local seen    = {}
    local q       = query:lower()
    for _, t in ipairs(TOPICS) do
        if not seen[t.key] then
            local ctx = nil
            -- summary
            if not ctx and t.summary and t.summary:lower():find(q, 1, true) then
                ctx = t.summary
            end
            -- syntax lines
            if not ctx then
                for _, s in ipairs(t.syntax or {}) do
                    if s:lower():find(q, 1, true) then ctx = s; break end
                end
            end
            -- section headings and body text
            if not ctx then
                for _, sec in ipairs(t.sections or {}) do
                    if sec.heading and sec.heading:lower():find(q, 1, true) then
                        ctx = sec.heading; break
                    end
                    if sec.text and sec.text:lower():find(q, 1, true) then
                        -- Extract a short snippet around the match.
                        local s = sec.text
                        local lo = s:lower()
                        local si = lo:find(q, 1, true)
                        if si then
                            local start = math.max(1, si - 20)
                            local stop  = math.min(#s, si + #q + 40)
                            ctx = (start > 1 and "…" or "") .. s:sub(start, stop):gsub("\n", " ") ..
                                  (stop < #s and "…" or "")
                        end
                        break
                    end
                end
            end
            if ctx then
                results[#results + 1] = { topic = t, context = ctx }
                seen[t.key] = true
            end
        end
    end
    return results
end

-- Print text with the first occurrence of `word` highlighted.
local function print_with_highlight(text, word, base_color, hi_color)
    local lo = text:lower()
    local wi = word:lower()
    local si = lo:find(wi, 1, true)
    if not si then
        ColourNote(base_color, "", text)
        return
    end
    ColourTell(base_color, "",  text:sub(1, si - 1))
    ColourTell(hi_color,   "",  text:sub(si, si + #word - 1))
    ColourNote(base_color, "",  text:sub(si + #word))
end

-- ─── ENTRY POINT ─────────────────────────────────────────────────────────────

function onHelp(name, line, wildcards)
    local raw = (wildcards.search or ""):lower():match("^%s*(.-)%s*$")

    if raw == "" or raw == "xhelp" then
        show_help_index()
        return
    end

    if raw == "summary" then
        show_help_summary()
        return
    end

    -- 1. Exact key / alias lookup. Then the same with trailing words dropped
    --    and 'xset ' / 'snd ' added or removed, since people type the command
    --    they want help with. A bare 'xset' or 'snd' is too broad to count.
    local topic = TOPIC_MAP[raw]
    if not topic then
        local bare = raw:gsub("^xset ", ""):gsub("^snd ", "")
        for _, form in ipairs{ bare, "xset " .. bare, "snd " .. bare } do
            if not topic then topic = TOPIC_MAP[form] end
        end
        local shorter = raw
        while not topic do
            shorter = shorter:match("^(.*)%s+%S+$")
            if not shorter or shorter == "xset" or shorter == "snd" then break end
            local short_bare = shorter:gsub("^xset ", ""):gsub("^snd ", "")
            topic = TOPIC_MAP[shorter] or TOPIC_MAP[short_bare]
                 or TOPIC_MAP["xset " .. short_bare] or TOPIC_MAP["snd " .. short_bare]
        end
    end
    if topic then
        show_help_topic(topic)
        return
    end

    -- 2. Partial key / alias match (substring in any key or alias string).
    local key_matches = {}
    for key, t in pairs(TOPIC_MAP) do
        if key:find(raw, 1, true) then
            local already = false
            for _, m in ipairs(key_matches) do
                if m == t then already = true; break end
            end
            if not already then key_matches[#key_matches + 1] = t end
        end
    end

    table.sort(key_matches, function(a, b) return a.key < b.key end)

    if #key_matches == 1 then
        show_help_topic(key_matches[1])
        return
    elseif #key_matches > 1 then
        ColourNote(C_HDR_LABEL, "", HR)
        ColourNote(C_HDR_TOPIC, "", "  Multiple topic matches for '" .. raw .. "':")
        Note("")
        for _, m in ipairs(key_matches) do
            ColourTell("", "", "  ")
            help_link(m.key)
            ColourTell(C_SEP, "", "  ")
            ColourNote(C_SUMMARY, "", m.summary)
        end
        Note("")
        ColourNote(C_HDR_LABEL, "", HR)
        return
    end

    -- 3. Full-content search across summaries, syntax lines, and section text.
    local content_matches = search_topic_content(raw)

    if #content_matches == 1 then
        show_help_topic(content_matches[1].topic)
        return
    end

    if #content_matches > 0 then
        ColourNote(C_HDR_LABEL, "", HR)
        ColourNote(C_HDR_TOPIC, "", "  Content search results for '" .. raw .. "':")
        Note("")
        for _, m in ipairs(content_matches) do
            ColourTell("", "", "  ")
            help_link(m.topic.key)
            ColourTell(C_SEP, "", "  ")
            print_with_highlight(m.context, raw, C_SUMMARY, C_HDR_TOPIC)
        end
        Note("")
        ColourNote(C_BODY, "", "  Type  xhelp <topic>  to read the full entry.")
        Note("")
        ColourNote(C_HDR_LABEL, "", HR)
    else
        ColourNote(C_HDR_LABEL, "", HR)
        ColourNote(C_BODY, "", "  No help topic found for '" .. raw .. "'.")
        Note("")
        ColourTell(C_BODY, "", "  Type ")
        help_link("xhelp", "xhelp")
        ColourNote(C_BODY, "", " to see the full topic list.")
        Note("")
        ColourNote(C_HDR_LABEL, "", HR)
    end
end
