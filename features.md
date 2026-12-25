# Search & Destroy: Features

Everything Search & Destroy (S&D) can do, grouped by what you are trying to
accomplish. In game, `summary` lists every command and `help <command>` explains
one in full. `snd settings` opens a point-and-click window for the options.

---

## Campaigns, global quests and quests

- **Target window.** A tabbed miniwindow shows your campaign, global-quest and
  quest targets side by side, with hops from where you stand, area difficulty,
  the keyword that will be sent, and where each target is. Click a target to go
  to it.
- **`cp` / `gq`** (and `cpi`, `gqi`, `cpc`, `gqc`) load your campaign or global
  quest into the window. `cp reroll` rerolls one target with the Oracle
  premonition skill.
- **`xcp [n]`** runs you to a target by its position in the list, and after the
  last kill it goes straight to the next mob. `xcp mode` sets what happens on
  arrival, and `xcp quest` / `quest` points a bare `xcp` at your quest mob.
- **`xq`** reloads your quest. **`xqt`** retargets the current quest mob.
- **Kill checks.** After each kill S&D can run `campaign check` or
  `gquest check` for you (`xset killcheck`). `xset cpalias` and `xset gqalias`
  give you short commands for them.
- **A lazy `xcp`.** It goes after live targets; `xcp <n>` on a dead one goes to
  the first live target after it, unless `xcp override on` (never a target you
  killed yourself). On a global quest it waits for a dead mob to repop. `xset gqnearest` runs you to the closest room the mob has been
  recorded in. `xset gqrefresh` reloads the list whenever you send a command of
  your choosing.
- **Which area?** When a mob's room name fits several areas, S&D picks the
  likeliest and keeps the rest one click away (`mobarea`).
- **Favorite areas.** Mark areas with `xset area edit <key> favorite on`, and with
  `xset favorites on` their targets are always listed first, whatever the route,
  and `xset favstar` marks them with a star.
- **Route planning.** `pathing` orders a campaign's targets to shorten the trip,
  and express mobs can skip the area start room.
- **Level limits.** `level buffer` and `xset level` control which room targets
  are accepted for your level, and `noexp` stops you leveling by accident
  mid-campaign.
- **Superheroes.** `cp timer` (`next cp`) shows the time until the next
  campaign can be requested, and "Check CP on Login" sends the check for you.

## Finding and reaching mobs

- **Scanning.** `qs` scans for your target. `xset smartscan` chooses what S&D
  does with a scan. Scans can be shown in a small window (`xset scanwin`),
  highlighted (`xset scancolor`), and filtered (`xset scanhide`,
  `xset scanplayers`, `xset scanremember`).
- **Hunting.** `ht` does the hunt trick. `ah` / `aha` follows hunt directions
  until you find the target. `ak`, `kk` and `qk` are quick-kill commands you can
  set for your current target.
- **`qw` and `xwhere`.** `qw` sends `where` for your target. `xwhere` sends a
  series of `where N.mob` commands to locate every instance.
- **Mob search.** `ms` searches the mob database by name, area and level.
  `mgo` / `mgoto` walks to a room from the last result by number.
- **Room search.** `xm` / `xmall` find rooms by name, and `rlh` lists rooms that
  link to a given room. `go` and `nx` step through the results.
  `xset autonav` walks there on its own when there is exactly one match.
  `xset roomwin` shows the rooms in a small window.
- **Running.** `xrt` / `xrun` run to a room or a saved mark. `xmap` moves
  between rooms by ID.
- **Express mobs.** Mobs you reliably find in the same room can skip the area
  start room (`express`).
- **Keywords.** `kw` overrides a mob's keyword when the default does not work.
- **Same name, different levels.** `xset mob levelroom <mob> <min>-<max>` sets a
  room for campaigns taken at those levels, for two mobs of one name in one area.
- **Mob flags.** `mob` tags a mob to hide it, skip the hunt, pin its room, or
  note its level and difficulty.

## Doors, mazes and areas

- **Key lookup.** When a door says "You do not have a key for ...", S&D looks up
  which key opens it in the Gaardian Map Archives and tells you the key, who or
  where it is, and what the mapper wrote. `xkey [direction]` asks by hand and
  `xset doorkeys` turns it off. Nothing is bundled; pages are fetched when
  needed and kept locally.
- **Keys and custom exits of an area.** `xmap keys` lists every locked door of
  the area you are in with its key and who has it, and `xmap cexits` lists the
  custom exits (such as 'enter grate'). Add `here` for the current room only.
- **Mazes.** `mstep` walks you through a maze, learning it as you go. `mstep
  exit` leads you out and `mstep explore` maps it. `xset mstep auto` does it for
  you. Partroxis and Prosper's Island have special guidance. `xset maze` marks
  where a maze starts so `xcp` and `go` run you there.
- **Recall holds.** In rooms where you cannot recall, S&D holds a `home` or
  `recall` and takes you out first.
- **Mapper "no path".** If the mapper cannot find a path because you are in a
  maze, S&D leads you out and then resends your command.
- **Area start rooms and marks.** Areas have no built-in start rooms, so S&D lets
  you nominate one per area and remembers it. `xset mark` saves named rooms,
  `xset marks` browses them, and `xset alink` records one-way links through a
  step you have to do yourself.
- **Area data.** `index areas` imports area data from the game, `xset area`
  edits your area records, `xset level` overrides an area's level range, and
  `xset import` brings ranges over from an older install. `vidblain` fixes
  navigation inside Vidblain.
- **Room notes.** `rn` shows mapper room notes for the current room or an area,
  and `xset table notes` shows them inline in search results.

## Window and display

- The miniwindow can be shown, hidden, resized and reset (`win`), has optional
  command buttons (`window buttons`), choosable columns (`cols`), tab colors for
  what you can take and quest time warnings (`tab status`), auto-expansion
  (`autoexpand`), and a statistics window (`stats window`).
- `silent` turns off printing the target list in the main window. `sound`
  alerts you when a target comes into your vicinity. `xset rlink` annotates the
  target list with room links.
- Collapsible categories in the settings window, each with a help link.

## Statistics and history

- `snd stats` shows per-level stats, a daily summary, or area kill counts.
  `snd history` shows your recent campaigns, quests and global quests.
  `snd summary` shows quest points, trivia points and activity for the session.
- `window stats` chooses which statistics the main window shows.

## Data and housekeeping

- **Mob database.** S&D remembers where it has seen and killed mobs. `xmobdeaths`
  stores death counts, and `xdb clean` strips flags and merges duplicates.
- **Importing.** `snd migrate` and `mergePwar` import mob sightings from Pwar's
  Search & Destroy.
- **Updating.** `snd update` follows published releases only, and keeps your own
  code changes. `snd force update` re-downloads everything. `snd revert` (and
  `snd restore`) goes back to the version you had before the last update.
  `snd check_update` toggles the check at login, and `xset autoreload` reloads
  automatically when it is safe. `snd changelog` shows what changed.
- **Diagnostics.** `snd doctor` checks the install in one screen. `snd version`
  shows what is installed and where it loaded from. `xset debug` logs activity to a file for bug reports. `xset ascii`
  switches to plain ASCII.

---

[Back to the README](README.md) | [Changelog](changelog.md)
