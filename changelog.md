# v6.2.2.25

## Added

- **'snd repair'** reinstalls every plugin file clean from the latest release
  when an install is broken. What it replaces is saved in a dated folder first;
  if any download or write fails, nothing changes. 'snd repair confirm' runs it.
  The update to this version is still done by your old updater, so if you see
  errors after it, run 'snd repair confirm'.
- A broken install (a module that did not load, or missing functions) is now
  reported once at load, pointing to 'snd repair'.
- **Personal best** ('xset pb', on by default): your fastest campaign and global
  quest at each level, shown on the CP and GQ tabs and in 'snd pace', with
  whether the current run is on course to beat it. 'snd pace best' and the Bests
  button of the statistics window list every level.  A global quest that was
  already under way when S&D first saw it is not timed.

## Fixed

- A merge that would leave out a function of the new version, or use a local it
  removed, now installs the new file as published and saves your copy.
- Timers no longer repeat an error every second when a function is missing.
- A failed download during 'snd update' no longer overwrites the 'snd revert'
  backup.
- **'snd update' no longer takes untouched files for your edits**, such as after
  copying MUSHclient to another computer or unzipping a release over an old one.
  When it cannot check against your installed version it now says so.
- A merge no longer keeps code whose declaration it had to drop, and version
  lines, a UTF-8 BOM or changed indentation no longer count as edits.
- An update that cannot download or write every module now changes none of them.
- **'snd update' and the release check** no longer fail with "GitHub answered
  HTTP 200". A check that does fail now says what was wrong.
- **Send To Back is remembered** for every S&D window, through redraws, reshows
  and reloads, until you choose Bring To Front.  'xset winreset' forgets the
  choices, for a window that is completely covered.
- The statistics window comes to the front when you ask for it, even if it is
  already open under another window.

## Changed

- **The Maze Rooms window** ('snd pwhere') can be resized from its lower right
  corner and remembers its size.  Rows that do not fit scroll with the mouse
  wheel, and a narrow window uses one column.  'xset winreset' restores the
  default size.
- **Finish estimate** ('xset eta') now works target by target: your usual fight
  time with each mob left, plus the usual travel time, times the number needed.
  A mob you have not timed uses its area's average, then your overall average,
  then a standard figure.
- The estimate now shows from your first campaign, and says 'roughly' while
  much of it is guesswork.
- 'snd pace' lists the fight times of your current targets.
- Each timed target now keeps its fight time.

# v6.2.2.24

## Added

- **Campaign time-left warning** ('xset cpwarn'), on by default at 60 and 15
  minutes, with the quest warning's sound.
- **Targets-here note** on entering an area ('xset herenote'), off by default.
- **Database backups**: 'snd backup', 'snd backup restore', and a daily
  automatic one ('xset dbbackup', on by default; 5 kept, none older than 30
  days except the newest).
- **Finish estimate** on the CP and GQ tabs and in 'snd pace' ('xset eta'), on
  by default.
- **Locked-door warning** before a walk, from maps already looked up ('xset
  doorwarn'), on by default.
- **Time to level.** 'snd grind' and the Current tab of the statistics window
  say about how many kills and minutes it takes to level in the area.
- **Daily and weekly goals.** 'snd goal daily qp 200' and the like, for quest
  points, campaigns, global quests and gold, with progress bars on the new
  Goals tab ('snd goal window') and a note when you reach one.
- **CSV export.** 'snd export history' and 'snd export grind' write your
  records to a file for a spreadsheet and show where it went.
- **'xset mob gq' and 'xset mob cp'** mark the room of a mob for global quests
  only, or campaigns only, for when similarly named mobs are different mobs.
  It works like express; 'xset mob ungq' and 'uncp' remove the mark.
- **'xback'** returns you to the room you were in before the last xrt, xcp, go
  or nx walk.
- **'xmob <name>'** lists the areas and rooms where you have seen or killed a
  mob, with counts and links to walk there.
- **'xmark near'** lists your named marks, nearest first, with links.

## Fixed

- The targets-here links go to the mob they name even after the list has
  moved.
- The database backup limits are also applied each time S&D loads, including
  with the automatic backup off.
- A restore is refused when another program has the database locked.
- The locked-door warning for 'go <n>' names the area of the room you are
  walking to.
- **'xset mob express <mob>'** works for a mob name of more than one word; the
  last word was read as a room number and refused.
- **Grinding and pace statistics on a fresh install or upgrade** are recorded
  from the first session, not only after a reload.
- **'snd grind fit' and the Best tab** no longer freeze the client in a
  well-ground area.
- **Fight times** no longer include the wait after a fight you fled, died in or
  did not finish.
- **'Fit' in the statistics window** is remembered after a reload.
- **Right-clicking a target row** while on a campaign and a global quest acts on
  the mob in the tab you have open.
- **Global quest reward summary** says the bonus quest points came from mobs.
- **Areas with no start room.** `xrt`, and the quest or target routes that use
  it, now walk to the closest mapped room in the area instead of only saying
  that no start room is defined.
- **A new walk no longer gets undone by an old one.** Sending 'xcp', 'go',
  'nx' or 'xcp 0' now drops whatever an earlier trip was still waiting for, so
  you no longer see 'execute-in-area timed out' clear your new target, or an
  old 'where' or 'hunt' run late.
- **Vidblain trips** with 'xset vidblain' on no longer time out after arriving.
- **'nx' and 'nx-' stop a maze run** ('mstep explore' or 'mstep exit') instead
  of walking while it keeps sending moves.
- **'xset level'** no longer damages the override of another area whose name
  ends the same way (e.g. 'vale' and 'carnivale').
- **'xpreview'** now reports rooms inside a maze, and names a marked maze start
  as such.
- **'ah' with no target** now just tells you so. It no longer leaves auto-hunt
  armed, which could cause a script error or a false 'Auto-hunt complete', and
  'ah' on your target now ends a running 'ht' first.
- **'xset start'** says when nothing was saved (unknown area, or your room is
  not known yet) instead of reporting success.
- **'xset mob express here'** (or a room number alone) applies to your current
  target instead of saving a mob named 'here'.
- **Switching characters** no longer leaves the previous one's targets, lists
  and campaign reroll numbering behind.
- **'snd update' typed twice** no longer starts a second update over the first,
  which could leave 'snd revert' with a mix of versions.
- **Room campaigns with common room names** build their target list with far
  fewer database lookups.

## Changed

- **The version is in every window's title bar.** You no longer need
  `snd version` to see which version you are on.
  - The main window reads 'Search & Destroy v6.2.2.24'.
  - The scan, rooms, statistics, grind and pace, settings, maze and campaign
    reroll windows show it the same way, e.g. 'SnD Scan v6.2.2.24'.
  - It follows the running version, so it changes the moment you update or
    reload.
  - The title of a rooms window opened for one mob is left as it was, so a long
    mob name does not run into the close button.

## Fixed (second audit)

- A refused 'xcp' (fighting, running) no longer cancels the walk under way.
- 'xset mob gq|cp|express <roomid>' saves the mark under that room's area.
- Switching characters drops the old destination, arrival action and gquest.
- A download that times out is now reported; door keys and 'snd update' no
  longer stall after one.
- Scan and consider tag a target in any of its candidate areas.
- 'snd stats ... week N' and 'year N' use the number.
- The statistics window redraws once per kill instead of several times, and a
  consider saves its sightings in one write.

# v6.2.2.23

## Added

- **`snd grind`: grinding statistics.** Every kill is stored with its exp, gold,
  fight time and the wait since the last kill. `snd grind` shows totals, the
  shortest and longest fight, and exp and gold per hour, then your best areas;
  `snd grind gold` ranks by gold, and `snd grind <area>` shows the average and
  deviation, the median and a histogram of fight times. Bonus exp (double exp)
  is kept apart so areas compare fairly. Exp is kept by type (normal, rare kill,
  double, daily blessing) so none of them skew the averages; `snd grind reset`
  and `snd pace reset` start the figures again without deleting anything.
  The new Best tab (`snd grind fit [area]`) slides a window of eight levels (and
  one of 800 alignment points) over the levels and alignments you actually
  played in the area and draws the exp/hour and gold/hour curve, marking the
  peak and whether it is a real peak or only the edge of what you have played;
  each kill now also records your alignment.
  Exp per hour uses base exp only, and bonus gold (daily blessing and the
  like) is kept apart so gold per hour and gold per kill show base gold too.
- **The Statistics window (`snd pace window`, `snd grind window`).** A small
  window with Current (tiles for the area you are in), Top (the best three areas
  plus yours, click one to look at it) and Pace tabs, option buttons instead of
  typed words, a Reset button, mouse-wheel scrolling, a resize grip and a Fit
  button. Bring To Front / Send To Back on right-click. It refreshes after each
  kill or finished target.
- **`snd pwhere`: the Partroxis maze in a window.** Lists the rooms in walking
  order, two columns, each with the mob that lives there. Mobs on your campaign
  or gquest are green, your current target gold, finished ones gray, and a `>`
  marks the room you are standing in. It opens only when asked; `snd pwhere
  <area>` names another listed maze.

## Changed

- **Every Partroxis mob is an express mob,** since none of them leaves its room,
  and a click on a mob's name in the `snd pwhere` window walks you to its room.
- **Partroxis campaign mobs are ordered by room.** The maze's rooms and the mob
  in each are known, so a Partroxis target is pinned to its own room (shown as
  "Room name (area key)") and the campaign list puts those mobs in the order you
  meet them, whatever their ratings or express flags. The hop count between two
  of them is the number of rooms between. A room you pinned yourself is kept.

## Fixed

- **`snd grind` did not count gold or rare-kill exp.** Gold lines with "shunned
  corpse", the Revolution's share and split shares are now counted, and
  rare-kill, daily-blessing and halved exp are handled.
- **The statistics window's footer ran off the right edge.** It now wraps to the
  window's width.
- **The `snd pace` table did not line up.** Columns are now as wide as their
  widest entry, and the rules match the table's width.
- **`xset marks list` searched for the word "list".** It reported "No marks
  match 'list'", so a player with marks carried over from before v6 saw none.
  `xset marks list` and `xset marks all` now show the full list.
- **Pre-v6 marks looked lost.** Before v6 `xset mark` could set an area's start
  room as well as name a room. Named marks carried over into `xset marks`; ones
  that only set an area's start room are listed by `xmark list`. `xset marks`
  and `xset import` now say where each kind is, and the help explains it.
- **`mstep` toward a campaign mob explored every exit instead of walking there.**
  Without a walk in progress it fell back to learning the maze. With a target
  that lives in a known room it now guides you toward that mob's room, picking
  the exit named for the next room.
- **Partroxis never read the exits when stepping without a walk.** `mstep` (and
  `mstep` auto) with no walk in progress tried every exit of every room, because
  asking the game for the exit names only happened during a guided walk. In a
  listed maze it now always reads the exits and takes the one named for the next
  room. With no target in the maze it guides you through, in order, to the last
  room; `mstep explore` still learns every exit.
- **An automatic `mstep` run stopped at a custom exit ("the exit was not taken").**
  In a maze whose rooms are named (Partroxis), the run waited for the guide to
  send the custom exit (`enter gate`), but the guide only did so after a
  listing it skips during a run, so nothing ever sent it. The run now sends it.
  If a custom exit does nothing (it is not in that room, or the game refuses
  it), S&D stops offering it there, says so, and goes by the exit named for the
  next room instead of stopping.
- **A room marked as a maze start counts as part of the maze.** If you marked
  one with `xset maze` but the mapper does not flag it as a maze, `mstep` said
  "you are not in a maze". It now treats the marked room as a maze room.
  Partroxis's entry room is a maze room too.

# v6.2.2.22

## Added

- **`snd doctor`.** One screen that checks the install: the modules match the
  plugin file's version, every module is present and loaded, the database
  passes SQLite's quick check and has no rows pointing at missing areas or
  duplicate areas, the areas list and the mapper database are there, and what
  `snd revert` would restore. It lists every setting that is not at its default,
  and tells you what to do about each failure. It lives in the plugin file, so
  it still answers when a module will not load.
- **A plugin file newer than its modules says so.** Each release stamps its
  modules with the version. When the plugin file loads and they differ, S&D
  prints one line saying to run `snd update` or reinstall, instead of a pile of
  "could not be found" errors.
- **`snd pace`.** Every target you finish on a campaign or global quest is
  stored with the time since the one before. `snd pace` shows the average,
  fastest, slowest and targets per hour, then the areas that cost the most time
  per target; `snd pace cp`, `gq` or `areas` narrows or widens it. Breaks of
  over ten minutes are not counted.
- **`xpreview [n]`.** Shows how S&D would get you to the current target, or row
  n of the list: the room it heads for, how many steps, whether it starts with a
  portal or recall, the areas crossed, mazes on the way, and a room link's near
  side. Nothing is sent to the game.
- **`xset export` and `xset import`.** Writes the areas you edited, favorite and
  long-repop areas, mob keywords and level rooms to a text file in the plugin
  folder, and reads one back on another character or install. Importing only
  adds and updates, and a base area takes only its difficulty rating.
- **`snd import mobber [file]` and `snd import loot [file]`.** Brings the data
  of mobber (mobber.db, or the older mobs.db) and the Mob Logger (loot.db) into
  S&D: where each mob was seen, each area's level range, and the keywords
  somebody set by hand. Mobber's automatic guesses are not carried over. It
  only adds, never changes what S&D has, and only reads the file you name.
- **Campaign Reroll window for Oracles.** The game numbers campaign targets in
  the order its premonition listed them, not the route order S&D's window uses.
  `xreroll` (and the premonition itself, automatically) opens a window listing
  them in the game's order, colored by difficulty (the mob's own rating, else
  its area's) with your usual pace in that area. Click a row, then Reroll.
  Colors are in the settings window ("Colors -- Campaign Reroll") or
  `xset rerollcolor <1-5|unrated> <color>`; `xset rerollwin on|off` turns the
  automatic opening off. The window closes as soon as the one reroll is used.
- **Already in Outer Space (sohtwo)? `xcp` and a bare `go` work from where you
  are** instead of walking back to the start of the zone first. Only for a
  target "in Outer Space" while standing in an Outer Space room; `go <n>` and
  `nx` still move you.
- **Express and pinned targets in an area quest show `Room (areakey)`** in the
  window and the printed list, not `? (areakey)`: the room's name is looked up
  from the mapper.
- **`xnear` finds a mob to hunt near a target that cannot be hunted** (such as
  a campaign mob). It lists the other mobs seen in the target's room whose
  keyword would not also pick the target; with none, the mobs seen closest to
  it, nearest first. `xnear <n>` auto-hunts item n and keeps your target.
- **`snd zones [mobs|rooms|level] [text]`.** Lists every area with its level
  range, how many mobs and rooms S&D has on record there, and whether it has a
  start room. Sort it, or give a word to narrow it to matching areas.
- **Favorite areas carry a star** in the window (and `[*]` in the printed list).
  `xset favstar on|off`, also in the settings window under Pathing.
- **`xset feedback on|off`** (on by default, in settings under Behavior). Bare
  `xcp` says how many dead, killed or unreachable targets it skipped, and
  `xcp <n>` says when it swapped a dead row for the next live one. Off keeps
  them quiet; failures are always said.
- `xcp <n>` writes a debug line (`dead=`, `killed=`, `override=`) so a report
  about the wrong target can be read at a glance.

## Changed

- **Database backups keep the newest five.** The dated copies a Pwar import
  makes (`<db>.pre-migrate.<time>.bak`) are pruned to the five most recent. The
  first copy, from before any import, is never removed. The file backup for
  `snd revert` still keeps one earlier version.
- **`xset speed walk` now walks.** The flag was only a note before. It is saved
  per character, and every trip that does not ask for a speed itself uses
  `mapper walkto`.
- **Duplicate area rows are folded into the real area.** When the areas table
  holds a placeholder with the same name as a real area, its keywords, kills,
  sightings and the rest move to the real key and the placeholder is removed,
  once, the next time S&D loads. Keywords the real area already has are kept
  as they were, and a placeholder with no real twin is left alone.

## Fixed

- **"No rooms found." for a quest whose room `go` could reach.** The quest code
  found the room, but searched for it under the wrong area, so the room list
  came up empty. Two things fed it a wrong area. An area can have a second
  row, made by an old keyword exception that named the area by its display name
  ("Chakra Spire") instead of its key ("chakra"), and the name lookup picked
  that row. And when the game's area name is not the one S&D has on file (the
  game now says "Wayfarer's Caravan" where S&D has "Gypsy Caravan"), the area
  stayed the display name. The quest target now takes the area from the room the
  mapper found, and the name lookup prefers the real area over a stub.
- **`xset area del` could not take an area key with spaces**, which is exactly
  what a stray placeholder area has. It takes the whole rest of the line now.
- **`ah 0` did nothing.** Only `ah0` and `aha` aborted auto-hunt; `ah 0` is the
  same now.
- **Keyword migration filed display names as new areas.** Step 4 turned every
  area name an old exception held into a placeholder area, even when a real area
  had that name. It now files the keywords under the real key and only makes a
  placeholder for a name no area has.

# v6.2.2.21

## Fixed

- **A "quest_flash_tick could not be found" error when loading.** The timer that
  flashes the quest tab named its function in the plugin file. When the plugin
  file was newer than the `snd_modules` folder next to it (a manual copy, or an
  update that stopped part-way), MUSHclient refused that timer with
  "The timer (quest_flash_timer) subroutine named quest_flash_tick could not be
  found". The timer now calls the function only when it exists, so the plugin
  loads either way. If you see it, `snd update` or reinstalling the full zip
  brings the modules up to date.

# v6.2.2.20

## Added

- **Campaign and gquest status survive a reload.** Before S&D reloads itself
  (after `snd update`, or `snd reload`) it notes whether you are on a campaign
  and whether you are on a global quest. When the new copy has loaded it sends
  `cp check` if you were on a campaign and `gq check` if you were on a global
  quest, a few seconds later, and nothing for the one you were not on. The note
  is only good for five minutes and is used once, so opening the world later
  never sends a stray check.

## Fixed

- **The xcp dead setting had its own "Behavior" heading.** It sat apart from
  the other Behavior rows and showed the heading twice. It is with the rest
  now, and a test keeps every category in one block.

## Changed

- **`xcp dead off|express|all` is replaced by a simple `xcp override`.** `xcp`
  is always lazy: it goes after live targets, and bare `xcp` picks the first
  live one. With `xcp override off` (the default), `xcp <n>` on a dead row goes
  to the first live target after row n, and says so. With `xcp override on`,
  `xcp <n>` goes to row n even when it is dead. Either way, `xcp <n>` never
  goes back to a target you killed yourself; it goes to the first live one
  after it. This also fixes `xcp dead off` still going after dead targets known
  by their area alone. `xset gqdead on|off` is the same switch, and the setting
  is in the settings window under Behavior ("xcp Override").

# v6.2.2.19

## Added

- **Which key opens this door?** When a door answers "You do not have a key
  for ...", S&D now looks it up in the Gaardian Map Archives
  (maps.gaardian.com), where mappers have recorded the locked doors of most
  areas, and tells you the key's name, what the mapper wrote about who has it
  (including whether the mob is noscan, nowhere or nohunt) and the room it is
  found in when they gave one. For example, the tower door in Fury City names
  the tower key and Philip the rat.
- It works out which door you mean from the area, the room, the direction you
  last tried, the door's name and the rooms the mapper has beside you, and it
  lists every door that still fits when it cannot tell.
