# Search & Destroy

Safe, legal Search & Destroy for Aardwolf — a quality-of-life plugin for
MUSHclient that gets you to your quest, campaign, and global-quest targets
faster.

**Version 6.0** is a ground-up rewrite. If you have used an earlier release,
the commands you know still work; almost everything behind them is new. See
[What's new in v6](#whats-new-in-v6) below, or run `snd changelog` in-game.

---

## Contents

**Looking for everything it can do?** See [features.md](features.md).

**Broken after updating to 6.0.7?** [Here is how to fix it](#fixing-a-broken-607-install).

- [What is Search & Destroy?](#what-is-search--destroy)
- [Screenshots](#screenshots)
- [Background](#background)
- [Requirements](#requirements)
- [Installing](#installing)
- [Getting started](#getting-started)
  - [The commands you will use most](#the-commands-you-will-use-most)
  - [Teaching it about the world](#teaching-it-about-the-world)
  - [Settings and housekeeping](#settings-and-housekeeping)
- [What's new in v6](#whats-new-in-v6)
  - [New in 6.2.2](#new-in-622)
  - [New in 6.2.1](#new-in-621)
  - [New in 6.2](#new-in-62)
  - [New in 6.1](#new-in-61)
  - [New in 6.0.9](#new-in-609)
- [Updating](#updating)
- [Repairing a broken install](#repairing-a-broken-install)
- [Credits](#credits)
- [Fixing a broken 6.0.7 install](#fixing-a-broken-607-install)

---

## What is Search & Destroy?

Search & Destroy is a quality-of-life tool. It uses the mapper plugin to get
you to your quest mobs, campaign targets, and global quest mobs faster. It
loads each target's keyword into an alias, so reaching a mob is a matter of
typing the alias and pressing enter. A tabbed miniwindow shows your quest,
campaign, and global-quest targets side by side, and clicking a target
navigates to it.

It uses its own run-to feature to reach a chosen "start" room for an area. To
be clear about why that is necessary: areas have no inherent start rooms, which
is exactly why the mapper cannot simply run you to an area on request. S&D
lets you nominate one per area and remembers it.

In short, it speeds up your quests, campaigns, and global quests. It is
**not** a bot, whatever anyone tells you. It sends nothing you could not type
yourself, and it never acts without you asking.

[Back to contents](#contents)

---

## Screenshots

These are drawn by the plugin's own window code from real data: a real
campaign and real history from the author's databases. The global quest is
sample rooms and mobs picked from the same database. Each picture is a
thumbnail: click it to enlarge it in place, and click again to fold it away.

**A campaign.** Hops from where you stand, the area's difficulty, the keyword
that will be sent, and where each target is. A gold `*` marks an express
target, one you reliably find in a room you have killed it in.

<details>
<summary><img src="screenshots/campaign.png" alt="A campaign: 18 targets, hops, difficulty, keywords and areas" width="240"><br><sub>A campaign: 18 targets, hops, difficulty, keywords and areas (click to enlarge)</sub></summary>

<img src="screenshots/campaign.png" alt="A campaign: 18 targets, hops, difficulty, keywords and areas" width="100%">

</details>

**A global quest by room.** A room name can fit several areas. S&D takes the
areas where that mob has been seen, killed or given a keyword, shows the best
as the row, and keeps the others behind **[+]**. Click it to open the list,
click an area to go there, or right-click it and choose *Not this area
(never)* to strike it off that mob for good (`xset mobarea`).

<details>
<summary><img src="screenshots/gquest_areas.png" alt="A global quest, with the other possible areas of one mob opened under its row" width="240"><br><sub>A global quest, with the other possible areas of one mob opened under its row (click to enlarge)</sub></summary>

<img src="screenshots/gquest_areas.png" alt="A global quest, with the other possible areas of one mob opened under its row" width="100%">

</details>

**Between campaigns** the tab shows your statistics tiles instead of an empty
list. Click a section's name to roll it up, or choose what the main window
shows in settings.

<details>
<summary><img src="screenshots/campaign_idle.png" alt="The campaign tab with no campaign: today's statistics" width="240"><br><sub>The campaign tab with no campaign: today's statistics (click to enlarge)</sub></summary>

<img src="screenshots/campaign_idle.png" alt="The campaign tab with no campaign: today's statistics" width="100%">

</details>

**The quest tab** shows the last quest and its rewards.

Once the quest mob is dead the tab reads **Turn in quest!** with the time left, in its own highlight. In `xset` settings you can also have it fade toward a warning color over the last minutes of a quest, and get a warning (with your own `.wav` if you like) at times you choose, such as `10,5`. The sound follows `xset sound`. Tabs are also tinted by whether you can take a quest, campaign or announced gquest (`xhelp tab status`).

<details>
<summary><img src="screenshots/quest.png" alt="The quest tab: the last quest and its rewards" width="240"><br><sub>The quest tab: the last quest and its rewards (click to enlarge)</sub></summary>

<img src="screenshots/quest.png" alt="The quest tab: the last quest and its rewards" width="100%">

</details>

**The statistics window** (`snd stats win`, or the **hist** button) shows the
same tiles in full, for each tab, even during a campaign.

<details>
<summary><img src="screenshots/stats_window_cp.png" alt="The statistics window, campaign tab" width="240"><br><sub>The statistics window, campaign tab (click to enlarge)</sub></summary>

<img src="screenshots/stats_window_cp.png" alt="The statistics window, campaign tab" width="100%">

</details>
<details>
<summary><img src="screenshots/stats_window_quest.png" alt="The statistics window, quest tab" width="240"><br><sub>The statistics window, quest tab (click to enlarge)</sub></summary>

<img src="screenshots/stats_window_quest.png" alt="The statistics window, quest tab" width="100%">

</details>

**The scan window** (`xset scanwin on`) lists the last scan by direction, with
your targets highlighted. The mobs in this picture are sample ones.

<details>
<summary><img src="screenshots/scan_window.png" alt="The scan window: mobs listed under each direction" width="240"><br><sub>The scan window: mobs listed under each direction (click to enlarge)</sub></summary>

<img src="screenshots/scan_window.png" alt="The scan window: mobs listed under each direction" width="100%">

</details>

**The room list window** (`xset roomwin on`): the rooms of the current search.
`>` marks where you are headed, `+` where you have been, and clicking a room
goes there.

<details>
<summary><img src="screenshots/room_window.png" alt="The room list window" width="240"><br><sub>The room list window (click to enlarge)</sub></summary>

<img src="screenshots/room_window.png" alt="The room list window" width="100%">

</details>

**Settings** (`snd settings`, or the `*` at the left of the title bar): colors and fonts, what the window shows, and a
**help** link beside every switch.

<details>
<summary><img src="screenshots/settings_window.png" alt="The settings window: fonts and colors" width="240"><br><sub>The settings window: fonts and colors (click to enlarge)</sub></summary>

<img src="screenshots/settings_window.png" alt="The settings window: fonts and colors" width="100%">

</details>
<details>
<summary><img src="screenshots/settings_display.png" alt="The settings window: display and behavior switches" width="240"><br><sub>The settings window: display and behavior switches (click to enlarge)</sub></summary>

<img src="screenshots/settings_display.png" alt="The settings window: display and behavior switches" width="100%">

</details>

[Back to contents](#contents)

---

## Background

Years ago, WinkleWinkle ventured into what some may have considered dangerous
territory and wrote the very first Search & Destroy plugin. Some people hated
it, others loved it. Some people consider(ed) it botting, but it does not break
any rules as-is. Some time after the initial creation, Fiendish made a change
to the mapper database, and it broke WinkleWinkle's Search & Destroy plugin for
many. Nokfah created a fix for it, however, and people were happy once more.

Then WinkleWinkle quit playing, and no more updates happened. Over time, people
had forked his version in efforts of making their own, but one of the greatest
forks happened when Starling got bored and decided to invest time into learning
how it works as well as enhancing it even further. Pwar also created his own
version, and Rauru created a similar version himself. There are probably
several others out there, but none known more than Starling's or Pwar's
versions.

Starling, unfortunately, was banned a while back. In an effort to make sure
that Search & Destroy remained a legal script to use, it was asked that I take
up the maintenance on it. So, here we are today, with further improvements to
be made in the future.

[Back to contents](#contents)

---

## Requirements

* **MUSHclient 4.90 or later**, with the Aardwolf MUSHclient package
  (`aardwolf_colors.lua`, `async`, `movewindow`, the theme system, and the
  GMCP mapper plugin all come from it). S&D reads the mapper's database to
  plan routes.

[Back to contents](#contents)

---

## Installing

Download the release archive from the **Releases** page — not the green
*Code → Download ZIP* button, which gives you the whole source tree.

1. Extract the archive into MUSHclient's `plugins` folder. You get
   `Search_and_Destroy.xml` plus a `sounds` and a `snd_modules` folder beside
   it; keep them together.
2. In MUSHclient, choose **File → Plugins → Add** and select
   `Search_and_Destroy.xml`.

That is the whole install. The archive carries everything the plugin needs to
run, so it works straight away. On first load it does fetch two one-time
things — its area data, and a seed script that runs once and deletes itself —
so the first run wants a working connection, but the plugin itself is already
there.

`snd update` replaces modules in `snd_modules` in place, and only the ones that
actually changed.

If you have edited the code yourself, the updater saves your copy as
`<file>.backup` and merges your changes into the new version. A function it cannot
merge is saved in `<file>.user.lua`, and the update tells you which one.

You do not need to clone this repository. In particular, do not copy the `lua`
folder into your plugins directory: it is the development checkout, the plugin
ignores it unless it contains a `.dev` marker, and its module names are generic
enough to collide with scripts of your own. The plugin says so on load if it
finds modules there.

Your data lives in `SnDdb.db`, alongside the mapper's own database. The mapper
database is only ever read, never written.

[Back to contents](#contents)

---

## Getting started

Run **`xhelp`** in-game. It opens a browsable, clickable index of every
command, grouped by category, with per-subcommand entries and full-text search
(`xhelp <anything>` falls through to a content search when no topic matches).
For a plain list of everything S&D can do, see [features.md](features.md).

Everything below is documented there in more detail.

### The commands you will use most

| Command | What it does |
|---|---|
| `cp info` / `gq info` | Load campaign or global-quest targets into the window |
| `cp check` / `gq check` | Run `campaign check` / `gquest check` |
| `xcp` | Navigate to a campaign or gquest target by index |
| `xcp override [on\|off]` | Whether `xcp <n>` may go to a dead target (off: the first live one after it) |
| `xkey` | Which key opens the locked door in this room (also looked up automatically) |
| `xmap keys` / `xmap cexits` | The area's locked doors and keys, or its custom exits; add `here` for this room |
| `xq` | Reload and display current quest information |
| `xqt` | Retarget the current quest mob (e.g. after using `xcp` or `qw`) |
| `go` | Jump to a specific room in the current search results by index |
| `nx` | Step to the next or previous room in the current search results |
| `xrt <area>` | Run to the start room of an area by keyword |
| `qw` | Send `where` for your current target or a named mob |
| `ht` | Perform the "hunt trick" for your current target or a named mob |
| `xw <mob>` | Send a series of `where N.mob` commands to find every instance |
| `kk` / `ak` / `qk` | Set or execute a quick-kill sequence on your current target |
| `mstep` | Move one room through a maze S&D is guiding you through |
| `xset alink <command>` | Link two rooms through a step you do yourself, such as a kill (`delete` undoes) |
| `qs` | Scan for your target, the way `xset smartscan` says |

### Teaching it about the world

S&D gets better the more you tell it. All of this is per-character and
persistent.

| Command | What it does |
|---|---|
| `xset mark` | Save named room shortcuts, used by `xrt` for navigation |
| `xset area list` | List areas you have added, or areas still missing a start room |
| `xset area edit <key> ...` | Set an area's start room, minimum level, or difficulty |
| `xset area edit <key> include <level\|min-max>` | Also search that area's rooms at extra levels |
| `xset index areas resetlevels` | Put every area's level range back to what the game says |
| `xset maze` | Mark where a maze starts; `xcp`, `go` and `nx` then run you straight there |
| `xset mob <flag> <mob>` | Tag a mob: hide it, skip hunting it, pin its room, rate it |
| `xset mobarea strike <row>` | When a mob fits several areas, never offer that area for it again (`restore`, `list`, `use` too) |
| `xset mob express <mob>` | Skip the area start room for a mob you reliably find in one room |
| `xset mob levelroom <mob> <min>-<max>` | A room for a mob at those campaign levels, for two mobs of one name in one area |
| `xset area edit <key> favorite on` | Mark a favorite area; `xset favorites on` lists its targets first |
| `xset kw <keyword>` | Override a mob's target keyword when the default does not work |

### Settings and housekeeping

| Command | What it does |
|---|---|
| `snd settings` | Open the point-and-click settings window |
| `xset win` | Show, hide, resize, or reset the miniwindow |
| `xset winreset` | Put S&D's windows back at the top left |
| `xset pathing` | Control campaign route optimization and express mob ordering |
| `xset favorites` | List the targets of your favorite areas first, whatever the route |
| `xset doorkeys` | Turn the automatic key lookup at locked doors on or off |
| `snd doctor` | Check this install: modules, database, mapper, and every setting that is not at its default |
| `snd pace [cp\|gq\|areas]` | How long your targets take, overall and by area |
| `xpreview [n]` | Show the route to the current target, or row n, without moving |
| `xreroll` | Oracle: open the Campaign Reroll window (game order, colored by difficulty); `xset rerollwin on\|off`, `xset rerollcolor <1-5\|unrated> <color>` |
| `xnear [n]` | Find a mob to hunt near a target that cannot be hunted (same room first, then closest); `xnear <n>` auto-hunts it |
| `snd zones [mobs\|rooms\|level] [text]` | List every area with its level range and how many mobs and rooms are on record |
| `snd import mobber [file]` | Bring in a mobber.db, mobs.db or Mob Logger loot.db: mob locations, area ranges and hand-set keywords (adds only) |
| `xset export [name]` / `xset import <name>` | Write your area edits, keywords, level rooms and favorites to a file, or read one back |
| `xset favstar [on\|off]` | Mark the rows of favorite areas with a star |
| `xset feedback [on\|off]` | Say why `xcp` skipped targets |
| `snd stats` | Per-level stats, a daily summary, or area kill counts; add `win` to open them in a window |
| `snd history` | Your recent campaigns, quests and global quests; add `win` for the statistics window |
| `xset buttons` | Show or hide the row of command buttons under the title bar |
| `xset maze ...` | Maze guidance: `guide`, `links`, `import`, `forget` |
| `xset smartscan <target\|highlight\|none>` | What a scan does: only the target it was sent for, highlight targets, or nothing |
| `xset scanwin` | A window showing each scan, filtered and highlighted as `smartscan` says |
| `xset scanremember` / `scanclear` | Have a plain `scan` repeat the last name you scanned for / forget it |
| `xset scanhide` | Keep scans out of the main window while the scan window is on |
| `xset scancolor <color\|default\|off>` | The highlight color behind your targets |
| `xset scanplayers` | Show or hide players in scans |
| `xset roomwin` | A window listing the rooms of the current search |
| `snd changelog` | See what changed since your version, or the full history |
| `snd update` | Update to the latest version |

[Back to contents](#contents)

---

## What's new in v6

v6.0 is not a feature patch on the earlier releases — it is a ground-up
rewrite. The original was a single monolithic XML file with all logic inline;
v6 is a multi-file plugin with the code split into focused modules that the
plugin downloads and loads on demand.

The changes users notice most:

* **Route optimization.** A traveling-salesman solver plans the order to visit
  your campaign targets in, using real room-distance data from the mapper
  rather than guessing. You can rate areas — and individual mobs — by how
  awkward they are to *reach*, and the route respects that.
* **A themed, tabbed miniwindow.** Quest, campaign, and global-quest targets
  each get a tab. It follows the Aardwolf package's color scheme and
  participates in the layout-lock and z-order systems.
* **Everything persists in a database.** Marks, area records, mob flags,
  keywords, campaign history and per-level statistics live in `SnDdb.db`
  instead of scattered client variables, per character.
* **Campaign and quest history**, with per-level statistics and predictions
  based on your own past runs.
* **A real help system.** `xhelp` is a structured, searchable, hyperlinked
  topic browser rather than a wall of text.
* **Smart updates.** `snd update` fetches only the modules that actually
  changed, and keeps local edits you have made where upstream has not touched
  the same code.

For the full list — every feature, every fix — run `snd changelog` in-game or
read [changelog.md](changelog.md).

### New in 6.2.2

* **Which key opens this door?** When a door says "You do not have a key for
  ...", S&D looks the key up in the Gaardian Map Archives and tells you its
  name and who has it. `xkey` asks by hand; `xmap keys` lists every locked door
  of the area, and `xmap cexits` its custom exits ('enter grate').
* **`xcp` is lazy.** It only goes after live targets. `xcp <n>` on a dead one
  goes to the first live target after it, unless `xcp override on`. A target
  you killed yourself is never gone after again.
* **Favorite areas.** Mark them with `xset area edit <key> favorite on`, and
  with `xset favorites on` their targets are always listed first.
* **`snd doctor`** checks the install in one screen (modules match the plugin
  file, database, mapper, settings that are off their defaults) and says what to
  do about anything wrong. A plugin file newer than its modules now says so when
  it loads instead of failing with "could not be found".
* **`snd pace`** shows how long your targets take, overall and by area.
  **`xpreview [n]`** shows the route to a target without moving.
  **`xset export`** and **`xset import`** share your area edits, keywords, level
  rooms and favorites between characters or players.
* **Favorite areas get a star** (`xset favstar`), and **`xset feedback`** says
  when `xcp` skips targets. `xset speed walk` now really walks. Database
  backups keep the newest five.
* **Two mobs, one name.** `xset mob levelroom <mob> <min>-<max>` gives each its
  own room by campaign level.
* **Automatic mstep** (`xset mstep auto`) walks mazes for you, with `mstep exit`
  and `mstep explore`, guidance for Partroxis and Prosper's Island, and a way
  out when the mapper finds no path. Recall and `home` are held in mazes the
  mapper cannot leave.
* **Next CP timer** for Superheroes, in the CP tab, and **Check CP on Login**.
* **Collapsible settings.** Click a category to fold it shut. Every switch has a
  help link, and help covers every command.
* **Updates keep a backup.** `snd revert` goes back a version when the new one
  runs but is not better. `snd restore` puts the saved copy back if an update
  breaks S&D, even when a module will not load.
* **No self-installs.** S&D only checks for updates; `snd update` installs.
* **Fixes.** `xcp` right after a kill goes straight to the next mob, `qwx` takes
  a mob name, Nottingham and other pathing, and a long list in the changelog.

### New in 6.2.1

* **Turn in quest!** The quest tab says it once the mob is dead, with the time
  left, in its own highlight.
* **Tab status colors.** See at a glance whether you can take a quest,
  campaign or announced gquest.
* **Quest time warnings and fade.** Optional warnings at times you choose, with
  your own sound, and a tab that changes color as time runs down.

### New in 6.2

* **`xcp` finds the room** (6.2.0.1). It runs to where you have met the mob
  most. With no path there, it says so and runs you to the start of the area.
* **Paths through links.** Room links, action links and maze connections all
  count in routes and hop counts. A hop count marked `*` goes through a link.
  At a room link S&D stops, asks you to get across, and carries on when you
  are through (it gives up after ten minutes).
* **Action links.** `xset alink kill bob` records a one-way way through a room
  that needs something done. Later walks stop there, tell you what to do (it
  is not sent for you), and carry on once you are through.
  `xset alink delete` removes a wrong one.
* **No more mapper "could not find a path" block** on walks S&D starts. You
  get one line, and a link to try the mapper anyway.
* **Better windows.** Every window has Bring To Front / Send To Back on
  right-click, opens in front and scrolls when needed. `xset winreset` brings
  them back to the top left.
* **Fixes.** A finished quest no longer clears your campaign or gquest target,
  `gq check` before a gquest starts no longer counts you as running it, bare
  `qw` searches for your current target, and `snd update` can be run again
  after a failed download. The rest are in the changelog.

### New in 6.1

* **Offline installs** (6.1.0.2): the release zip includes the base area list
  and the one-time seed, so a sandboxed or offline MUSHclient no longer
  starts with no areas or keywords.
* **`%t` in `xset kk`** (6.1.0.1) places the target keyword with no quotes
  added, for aliases of your own that quote their argument:
  `xset kk 13 %t`.
* **Maze guidance uses custom exits.** If a custom exit in your mapper (such as
  `camp`) is on the way to your target, S&D sends it for you and carries on.
* **The hunt trick finds a target in your own room.** It now says the target is
  very likely in the room instead of "Hunt trick failed".
* **Better keyword guesses.** Names with a hyphen or apostrophe use the part
  before it, which matches however the builder wrote them, and the Mountains of
  Desolation stone giants no longer share one keyword. `xset kw fix` is retired.
* **Names fit the column in any font**, not just fixed-width ones.
* **`xset ascii on`** prints plain text if your font shows boxes for the lines
  and dashes in help. **`xmap <roomID>`** works without `move`.
* **Quest ready after a daily blessing reset**, gquests won by someone else are
  noticed, and many smaller fixes from the community. See the changelog.

### New in 6.0.9

* **A better scan window** (`xset scanwin on`): grouped by direction, like
  entries counted, flags in color, resizable.
* **`scan <name>`** highlights partial matches; `xset scanremember` repeats the
  last name on a plain `scan`.
* **Updates keep your own code changes** (from the update after this one).
* **Global quest statistics** are recorded correctly.

[Back to contents](#contents)

---

## Updating

Run **`snd update`**. It checks for a newer release, downloads only what
changed, and tells you what it did.

The first time you load a new version, S&D shows you what changed since the one
you were running. `snd changelog` does the same on demand, `snd changelog all`
shows the complete history, and `snd changelog since <version>` shows a
specific range.

[Back to contents](#contents)

---

## Repairing a broken install

If S&D prints errors about missing functions, says a timer function was "not
found or had a previous error", or a module will not load, type **`snd repair`**
to see what it will do, then **`snd repair confirm`**. It reinstalls every
plugin file clean from the latest release. Your own code changes are not carried
over; each file it replaces is saved first in a `snd_repair_<date>-<time>`
folder beside the plugin. Your settings and database are not touched.

This needs version 6.2.2.25 or later. After updating to it from an older
version, run it if you still see errors.

**If `snd update` cannot get you there**, or `snd repair` is not recognized,
replace just the plugin file by hand:

1. In your MUSHclient `plugins` folder, rename `Search_and_Destroy.xml` to
   `Search_and_Destroy.xml.old`, so your copy is kept.
2. From the **Releases** page, download the latest release archive (6.2.2.25 or
   later) and take `Search_and_Destroy.xml` out of it into the `plugins` folder.
   Leave `snd_modules` and `SnDdb.db` where they are.
3. In MUSHclient, choose **File -> Plugins**, select Search and Destroy and
   click **Reinstall** (or restart MUSHclient).
4. Type `snd repair confirm`.

[Back to contents](#contents)

---

## Credits

WinkleWinkle wrote the original. Nokfah kept it alive through a mapper change.
Starling's fork is the direct ancestor of this one. Pwar and Rauru wrote their
own versions along the way.

Sound effects obtained from [zapsplat](https://www.zapsplat.com).

Maintained by **Crowley**.

[Back to contents](#contents)

---

## Fixing a broken 6.0.7 install

Some people found S&D broken after updating to 6.0.7, and it could not repair itself. If that is you, a clean reinstall fixes it, and **your data is safe as long as you leave `SnDdb.db` alone**:

1. In MUSHclient, close any world that has S&D loaded, or close MUSHclient.
2. Delete S&D's own files from your `plugins` folder: `Search_and_Destroy.xml`, and the `snd_modules` and `sounds` folders beside it. **Do not delete `SnDdb.db`** (your marks, keywords, history and settings live there, alongside the mapper's own database).
3. Download the latest archive from the **Releases** page, not *Code -> Download ZIP*, and extract it into the `plugins` folder as described under [Installing](#installing).
4. Start MUSHclient and choose **File -> Plugins -> Add**, then select `Search_and_Destroy.xml`.

From there `snd update` works as normal. If anything is still wrong, open an issue and say what S&D prints when it loads.

[Back to contents](#contents)