- Nothing is bundled: an area's page is fetched once, the first time you meet a
  locked door there, and its doors are kept in S&D's own database. The list of
  maps is fetched once too. `xkey [direction]` asks by hand, and
  `xset doorkeys [on|off]` (also in the settings window) turns it off.
- The answer credits the Gaardian Map Archives and the mappers of each map.
- **`xmap keys [here]`** lists every locked door of the area you are in: the
  room, the direction, the door, its key and what the mapper wrote about who has
  it. **`xmap cexits [here]`** lists the custom exits (the ones that are not a
  compass direction, up or down, such as 'enter grate' or 'say glass') and where
  each leads. With `here` they show only the room you are standing in. Both say
  so when the archives have no map for the area or nothing to list.

- **Favorite areas.** `xset area edit <key> favorite on` marks an area, and
  with `xset favorites on` (also in the settings window, off by default) every
  target in a favorite area is listed first in your campaign or global quest,
  whatever route the pathing worked out. Favorites keep the route's order among
  themselves and the rest follow, with the hop counts matching the order shown;
  `xcp` therefore goes to them first. `xset area edit <key> favorite off`
  unmarks one.
- **Two mobs of one name in one area, told apart by level.** A mob can share a
  name with another in the same area (a level 18 roc in one part of Autumn, a
  superhero roc in another). `xset mob levelroom <mob> <min>-<max> [here|roomid]`
  sets the room for campaigns taken at those levels, for example `roc 1-100`
  where you stand, and `roc 201+` from the other room. A matching room is used
  like an express room: `xcp` goes straight to it. The narrowest range wins,
  other levels use the usual room, `xset mob levelroom <mob> clear` removes
  them and `xset mob levelroom list` shows them.

## Changed

- **Dead is not killed: `xcp dead off|express|all`.** A target is *dead* when
  the list shows it dead but the campaign or global quest still wants it, and
  *killed* when you finished it off yourself. A killed target is never gone
  after again. `xcp dead` says what `xcp` does about dead ones: `off` (the
  default) skips them and refuses `xcp <n>` on one, saying it is dead but still
  a target; `express` goes after dead targets marked express; `all` goes after
  every dead target still wanted. A dead *area* campaign target is always gone
  after as if it were alive. It also works on campaigns, not only global quests, and it
  is in the settings window under Behavior. `xset gqdead on|off` still works and
  means `xcp dead all|off`. `xcp 1` on a row you just killed still means "the
  next one"; `xcp <n>` on another killed row says it is already killed. This
  also fixes `xcp 1` refusing a dead first target with "all dead or location
  unknown".

## Fixed

- **'xcp' on an area campaign target nobody has met before no longer says "No
  path could be identified".** When S&D has never seen or killed the mob in
  that area there is no room to send you to, which is ordinary: it still runs
  you to the area's start, but it now says that no room is recorded yet, not
  that a path failed. With `xcp mode off` it also says nothing will look for
  the mob on arrival, and that `xcp mode qw` or `xcp mode ht` will.

## Removed

- **`snd dev update` is gone.** It pulled unfinished work from a branch, and
  it was not being used. `snd update` and `snd force update` follow releases,
  as before.

# v6.2.2.18

## Fixed

- **`xcp` right after a kill no longer waits.** It was held for up to five
  seconds for a campaign or gquest check to rebuild the list, even with
  `xset killcheck` off, when no check was ever coming. A kill SnD recognizes is
  already off the list, so `xcp` now goes straight to the next mob whether
  killcheck is on or off.
- `xcp` is still held briefly in one case only: the kill could not be matched
  to a mob and a check is on its way to correct the list.

# v6.2.2.17

## Fixed

- **`mstep exit` in Prosper's Island now walks you out to the Imaginarium
  (2010).** The links between rooms are kept, but the exit that leads back
  moves at every repop, and `mstep exit` only used directions it had walked
  since the repop: it found none, said everything was linked, and stopped. It
  now tries the exits not yet tried, those named for the next room first, and
  stops when it reaches 2010. `mstep explore` finishes the same way.
- **Partroxis:** the only way out of the maze is to hunt a mob that lives in
  the area (a cherub or grax, for example), which puts you out in the room
  before the maze. `mstep exit` there now says so, and the help says so too,
  instead of walking back to the start.
- **Recall from inside a maze.** The mapper cannot leave a maze (norecall
  stops recall and `home`, noportal stops portals, a prison is both). With
  automatic mstep on, in a maze the mapper knows as norecall (and in Partroxis
  and Prosper's Island), `recall` and `home` are now held; S&D walks out as
  `mstep exit` does, then sends it. `mstop` drops it. In Partroxis it says to
  hunt a mob instead.
- **The mapper finding no path.** S&D now reads the mapper's search output.
  When a `mapper goto` reports that it could not find a path, S&D steps in: a
  room behind a maze becomes a walk of its own, as if you had used `go`; from
  inside a maze that cannot be left, the command is held, the maze walked out
  of, and the command sent again. Nothing you type is read, and the mapper is
  not changed.
- No more `xset maze forget` needed to get `mstep exit` moving after a repop.

# v6.2.2.16

## Changed

- **The Next CP timer is in the CP tab.** It now shows as a "Next CP" tile in
  the Today section of the CP tab (with the game's counts), no longer in the
  window's information row. The setting and its behavior are unchanged.
- **One "Behavior" category in settings.** There were two, split by Quest
  Warning and Global Quest; their rows are now together under one.
- The help for the timer says where it shows.

## Fixed

- The timer no longer takes room in the information row, where it crowded the
  campaign counts and could be cut off in a narrow window.
- The settings that sat under the second "Behavior" heading (room notes after
  qw, maze guidance, automatic mstep and debug mode) were hard to find when the
  first was folded. They fold and open with the rest.

# v6.2.2.15

## Added

- **Next CP timer for Superheroes.** At Superhero (level 201) the first 10
  campaigns of a day have no wait; after the 10th has been requested, the next
  can be requested two hours after the last one, provided the previous campaign
  is completed. A new setting, "Next CP Timer (Superhero)" (off by default,
  under Display), shows "Next CP:" in the window's information row: "-h --m" for
  the first 10, then the time left in hours and minutes (2h 00m, 1h 59m,
  0h 59m ...), the seconds in the last minute, and "Ready" when it is up. It is kept for each character and starts over each day. If
  campaigns were requested before S&D was running, it uses the game's own count
  of those completed today. See `help cp timer`.
- **Check CP on Login** (setting, off by default): asks the game for `cp check`
  a few seconds after you log in, quietly, so the window's counts and the timer
  are right straight away. The game's "You cannot take another campaign for 1
  hour, 59 minutes and 27 seconds." now sets the timer, and is read whatever
  units it shows (`2 hours.`, `1 hour, 30 seconds.`, `2 hours, 00 minutes, 0
  seconds.`).

## Fixed

- **Help for the Partroxis and Prosper's Island mazes.** The "maze guide" help
  described them as mazes with a fixed order, each room leading on to the next.
  They are real mazes, with many rooms, several exits each, and exits that lead
  back. What sets them apart is that their rooms have different names, so a way
  through is found by name: to reach one room, take the exit whose room has the
  next room's name. The help now says so, covers the duplicate names ("Behind
  the Stage"), the closed doors, the Imaginarium in Prosper's Island, and that
  the same name reading is used in any maze with differing room names.
- Comments in the code say the same.

# v6.2.2.14

## Added

- **Partroxis New World, in order.** The 40 rooms after the start of the
  Partroxis maze lie in a fixed order: each room leads on to the next, and only
  the direction changes at a repop. S&D now knows that order, so a campaign,
  `go` or `xrt` to a room or mob there works without anything learned first.
  It runs you to the maze and guides you from room to room.
- **It reads the exits to pick the way.** In that maze S&D asks the game for
  the room's exit list (quietly) and tries first the exit whose room name is the
  next room's. If that was the wrong one, it tries the next exit with that name
  and keeps what it learns. The gates are taken for you. If the room you want is
  behind you, the way back is `hunt cheryb`.
- **`xset maze express`** (stand in Partroxis): marks every mob of the maze as
  an express mob, pinned to its room, so a campaign sends you straight to it.
  `xset maze express off` clears them.
- Automatic mstep follows the same order when a walk to a target is on.
- **Prosper's Superhero maze.** Every link between its rooms is known to S&D
  (the Imaginarium, 2010, is the landing and the only way out; the area is
  no-portal), so a walk there needs nothing learned first, and the exits are
  read by room name as in Partroxis.
- **The exits listing is read as the game shows it**: a door in parentheses,
  `(North) : The door is closed.`, counts as an exit with no known room name and
  is tried after the exits that match and before those known to lead elsewhere.
  Custom exit lines are read quietly too. The same reading is now used in any
  maze whose rooms have differing names, whenever the way is not already known.
- **`mstep exit` says when there is no other way out.** Once every link is
  filled in and the only way out leads back to the start of the maze, it says
  "no other non-maze exit located" and returns to the start of the maze, rather
  than stopping silently. `mstep explore` ends the same way.

The exit list is only asked for in a maze like this, and only while a walk to a
target is guiding you.

# v6.2.2.13

## Added

- **`mstep exit`**: automatic mstep for when you have no target room, such as
  while you are exping or exploring. It walks the maze until it reaches a room
  that is not part of it and does not just lead back to the start of the maze
  (the rooms you mark with `xset maze`), or a custom exit that leads out, and
  stops there. A step out to a room that only leads back to the start sends it
  back in, and it carries on.
- **`mstep explore`**: learns every connection in the maze. Whenever a step
  leaves the maze early it goes back in, until every room has been linked. It
  then says the maze has been explored and carries on as `mstep exit`.
- Both need automatic mstep turned on (`xset mstep auto`), start only from
  inside a maze, and stop for `mstop`, combat, not standing, a move that never
  lands, or 300 moves. When S&D is walking you to a target, plain `mstep`
  follows that walk as before.

## Changed

- The help for `mstep` covers the two new modes and adds a note on automation:
  it is a convenience, off unless you turn it on, and how it is used is up to
  the player. `snd settings` help now explains folding categories and the
  `help` links beside each setting.

# v6.2.2.12

## Added

- **Settings categories fold shut and open.** Click a category's name in the
  settings window to fold its settings away; click it again to open them. A
  `[-]` or `[+]` in front of the name shows which. Right-click a category name
  to fold all of them or open all of them.
- Which categories you folded is remembered between sessions, and shared by
  all your characters. Every category starts open, as before.

Nothing else about the settings changed: clicking a setting edits it, `help`
still opens its help, and the scrollbar shortens as categories fold.

# v6.2.2.11

## Added

- **Automatic mstep is in the settings window** (under Behavior). Clicking it
  works like `xset mstep auto`: the first time, it shows the notice and stays
  off until you type `xset mstep auto agree`. After that it switches on and off
  with a click.

The setting is off by default and is shared by all your characters. Nothing
about how it walks a maze has changed.

# v6.2.2.10

## Fixed

- **`go` ran you to the maze and then left the stepping to you.** The walk
  ends with your character still marked as running, and automatic mstep would
  not begin in that state. It now begins anyway, waits for the run to end, and
  then steps. It stops as before if you are in combat or not standing.

- **Automatic mstep repeated "one moment -- checking where that exit led".**
  It retried every few tenths of a second and said so each time. During a run
  it now waits silently for a move to land. Typing `mstep` yourself still
  tells you.

When `go` brings you to a maze and `xset mstep auto` is on, S&D now begins
stepping through it without a further command. If it still does not, run
`snd debug`, then `go`, and send the output.

Typing `mstep` yourself, or `mstop` to end a run, works as it did.

# v6.2.2.9

## Changed

- **`go` starts automatic mstep.** With `xset mstep auto` on, when a walk
  reaches a maze S&D now begins stepping through it at once, so you do not
  need to type `mstep`. With it off, nothing changes.

## Fixed

- **A step out of the maze could end the guidance.** When a move took you out
  of a maze room to a room that is not on the way, S&D now quietly checks
  whether the mapper has a direct path to your target and takes it. If not,
  it goes back into the maze by the exit that room shows to the maze room, and
  carries on. It tries that once per room and says nothing unless it fails.
- **Automatic mstep kept stepping when the maze part of a walk was done.** It
  went on exploring at a custom exit or an action link instead of letting the
  walk carry on. A run that began on a walk now ends when the maze part of that
  walk does, and the guide takes a custom exit (such as `camp`) itself.

# v6.2.2.8

## Added

- **Automatic mstep (`xset mstep auto`).** Off by default. With it on, typing
  `mstep` once makes S&D walk the maze for you, one room at a time, until you
  are through it or have learned all of it. `mstop` ends a run. It also stops
  when you are in combat or not standing, after a move that never lands, and
  after 300 moves in one run. Without it, `mstep` is one move, as before.
- The first time you turn it on, a notice explains that it is meant to take
  the tedium out of play you are taking part in, not for unattended or bot
  play, and that you are responsible for how you use it. Type
  `xset mstep auto agree` to accept. After that it turns on and off freely
  with `xset mstep auto on` and `xset mstep auto off`.

# v6.2.2.7

## Fixed

- **A walk could run you to an action link when a maze led there anyway.** The
  search now goes in order: the mapper's own path; then a way through a maze,
  including one that ends in a room the mapper walks to the target from; and
  only then an action link such as `kill sheriff`. Before, a link could be
  chosen first just because the room beyond it also had a learned route on.
- **The walk to a quest mob ran in circles after an action link.** After you
  did the link's action and arrived on the far side, S&D found a learned route
  back to the link and sent you through it again, over and over. Once you
  stand on a learned way to the target, S&D follows it and plans no link.

If you were stuck in this loop, `mstop`, then `go` again.

# v6.2.2.6

## Changed

- **No automatic `where` when the target is already in the room.** On arriving,
  if your `xset nx` action is a scan or consider, S&D now waits for it. When it
  shows the target in the room with you, `where` is not sent. If the target is
  not there, or the scan never answers, `where` is sent as before.

Typing `qw` still asks, whatever the scan showed.

A `where` still waiting is dropped if you start another walk or change target,
so it is never asked about the wrong mob.

## Fixed

- **Clicking the quest mob now takes you to it.** It only targeted the mob; a
  campaign or gquest row has always targeted and traveled. `xqt` still only
  targets.
- **`go` after `xq` could walk to your campaign mob.** When the quest room was
  not in your mapper, the campaign mob's room list stayed behind.

# v6.2.2.5

## Fixed

- **`snd update` stopped at "saving v... before the update".** The backup asked
  MUSHclient for a shorter pause than it allows, so the next step never ran and
  nothing was downloaded. Affects updating *from* 6.2.2.1 through 6.2.2.4.

## If you are stuck on an older version

The fix cannot run until you have it. Type this, and type it again each time the
update stops, until it says the update is complete:

    \\\CallPlugin("30000000537461726C696E67", "snd_backup_step")

`\\\` is the usual script prefix; use yours if it is different. If you have
reloaded since the update stopped, run `snd update` first.

# v6.2.2.4

## Fixed

- 'qwx <mob>' works. It was in the help but had never been wired up, so
  only a bare 'qwx' did anything. No quotes are needed: 'qwx triton cleric'
  finds 'a triton cleric'.
- 'cp c' runs 'campaign check', as the help said it did.

## Help

- Every help topic was checked against the commands. Corrected: xw (checks
  up to 12, not 5), xset speed, xmap, xrt, xmark list, nx actions, noscan,
  ms and xmobdeaths.
- Added commands that worked but were not listed, such as 'ah <mob>',
  'qw 2.guard', 'xcp 0' and 'roomnote <roomID>'.


# v6.2.2.3

## Fixed

- Quick-where no longer floods the game with 'where 2.mob', 'where 3.mob'
  and so on until the replies are all "There is no ... around here".
- Room descriptions and other long lines that arrived before the reply
  were each counted as a different mob, and each one sent another 'where'.
- S&D now sends a hidden marker before each 'where' and only reads what
  follows it. You will see nothing new on screen.
- This used to be covered up by sending 'stop' to clear the queue. That
  was removed because it could also throw away commands you had queued, so
  the extra queries are now never sent at all.


# v6.2.2.2

## Changes

- 'snd restore' is part of S&D itself. 6.2.2.0 and 6.2.2.1 kept it in a
  second plugin, SnD_Restore, which was only set up by an update. It was not
  needed: a module that fails to load leaves the plugin file, and its
  commands, running. S&D removes SnD_Restore if it finds it.
- 'snd restore' puts the saved copy back whatever state S&D is in, and no
  longer stops when the saved copy is the version you are running.
- 'snd dev update' no longer overwrites the saved release copy, and a second
  'snd update' while the first is still backing up is refused.

## Notes

- Until an update has made a backup, both commands say there is nothing to
  put back.
- If S&D's own plugin file will not load at all, no command can run; the
  saved files are named <file>.bak beside the originals.
- No other changes in this release.

# v6.2.2.1

## Fixes

- A reload after an update is no longer held back with "a route is in
  progress" when you are not on one. The room list left over from your last
  search was being counted as a route, so the update waited forever and the
  message kept coming back.
- Backing up before an update no longer freezes the client for a few
  seconds. Only the files the update replaces are saved, a handful instead
  of everything, in short slices so you can keep typing.
- 'snd force update' on the version you already run no longer replaces the
  saved earlier version with the current one.
- The recovery plugin is no longer rewritten and reloaded on every update
  when nothing about it changed.

## Notes

- The backup still finishes before any file is replaced.
- S&D still waits while you are working a campaign or quest target, have a
  target list loaded, or are fighting.
- No other changes in this release.

# v6.2.2.0

## New

- **Updates keep a backup.** Each update saves the version it replaces:
  modules as <file>.bak and the plugin file as Search_and_Destroy.xml.bak.
- **snd revert** goes back to that version when the new one runs but is not
  better. 'snd update' brings the newer release back.
- **snd restore** is for when an update leaves S&D unable to load. A small
  separate plugin, SnD_Restore, answers it even then. It acts once, and
  stands down after S&D answers its first command.

## Fixes

- S&D no longer installs an update by itself when it loads. It only tells
  you one is available; 'snd update' is what installs it.

## Notes

- 'xhelp snd revert' explains both commands.
- Save the world after an update so SnD_Restore stays in the plugin list.

# v6.2.1.0

## New

- **Turn in quest!** Once the quest mob is dead the quest tab says so, with
  the time left, in its own highlight color.
- **Tab status colors.** A tab is tinted by whether you can take a quest or
  campaign, or join an announced gquest in your level range. Set the colors,
  or switch this off, under 'Status' in the settings window.
- **Quest time warnings.** Choose the minutes left to be warned at, such as
  10,5, with your own .wav if you like. Off until you set it.
- **Quest tab fade.** The tab can fade toward a warning color over the last
  minutes of a quest. Off until you set it.

## Fixes

- After a reload, a quest mob already killed no longer shows the quest as
  ready to take.
- Switching characters no longer keeps the last character's quest.
- The quest is asked about again after a reconnect.

## Notes

- Gquests are known only from announcements seen while S&D is loaded.
- Warning sounds follow 'xset sound'.
- 'xhelp tab status' explains the new settings.

# v6.2.0.1

## Changes

- **`xcp` looks for a room first.** A target listed by area now goes to the
  room its mob has been met in most, not just to the start of the area.
- **No path, no dead stop.** When there is no path to the mob, S&D says so and
  runs you to the start of its area, so you can find the mob from there.
- **A target with no known location** no longer leaves the previous mob's
  rooms loaded for `go` and `nx`.

## Notes

- The room is chosen from your own sightings and kills. A mob you have never
  met has none yet, so S&D runs to the start of the area.
- Linked rooms count as a path, as they did in 6.2.0.

# v6.2.0

## New

- **Paths count every link.** Room links, action links and learned maze
  connections are now part of routing. A link can be anywhere on the way, not
  only at the target. At a room link S&D stops, asks you to get across, and
  carries on when you enter the linked room, or gives up after ten minutes.
  A hop count marked `*` goes through links.
- **No more mapper "could not find a path" block** on walks S&D starts. When
  the mapper has no path, S&D says so in one line, says if a path does exist
  through linked rooms, and offers a link to try the mapper anyway.
- **All windows** (main, settings, statistics, scan, room list) have Bring To
  Front and Send To Back on right-click, open in front, have a close button
  and scroll when the contents do not fit. `xset winreset` also moves the
  scan and room list windows to the top left.
- **Action links: `xset alink`.** For rooms the mapper cannot reach because
  you have to do something first, such as a kill that a custom exit cannot
  hold. Type `xset alink kill bob` where it is done: the command is sent once
  and the next room you reach is linked. Later walks take you to that room,
  tell you what to do (it is not sent for you), and carry on when you arrive.
  `xset alink delete` cancels or removes a wrong one. Separate several
  commands with `;;`. See `xhelp xset alink`.

## Bug Fixes

- **Quest end** no longer clears a campaign or gquest target you have set.
- **`gq check` on a gquest that has not started** no longer marks you as
  running it, and shows the game's reply.
- **Bare `qw`** searches for what is targeted now, not in the style of the last
  search.
- **`xset mobarea use`** choices are no longer forgotten when the other
  activity reports that it is not running.
- **`snd update`** leaves the plugin file alone when a module failed to
  download, so running it again finishes the job.
- **Window positions** moved just before disabling the plugin are kept, the
  scan and room windows stay on screen, and history and settings come to the
  front each time you open them.
- **Maze guidance** no longer raises a script error in a room with no number,
  and routes through unnumbered rooms are recognized.

## Notes

- Action links are stored in your own database; nothing needs setting up.
- Room links you already have are used by the new routing as they are.

# v6.1.0.2

## New

- **Works offline and in sandboxes.** The release zip now includes
  `areas.json` and `seed_data.lua` in `snd_modules/`. A fresh install that
  cannot reach GitHub (a sandboxed MUSHclient, or no network) loads the
  shipped base area list and starts with its areas and keywords instead of an
  empty list. The download is still tried first, so a connected install gets
  the current list; the shipped copy is used only when the download fails.

Notes:

- Existing installs are not affected: they already have their areas, and the
  seed deletes itself once it has run.
- Updating with `snd update` does not need the shipped copies, so the update
  files themselves are unchanged apart from `areas.lua`.
- If you place the files by hand, keep `areas.json` in `snd_modules/` (or
  beside the plugin file) and it is found automatically.

# v6.1.0.1

## New

- **`%t` in `xset kk`.** S&D sends the target in single quotes after each
  kill command, so an alias of your own that already quotes its argument (such
  as `13` = `cast 'web' '%1'`) got the target quoted twice. Put `%t` where the
  keyword should go and nothing is added.

Examples, with the target "missionary elven":

- `xset kk 13 %t` sends `13 missionary elven`, and your alias adds its own
  quotes.
- `xset kk cast 'web' '%t'` sends `cast 'web' 'missionary elven'` directly.
- A command without `%t` is sent as before, with the target in quotes.
- `notarg` still sends a command with no target at all.

# v6.1.0

## Bug Fixes

- **Fixed: maze guidance ignored custom exits.** Where a custom exit in your
  mapper (such as `camp`) is on the way, the guide now tells you to use it and
  sends it for you, then carries on to the target. It is checked before the
  room's normal directions.
- **Fixed: a daily blessing quest reset left the quest tab saying you were
  still waiting.** It now says you may quest again.
- **Fixed: maze exit counts were never saved**, so you never saw "2 of 4
  exits linked" and `mstep` could not tell when a room was finished. `xset maze
  forget` now drops the counts too.
- **Fixed: `nx` typed just as a walk started sent the same walk again.** It is
  now ignored for a few seconds; `go` always sends.

Fixes contributed in GitHub #25:

- Gquests won by someone else, or canceled for too few players, are now
  noticed.
- A room campaign is no longer read as an area campaign because one target
  shows an area name.
- Room targets no longer point into noquest areas, and gquest targets across
  the whole level range are listed.
- Routes see map changes made since S&D loaded.
- `mobdeaths here` typed by hand is stored, and new runs add to the levels
  already known.
- `cp check` and `gq check` no longer show stray "You entered:" lines.
- noexp is read from the game after a load. Automatic noexp only acts when you
  have set a TNL cutoff.
- Mob names saved by S&D 5 with scan flags are cleaned once. Nothing is
  deleted.
- Rook Order leaders in Avian Kingdom are given their own names as keywords.
- A callback that is not a function, passed to `execute_in_area`,
  `execute_in_room` or `set_xcp_arrival_action`, is reported once instead of
  silently doing nothing.
- A quick-kill command ending in `notarg` passes `Execute` only the command.
- The hunt trick, the stone giants and the keyword changes are under "Hunting
  and keywords" below.
## Notes

- A custom exit has to be saved in your mapper for the guide to see it.
- A custom exit that only leads a longer way round is not used.
- It is sent only while you are standing and out of combat, and once per room;
  after that, `mstep` or the command itself.
- A custom exit with a `wait()` in it is not sent; S&D tells you the
  `mapper goto` that runs it.
- The other kind of quest reset leaves about a minute; that still counts down.
  After any reset S&D asks the game how long is left.

## Hunting and keywords

- **Fixed: the hunt trick said "Hunt trick failed" when your target was in your
  own room.** `hunt` answers "<mob> is here!" for every mob of that name in
  the room, so a target standing among namesakes looked like all the others.
  When the trick has run out of same-named mobs elsewhere, it now says the
  target is very likely in this room, one of the N here. It is not certain, but
  it is by far the likeliest. (From GitHub #25.)
- **Fixed: the Mountains of Desolation stone giants shared one keyword.** Every
  "a Stone giant <name>" was guessed as `stone <name>`, so targeting one found
  whichever giant came first. They are now `giant girl`, `giant chef` and so
  on. (From GitHub #25.)
- **Changed: guessed keywords stop at a hyphen or apostrophe.** A con line
  shows the name (`A Hairy Half-Griffon`), not the keywords, and each area's
  builder wrote them their own way: `half-griffon`, `half griffon` or
  `halfgriffon`. Keywords match by prefix, so `half` finds all three. A name
  like `Dra'ork` gives `dra`. A one-letter first part (`t-rex`) keeps the whole
  word. Keywords you set yourself are never touched. (From GitHub #25.)
- **`xset kw fix` is retired.** It rewrote stored keywords into the whole
  hyphenated word, which stops working for mobs whose builder left the hyphen
  out, and it no longer runs on load. Keywords it already rewrote are left as
  they are; a keyword that does not work is set with `xset kw`.

## Window and commands

- **Fixed: names were cut far too short in a font that is not fixed-width**
  (GitHub #20). Mob names, keywords, destinations and the other areas of a
  target were cut to a number of characters worked out from the width of a
  "W", which in such a font left more than half the column empty. They are now
  cut to the width they actually take.
- **`xmap <roomID> [walk|run]` works without `move`** (GitHub #19). The old
  `xmap move <roomID>` still works.
- **New: `xset ascii on`** (GitHub #18). If your font lacks the lines, long
  dashes and arrows S&D uses in help, the changelog and messages, and shows
  boxes instead, this prints plain `-`, `=` and `->`. Off by default.

# v6.0.9.2

## Bug Fixes

- **Fixed: `smartscan target` ignored your target on a plain `scan`.** 6.0.9.1
  only narrowed a scan when you typed a name.

With `xset smartscan target`:

- `scan`, `qs` and the arrival scans look only for your current target.
- `scan shu` looks for that name instead.
- With no target, or a target tagged noscan, `scan` shows everything.
- A direction (`scan n`, `scan here`) is never narrowed.
- With `xset scanremember on`, `scan` repeats your last name, ahead of the
  current target.

# v6.0.9.1

## Bug Fixes

- **Fixed: `smartscan target` narrowed scans that had no target.** It now applies
  only when a scan is sent for a target (`scan <name>`, `qs`, or the smartscan
  arrival action). A plain `scan` is a normal scan.

With `xset smartscan target`:

- `scan shu`, or `qs` with a target chosen, shows only that target.
- `scan` on its own, or in a direction, shows everything there, even while you
  have a target chosen. Targets are still tagged; only `highlight` mode lights
  them up.
- With `xset scanremember on`, a plain `scan` that repeats your last name counts
  as scanning for it.

# v6.0.9

## New

- **The scan window is its own switch: `xset scanwin on|off`** (or "Scan Window"
  in settings), and follows `xset smartscan`. It lists each direction with what
  is there underneath, counts like entries (`x2`), shows flags in the game's
  colors and doors, can be resized and scrolled, and clears when you leave the
  room. Every scan opens it, saying "No targets visible." when there are none.
- **`scan <name>` makes that name the target for the scan.** Partial words and
  any capitals match: `scan shu` finds Shuazi and a shunned guy.
- **`xset scanremember on`** makes a plain `scan` repeat the last name you
  scanned for; **`scanclear`** forgets it.
- **`xset scanhide on`** keeps scans out of the main window while the scan
  window is on.
- **`xset scancolor <color|default|off>`** sets the highlight behind targets.
- **The room list window can be resized** and shows each room's area.

## Changes

- **Only `smartscan highlight` highlights.** `target` lists the matches plainly.
- **Updates keep your own code changes.** Your edits are backed up and merged
  with the new version; a function that cannot be merged is saved and you are
  told. This takes effect from the update *after* this one, since this update is
  run by your old version: if you have edited S&D's files, copy the plugin
  folder first.

## Bug Fixes

- **Fixed: global quests were not recorded correctly.** Wins and finishes (a
  finish after someone else won was counted as a failure), their rewards and the
  QP for each mob are now recorded, including mob QP from a gquest you lose.
  `gq info` no longer changes your campaign's reward figures, and reloading
  during a gquest no longer restarts its record.
- **Fixed: `qw` finding a mob in another of its possible areas** did not switch
  the target to that area.
- **Fixed: a short freeze after `qw`** when some same-named rooms had no path.

# v6.0.8

## New

- **`xset scanplayers on|off`** (or "Show Players on Scan" in settings) shows or
  hides players, the `(P)` / `(Player)` lines, in scans.
- **`xset smartscan <target|highlight|window|none>`** chooses what a scan does:
  your target only, everything with targets highlighted (default), everything
  with a window listing where your target is, or nothing at all. Also in
  settings.
- **Scans show everything and highlight your target.** Players, other mobs and
  other directions are no longer hidden, and `qs` now sends a plain `scan`.
  Campaign, gquest and quest mobs, and a mob you named with `qw` or `ht`, are
  tagged and highlighted. The `con` that smart scan runs for a hidden mob lists every
  mob too.
- **The room list window closes when its campaign, gquest or quest is over.**
- **Extra levels for an area: `xset area edit <key> include <level|min-max>`.**
  Room campaigns and gquests then also look in that area at those levels,
  without widening everything in between. Prosper's Island includes 200-201 out
  of the box, so its theatre rooms (Back Stage and the rest) show up again.
  `include` replaces `xset area edit <key> max`.
- **`xset index areas resetlevels`** puts every area's level range back to what
  the game says and removes your `xset level` and `include` settings, listing
  them.
- **`xcp`, `go` and `nx` run you to your marked maze start.** Mark where you want
  to begin with `xset maze`. When a target is in that maze (its room has the
  same name as the start, or the mapper has no path to it), one command takes
  you there. Before, you were sent to the area entrance or to a room the mapper
  could not really reach.
- **Room list window.** `xset roomwin on` (or "Room List Window" in settings)
  keeps the rooms of the current search in a small window: `>` marks the room
  you are headed to, `+` the ones you have visited, and clicking a room goes
  there.
- **Better order for same-named rooms.** Most likely first, as before; equally
  likely rooms are now ordered by the shortest way through them from where you
  stand, instead of by room number.

## Changes

- **Updates follow releases, not the main branch.** `snd update` and the
  automatic "new version available" banner now ask GitHub for the latest
  published release. It is an update only when that release's version is
  greater than yours, and every file (modules, manifest, plugin) is then
  downloaded from that release's tag. Before, both read `VERSION` and the
  manifest from `main`, so anything pushed there reached every player who ran
  `snd update`, finished or not. If GitHub can't be reached, nothing is
  updated. `snd force update` re-downloads the latest release.
- **`snd dev update [branch]`** pulls from `main` by default, or from a branch
  you name, so work in progress can be tried without a release.

## Bug Fixes

- **Fixed: `xrt` / `xrun` could not route into Vidblain.** The Vidblain check was
  given an area key (or nothing, for a mark) where it expects a room id, so
  `xset vidblain` never took effect for `xrt`, `xrun`, or marks inside Vidblain.
  It now checks the destination room. Note the setting still only applies below
  the portal level set with `xset vidblain level`.
- **Fixed: `xrt start` and `xmap move <id> walk` failed** ("The mapper goto
  command expects a room id"). Walking without portals now uses
  `mapper walkto <id>`; running is a plain `mapper goto <id>`.

# v6.0.7

## New

- **`mstep` says what it learned and where it is going.** Each `mstep` move now
  reports the two rooms it linked and how many of the room's exits are linked
  (`Fog A (10) -n-> Fog B (11). 1 of 3 exits of Fog A linked.`). S&D stores how
  many exits each maze room has; once a room leads to that many different rooms
  all its exits are linked, and `mstep` walks through it to the nearest room
  that still has exits to learn. When every room it can reach is fully linked it
  says so as soon as the move that links the last exit arrives, and `mstep`
  then stops until the area repops.
  An area can repop while you are elsewhere, so if a move along a remembered
  direction lands in a different room than before, S&D takes that as a repop:
  it forgets all the directions, keeps the room-to-room connections, and says so.
- **Check after each kill is optional.** `xset killcheck on|off` (also
  "Check After Each Kill" in the settings window) decides whether S&D sends
  `campaign check` / `gquest check` after every kill. On by default, as before.
  Off sends nothing; type `cp check` / `gq check` or click `ref` when you want
  one.
- **Maze guidance.** In an Aardwolf maze a room always leads to the same
  rooms; only which direction goes where changes when the area repops. S&D now
  learns that as you walk: each single step out of a maze room is saved as a
  connection, and its direction is remembered until the area repops. When the
  mapper has no path to a target but the learned connections show a way
  through a maze, S&D runs you to the maze, tells you the next room at each
  step, and carries on to the target once you are out. `mstep` moves you one
  room (the known direction, or one not yet tried) -- S&D never walks a maze by
  itself. `mstop` ends the guidance, `xset maze guide on|off` switches it,
  `xset maze links` shows what has been learned, `xset maze forget` drops an
  area's connections, and `xset maze export` / `xset maze import` save them to
  a text file and add them from one, so connections can be shared. A move that cannot be told apart from another
  (typed ahead, fleeing, recalling, a speedwalk...) teaches nothing.

- **A statistics window and statistics tiles.** The quest tab, and the campaign
  and global quest tabs while nothing is under way, now show **Last**, **Today**
  and **Since** sections as tiles, each under a rule and rolled up or down by
  clicking its name. *Since* can be reset without deleting any history. The
  bottom status bar is gone. `snd stats win` or `snd history win` (also the
  **hist** button and the right-click menu) opens a window with the same tiles
  for each tab, in full, even during a campaign or global quest. Without `win`
  those commands print text as before. A **Main Window Statistics** group in
  settings chooses which sections and which kinds of figure the main window
  shows. Lucky and bonus QP and the quest target are now recorded for the quest
  statistics.

- **A settings star.** A `*` at the left end of the window's title bar opens the
  settings window, instead of right-clicking for the menu.

- **Command buttons.** The old button row is back under the title bar: `xcp`,
  `go`, `kk`, `nx`, `qs`, `qw`, `ht`, `ref` and `hist`, each with a
  left-click and a right-click action (hover for what they do). `xset buttons
  off` or **Command Buttons** in settings hides them.

- **Global quest options.** `xset gqnearest` sends `xcp` to the closest room a
  mob has been recorded in. `xset gqdead` lets `xcp` go after a mob the game
  lists as dead: it runs `where` once, flags the mob `[repop]` if it is not
  there, and asks again when the area repops while you stand in it. A mob a
  `gq check` shows dead is also tagged `[repop]`: out of its area, the next
  tick lists it alive again; in it, the game's area repop message does. Areas
  that take longer are marked with `xset area edit <key> longrepop on`.

- **Tag markers and a unique tag.** `xset mob unique <mob>` (or the row menu)
  marks a mob that no other is named like. The window and the printed list
  show `UQ` beside it, and `NS`, `NW` and `NH` for noscan, nowhere and nohunt;
  hover a row to read them. It is a cue only and does not change the route.

- **Info bar.** A `NoExp` flag shows while the game's noexp is on, and the TNL
  cutoff buttons (`-`, value, `+`, `Off`) are always shown, so the cutoff can be
  changed at any point in a remort.

- **Smaller additions.** `xset cpalias <word>` gives `cp check` your own short
  command. `xset qwnotes on` prints a room's mapper note in full after `qw`.
  `xset cols mob <25-75>` sets the mob name's share of the row. Every on/off
  and cycling setting has a **help** link to its `xhelp` topic. Rows in the
  window show the area beside a long room name. `xset kw restore` puts back
  missing built-in keywords.

- **Smarter area lookup for campaign and global quest mobs.** A target that fits
  several areas is now one row, not one per area. S&D takes every area with a
  room of exactly that name (or area of that name), looks for the mob itself in
  them whatever the room, and ranks them: seen in a room of that name, then
  kills, then sightings, then a keyword, then whether your level fits. With no
  record anywhere every area stays possible. The best area is the row; the others
  sit behind a **[+]** marker (click it to open the list) and in the printed list
  as `also:` links. Click one to go there, or right-click it, or the row, and
  choose **Not this area (never)** to strike it off that mob for good.
  `xset mobarea strike|restore|list|use` does the same by command.

## Changes

- Dead room targets keep their room, so `xcp <number>` and clicking a row go
  there whatever the last check said, and a successful `where` marks a gray mob
  alive again.
- Keyword guesses for long names always keep the last word (the noun), and a
  hyphenated word is never cut part way.
- Kills and re-checks no longer renumber the list: the order is kept unless a
  new target appears or the routing settings change.
- A finished quest returns the window to the campaign or global quest tab it
  took over from.
- The quest tab's tiles, the info bar and the settings window are restyled;
  the Quest Cooldown color, which did nothing, is gone.

## Bug Fixes

- **Fixed: an extended global quest ending was not recognized**, leaving its
  mobs listed afterwards, and a campaign ending re-printed the old global quest
  list at every check.
- **Fixed: the search after killing one of several of the same mob never ran if
  you were still fighting a second later.** It now runs once you stand up.
- **Fixed: `snd migrate confirm` could wipe the built-in keywords.** The Pwar
  import now replaces keywords mob by mob and keeps the rest; `xset kw restore`
  repairs an install that already lost them.
- **Fixed: `snd migrate confirm` committed its deletes before reading its
  sources**, so a mapper database under another name or a bad Pwar file wiped
  mob data. It is now all-or-nothing, backs the database up first and keeps
  kill counts.
- **Fixed: the first-install seed never applied and the areas file never
  downloaded**, so a new install had no keywords or area ranges.
- **Fixed: a replaced global keyword was added again, so the oldest kept
  winning.**
- **Fixed: switching character left the previous one's settings and history
  timings in memory.**
- **Fixed: a downloaded plugin file replaced the old one unchecked.** It is now
  installed only if complete, with the old file kept as a backup.
- **Fixed: success reported after a write that failed** (mob flags, express,
  maze, area delete, settings).
- **Fixed: quick-where acting on stale state** -- an unanswered `where`
  restarting minutes later, a hidden `stop` that could drop your own commands,
  and names over 30 characters not matching.
- **Fixed: gquest loading, kill matching and `xcp` during a list refresh.**
  Kills are matched to the mob last damaged (global quest kills give no XP
  line), an unmatched kill no longer guesses, and an `xcp` typed while the list
  updates runs on the new list.
- **Fixed: list rebuilds corrupting target state** -- old kill marks laid over a
  fresh check, the shared campaign/area type, and the current target losing its
  place when the list was re-sorted.
- **Fixed: the campaign tab kept showing a level after its 168 hours ran out.**
- **Fixed: Outer Space mobs showing as unknown or in the wrong half of the School
  of Horror.** A campaign or global quest target that lives in Outer Space
  (`sohtwo`) is now sent to `sohtwo`, not listed under both `soh` and `sohtwo`
  with no route. The area's start room is 30784 and its level cap 201 (a range or
  room you set yourself is kept).
- **Fixed: lost built-in keywords come back once on upgrade.** An earlier migration
  could drop the built-in keywords (Outer Space mobs among them). They are now
  restored once, keeping every keyword you have, and a keyword you delete later
  stays deleted. `xset kw restore` also no longer fails as a whole when one area
  is missing from the database.
- **Fixed: `mstep` stuck on "waiting for the last move to arrive".** `mstep`
  no longer watches the commands you type or other plugins send. It knows the
  room and the exit it chose, so it sends the move and learns where it led
  whatever else is sent around it (only a fight or stun spoils that). The only
  wait left is for its own move to arrive, for at most five seconds.
- **Fixed: `cp reroll <n>` refusing with "Can't confirm slot".** The premonition
  list pads slots 1-9 with a space, so only slots 10 and up were recorded. A
  reroll also changes a slot, and the new list is now taken over, so the next
  reroll translates against the campaign as it stands.
- **Fixed: the window opening where MUSHclient could not show it.** A saved position
  outside the output area (a smaller screen or window, or a damaged setting)
  left the window unreachable, and MUSHclient could report it as out of bounds.
  The window is now shown at the nearest edge without losing the position you
  saved, and S&D says so once. A damaged saved size can no longer make a window
  too small to grab, and the settings and statistics windows always open on
  screen.
- **Fixed: layout faults in the window** -- swapped red and blue in built-in
  colors, a background hotspot taking row clicks, a rolled-up window painted
  over, auto-expand overflowing, the wheel not reaching the last rows, and
  the color picker preselecting the wrong color.
- **Fixed: loading took seconds on a long history** (a quadratic query run on
  every load).

# v6.0.6

## Bug Fixes

- **Fixed: `xcp` ignored a configured `xset rlink` for a room-named campaign
  target, and for an express target whose room wasn't flagged as a maze.**
  `go_to_current_target` ('go') has always honored any configured link
  unconditionally; `xcp_goto_target` only ever checked one for an express
  target, and only when the mapper's own data flagged that room as a maze
  room — a room-CP target never checked at all, and an express target
  behind some other kind of obstacle (a locked door, a portal-only room)
  with a genuinely configured link still got ignored. Both routes now check
  for a link first, unconditionally, before falling back to the area
  entrance — matching what `go` already did.

- **Fixed: `go`/`go <N>` also ignored a configured `xset rlink` — the case
  that matters most, since it's what actually runs for every real `go` once
  `xcp`'s own arrival search has populated the room list.** The link-aware
  routing in `go_to_current_target` only ever covers the case where that
  list is still empty; in normal play (`xcp` → arrival search populates the
  list → `go`) it never is by the time `go` runs, so the indexed branch —
  which walked straight to the destination with no link check at all — is
  what every real `go` took. Same fix as above: check for a link first,
  unconditionally, before walking straight there.
  Reported upstream with a full root-cause writeup and a working PR by
  **tonybustamante**.

- **Fixed: `xcp` could report "no reachable targets" right after switching
  to a campaign or gquest that still had live ones.** Finishing one of two
  simultaneous activities (a gquest completing while a campaign is still
  running, or vice versa) already moved the miniwindow's tab focus to
  whichever was still active — but `main_target_list` and `current_activity`
  stayed pointed at the one that just ended, so `xcp` kept iterating its
  now-empty list. Ending either one now rebuilds the target list for
  whichever is still running, the same way switching to its tab by hand
  already does.

- **Fixed: `nx` could bounce between the same two rooms forever, or claim a
  detour that never happened, when a campaign/gquest target had several
  same-named rooms.** The automatic quick-where that fires on `nx`/`xcp`
  arrival re-searches the target's own mob, and that re-search always reset
  `nx`'s position back to room 1 — discarding all progress every single
  arrival, on any list with duplicate room names. It was also
  indistinguishable from a genuine detour (searching some *other* mob mid
  navigation), so it printed a spurious "Nav saved — type 'xcp' to resume"
  for a navigation that was never interrupted. This kind of self-search is
  now recognized for what it is: when it resolves to the exact same room
  the list was already on, `nx`'s position is kept instead of reset, and no
  detour is recorded. (A same-room-set re-search that gets re-sorted by the
  arrival scan/con action — moving that room to a different position in the
  list — falls back to the ordinary reset rather than risk pointing `nx` at
  the wrong room.)
  Reported by **Obyron** (an 11-room list bouncing `nx` between the first
  two rooms) and **Cephrael** (the spurious "Nav saved" and a hunt/where
  cycle that never progressed).

- **Fixed: a campaign mob whose area S&D guessed wrong could stay listed
  and "alive" after being killed, with `xcp` routing back to it until a
  manual `cp check`.** The local kill match can occasionally resolve an
  ambiguous mob or room to the wrong area, or miss a kill the damage
  tracker never saw; nothing after that resynced against the server's own
  list short of the player typing `cp check` themselves. A campaign kill
  now also queues a background `cp check` shortly after, self-healing
  anything the local match got wrong the same way it already does for
  gquest kills.
  Reported by **Obyron**.

## New

- **`cp reroll <n>` now sends the number the game actually means.**
  Oracles' premonition skill rerolls one campaign target by its position in
  the game's *original* numbering — not the route-optimized order S&D
  displays the list in, which routinely disagrees with it. `cp reroll <n>`
  now translates `<n>` automatically, using the numbered list Oracles are
  shown on taking a new campaign. If S&D can't confirm the translation, it
  refuses rather than guessing, and shows you the original numbered list so
  you can read the right number off yourself. `campaign reroll <n>` (the
  full word) is a deliberate escape hatch that is never translated.

- **Right-click a target list row for its own settings.**  Every per-mob and
  per-area command S&D has — nohunt, nowhere, noscan, levelok, difficulty,
  express — used to be CLI-only, and assumed you were standing in the
  target's own zone. A right-click on any row now opens a menu of the same
  settings, scoped to that row's own mob and area regardless of where you
  actually are. Campaign rows also get a premonition reroll option.

# v6.0.5

## Bug Fixes

- **Fixed: the quest tab flashed for events that had nothing to look at.**
  Any quest event mid-campaign or mid-gquest — a new target, a kill, the
  quest ending — flashed the quest tab, not just the cooldown becoming ready
  again. Only a `ready` transition actually means something worth switching
  to eventually; the rest are just data updates. Only `ready` flashes now.

  Requesting a quest yourself while mid-campaign/gquest also used to only
  flash, the same as a passive event — but that's a deliberate action, not
  something happening in the background, so it now switches straight to the
  quest tab instead, the same way `xcp` earns the tab by navigating there.
  It stays there until you switch back yourself, or `cp check`/`gq check`
  does — both are a deliberate look back at the campaign/gquest, so both
  return the tab to it.

- **Fixed: hunt trick (or `where`) could fire on its own for an express
  mob.**  `xcp mode ht`/`qw` auto-fired on arrival however `xcp` got you
  there, including an express jump — but an express room is a remembered
  kill spot, not a guess the way a campaign-named or area-entrance room is,
  so nothing should hunt or `where` the instant you land there. `xcp` on an
  express mob now only walks you to the room and loads it as your target.
  If the mob is not there, run `ht`/`qw` yourself, or use `nx` to cycle the
  other rooms sharing that name — `nx` is the one place that does still
  fire the `xcp mode` action automatically, since reaching for it at all
  means express guessed wrong.
  Reported by **Selitos**.

- **Fixed: switching to `xset win tabs single` could leave no way back.**
  The right-click menu's checkable items (Single Tab, Auto-Expand List, Show
  Campaign/GQ Tab) used WindowMenu's checked-item marker to show a tick —
  which rendered as a grayed-out, unclickable entry instead, in at least one
  player's MUSHclient.  Once a setting became checked, the one menu item
  that could un-set it stopped responding to clicks at all — for single-tab
  mode specifically, that meant no way back to multiple tabs from the menu.
  Every one of those items now names the action a click performs directly in
  its label ("Show All Tabs" / "Show Single Tab Only", etc.) instead of
  relying on a checkmark — the same safe pattern the window's own
  show/hide toggle already used without issue.  `xset win tabs multi`
  (typed) was never affected, and still works either way.
  Reported live, with the exact symptom ("grayed out instead of ticked")
  that pinned it down.

- **Fixed: turning `xset express` off and back on could resurrect mobs
  already killed in between.**  Rebuilding the target list — which toggling
  express does, but so does anything else that calls it — reads from the
  last real `cp check`/`cp info` (or the gquest equivalents), which does not
  know about a kill made through the plugin since then; a kill only ever
  marks the in-memory list, with no way back into the check data it was
  built from. A rebuild now carries forward anything already marked dead
  (and a lower gquest kill count, for a multi-count entry) onto the fresh
  list, matched the same way a kill is recorded in the first place.

- **Fixed: an express target behind a maze room ignored a configured
  `xset rlink` and always routed to the area entrance instead**, even with
  the custom mapper exits (`cexits`) needed to actually reach it, and even
  though `go`/`qw` could already get there through the same link.  `xcp`'s
  own navigation never consulted a configured link for a maze room, only
  `go_to_current_target` did.  It now tries the link first, the same
  two-hop way `go` already does — to the link's near side, then attempting
  the real target room, which succeeds when `cexits` give the mapper a
  genuine path through what would otherwise be an untrustworthy maze — and
  only falls back to the area entrance when no link is configured.
## New

- **The default express kill-count threshold is now 3, up from 2.**  Express
  is meant for a mob you can confidently point at one specific room; 2 kills
  in the same room was flagging some mobs express too eagerly. Still fully
  configurable with `xset express <number>` — this only changes what a fresh
  install, or a character who never touched the setting, starts with.

- **`xset mob unexpress <mob>` — remove express from one mob without
  clearing everything else.**  The only prior way to remove express from a
  single mob was `clearflags`, which wipes every other flag and the
  difficulty rating along with it. `unexpress` forces express off and clears
  its pinned room, leaving everything else untouched — and unlike running
  `xset mob express` again, it always turns it off rather than toggling
  (which only undoes a set made from the same zone it was set in).
  `xset mob priority`/`unpriority` are gone: they set/cleared the same
  pinned-room data `express` already writes, nobody used them on their own,
  and `unpriority` alone could silently strip an express mob's destination
  room while leaving express on. `express` is now the only thing that ever
  sets a pinned room.

- **`xset win tabs single` — one tab instead of three.**  Collapses quest,
  CP, and GQ down to a single tab that always shows whichever is currently
  active, instead of three you click between.  `xset win tabs multi` goes
  back to the usual three; bare `xset win tabs` reports which you're in.
  Also available from the right-click menu.  Finishing a campaign or gquest
  while the other is still running moves the tab to what's still active
  instead of leaving it on a now-empty one — true in multi-tab mode too, but
  it's what makes single-tab mode actually track the active activity rather
  than getting stuck.  A quest event with no separate quest tab to flash
  flashes the one tab you have instead.

- **`snd changelog auto [on|off]` — turn off the automatic notice on
  update.**  On by default, same as always: the changelog since your last
  version shows once, automatically, the first time a new version loads.
  Turning it off doesn't lose anything — `snd changelog`, run by hand, still
  shows everything since the version you actually last saw, even after
  several updates went by unannounced.

# v6.0.4

## Bug Fixes

- **Fixed: `xcp mode ht` could cancel its own `where` the moment a hunt
  trick had escalated past the first same-named mob.**  Arriving at the
  target sends `where` to pin down the exact room, then cleans up any of the
  hunt trick's own leftover `hunt N.mob` replies still queued server-side by
  sending `stop` — but `stop` clears the whole pending command queue, not
  just hunt commands, and it ran *after* the `where` had already gone out.
  So any hunt trick that took more than one try — several mobs sharing a
  keyword, ordinary and unremarkable — sent `where`, then immediately
  canceled it. The cleanup now runs first.
  Reported by **MiSolo**, who traced it to the exact line.

- **Fixed: `xcp` could silently navigate to the wrong activity when running
  a campaign and a global quest at the same time.**  There is only the one
  navigator for both, and it acted on whichever was checked most recently —
  which is not necessarily the one you meant, and could change in the
  background (a gquest kill re-checks the gquest on its own).  `xcp` now
  notices when the tab you're looking at disagrees with the one it was about
  to act on, and switches to match before doing anything, saying so out
  loud.  Only applies when both are actually running; a single active
  campaign or gquest is unaffected.

- **Fixed: the "Today" campaign count in the miniwindow only updated if you
  ran `cp check` by hand while between campaigns.**  Aardwolf only includes
  "You have completed N campaign(s) today" in `cp check`'s response while
  you are not currently on one — actively working a campaign never showed
  it at all, no matter how many you finished.  Completing or quitting a
  campaign now triggers that check itself, right after the moment it lands
  you between campaigns, instead of leaving it to chance.
  Reported by **Spoke**.

- **Fixed: `xset win max/expand` and `min/collapse` didn't do what they were
  documented to.**  Both actually flipped `list_display_mode` — whether the
  target list auto-grows to fit its content or scrolls at a fixed height —
  a real, separate setting already exposed on its own via the right-click
  menu's "Auto-Expand List" entry.  Neither form ever touched the window's
  own height, despite the help text promising a collapse to "its normal and
  minimized state."  `min`/`collapse` now rolls the window up to just
  beneath the tab and TNL bar and remembers the height it was at;
  `max`/`expand` restores it.  A manual drag-resize clears the rolled-up
  state, and both survive a plugin reload.
  Reported by **Crowley**.

- **Fixed: a room-name CP/GQ match could ignore an area's real level range
  entirely, treating it as 1-201.**  Migrating mob or keyword data ahead of
  an area ever being indexed creates a placeholder row for it — just a key
  and a name, to satisfy a foreign key — with no real level data, so the
  database's own default (1-201, wide enough to filter out nothing) is what
  ends up stored.  Those placeholders are marked so a later index could fill
  them in, but `xset index areas` skipped every area whose key already
  existed, placeholder or not — even though the level range it needed was
  sitting right there in the game's own answer to the command it had just
  sent.  It now fills in a placeholder from that answer instead of skipping
  it; a genuinely complete row (from `areas.json`, or an earlier index) is
  still left untouched.  Existing installs: run `xset index areas` once to
  fix any placeholders already sitting in your database.
  Reported by **Obyron**, who had a level 10 campaign for 'the behir' in
  'Cell' come back with Horath — a level 150+ area — listed ahead of New
  Thalos, because every candidate area's stored range was 1-201.

- **Fixed: an express campaign or gquest target routed to the area entrance
  whenever the area had a maze anywhere in it, even nowhere near the
  target.**  The check was "does this area contain a registered maze room",
  not "is the target's own room one" — so a target well before a maze got
  the same fallback treatment as one behind it. Only a target whose own room
  is flagged with `xset maze` is affected now; everything else routes
  straight there as normal.  See `xset maze` and `xset rlink` in `xhelp` for
  how the two work together — `xset rlink` is what to use when a target's
  specific room really is behind a maze and you want it reached directly.
  Reported by **Cephrael**.

- **Fixed: the quest tab could steal focus from an in-progress campaign or
  global quest for no reason.**  Any quest-related GMCP update forced the
  miniwindow to the quest tab — including the ones that are pure background
  bookkeeping, like the quest cooldown timer simply reaching zero again, with
  no action from you.  That now only switches tabs when you are not
  currently mid-campaign or mid-gquest; being on either leaves your tab
  alone.  Reported by **Selitos**.

- **`xcp` now brings the miniwindow tab with it.**  It already retargeted to
  the next campaign or gquest mob after a kill; the visible tab did not
  follow, and could be left showing quest — including from the fix directly
  above.  Every `xcp` navigation now switches to the CP or GQ tab to match
  what it is actually working.  Reported by **Spoke**.

- **`xhelp xg` described the wrong thing.**  It said `xg refresh` redraws
  from memory and `xg reload` resets window layout.  Neither is what the
  aliases actually do: both act on whichever of campaign or gquest is
  running, `refresh` re-sending the check and `reload` the fuller info
  request — real trips to the game, not a local redraw.  Corrected, and
  cross-referenced from the new [R] button below, which is the same
  `reload` action as a click.

- **Fixed: mob names with a hyphen or apostrophe could get a keyword that
  does not include it.**  `half-griffon` could end up with a stored keyword
  of just `griffon`, `y'atora` could lose the apostrophe — and Aardwolf
  treats both characters as literal, so the shortened keyword simply does
  not match.  The keyword guesser itself was already fixed for this a while
  back, but a stored keyword always wins over a fresh guess, so every mob a
  player had already met kept the old, broken keyword regardless.

  On first load of this version, any stored keyword that looks like a fossil
  of the old bug — the mob's name has a hyphen or apostrophe, the stored
  keyword doesn't, and generating it fresh today would produce one that does
  — is corrected automatically, and reported.  Deliberate overrides that
  genuinely omit the character are left alone.  `xset kw fix` repeats the
  same check by hand, for anything set since.

  Reported by **Crowley**.

- **`snd update` reloaded twice.**  Modules and the plugin file are fetched by
  two independent paths, and both reloaded: the module path reloaded as soon as
  the last module landed, and replacing the plugin file reloads on its own.  A
  release that changes both — which is most of them — therefore reloaded twice.

  The visible half was the noise.  The module reload is scheduled a second out
  while the plugin file is still downloading, so it could restart the plugin
  with that download still in flight and lose the new plugin file altogether —
  leaving the version banner offering an update that had, from your side, just
  been installed, on every run.  Now only one path reloads: the modules hand
  theirs to the plugin-file check, which either replaces the file and reloads
  for both, or hands it back.  A module-only update still reloads, including
  when the plugin file cannot be reached.

  Reported by **Crowley**.

- **Fixed: room targets could all come out red, unclickable, and with no
  area.**  Two separate causes, both of which threw away rooms the plugin
  could perfectly well resolve, and both of which showed up as the same
  "unknown location" display.

  The first is a missing level.  The campaign level comes from `cp info` /
  `gq info` and from nowhere else — `cp check` and `gq check` do not carry it
  — so it is unset for a whole campaign whenever that info was never parsed:
  a gquest joined before the plugin loaded, or the first one after installing.
  It was then filtered on as though it were a real level of zero, and since no
  area has a minimum level of zero, every candidate area was rejected and every
  target lost its location.  Refreshing with `gq list` or `gq check` could not
  fix it, because the check is not where the level comes from.  An unknown
  level is now fetched once, the same way an unknown campaign type already
  was; if it still is not available, nothing is ruled out by level rather than
  everything.

  The second is older mapper databases.  The room lookup joined the mapper's
  rooms to its areas table, which required every area to have a row of its
  own — but the area key that join returned was the one already on the room,
  and the area name it fetched was never used, so the join filtered without
  contributing.  Mapper databases carried forward from years of earlier
  plugins do not always have a row for every area they have rooms in, and
  every room in such an area was silently dropped.  The lookup no longer
  consults that table.

  Reported by **Xaade**.

- **`xset import` no longer reads as a failure when it succeeds.**
  Its report ended "0 mark(s) added, 28 skipped", which sounds like 28 things
  it refused.  They were entries already correct — nothing needed importing.
  It now says so in as many words, and says what it covers: area level ranges,
  area start rooms and marks.  Keywords and mob tags are *not* part of it and
  never were; those come across when the database upgrades itself on the first
  run of the new version.  Nothing said so, so a report of having imported
  nothing looked like an answer about keywords when it was not one.

  Reported by **Spoke**, who was trying to bring months of keyword work
  forward.

- **Fixed: a finished gquest's level was applied to the next one.**
  Ending a campaign clears the level it was taken at, from the database as
  well as from memory.  Ending a gquest cleared only the memory copy, so the
  stored value survived — and it is read back on the next reload.  A new
  gquest could then be filtered against a finished one's effective level,
  quietly leaving out areas that were perfectly valid for it.  A stale level
  is worse than a missing one: a missing level is noticed and fetched, while
  a plausible wrong one is used without question.  A finished gquest's target
  list is now cleared too, as a finished campaign's already was.

- **`xcp mode ht` says when it uses `where` instead.**
  On a gquest it has always substituted `where`, because hunt only answers for
  campaign targets.  That is correct, and it has been the behavior since 2021,
  but nothing ever said so — a mode set to `ht` simply did something else, and
  a mode that silently does something else is indistinguishable from one that
  is broken.  It now says so the first time it substitutes in a gquest, once,
  not once per target.

- **A mistyped command no longer writes an error report.**
  Typing an option S&D does not recognize — `xset cols wibble`, `xset nx
  whatever` — was treated as an internal error, which means the whole recent
  trace was written to the debug log.  Guessing at an option name a few times
  produced a file full of trace dumps whose entire contents was the typo, and
  every one of them made a genuine error harder to find in the same file.

  Rejected command arguments now say the same thing, in the same color, and
  are still recorded in the trace — "they typed this, then that broke" is
  exactly the context a dump is for — but no longer trigger one on their own.
  A real failure still writes the trace immediately and unasked, which is the
  point of it: nobody turns debugging on until after the thing they wanted to
  see has happened.  The two are labeled apart in the log.

- **The database upgrade now says how many keywords it moved.**
  It moves them silently, once, unprompted, and that is the only moment they
  cross — so afterwards there was no way to tell "there were none" from "they
  were dropped".  It now reports the count, and reports separately any it
  could not move because the old row had no area recorded.  The old table is
  kept either way.

## New

- **A [R] title-bar button re-fetches CP/GQ info with a click.**  v5 had a
  button for this; v6 only had the typed commands (`xg reload` / `xgui
  reload`).  Shown on the CP and GQ tabs, it acts on whichever one is
  showing — particularly useful on a room GQ, where stale info is easy to
  end up looking at.  Requested by **Selitos**.

- **The quest tab flashes instead of stealing focus.**  A quest event mid-
  campaign or mid-gquest (a new target, a kill, the cooldown becoming ready
  again) no longer switches you away from the CP/GQ tab you're working — see
  the bug fix above — but you should still notice something happened. The
  quest tab now flashes a configurable color (**Quest Ready Flash** in `snd
  settings`, default orange) for about 5 seconds instead, and only when the
  quest tab is not already the one showing.  Switching to it yourself, by
  click or by command, stops the flash immediately.  Requested by
  **Selitos**.

- **`xset kw list [<area>]` — see the keywords you have.**
  There was no way to look at your own keyword overrides.  If you carried some
  forward from an earlier version, nothing could tell you whether they had
  arrived; if a mob was not being found, nothing could tell you what keyword
  was stored for it.  The list is grouped by area, and marks any keyword that
  applies only to the current character along with the shared one it is
  overriding — which is otherwise an unexplainable difference between two
  characters.

- **`xtest portals` — why the mapper walked when you have a portal.**
  S&D does not do its own routing: it hands the destination to `mapper goto`
  and the mapper decides the way, portals included.  So when a portal goes
  unused the answer is in the mapper's data, and this prints it — every portal
  the mapper knows, its level requirement, and whether you clear that at your
  level plus ten per tier.  `xtest portals <area>` narrows it.

- **A loud warning when the whole repository got installed instead of the
  release archive.**  Downloading the repo (`git clone`, or GitHub's green
  *Code → Download ZIP*) and extracting that into the plugins folder is not
  the supported install method, and two people have already had a confusing
  time of it that way — one saw MUSHclient become unresponsive, another saw
  errors that looked like the plugin itself was broken.  On load, the plugin
  now checks for files the release archive never ships (`README.md`,
  `DESIGN.md`, `manifest.json`, `CREDIT.md`) sitting next to it, and if it
  finds any, says so immediately and names the fix — rather than leaving
  someone watching a silent client and guessing.  This cannot repair a bad
  install by itself; there is nothing safe a plugin's own script can do about
  files already sitting beside it before that script has run. But it replaces
  the guessing with a plain answer.

  It is also explicit about the two ways that data is thin: a portal the
  mapper has never watched you use is not recorded at all — an alias of your
  own that holds and enters one teaches it nothing — and a portal whose
  destination room the mapper does not have cannot be routed to.

# v6.0.3

## Bug Fixes

- **Fixed: `xcp mode` did nothing unless the target was an area target.**
  With `xcp mode ht` set, nothing hunted after an `xcp`.  `xcp` takes one of
  three routes depending on the target: straight to a remembered kill room
  (express), to the room the campaign named, or to the area entrance.  Only
  the third ever ran the hunt or the where — and that is the route that needs
  it least.  The other two aim at one specific room, and a room is a guess:
  the mob was killed there once, or the campaign named where it was standing
  when the list was drawn.  When the guess is wrong you arrived, the arrival
  scan reported nothing, and the attempt ended there with nothing looking for
  the mob.  All three routes now honor the setting, including when resuming a
  target after a detour.

  This is what was behind an express jump landing two rooms from a white
  dragon and stopping: the room was right about where the dragon had been,
  and nothing asked where it was now.

  Reported by **Selitos**.

- **Fixed: a pinned room was ignored for room campaigns.**
  `xset mob priority` records "this mob is in *this* room", to settle which of
  several identically-named rooms to walk to.  For a room campaign the target
  was routed by matching the campaign's room name and picking the best-attested
  match, which never consulted the pin — so setting one had no effect at all
  there.  A pin is a deliberate answer and now outranks the ranking; the other
  same-named rooms are still listed for `nx` to cycle through.

- **`xcp` now records which route it took.**
  One debug line naming the branch, area, room ID, room name, whether the
  target is express or pinned, and the current mode.  Walking somewhere
  unexpected previously left nothing behind to say why, and the answer had to
  be reconstructed from the room names in the output.

## New

- **A debug dump now begins with your settings.**
  Most reports come down to "it does this for me and not for you", and the
  usual answer is a setting one of you changed — but the dump recorded what
  happened without ever recording what it was configured to do, so working
  that out took a round of asking.  `snd debug dump` and the header of a debug
  log now list them, and `snd debug settings` shows the same list on screen if
  you would rather paste a dozen lines than send a file.

  Only what you have actually set: a setting still at its default reads the
  same for everyone, so it cannot be the difference, and listing all of them
  would bury the few that can.  Where a per-character value overrides a global
  one both are shown — that is how the same command answers differently on two
  characters.  Colors and fonts are left out.

# v6.0.2

## Bug Fixes

- **Routing now knows which rooms block portals.**
  Every portal destination was treated as one hop from anywhere, which is
  wrong in the rooms that forbid portalling — there the real cost is the walk
  out to somewhere you can use one.  Measured against the mapper from a
  noportal room, the counts were short by a flat 4 hops on eleven of twelve
  targets, which is exactly that walk.  The noportal and norecall flags come
  from the mapper's own database, the same one the routing already reads, so
  this is as accurate as the mapper's data and needs nothing new installed.
  Hop counts now change as you move out of such a room, where before they
  were the same wherever you stood.

  Ordering was already right — a near-constant offset cannot reorder targets,
  and the visiting order matched the mapper's exactly — so this corrects the
  numbers in the Hops column rather than where you get sent.

- **Fixed: the route comparison banned portals on every call.**
  `xtest pathcompare` reported the mapper walking 44 rooms to a destination
  its own `mapper where` reaches in 2, and blamed our routing for the
  difference.  The mapper's `findpath` is asked whether to avoid portals, and
  that answer crosses between plugins as a string — but every string in Lua
  is true, including the empty one, so "no, portals are fine" read as "yes,
  avoid them".  Every measurement taken with it was of the wrong question.
  Ours and the mapper agree exactly where portals are allowed; in a room that
  blocks them ours is short by the walk out, which is 4 hops in the case
  tested, not 44.

- **Fixed: `consider` ignored any line that did not start with the mob.**
  `con all` puts the mob's flags in front of each line, and every consider
  trigger was anchored with no allowance for them — so lines whose wording
  begins with fixed text (`No Problem! ...`) matched nothing at all and were
  printed raw, repeatedly.  Where the wording begins with the mob instead,
  the flag was swallowed into its name, so the same mob was recorded under
  two different names depending on the message.

  Reported by **Obyron**, whose fix this is: capture the flags separately and
  put them back on the front.

- **Consider keeps the mob's colors.**
  The name was reprinted in a flat silver, discarding the coloring the MUD
  sent — which is most of what a consider line tells you at a glance.  The
  flags and the name are now cut out of the line's own styles with
  `TruncateStyles` from the Aardwolf package.

  They are located separately, because they are not always next to each
  other: `A killer bee snickers nervously` puts the name right after the
  flags, but `(G) No Problem! A busy squirrel is weak compared to you` does
  not.  Searching for the two joined found nothing in the second kind, so
  every mob whose message reads that way came out gray while the rest were
  colored — which looked like particular mobs failing rather than particular
  messages.

- **Fixed: `consider` reported on a target that no longer existed.**
  "Consider finished; target not visible here" was decided from a flag that
  only a *scan* ever cleared, so a consider read whatever the last scan had
  left behind — and went on saying it after the mob was killed or the
  campaign ended.  Running `consider all` appeared to fix it only because
  that rewrote the flag.  Each consider now starts from a clean slate, and
  says nothing when there is no target for it to be about.

- **Fixed: `xset kw <keyword>` stored the wrong thing entirely.**
  It set the keyword to something like `*alias2533801`.  The alias called a
  function that takes the keyword as its only argument, but MUSHclient calls
  a script as `(name, line, wildcards)` — so the keyword parameter received
  the alias's own internal name.  The build now fails if any alias handler
  does not take those three arguments.

- **Fixed: scans kept flagging mobs you had already killed.**
  The scan filter matched your campaign list without checking whether an
  entry was still alive, so a completed target went on being tagged and
  sounded on every scan — the scan appeared stuck on the mob you had just
  finished with rather than the one you moved on to.

- **Fixed: `qw` kept asking after it had found the mob.**
  `where <mob>` answers with one line per room, and only the first was
  compared against the target — the rest arrived after the search had already
  finished and been cleared, so each was read as "not the mob", and each sent
  another `where N.mob`.  Hence the trailing run of "There is no N.<mob>
  around here."  Disabling the triggers was not enough on its own: MUSHclient
  had already taken those lines off the socket.  Anything sent past the first
  query is also canceled with `stop`, so the queued ones do not come back
  later.  The hunt trick had the same shape and got the same treatment.

- **Express targets are marked in the miniwindow.**
  They already carried an asterisk in the printed list; the window worked out
  whether a target was express *after* it had drawn the mob column, so the
  mark could never appear on the half people actually watch.

- **`xset mob express` records the room, not just the area.**
  Express means "go to the room rather than the area entrance", so it has to
  know which room — but it only stored the zone the mob was already scoped
  by, and a room ID passed to it was used to look the zone up and then thrown
  away.  It now pins the room you are standing in, or the one you name, and
  clears it again when you turn express off.

  That pin was also never read by anything: `xset mob priority` has been
  storing a room since it was added, and routing carried on using the
  highest-kill guess regardless.  A pinned room is now what the window, the
  hop counts and `xcp` all use.

- **Fixed: `xset express` did nothing at all.**
  The alias captures the state and the kill threshold under one pair of
  names, and the handler read a different one — so `on`, `off` and the
  threshold all fell straight through to the "show current setting" branch,
  reported the unchanged value back, and changed nothing.  Nothing errored,
  which is why it looked like express mode simply not working.

  A check now fails the build if any alias captures something its handler
  never reads, or reads a name nothing supplies.  It immediately found three
  more: `xtest loadroom <room>` ignored the room you named, `xm {mob} <room>`
  accepted a mob and discarded it (that mob is what ranks the results), and
  `xtest simulate gq lose` threw every time it was used.

- **Areas start unrated instead of rated 1.**
  Every area was created with difficulty 1, so a deliberate "easy" could not
  be told apart from an area nobody had ever looked at — and route
  optimization treated the entire unrated map as its top-priority tier.
  Unrated is now 0, shown blank, and `xset area edit <area> difficulty 0`
  clears a rating you no longer want.

  Rating an area also stamps that rating onto every mob there without one of
  its own, so `xset mob tags` reports the number the mob is actually routed
  by rather than a blank you have to resolve against its area yourself.  Mobs
  you rate individually are left alone.

  Existing databases keep whatever is already stored: a 1 written by the old
  default cannot be told from a 1 you chose, so nothing guesses.  Set the
  areas you never rated to 0 if you want them blank.

- **Fixed: `xcp` walked you to the target twice.**
  It looked intermittent because it needs three things at once: `xset autonav
  on`, and a target that is either express or resolves to a single room.
  `xcp` navigates itself, then runs a room search to fill the `nx` list — and
  that search has its own autonav branch, which walks you there when it finds
  exactly one room.  So the display-only search sent you to the room you were
  already being sent to.  A search run purely for display no longer navigates.

  Reported by **Selitos** and **Cephrael**.

- **Fixed: mob tags were ignored for the mob you were actually targeting.**
  `nowhere`, `nohunt` and `noscan` were checked against `current_target.mob`
  and `current_target.arid` — two fields nothing has ever set.  The campaign
  list holds rows shaped `mob`/`arid`, but the current target renames them to
  `name`/`area`, and seven checks had been copied across without renaming.
  Nothing threw, because the lookup simply returned "no tag", so every one of
  those tags silently did nothing in the one case they exist for.

- **Fixed: `xset kw <keyword>` never saw your current target.**
  Same cause: it gated on `current_target.mob`, so it answered "'kw' has no
  current target" no matter what you had targeted.

  Reported by **Cephrael**, after `xcp` onto a barbarian trebuchet.

- **Express targets are marked again.**
  They carry a leading `*` in the target list, as they did in 5.99, with a
  legend under the list.  The destination column already read `Mob ` rather
  than `Area` for them, but nothing said that meant "express".  `xcp` also
  says out loud when it takes an express route, since walking straight to one
  room instead of the area entrance otherwise reads as a routing fault.

- **Fixed: `cp check` after a reload reported an internal error.**
  It answered "build_main_target_list: unknown area_or_room value: none",
  naming a variable no player has reason to have heard of.  The campaign type
  is parsed from `cp info` output and does not survive a reload, so the check
  had nothing to work from.  It now says to run `cp info`, and why.

## New

- **You can choose which columns the target list shows.**
  `xset cols` lists them; `xset cols <column>` flips one, or say `on`/`off`
  outright, in either word order.  `xset cols off` hides every optional column
  at once and `xset cols on` restores them.  They are also in `snd settings`.  Hops, Diff and Type can all be
  turned off — the hop count in particular is dead space if you leave route
  optimization off, since nothing populates it.  The number, mob and
  destination columns stay: without them a row cannot be read or clicked.
  The window itself widens and narrows to match: turning a column on adds room
  for it rather than taking that room out of the mob name, and turning it off
  gives the same pixels back.  Changing the keyword width does the same.  The
  window will not grow past your screen or shrink below its minimum, and a
  width you have dragged to is otherwise left alone.

- **New column: the keyword that would actually be sent.**
  Off by default; `xset cols kw on`.  It shows what `scan`, `hunt` and the
  quick-kill commands will use for each target, so a keyword that does not
  work can be *seen* rather than deduced from a command that quietly finds
  nothing — and corrected on the spot with `xset kw`.  A target with no
  keyword at all reads `(none)` rather than showing blank, since those two
  cases need different fixes.  It is 15 characters wide; `xset cols 20`
  changes that.  The width is in characters rather than a share of the window
  — a keyword is short and does not need more room just because the window
  has it.

- **`cp check` and `gq check` no longer make you run `cp info` first.**
  The campaign type is parsed from `cp info` and does not survive a reload, so
  a check run first had nothing to build from and said so.  It now runs the
  info itself and carries on — the command was never in doubt.

- **Updates now apply themselves, when nothing is in progress.**
  Fetching new modules did nothing until the plugin reloaded, and it left that
  to you — while replacing the plugin file reloaded unasked, which is the more
  disruptive of the two.  A module update now reloads once there is nothing to
  interrupt: no campaign or quest target loaded, no route running, not in
  combat.  Otherwise it says what it is waiting on and leaves the timing to
  you.  `xset autoreload off` restores the old behavior.

  It waits because a reload empties the in-memory campaign state — the target
  list, the current target, the route.  Nothing is lost, since settings, marks,
  keywords and history live in the database.

- **The upgrade from v6.0 no longer needs a manual step.**
  v6.0's plugin file has no way to replace itself, so v6.0.1 had to be
  installed by replacing `Search_and_Destroy.xml` by hand.  Modules do still
  update on a v6.0 install, though, so the upgrade is driven from a module
  instead: `snd update` fetches the new modules, and on the next load one of
  them notices the plugin file is behind, fetches it and reloads.  Everything
  it needs already exists in v6.0's plugin file.  Your database, settings,
  marks and keywords are untouched throughout.

- **`snd version` says when you are on a development build.**
  Versions may now carry a suffix — `6.0.2-dev` — and a pre-release sorts
  *below* the release it leads to, so a tester is not left thinking they are
  current once the real release ships.  The branch an update came from is
  recorded too, since a development branch is not obliged to change its
  version at all and would otherwise be indistinguishable from a release.

- **`xtest pathcompare` compares our routing against the mapper's.**
  Runs both over your current target list and prints the hop counts side by
  side, with the time each took.  It also marks which answers depend on a
  portal: our route seeds every portal destination as one hop from anywhere,
  which is why two runs from different rooms can produce identical counts —
  they are not "distance from you" but "one, plus the distance from the
  nearest portal exit".

# v6.0.1

## Bug Fixes

- **Fixed: `xset nx` could neither show nor change the arrival action.**
  It was two implementations that disagreed.  The bare form printed a global
  nothing ever assigned, so it always showed blank; the form that takes an
  action read the wildcard under the wrong name, so every attempt to set one
  fell through to the "show current" branch and did nothing.  Between them the
  action stayed on its default whatever you typed.  `none` was accepted by the
  command but missing from the list of actions, so it would have been rejected
  too.  One implementation now, and it describes what each option does.

- **Fixed: a crash when killing a campaign mob after `qw <mob>` or `ht <mob>`.**
  Naming a mob directly creates an ad-hoc target, and that target was built
  without a `name` field — so the message printed on killing a campaign mob
  concatenated `nil` and threw.  MUSHclient disables a trigger whose script
  errors, so the CP window then stopped updating for the rest of the session.
  Ad-hoc targets now carry the name you typed, and messages about the current
  target fall back to a label rather than throwing if a field is ever absent.

  Reported by **QuickBen**.

  The same audit found five more places — in `qw`, `scan` and quick-kill —
  where a missing keyword or name would have thrown the same way.  Commands
  that need a keyword now say so and stop, rather than sending a half-formed
  command or taking a trigger down with them.  A test fails the build if any
  target field is ever used somewhere a nil would throw.

- **Fixed: `snd update` re-downloaded every file, every time.**
  It decided what to fetch by comparing the manifest's hash for a module
  against a hash remembered from the last download — and that remembered hash
  was kept in a MUSHclient variable named `_snd_dlhash_<module>.lua`.  Variable
  names may only contain letters, digits and underscores, so the dot made the
  name illegal and the write was rejected; nothing checked the return value.
  The read then came back empty and every module compared as changed, so
  running the command twenty times downloaded all twenty files twenty times.

  Rather than just fix the name, the remembered hash is gone: the updater now
  hashes the file **actually on disk** and compares that.  It needs no
  bookkeeping to stay honest, so it is right on a fresh install, after a manual
  copy, after a reload, and after a failed write — none of which the old scheme
  survived.  Whether you have edited a module is likewise decided against the
  `.orig` baseline written when it was downloaded, which is what that file is
  for.

- **Update messages now name the command.**
  "Reload the plugin to apply updates" left you to work out how; it says
  `snd reload` now.  The same for the message shown when a first-time download
  fails.  The `snd update` help also spells out when a reload is needed at all
  — only when modules changed, since replacing the plugin file reloads by
  itself.

- **Fixed: a run-time error at the end of an update.**
  The plugin checks whether its own file is out of date the instant the module
  downloads finish — which is *before* the new modules have been loaded.  It
  did that by calling a function that lives in `constants.lua`, so on any
  install whose modules predate that function the call hit a nil global and
  threw mid-update.  The plugin file now reads the version constant directly
  and never depends on a module being loaded.

- **`snd force update` no longer discards your edits.**
  It re-downloads every module whether or not it already matches — which is the
  point of it — but it overwrote local edits with no backup at all, while an
  ordinary update always saves a copy before merging.  A file you had edited is
  now saved as `<file>.backup` before being replaced.

- **Removed the beta plumbing.**
  `snd force update beta` was listed in the help, but the branch argument was
  captured and thrown away — the handler never read it.  Along with two
  `betaVersion` / `prevBeta` globals that were only ever `nil` and existed to
  decorate a message.  All gone rather than left looking functional.

- **New: an always-on trace buffer.**
  Debug logging only ever helped if it was already switched on — and it never
  is the first time something goes wrong.  Every debug and error note is now
  kept in a small ring in memory whether or not debug mode is on, costing no
  file writes during ordinary play, and written out when it is worth reading:
  automatically on an error, or on demand with `snd debug dump`.  The log rolls
  over at half a megabyte, keeping one previous generation.

  `snd debug` reports how many notes are held.  For a report where nothing
  errored but the behavior was wrong, `snd debug dump` right afterwards
  captures the run-up.

- **New: `snd dev update`.**
  Pulls modules and the plugin file from a development branch instead of a
  release, so changes can be tested without cutting one.  Always a full
  re-download — a development branch's version does not change between pushes,
  so nothing would look stale — and it says plainly that you are on a
  development build.

- **New: `snd version`.**
  Reports the installed version, the plugin file it is running from, how many
  modules loaded and out of which folder, any module that failed to load, and
  whether the changelog has been shown for this release.  That "which folder"
  line is usually the answer when an update appears not to have taken effect,
  since modules in a developer folder are deliberately never replaced.

- **Fixed: the version was truncated to `6`.**
  MUSHclient stores a plugin's `version` attribute as a *number*, so a
  three-part version like `6.0.1` came back as `6` — which is what the load
  banner showed.  Every comparison against the published `VERSION` therefore
  saw a permanent mismatch, which on its own would have kept the update banner
  up forever and re-fetched the plugin file on every check.

  It is worse than truncation: MUSHclient refuses to load a plugin whose
  version has more than one decimal place at all ("Too many decimal places for
  numeric attribute named 'version'").  So that attribute can only ever carry
  major.minor, and the real version now lives in a string constant that
  everything else compares against.  The release tooling checks the two agree
  and that the attribute is the major.minor of the release.

- **Fixed: the update banner never went away.**
  Running `snd update` downloaded the modules, told you to reload, and then
  announced the same update again on the next login.  The banner compares the
  published `VERSION` against the version in the plugin file — and nothing
  updated the plugin file.  `do_update()`, the only caller of the code that
  replaces it, was never called from anywhere, so both `snd update` and
  `snd force update` refreshed modules and nothing else.  A module update now
  brings the plugin file itself up to date too.

  The write is also checked before the plugin is reloaded — it used to reload
  regardless, which on a failed write restarts the plugin expecting new code
  and silently gets the old file back.

  The check runs even when no module changed, so a release that only touches
  the plugin file still reaches you; a missing release tag now says which tag
  it wanted instead of a bare error; and a release whose plugin file disagrees
  with its published version is reported rather than quietly updating on every
  run forever.

  **Existing v6.0 installs need `Search_and_Destroy.xml` replaced by hand once**
  — the v6.0 plugin file has no way to replace itself.  Modules and sounds
  already update on their own, and your database is untouched.

- **Fixed: `xset win` ignored what you asked it to do.**
  The alias accepts `on`, `off`, `show`, `hide`, `max`, `expand`, `min` and
  `collapse`, but ran a handler that takes no arguments and simply flipped
  visibility — so `xset win on` could turn the window **off**, and the
  expand/collapse forms did nothing at all.  Each option now does what it says.

- **Fixed: the miniwindow could go missing while you were away.**
  Two independent causes, both of which leave you staring at a client with no
  window:

  *Reconnecting.*  Disconnecting tears the window down and nothing put it back,
  so idling out and returning left no window.  It is now rebuilt on reconnect,
  honoring your show/hide setting so a window you deliberately hid stays
  hidden.

  *A resolution change.*  The window's position is restored from a previous
  session as absolute coordinates, and nothing checked them against the current
  desktop.  A monitor sleeping and waking, a laptop undocking, or a remote
  session resizing could leave the window parked outside the visible area —
  present, but invisible.  Worse, `xset winreset` restored the same saved
  coordinates, so the documented cure did not work either.  A window with
  nothing left on-screen to grab is now moved back, and says so.  One left
  deliberately half off the edge is untouched.

- **Fixed: a vanished miniwindow would not come back.**
  `xset win on` called `WindowShow` on the window handle, which does nothing
  when the window has been deleted — leaving `xset winreset` as the only
  command with any effect, because it is the only one that recreates it.
  Showing the window now rebuilds it first if it has gone, and toggling a
  window that has disappeared brings it back rather than recording another
  "off".

- **Clearer messages when you are on a quest.**
  `xcp` answered "not on a CP or GQ" — true, but unhelpful when you are on a
  quest and quest targeting is simply switched off, which nothing said.  Both
  `xcp` and `kw` now point at `xcp q` and `xqt` instead.

- **Fixed: `xcp` did nothing on a global quest.**
  Every place that set `current_activity` set it to `"cp"` or `"none"` — the
  gquest path set `player_on_gq` but never the activity — so on a GQ it stayed
  `"none"`, and both `xcp` entry points abort on that with "not on a CP or GQ"
  while the target list sat fully populated beside them.

- **Fixed: area targets sent you to the area entrance from inside the area.**
  When a target has no specific room to walk to, the plan is to hunt or `where`
  from within its area — but the route was still measured to that area's start
  room even when you were already standing in it.  In practice: two targets in
  one area, kill the first, `cp check` finds no room route, and `xcp` walks you
  back to the entrance.  Being in the target's area now costs 0 hops and moves
  you nowhere.

- **Fixed: room-name CP targets ignored what you had already seen.**
  When a campaign target is given as a room name, S&D finds every room of that
  name in the mapper and ranks the candidate areas.  It checked sightings for
  an exact mob-and-room-name pair — and a comment above it claimed "exact room
  match first, then area-wide", but the area-wide half was never written.  So
  if you had never seen the mob in a room of that exact name, every candidate
  area was ranked identically, discarding the fact that you may well have met
  the mob elsewhere in one of them.

  Areas where the mob has actually been seen now rank above areas where it has
  not, ordered by how often, and areas with no sighting at all are marked
  unlikely so routing leaves them for last.  An exact room sighting still wins
  outright.  When the mob has been seen nowhere, every candidate stays equally
  likely — guessing would be worse than admitting there is nothing to go on.

  Reported by **Obyron**, who had hit the same class of bug in 5.99 from the
  other direction: there the area-wide branch existed, but its condition could
  never be false, so it never ran.  He then caught the first version of this
  fix ordering the candidates by sighting count, which achieved nothing — the
  list is re-sorted by area key afterwards so that every target in one area is
  visited together, and that threw the order away.  Which tier a candidate
  lands in does survive it, so the weaker guesses are deferred rather than
  merely ranked below the stronger one.

# v6.0

## New Features

### Navigation

- **Room link annotations** (`xset rlink <room1> <room2> {note}`)  
  Connect any two room IDs with a short annotation note.  When a CP or GQ
  target's room appears in a configured link, the note is displayed alongside
  that mob in both the MUD target list and the miniwindow:
  ```
  14) Mimi Momoney (prosper) {6 room maze}
  ```
  TSP now uses room links as a routing fallback — see **Pathing redesign**
  below — but the note is always shown regardless of whether the link was
  actually used for routing.  `xset rlink` with no arguments lists all
  configured links; running `xset rlink <r1> <r2>` on an existing link removes
  it.

- **`xset mark` now actually resolves "missing start room" areas, not just
  `xrt`.**  Marking a room only ever wrote to the separate marks table —
  useful for `xrt <name>`, but invisible to real routing (`area_anchor_room`
  in pathing.lua, `get_start_room`'s exact-key lookup) and to `xset area list
  unset`, which both only ever read `areas.start_room`.  So marking an
  area's entry point (exactly what `xset area list unset`'s own hint text
  tells you to do) didn't remove it from that list, and didn't help TSP
  route to it either.  Now, whenever a mark's name exactly matches a known
  area key that has no start room configured — `xset mark` (bare, in that
  area), `xset mark <name> <roomid>`, and `xset marks edit` — it also fills
  in `areas.start_room`.  An area that already has one configured is never
  overwritten.

- **Navigation speed** (`xset speed [run|walk]`)  
  Sets the movement mode used during mapper-driven navigation to either `run`
  or `walk`.  Calling with no argument toggles between the two.  Defaults to
  `run`.

- **Smart `go` alias — navigate to current target with room-link awareness.**  
  Typing `go` with no index argument now navigates directly to the current CP,
  GQ, or quest target instead of failing silently.  The behavior adapts to the
  active activity:
  - **Quest:** routes to the mapper-resolved room ID (if known), or falls back
    to the area start room.  Populates the `nx` list for alternative room
    cycling the same way CP mobs do.
  - **CP / GQ:** checks whether the current target has a specific room ID with
    a room link configured; if yes, uses link-aware navigation; otherwise
    delegates to normal `xcp`/`xgq` routing.

  **Room-link chain navigation** — when the target room has a configured room
  link (set via `xset rlink <near> <far> {note}`), `go` automatically handles
  the two-leg journey:
  1. `mapper goto <near>` — routes to the link entrance (mapper-accessible).
  2. On arrival at the entrance: `mapper goto <far>` is attempted (succeeds for
     mapped connections; fails silently for true mazes where the player navigates
     manually).  A second `execute_in_room` waits for the player to reach the far
     room regardless of how they get there.
  3. On arrival at the target room: `action_on_destination_arrived()` fires
     normally (scan / consider, depending on the `xset nx` setting), and link
     state is cleared.

  `go <N>` (with a number) continues to work exactly as before — navigating to
  `gotoList[N]` from the last room search.

- **TSP pathing toggle** (`xset pathing on|off`)  
  `xset pathing` now toggles route optimization and reports the current state.
  `xhelp pathing` documents the feature.

- **Pathing redesign — findpath-first, three-tier room resolution**  
  Route distances are now computed with the Aardwolf mapper's own `findpath`
  as the primary source (our own BFS only kicks in as a fallback if the mapper
  module isn't loaded).  Every target — express or not — is resolved through
  the same three-tier fallback:
  1. **Direct** — path straight to the mob's specific best-kill room.
  2. **Room link** — if there's no direct path (or the room is a registered
     maze entrance, whose exits shuffle and can't be trusted for routing),
     falls back to a configured `xset rlink` connection: routes to the link's
     mapper-reachable near side, and treats the mob's own room as where you
     actually end up for the purpose of calculating the *next* target's
     distance.
  3. **Area start room** — always-available last resort.
  This replaces the old express-only room lookup (non-express mobs previously
  skipped straight to the area start) with one consistent, more accurate
  resolution path for every target.

- **Route ordering is now a real nearest-neighbor chain, not a one-time
  sort from your starting room.**  Area groups used to be sorted once by
  distance from wherever you were standing when the route was built — so an
  area that happened to look close to your *starting* position could get
  visited before an area that was actually much closer to the *first* stop,
  forcing a backtrack across the map.  The route is now built as a proper
  chain: start room → nearest area, that area → whichever remaining area is
  nearest *from there*, and so on.  Difficulty is still a hard priority
  (every difficulty-1 area is chained before any difficulty-2 area), and
  express-grouping's `first`/`last` halves each chain independently, with
  the second half continuing from wherever the first half's chain ended.

- **TSP performance improvements**  
  Route optimization is significantly faster, especially on CPs with many
  targets spread across areas:
  - **Shared hop-count cache** — any room-to-room distance already computed
    during resolution is reused everywhere else it's needed (shared area start
    rooms, repeated room-link near sides, etc.) instead of being recalculated.
  - **Per-area start-room cache** — since many targets in a CP/GQ typically
    share an area, the area's start room is now looked up once and reused,
    not re-queried per mob.
  - **One resolution pass** — the old design queried a target's route room,
    then separately re-checked reachability with its own duplicate fallback
    queries if that failed.  Resolution and reachability are now the same
    single pass.

- **Express mob grouping** (`xset pathing express [off|first|last]`)  
  Controls where express mob areas appear in the optimized route:
  - `off` (default) — a single nearest-neighbor chain covers every area.
  - `first` — all areas containing at least one express mob are chained
    first; non-express areas are then chained on from wherever that left off.
  - `last` — same, with non-express chained first and express second.
  
  Within a mixed area (both express and non-express mobs), the express mob is
  listed first so the player navigates to the specific kill room before hunting
  the remaining mob from there.  In-area hop counts are shown for express mobs
  that require navigation within the area; non-express mobs show 0 hops (no
  specific room to navigate to).

- **Level buffer setting** (`xset level buffer <n>`)  
  `xset level buffer <n>` sets the number of levels above an area's stated
  maximum that still qualify as in-range for a room-type CP or GQ.  Default
  is 25.  `xhelp level buffer` documents the feature.

---

### Mob Hunting & Management

- **The hunt trick can no longer spam the MUD indefinitely.**  `ht_continue`
  fires on the game's "hunt found a mob" line and immediately hunts the next
  index; nothing in that loop is self-terminating, it ends only when
  `ht_complete` or `ht_fail` matches a line of output.  Quick-where has the
  same shape and was capped at 101 after it sent `where N.mob` forever in
  doors-and-fences areas — the hunt side never got the same guard, so
  unrecognized output would send `hunt N.mob` without limit.  Both now share a
  single named bound.

- **Per-mob difficulty ratings** (`xset mob difficulty [0-5] [mob]`)
  Rate how hard an individual mob is to *get to* on the same 1-5 scale as an
  area — your own assessment of the chore involved in reaching it, not a
  measure of how dangerous it is in a fight — defaulting to whatever you are
  currently targeting:
  ```
  xset mob difficulty            -- show the current target's rating
  xset mob difficulty 4          -- rate the current target 4
  xset mob difficulty 4 a orc    -- rate a named mob in the current zone
  xset mob difficulty 0          -- clear it, back to the area's rating
  ```
  Ratings are stored per mob per zone, so the same mob name in two areas is
  rated separately, and an unrated mob simply inherits its area's rating.

  A rating changes routing two ways.  An area is rated by the **average** of
  its targets, and only ever upward.  An unrated mob counts as its area's own
  rating, so an area with nothing rated averages exactly to itself and does
  not move; rating mobs pulls the average toward their numbers in proportion
  to how much of the area they represent:

  | Area rated | Targets                  | Effective |
  |------------|--------------------------|-----------|
  | 3          | four, none rated         | 3.0       |
  | 3          | four, one rated 5        | 3.5       |
  | 3          | four, three rated 5      | 4.5       |
  | 3          | two, both rated 1        | 3.0 (never demoted) |

  The value stays fractional — it is only used to sort tiers, never shown — so
  a 3.5 area slots cleanly between plain-3 and plain-4 areas.  Difficulty
  outranks hop distance entirely, exactly as area difficulty already did.
  Within an area, the easiest-to-reach mobs are listed first, so you pick up
  the quick ones on the way in and leave the awkward one for last.  Express
  mobs are still listed before non-express ones regardless of rating: that
  ordering is about having a known kill room to navigate to, which is adjacent
  to but distinct from how awkward a mob is to reach.

  The **Diff** column in the CP/GQ window now shows the mob's own rating where
  it has one and its area's otherwise, and `xset mob tags` gained a Diff
  column.  Note that `xset mob clearflags` removes the rating along with the
  flags, and that a rating only affects a route while that mob is actually one
  of your targets.

- **`ht`'s hand-off to `qw` after "You seem unable to hunt that target"
  now correctly recognizes the very first `where` result.**  The hunt
  trick's exact-match check compared the target's name with stop-words
  removed ("the rabbit hound" → "rabbit hound") against the *raw* mob name
  text from the actual `where` output line — which always includes the
  article.  Since the two never matched, every line in the `where` results
  looked like "not found," so it kept retrying with an incremented index
  (`where 2.rabbit`, `where 3.rabbit`, ...) instead of stopping at the
  correct room, eventually exhausting into "Mob not found — Previous
  sightings" even when the mob's exact line was right there in the first
  response.

- **Express mob navigation now shows all similarly-named room locations and
  enables `nx` cycling.**  When `xcp` navigates to an express mob's room, S&D
  now also runs a room search for all other identically-named rooms in the area
  and displays the full location list.  If the mob is not in the expected room,
  the player can type `nx` to cycle through alternative locations — the same way
  non-express mobs work.  The express room (highest kill count) is always
  navigated to first; the list is shown as additional context.

- **Express mode toggle** (`xset express [on|off|<number>]`)  
  Globally enables or disables express navigation (route directly to the known
  kill room when kill-count data is available).  Passing a number sets the
  minimum kill count required before a mob qualifies as express (default: 2).
  `xset express` with no argument shows the current state and threshold.  Note:
  `xset mob express` is a separate per-mob unconditional override that always
  uses express regardless of this global toggle.

- **Per-mob express flag — flexible syntax** (`xset mob express [<mob> [here|<roomid>]]`)  
  `xset mob express` now works with or without arguments:
  - **No arguments:** uses your currently targeted mob and sets the express room
    to the room you are in.
  - **`<mob>`** or **`<mob> here`:** sets the express room to your current
    location for the named mob in the current zone.
  - **`<mob> <roomid>`:** sets the express room to a specific room ID — useful
    when you are not currently in the mob's room.

- **Mob level tracking infrastructure** (`xmobdeaths`)  
  Many areas contain multiple mobs with the same name at different levels — for
  example, "A hawk" in the Tree of Life exists at levels 175, 185, 193, 198,
  205, and 210.  When you `con` a hawk during a campaign, the difficulty band
  alone doesn't tell you which one it is.  `xmobdeaths` sends `mobdeaths here`
  and parses the output into a new `mob_duplicates` table, recording:
  - **How many distinct mobs** share that name in the area (the `count` field).
    A count of 1 means S&D can route confidently; a count of 6 means it should
    stay cautious rather than locking in an express room too early.
  - **Every level at which the mob has been seen dying.**  When `con` data
    narrows this to a single match, it appears as `[Lv N]` in the consider
    output, letting you immediately confirm whether the mob in front of you is
    your campaign or GQ target.

  This data also strengthens the area disambiguation logic used when two areas
  share a display name (such as School of Horror / sohtwo): the area with
  recorded kills for the mob name is preferred over one with none.  Run
  `xmobdeaths` once per area to populate the table; the data persists across
  sessions.

- **`noaction` mob flag** (`xset mob noaction <mob>`)  
  Convenience alias that sets `nowhere`, `nohunt`, and `noscan` all at once.
  Useful for mobs that share a name across many key IDs and cannot be located
  by any of the three methods (e.g. a mob with six different key IDs all in
  rooms named "Battlefields of Faith").  If all three flags are already on,
  the command turns them all off; otherwise it turns all three on.

- **`noscan` mob tag** (`xset mob noscan <mob>`)  
  Marks a mob that does not appear in `scan` output at all (the server simply
  does not report it).  When this flag is set, S&D skips the scan step for that
  mob entirely rather than waiting for results that will never arrive.  Listed
  alongside the existing `nohunt` and `nowhere` tags in `xset mob tags`.

- **`levelok` mob tag** (`xset mob levelok <mob>`)  
  Some areas contain a handful of mobs planted well outside the zone's
  normal level range (e.g. a level-40 mob in an otherwise level-90+ area).
  Room-name campaigns/GQs normally discard a room match whose area's level
  range doesn't cover the level the campaign/GQ was taken at — silently, even
  when the room name genuinely matched — so those mobs could never be
  targeted.  Flagging a mob `levelok` (while standing in its room) bypasses
  the level-range check for that specific mob/zone pair only; every other
  mob in the area is still filtered normally.  Listed alongside `nowhere`,
  `nohunt`, `noscan`, and `express` in `xset mob tags`.

- **`nowhere`/`nohunt`/`noscan` tags are now respected everywhere, not just
  in `ht`/`qw`/`qs`.**  A few less-common paths to the same commands weren't
  checking these tags at all: `smart_scan` (`xset nx smartscan`) and the
  `scan`/`scanhere` arrival actions (`xset nx scan` / `xset nx scanhere`)
  would scan for the current target regardless of `noscan`, and `ah` with no
  argument (auto-hunt on your current target) would hunt regardless of
  `nohunt`.  All three now check the tag first and print `Skipping scan/hunt
  — mob is tagged noscan/nohunt.` instead of sending the command, matching
  what `ht`/`qw`/`qs` already did.

- **Generated keywords no longer mangle apostrophes or hyphens Aardwolf
  treats as significant.**  Two related bugs in `gmkw`'s auto-generated
  keywords: the `elemental` area's apostrophe-preserving filter (for names
  like `dra'ork servant`) was actually dropping the apostrophe entirely
  (`draork servant`), and every mob name with a hyphen (`yama-uba`,
  `will-o-wisp`, `master-at-arms`, compound adjectives like `long-tailed
  green basilisk`) had its hyphens replaced with spaces, splitting a single
  keyword into two words. Aardwolf's command parser requires apostrophes and
  hyphens as literal characters — `con draork` and `kill yama uba` both fail
  where `con dra'ork` and `kill yama-uba` succeed. Both are now preserved.

- **Quick-where no longer spirals into a runaway retry loop when the current
  area refuses to run `where`.**  A few areas (the manor, notably) reply to
  `where` with "There are too many doors and fences to see who is in this
  area." instead of a normal result or "no match" line.  Neither of the
  QuickWhere triggers recognized that sentence, so nothing ever reset the
  quick-where state — the trigger group stayed enabled, and the next
  unrelated line of output that happened to look vaguely like a where-result
  got misread as "not found," incrementing the retry index and re-sending
  `where N.mob` again. Left unchecked this climbs indefinitely (`where
  47.treant`, `where 48.treant`, ...) and survives even an `hta` abort, since
  the hunt trick itself had already handed off to quick-where by that point.
  A dedicated trigger now catches the message directly and cleanly aborts
  quick-where (and the hunt trick, if that's still active) with an
  explanatory note instead.

- **Mob keyword management** (`xset kw` / `xset kw <keyword>`)  
  Stores a shorthand keyword for a mob, used when `hunt` is more reliable with
  a shorter keyword than the full mob name.  `xset kw` with no argument opens
  dialogs to choose the area, mob name, and keyword.  `xset kw <keyword>` sets
  the keyword for the current CP/GQ target directly, without dialogs.
  Keywords are stored in the database and applied automatically during hunting.

- **Consider output enhancement**  
  The raw MUD consider output is replaced by a clean, consistently formatted
  display showing the mob name, a color-coded difficulty range, activity tags,
  and (when mob death data is available) a narrowed level guess:
  ```
  [CP] Hill Giant                 +5 to +9    [Lv 85]
       Tavern Keeper               -2 to -4
  ```
  - Activity tags (`[CP]`, `[GQ]`, `[Q]`) are prepended in gold/magenta if the
    mob is on the current campaign, global quest, or personal quest target list.
  - Divine protection and shopkeeper mobs are shown consistently with the same
    tag/name format and an unkillable marker.
  - In smart noscan mode (`xset nx smartscan`), only activity targets are shown.

- **Consider outcome colors are now customizable.**  The 13 difficulty-band
  colors used in the formatted `con` output (cornflowerblue for "-20 and
  below" up through red for "+51 and above") were hardcoded.  They're now
  individually overridable in the settings popup under "Colors — Consider,"
  the same pattern used for every other color in the plugin — useful if
  you're migrating from Pwar's plugin and its color scheme feels more
  familiar, or you just want better contrast for your color scheme.

- **Consider output overwrite** (`xset con_overwrite`)  
  Toggles whether S&D's formatted `con` output replaces the raw MUD output
  (default: on) or is displayed alongside it.  Turn off if you prefer to see
  both the raw and annotated versions simultaneously.

- **Mob search (`ms`) rewritten with full syntax support.**  
  `ms <mob>`, `ms here <mob>`, `ms <areakey> <mob>`, `ms <mob> <level>`,
  or any combination.  The area qualifier is detected by checking if the
  first token is `here` or an exact area key; everything else is the mob
  name.  A trailing number filters to areas whose level range overlaps
  ±5 of that level.  Results join `mob_sightings`, `mob_kills`, and `areas`,
  showing room name, zone, level range, and kill count.  Results are sorted
  by match quality: exact name → whole word at end → whole word mid-name →
  prefix match, with shorter names ranked first within each tier.  Row numbers
  are clickable for instant navigation; `xmg <#>` also works.  Bare `ms`
  shows usage.  `xhelp ms` documents the command.

- **Autonav** (`xset autonav [on|off]`)  
  Opt-in, default **off**.  When `xcp` or `qw <mob>` resolves to exactly one
  mapper room, S&D auto-navigates to it immediately instead of waiting for a
  `go 1` click — matching Pwar's behavior for unambiguous targets.  If the
  search resolves to more than one room (a common room name like "The
  Kitchen"), the room list is still shown and requires a manual pick, so
  autonav never walks you into the wrong zone.  Applies uniformly to `xcp`
  (room-type and area-type) and plain `qw`; quest retargeting is
  deliberately excluded, since it can fire on GMCP events like reconnect —
  auto-walking there would move the player unexpectedly.

- **Area difficulty rating** (`xset area edit <key> difficulty <1-5>`)  
  Assigns a 1–5 difficulty rating to any area.  The TSP/pathing route planner
  uses this to prioritize easier areas first when generating the CP kill order:
  lower difficulty numbers are scheduled before higher ones.  Use this to push
  notoriously annoying or slow areas (labyrinths, clan halls with narrow access
  windows, areas requiring keys) toward the end of your route without removing
  them from the list entirely.

---

### Campaigns & Quests

- **A stalled `cp info` / `cp check` / `gq info` / `gq check` now says so.**
  All four clear the target list and redraw *before* sending their command, and
  all four passed no timeout callback — so a capture that never completed (server
  lag, or output whose end tag went unrecognized) left an empty CP/GQ tab with
  nothing said about why, indistinguishable from genuinely having no targets.
  Each now reports what timed out and which command to run again.  Successful
  captures are unaffected: the capture library clears the timeout callback the
  moment the end tag arrives.

- **CP difficulty prediction**  
  After each `cp check` resolves, S&D prints your level-specific CP history
  (average, best, and worst completion time) if you have at least 3 completed
  CPs at that level.  Requires no extra command — shows automatically alongside
  the target list.

- **Today's campaign count in the info bar** (`Today: X/Y`)  
  The info bar now shows how many campaigns you have completed today.  `X` is
  the total across all remorts for the day; `Y` is the count at your current
  superhero tier.  The values are session-only — nothing is written to the
  database.  They are populated automatically whenever `cp check` is run while
  not on a campaign, from the MUD's own "You have completed N campaign(s)
  today" / "...today at this superhero" output.

- **Quest premonition detection**  
  A trigger automatically catches the "You ignore your premonition and request
  another quest" line, allowing S&D to correctly handle the resulting quest
  state without manual intervention.

---

### Statistics & History

- **The campaign level now survives a plugin reload.**  `cp_info_level` — the
  level the current campaign was taken at — is persisted to `cp_level_taken`
  whenever `cp info` is parsed, but `init_xml_settings()` (which restores a
  dozen other globals on load) never read it back.  Reloading mid-campaign
  reset it to 0, and `build_room_targets` then filtered targets against level 0.

- **The campaign-time prediction no longer skips itself.**  It looked like it
  fell back to your character's level when the campaign level was unknown:
  `tonumber(cp_info_level) or tonumber(gmcp(...)) or 0`.  But `cp_info_level`
  starts as the number 0, and 0 is truthy in Lua — so the fallback could never
  run, and the `if level <= 0 then return end` guard on the next line silently
  skipped the prediction in exactly the case the fallback existed for.

- **Completing a campaign, GQ or quest that began before S&D loaded is now
  recorded.**  `history_start()` only runs off the "I have selected N targets"
  trigger (and the GQ/quest equivalents), so installing or reloading the plugin
  part way through an activity left no in-progress row.  On completion
  `history_end()` found nothing to update and returned early from inside its
  own `pcall` — which reports success — so the rewards were discarded, nothing
  was written, and the reward panel was shown anyway.  The run simply never
  appeared in history or stats, while looking like it had been recorded.
  Completions with no start row now insert one; the start time is genuinely
  unknown, so duration reads as zero rather than being invented.  Activities
  that end any other way (failed, reset) with no row are still ignored rather
  than fabricated.

- **Activity history log** (`snd history [quest|gquest|campaign]`)  
  Prints the last 20 completed activities from the persistent history database,
  optionally filtered by type.  Each entry shows the completion timestamp,
  number of targets, time taken, and rewards earned.

- **Session summary** (`snd summary`)  
  Prints a compact table of everything completed since the plugin loaded:
  campaign count, quest count, GQs won vs. entered, and total QP, TP, trains,
  practices, and gold earned.

- **Area kill heatmap** (`snd stats areas`)  
  Shows the 30 areas where you have accumulated the most kills, with total kill
  count and distinct mob type count per area (global across all characters).
  Helps identify which areas to prioritize learning.

- **Time-range modifiers for `snd stats`**  
  `snd stats quest`, `snd stats campaign`, `snd stats gquest`, and
  `snd stats overtime` now accept an optional period and count/qualifier to
  narrow results to any time window:
  ```
  snd stats quest              — all time (unchanged)
  snd stats quest day          — today (since midnight)
  snd stats quest day 45       — last 45 days
  snd stats quest day last     — yesterday
  snd stats quest week         — this week (Sun to now)
  snd stats quest week last    — previous full week (Sun–Sat)
  snd stats quest month        — this calendar month
  snd stats quest month 3      — last 3 calendar months
  snd stats quest month last   — previous calendar month
  snd stats quest year         — this calendar year
  snd stats quest year last    — previous calendar year
  ```
  The same modifiers work identically for `campaign`, `gquest`, and
  `overtime`.  `snd stats overtime` with no period still defaults to the
  rolling 14-day window.  Every output table now includes a title row
  showing the activity type and the active time window.

---

### Display & Output

- **Smart-noscan mode now hides unkillable mobs too.**  After a smart scan,
  only mobs on the activity list should be reported.  `consider_mob_line`
  filtered correctly, but `consider_unkillable` — which lives in the XML script
  block — guarded on `con_after_scan`, a chunk-local declared in
  `scanning.lua`.  A Lua local is not visible outside the file it is declared
  in, so from the XML that name resolved to a nil global and the guard silently
  never fired: shopkeepers and divinely-protected mobs were printed even when
  everything else was filtered out.  The flag is now read through an accessor
  that crosses chunks.  A sweep of every module local referenced from the XML
  confirmed this was the only such case.

- **The alternating row color matched in one place and not the other.**
  `color_alternating_row` was read with a default of `#0C0C1A` by the miniwindow
  and the settings popup, but `#000040` by the MUD-side target list — so until
  you set it explicitly, the same setting rendered two different colors
  depending on where you looked.  All four sites now use the value the settings
  popup declares.

- **Reward summary displayed in the tab on activity completion.**  
  When a campaign, global quest, or quest completes, the target list is replaced
  by a compact reward summary showing QP (with daily bonus noted separately),
  gold, TP, trains, and practices, plus the total time taken.  The summary
  persists until the next activity begins.  Quest rewards appear on the QST
  tab below the "You may quest again" line.

- **Table-formatted target notes** (`xset table notes` / `xset table width <n>`)  
  When table notes are enabled, the CP/GQ target list printed to the MUD output
  buffer is formatted in a fixed-width boxed table rather than plain lines.
  Width defaults to 80 characters; `xset table width <n>` adjusts it (max 150).

- **High-DPI displays no longer clip title bar / button text.**  The
  miniwindow's auto-scale heuristic only looked at screen resolution
  (`_screen_w / 1920`), which under-detects a common case: a 1920×1080
  display running Windows at 125–200% scaling still reports a "normal"
  resolution, but the OS renders every bit of text visibly larger, clipping
  chrome that was sized off the un-scaled font metrics.  The scale
  calculation now also checks the OS's actual DPI (`GetDeviceCaps(88)`,
  logical pixels per inch — 96 = 100%) and uses whichever of the two signals
  (resolution or DPI) calls for more scale, feeding a correctly-sized font
  into the same auto-selection this always used.  Not applied when you've
  manually picked a font/size via "Change Font..." — those settings are
  respected as-is.

- **Right-click context menu on the miniwindow.**  
  Right-clicking anywhere on the window background opens a menu with:
  - **Font size** — Small / Medium / Large (current size is checked).
  - **Tab visibility** — toggle the Campaign and Global Quest tabs on or off.
    The Quest tab is always visible.  If the active tab is hidden, the
    window automatically switches to the next available tab.
  - **Window controls** — Hide Window, Bring To Front, Send To Back.  
  Right-clicking directly on a tab header opens a shorter tab-specific menu:
  hide/show that tab (QST tab has no hide option) plus the font size options.

- **Sound alerts** (`xset sound`)  
  Toggles audio notifications that play when a target mob is found during scan
  or spotted nearby.  Requires `.wav` files included with the plugin.

- **Aimed mobs `(!)` now match correctly in scan/consider output.**  
  `strip_mob_flags` only recognized flags whose parenthesized text started
  with a letter (`(F)`, `(Wounded)`, etc.), so Aardwolf's Aimed flag — shown
  as a bare `(!)` rather than a word — was never stripped from the front of
  the mob name.  That left `(!) A ranger's target` unmatched against the
  stored `a ranger's target`, silently breaking `[CP]`/`[GQ]` tagging and
  `mob_sightings` storage for any mob you had aimed.

---

## Quality-of-Life Improvements

### Target Window

- **Modernized target window.**  
  The miniwindow has been redesigned with a cleaner, more information-dense
  layout:
  - **Info bar** between the tabs and the target list shows your current noexp
    status and your TNL (to-next-level).  `[+]` and `[-]` buttons let you raise
    or lower your auto-noexp TNL threshold in increments without opening any menu.
  - **Tab labels** now show contextual detail at a glance — the CP tab includes
    the level at which the campaign was taken; the GQ tab includes the GQ number
    and level range (e.g. `GQ · #1234 · 186-201 · 3`); the QST tab shows quest
    state (`QST ready`, `QST 5m`, `QST done!`, or plain `QST` when on a quest).
  - **Target rows** have a thin colored stripe on the left edge: green for alive
    targets with a known location, gray for dead, orange for the currently
    targeted mob, and red for unknown location.
  - **CP sub-header** shows "Campaign taken at level N" above the target list
    when that information is available.
  - **Stats footer** shows all-time completion stats for the active tab:
    total completed, average time, and personal best (`CP: 42 done  avg 8m 30s  best 3m 12s`).
  - Window size and font scale automatically with your screen resolution.

- **"Diff" column shows each target's area difficulty at a glance.**  
  The CP/GQ target list now includes a Diff column next to Hops, color-coded
  the same way as `xset area list` (gray → green → yellow → orange → red for
  difficulty 1 through 5).  Set an area's rating with
  `xset area edit <key> difficulty <1-5>`.  Blank for targets with an unknown
  or unrated area.

- **Font picker replaces fixed size options.**  
  Right-clicking a tab or the window background now shows "Change Font..."
  which opens the OS font picker dialog.  Any font, size, bold, or italic
  style may be chosen.  The selection is saved globally and reloaded on every
  session.  "Reset Font" returns to the auto-selected default (Dina → Courier
  New → Lucida Console, scaled to screen resolution).  The old Small/Medium/
  Large menu items are removed.

- **Window chrome scales with font size.**  
  The tab bar, info bar (noexp/TNL row), and stats footer heights are no longer
  fixed pixel constants.  Each section grows automatically to fit the chosen
  font so text is never clipped at large font sizes (e.g. 16 pt).

- **Settings tab (SET) — full in-window settings panel.**  
  A new **SET** tab is always visible alongside QST/CP/GQ.  Right-clicking
  anywhere and choosing "Settings..." also jumps to it.  The panel shows every
  user-editable setting with its current value and a live color swatch for
  color settings.  Clicking any row opens the appropriate editor:
  - **Font** → OS font picker (`utils.fontpicker`).
  - **Color** → OS color picker (`utils.pickcolour`) or hex `#RRGGBB` input
    as a fallback.
  - **Toggle** (On/Off) → flips immediately.
  - **Choice** → dropdown via `utils.choose`.
  Settings are grouped into categories:
  - **Font** — font family, size, bold, italic.
  - **Colors — Window** — active tab accent line, tab border, info bar BG,
    status bar BG (previously hardcoded).
  - **Colors — Tabs** — per-tab accent line overrides for QST, CP, and GQ,
    allowing each tab to have its own highlight color.
  - **Colors — Targets** — normal, targeted, server-dead, unknown, alternating
    row tint.
  - **Colors — Quest** — quest ready, quest complete, quest cooldown.
  - **Display** — list mode (scroll/expand), CP tab visibility, GQ tab
    visibility.
  - **Behavior** — debug mode toggle.

- **Scrollable and expandable target list.**  
  CP and GQ target lists are no longer clipped when they exceed the visible
  area.  Two modes are available (toggle via right-click on the **title bar**
  → "Auto-Expand List"):
  - **Scroll mode** (default): the window keeps its current size; a scrollbar
    appears on the right edge when the list is longer than the visible area.
    Click the upper half of the scrollbar track to page up, lower half to page
    down.
  - **Expand mode**: the window automatically grows to fit every entry in the
    active list.  Height is capped at 90% of the screen.

- **Tab order changed: QST → CP → GQ.**  Quest is now the first (leftmost)
  tab and is always visible.  Campaign and Global Quest tabs can be hidden
  via right-clicking a **tab** or the **title bar** menu.  The default active
  tab on load is now Quest.

- **Window close button.**  A × button in the title bar hides the window.
  Right-click the title bar → "Show Window" to restore it, or type
  `xset win show`.

- **Reward summary no longer overflows a short window.**  The QP/gold/TP/
  trains/practices summary that appears after completing a quest, CP, or GQ
  now stops drawing at the bottom of the list area instead of spilling past
  it, matching how the rest of the window already respects that boundary.

---

### Navigation & Automation

- **Quest room list appears automatically on quest accept.**  When a quest is
  assigned, S&D immediately searches for the target room and displays the
  matching room list — no need to type `go` first.  Subsequent `go` commands
  reuse the cached list without repeating the search.

- **Detour and resume — nav state is saved and restored automatically.**  
  Inspired by Obyron's workflow: if you use a room search (e.g. `ms` or `xwhere`)
  while navigating a CP/GQ target, S&D saves your current room list and `nx`
  position before overwriting it.  When you finish the detour and type `xcp`,
  S&D detects the saved state and navigates back to exactly the room you were
  checking — including the correct `nx` index — instead of starting the search
  over from room 1.
  - A message is shown when the save fires: `Nav saved for [Mob] — type 'xcp'
    to resume after your detour.`
  - On restore: `Resumed [Mob] — room N of M.`
  - The save is discarded automatically if the target is killed, the CP ends,
    or you explicitly navigate to a different target.

- **`xcp` auto-navigates for all target types.**  Previously, `xcp` only
  auto-navigated for express targets.  Now:
  - **Room CP:** navigates immediately to the best-matched room (the first
    result from the room search) in addition to showing the full room list.
  - **Area CP:** navigates to the area's start room.
  Express targets continue to navigate as before.

- **`nx-` no longer double-scans.**  Stepping to the previous room with
  `nx-` was always running an extra scan on top of whatever arrival action
  you'd configured with `xset nx` — a stray leftover that `nx` and `go` never
  had.  `nx-` now triggers only the one configured action, same as `nx`/`go`.

---

### Activity States & Feedback

- **Two distinct dead states for CP/GQ targets.**  
  - **Server-dead (waiting for respawn):** Mob appeared as `(Dead)` in
    `cp check` / `gq check` because someone else killed it.  Shown with a
    `[D]` prefix and grayed out — the mob still needs to be killed once it
    respawns.
  - **Player-killed (completed):** Player killed the mob themselves.  Shown
    with a strikethrough line through the mob name in the miniwindow,
    indicating it is done for this CP/GQ run.

- **Quest reward summary now displays immediately after quest completion.**
  The miniwindow QST tab shows QP, gold, TP, trains, and practices as soon as
  the quest is turned in, including during the cooldown period.  Previously the
  reward was only shown once the cooldown expired and the tab read "You may
  quest again."  The cooldown state now reads "Quest not ready." instead of
  the inaccurate "Not currently on a quest."

- **`[CP]`/`[GQ]`/`[Q]` scan tags now show up for unknown-location targets
  too.**  A room-type CP or GQ target whose location isn't in the mapper was
  silently never tagged during `scan`/`consider` even when it was standing
  right in front of you — the activity-tag check only recognized that case
  for area-type targets.  Both now tag correctly.

---

### Campaigns & Level Matching

- **Per-area level range override** (`xset level <areaid> <min> <max>`)  
  Some areas (e.g. `sohtwo` — Outer Space) have a stored level range that
  is too narrow, causing valid targets to be silently filtered out.  This
  command overrides the range used when matching room CP/GQ targets for that
  area.  `xset level <areaid> reset` removes the override.  The global level
  buffer still applies on top of the override max.  `xset level buffer` (no
  args) now lists all configured overrides alongside the buffer value.

- **Suppressed `** Ignoring (level...)` spam.**  Out-of-range room matches
  no longer print a line per result.  Targets with no reachable rooms
  continue to appear as `unknown` in the target list.

---

### Help & Debugging

- **Help system expanded and improved.**
  - `xhelp summary`, `xhelp pathing`, `xhelp level buffer`, `xhelp ms`, and
    entries for `xmobdeaths`, `xwhere`/`xw`, and `xg` refresh/reload added.
  - All `xset mob` subcommands (priority, nohunt, noscan, express, tags,
    clearflags, nowhere) are now reachable via `xhelp mob priority` etc.
    Similarly for `xset mark` and `xset maze` subcommands.
  - `xhelp <word>` now falls through to a full-text content search across all
    topic summaries, syntax lines, and section text when no topic name matches.
    Matched keywords are highlighted in results.
  - `xhelp summary` reorganized by category with clean 80-column alignment.

- **Every command now has help text, and the suite enforces it.**
  Commands live as aliases in the XML and documentation lives in a table in
  `help.lua`, with nothing linking the two — so a command added without a help
  entry stayed invisible until a user typed `xhelp` for it and got nothing
  back.  An audit of all 154 commands found nine undocumented, including
  `snd settings` (the entire settings window) and `xset mob levelok`.  All are
  now documented, along with `xset autonav`, `xset debug`, `xset import`, and
  `xset fontsize` / `xset linespace`.

  Command synonyms now resolve too: `xhelp xgui reload`, `xhelp xrunto`,
  `xhelp hta`, `xhelp xwh`, and `xhelp xset window` previously found nothing
  even though the commands themselves worked.

  `tests/help_coverage_test.lua` re-derives the command list from the XML on
  every run and fails on any command with no help text, so this cannot drift
  again.  It also catches duplicate topic names (which silently shadow a
  topic), `see_also` entries pointing at topics that do not exist, and topics
  that render empty.

- **Removed a dead alias.**  `xset sendecho` was declared with an empty script
  and no body, and was routed away from the MUD — typing it did nothing at all
  and said nothing about why.

- **Debug mode with persistent log file** (`xset debug on|off`)  
  When debug mode is enabled, all `DebugNote` output and all errors are written
  to a timestamped log file (`SnD_debug.log` in the MUSHclient data folder) in
  addition to appearing on screen.  The log can be sent directly to the
  developer for diagnosis.
  - `xset debug on` — enable debug mode, open the log, print its path.
  - `xset debug off` — flush and close the log.
  - `xset debug` — show current state and log path.
  - `snd debug` — show log file path.
  - `snd debug clear` — truncate the log without disabling debug mode.
  - Each log session opens with a header (S&D version, character name,
    timestamp) so multiple sessions in one file are distinguishable.
  - `ErrorNote` output is captured to the log whenever debug mode is on.
  - Out-of-level-range ignored rooms (previously suppressed) are now logged
    to the debug file automatically and also shown on screen in debug mode.

---

### Plugin Updates

- **Fixed: `snd changelog`, the version check and the plugin download never
  even tried.**  `download_file` guarded on a global `async_ok`, but the only
  places that variable was ever assigned declared it `local` inside another
  function.  The global stayed `nil`, so every call took the failure branch and
  printed "Error on file download" without contacting anything.

- **Fixed: `snd update` died on an assertion inside the async library.**
  The third argument to `doAsyncRemoteRequest` means different things in
  different versions of the Aardwolf package — the current one treats it as the
  protocol and infers it from the URL when omitted, while older copies treat it
  as the HTTP verb and reject a missing one.  The module bootstrap passed
  `"GET"` and worked; the update path passed nothing and raised, which only
  surfaced once the manifest URL was fixed and the request was actually
  attempted.  All downloads now go through one helper that tries the modern
  form and falls back to the older one, so either version of the package works.

- **Releases now ship the plugin's modules.**
  The archive contains `Search_and_Destroy.xml`, `sounds/` and `snd_modules/`,
  so a fresh install has working code the moment it is added — no waiting on a
  download before anything can run.  One-time files stay out of it:
  `seed_data.lua` runs once and deletes itself, and `areas.json` is fetched
  only when the areas table is empty, so shipping either would put a file in
  the archive that is stale as soon as it is used.

  `snd_modules/` beside the plugin is also where `snd update` writes, so a
  shipped install updates in place.  The folder is deliberately not called
  `lua/`: that name collides with the personal script folders people keep next
  to their plugins, and it is the path the plugin reserves for a development
  checkout.  Installs from the previous layout still find their modules and
  migrate on the next update.

- **Fixed: a fresh install opened with a wall of errors.**
  MUSHclient validates every trigger's and alias's script name the moment the
  plugin's script block finishes — before the plugin has had a chance to
  download anything.  On a first install the 81 functions the modules define
  did not exist yet, so a new user's first sight of S&D was around a hundred
  `subroutine could not be found` errors.  The plugin then downloaded its
  modules and worked fine, which made it worse: the errors were
  indistinguishable from a real failure.  The script block now declares a
  placeholder for any name that is not already defined, and loading the modules
  replaces them.

- **Fixed: your own `lua` folder could shadow the plugin's modules.**
  `<plugin>/lua/` was preferred over downloaded modules unconditionally.  S&D's
  module names — `util.lua`, `constants.lua`, `settings.lua`, `db.lua`,
  `window.lua`, `help.lua` — are exactly what a personal script folder tends to
  contain, so anyone keeping their own scripts beside their plugins could have
  their `util.lua` loaded in place of S&D's, failing in ways that look nothing
  like the cause.  That folder is now used only when it contains a `.dev`
  marker file.  If S&D modules are found there without one, it says so once
  rather than silently ignoring them.

- **The plugin now says when its modules cannot update.**
  `<plugin>/lua/` is the bootstrap's developer path: modules found there are
  loaded in preference to downloaded ones, and the updater deliberately never
  replaces them so a working copy survives an update.  Extracting the whole
  repository into your plugins folder produces exactly that layout — and then
  every module is pinned while the plugin XML keeps updating normally, leaving
  a new plugin beside stale modules.  It used to happen in total silence; now
  it is reported on load, with the folder named and how to silence it if it
  was intentional.

  Releases also ship an archive containing only the plugin and its sounds, so
  the source tree is not the obvious thing to download.

- **`tools/verify_release.py` checks what was actually published.**
  Every other check in the repository only sees local files, so a push that is
  behind, a file sent to the wrong path, or a missing release tag all look
  fine right up until a user hits them.  This probes the live repository
  through the same `SND_RAW_URL` / `SND_BRANCH` the shipped plugin uses and
  compares the published bytes against the local tree.

- **Every remote URL now derives from one configurable base.**
  The plugin downloads six things — itself, its modules, `manifest.json`,
  `changelog.md`, `areas.json`, and the sound files — and the URLs for them
  were spread across three files, two of them as chunk-locals that could not
  be overridden from anywhere.  Moving the repository meant finding all six.
  They now come from two lines in `Search_and_Destroy.xml`:
  ```
  SND_RAW_URL = "https://host/USER/REPO/~files/%s/%s"   -- branch, then path
  SND_BRANCH  = "alpha"
  ```
  The whole pattern is configurable rather than just the domain, because the
  path shape differs by host (Gitea's `~files/<branch>/<path>` versus GitHub's
  `raw.githubusercontent.com/USER/REPO/<branch>/<path>`).  A test fails the
  build if any file hardcodes a URL of its own.

- **Fixed: `xset sound` could never actually play a sound.**
  Playback looked for the `.wav` files loose in the MUSHclient base directory
  and nothing ever put them there.  A `download_sounds()` existed to fetch
  them but was never called from anywhere — and could not have worked if it
  had been, because it built its download list from two variables that were
  never assigned (both `nil`, so the list was empty) and wrote to a different
  directory than playback read from.  So a documented, help-indexed feature
  was inert on every install.

  The sound files now ship in a `sounds/` folder beside the plugin, and that
  dead download code is gone.  A missing folder reports once rather than on
  every scan.

- **Repointed to the public GitHub repository.**  `SND_RAW_URL` and
  `SND_BRANCH` now resolve to
  `raw.githubusercontent.com/AardCrowley/Search-and-Destroy-Revamp` on `main`.
  Modules, the manifest, the changelog and the seed data come from the branch;
  the plugin file itself is still pulled from a `v<version>` tag, so updating
  gets an immutable release rather than whatever `main` holds at that moment.

  Note that this is a **different repository** from the 5.x releases.  An
  existing 5.99 install checks `Search-and-Destroy/master` for updates and will
  never see this one, so upgrading from 5.x is a manual install rather than an
  automatic update.

- **Fixed: the update check could never fetch the manifest.**
  `manifest.json` lives at the repository root, but it was requested through a
  base URL ending in `lua/`, so `snd update` asked for `lua/manifest.json` and
  got a 404 every time.

- **`snd changelog` now shows what changed since *your* version.**
  The first time you load S&D after an update, the releases you have not seen
  yet are printed automatically, and `snd changelog` on its own does the same
  thing on demand:
  ```
  snd changelog                  -- what changed since your version
  snd changelog all              -- the complete history
  snd changelog since 6.0        -- everything newer than a given version
  ```
  If you are already on the newest release it says so, rather than printing
  nothing — silence is hard to tell apart from a broken command.  If the
  download fails, nothing is recorded as seen, so the notice returns on the
  next load instead of being lost.

  This existed in name only before.  The version-diff branch was unreachable
  (`get_changelog` was only ever called in "show everything" mode), the
  version it compared against was written to settings but never read back so
  it was `nil` on every load, the comparison ran `tonumber()` over version
  strings and would raise on anything that was not a plain number, and the
  URL pointed at a JSON file that does not exist.  Releases are now sections
  in this file, keyed by a `# v<version>` heading and rendered directly.

- **`snd update` now protects local edits instead of quietly reverting
  them.**  If you've tweaked a module file yourself, updating used to apply
  the new upstream version of anything you'd changed and stash your edit in
  a separate `<file>.user.lua` file for you to notice and manually re-apply —
  effectively reverting your change on every update unless you caught it.
  The merge now keeps your edit **live** in the updated file whenever
  upstream hasn't touched that same code; you only see a sidecar note when
  there's a genuine conflict (both sides changed the same thing, or upstream
  removed something you'd modified) that needs your judgment call.
  - **Blank-line-only edits no longer count as a modification** — an extra
    or missing blank line won't trigger a merge or a backup.
  - **The merged result is validated before it's ever written.**  If a merge
    wouldn't produce valid Lua, your existing file is left completely
    untouched and the update reports exactly why the merge failed (with the
    Lua error) instead of silently installing something broken.
  - A backup of your file (`<file>.backup`) is always written before a merge
    is attempted, regardless of outcome.
  - The post-update summary now separately reports plain updates, merges
    with edits preserved, merges needing manual review, and any merge or
    download that failed validation.

---

## What the Revamp Changed Structurally

v6.0 is not a feature patch on top of the original S&D — it is a ground-up
rewrite that happens to preserve all user-facing commands.  The public master
release was a single monolithic XML file containing ~10,000 lines of inline
Lua.  v6.0 replaced that with a proper multi-file plugin architecture.  The
changes below are invisible to the player but explain why the internals look
completely different.

- **Modular Lua architecture.**  
  All code was extracted from the XML script block and split into 17 focused
  modules, each loaded at startup via `dofile`:
  `constants`, `util`, `db`, `settings`, `characters`, `areas`, `mobs`,
  `keywords`, `targets`, `pathing`, `express`, `navigation`, `hunting`,
  `scanning`, `history`, `window`, and `help`.  Each module has a single
  responsibility and declared dependencies.  This makes the codebase
  navigable, testable, and patchable without touching the XML.

- **SQLite database backend.**  
  The original plugin used MUSHclient's `GetVariable`/`SetVariable` store,
  which persists data in an XML state file.  State files are prone to
  corruption, and a single corrupt file means total data loss with no
  recovery path.  SQLite's write-ahead logging and atomic commit model make
  it significantly more resistant to corruption, providing a much more stable
  long-term store.  v6.0 persists all state in `SnDdb.db`.  Tables include:
  `characters`, `areas`, `mob_sightings`, `mob_kills`, `mob_keywords`,
  `mob_tags`, `maze_rooms`, `history`, `settings`, `mob_duplicates`, and
  `room_links`.

- **Per-character and global settings.**  
  Settings moved from MUSHclient plugin variables into the `settings` DB table
  with explicit `char_id` scoping.  Global settings (font, colors, express
  mode) are shared across all characters.  Per-character settings (CP level,
  noexp threshold, nx action) are isolated per character.  The old variable
  names are migrated automatically on first load.

- **GMCP-native character identity.**  
  Character identification (used to scope per-character DB rows) is now driven
  entirely by GMCP data (`char.base.name`), replacing a fragile variable-based
  approach.

- **TSP route optimizer.**  
  A Traveling Salesman Problem solver (`pathing.lua`) computes the shortest
  route through all CP/GQ targets using the mapper's room-distance data.
  Route optimization can be toggled with `xset pathing on|off`.

- **Themed miniwindow.**  
  The target display was rewritten from a plain-text miniwindow into a
  fully-themed, tabbed interface (`window.lua`) that integrates with the
  Aardwolf package theme system.  It auto-inherits color scheme changes and
  participates in the z-order and layout-lock systems.

- **Bootstrap / auto-update.**  
  The plugin can download missing or outdated module files from the Gitea
  server on first install or after an update, then load them without a full
  plugin reinstall.  Module files in the local `lua/` dev folder always take
  precedence over downloaded versions.

- **Help system.**  
  `xhelp` was rewritten as a structured topic system (`help.lua`) with
  category groupings, full-text search, and per-subcommand entries — replacing
  scattered `InfoNote` blocks throughout the codebase.

---

## This Changelog

This file (`changelog.md`) documents all changes in human-readable Markdown
form and tracks v6.0 additions relative to the **public master release** of
S&D (not the private Beta 5.99 branch).  Features that exist in Beta 5.99
but were not yet in master at the time of v6.0 development may appear here
if they were independently re-implemented or extended; a full diff of master
vs. Beta 5.99 has not yet been completed.

Prior version history (v5.0–v5.x) is recorded in the `changelog` JSON file.

### Format

Each release is a level-1 heading — `# v6.0`, `# v6.1` — and everything under
it, up to the next such heading, belongs to that release.  Newest goes first.
Level 1 is reserved for this purpose: the document's own structure starts at
level 2, so a new release is added by prepending a heading, never by
renumbering existing content.

The plugin parses these headings to show a user only what changed since the
version they were running (`snd changelog`), so the version in the heading
must match the plugin's own version string — dotted numbers, `6.1`, not
`alpha-9`.  Anything before the first `# v` heading is ignored, which is why
this note is safe to keep here.
