# HollowOS 1.22.0

A desktop operating system for **CC: Tweaked** (Minecraft 1.20.1) in the Darkmoon Hollow look:
midnight-violet panels, moonfire-purple accents, moonlight highlights and a starfield desktop.

By Darkmoon Hollow Development.

![HollowOS desktop](docs/preview-desktop.png)

**What's changed:** see [CHANGELOG.md](CHANGELOG.md), or **Changes** on the HollowOS desktop.

## Requirements

- An **Advanced Computer** (gold) or **Advanced Pocket Computer**. Basic computers have no colour or mouse.
- Works on any screen size: computer (51×19), pocket (26×20) and turtle (39×13).

## Install

**Straight from GitHub** (needs the server's ComputerCraft internet access on):
```
wget run https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS/main/installer.lua
```
For a HollowOS Display computer, add `display` at the end of that line.

Or pick whichever is easiest:

1. **Drag and drop (easiest).** Open the computer in-game and drag `installer.lua` from your PC onto
   its screen. Then type `installer` and answer `y`.
2. **Pastebin.** Upload `installer.lua` to pastebin.com, then on the computer run
   `pastebin get <code> installer` followed by `installer`.
3. **Your own site.** Host `installer.lua` (for example on darkmoonhollow.xyz), then run
   `wget https://darkmoonhollow.xyz/hollowos/installer.lua installer` and `installer`.
4. **Copy the folder.** Copy `hollow/` and `startup.lua` into
   `<world>/computercraft/computer/<id>/` on the server or in your singleplayer save.

If the computer already has a `startup.lua`, the installer keeps it as `startup.old.lua`.
Running the installer again updates HollowOS and keeps your settings and password.

**Uninstall:** `installer uninstall`

## What's in it

- **Boot splash** with the Darkmoon Hollow moon and a loading bar.
- **First-run setup:** computer name, username and an optional password.
- **Login and lock screen.** Passwords are stored as salted SHA-256 hashes, never in plain text.
- **Desktop** with app tiles, a starfield and the moon.
  - **Status chips** along the bottom show what's connected at a glance (lockdown, Stargate, power,
    storage, colony, radar contacts, running timers). Click one to open its app.
  - **Arrange it:** right-click a tile to move it left, right or to the front, or hide it. Hidden
    apps stay in the Hollow menu, which gets an **Unhide** entry.
- **Windows-style layout** (the default): a taskbar along the bottom with the **Start** button,
  a button for each open app (click × to close) and the clock; the Start menu opens upwards and
  you can type to search it; desktop icons run down the left in columns; pop-ups appear as a
  box in the bottom-right corner (click it for Alerts, or × to close). Prefer the old look?
  Settings > **Layout** > Classic.
  - **Title bars:** apps get **_** (minimise to the desktop) and **×** (close) on the right of their
    title bar. Clicking the app you're in on the taskbar minimises it too.
  - **Alt+Tab** switches to the next open app.
- **Phone layout** (the default on pocket computers; Settings > Layout > Phone anywhere): a status bar
  on top (tap it for the notification shade: quick settings and the latest alerts), a home screen with
  a search bar, pages of app icons and a dock (Base, Messages, Map, Quests), and **<** back (close
  the app), **O** home and **[]** recent apps at the bottom.
- **Map terrain:** an Advanced Peripherals **Geo Scanner** next to a HollowOS computer (with its position
  set or GPS), or on a turtle running HollowOS, fills in the ground around it on the Map, like a
  minimap: grass, water, sand, trees, stone, snow, buildings. Computers share what they've scanned,
  so every Map (pockets too) shows it. Turn it off with **Land**.
- **Colours:** Settings > Colours (or right-click the desktop) picks Darkmoon Hollow, Windows blue,
  Dark or Light.
- **Disk drives as storage:** floppy disks in attached Disk Drives add room. While the computer is
  short of space (HollowOS keeps 150K free there for updates), new pictures, App Store apps, a picture
  wallpaper and update backups go on a disk instead. Settings > Disk space lists the disks, can move
  your pictures onto them, and names them.
- **Monitor screensaver:** Monitors > **Saver** shows drifting stars and the time when nobody has
  touched a board for a while. Lockdowns, the gate, raids and players on radar wake it.
- **Wallpapers:** right-click an empty spot on the desktop for Stars, Moon, Plain or Gradient. For a
  picture, pick a PNG in **Images** and press **Wallpaper**.
- **Classic layout top bar:** the Hollow menu, a tab for each open app (click × to close) and the in-game clock.
  A yellow badge (♦ and a number) counts alerts you haven't seen; click it to open Alerts.
- **Widgets:** the Widgets button next to Start opens live cards for power, storage, quests, the
  Stargate, security, the colony, radar, the next timer, the network, messages, alerts and disk space.
  Click a card to open its app.
- **Recycle Bin:** files deleted in Files or Images go there first and can be put back. It's emptied
  oldest-first when the computer runs short of room.
- **Search everything:** type in Start to find apps, settings, your files and folders (on the computer
  and disks) and quests. Enter opens the first result.
- **Screenshots:** press **F2** (or Screenshot in the quick panel) to save the screen as a picture in Images.
- **Quick panel:** click the clock for sounds on/off, Quiet mode (alerts are still listed but don't
  pop up or chime), the accent colour, Alerts, Settings, Lock, Restart and Shut down.
- **Multitasking.** Every app runs at the same time in its own tab; Ctrl+T closes only the app in front.

### Apps

| App | What it does |
|---|---|
| Files | Browse, create, rename, delete, edit and run files. Click once to select, again to open. |
| Terminal | A full CraftOS shell. Type `exit` to close the tab. |
| Editor | Opens any file in the built-in editor (Ctrl for Save / Exit). |
| Lua | The interactive Lua prompt. |
| System | Computer info, uptime, disk usage and open apps (with End buttons). |
| Devices | Lists attached peripherals and their methods. |
| Redstone | Shows inputs and switches outputs (on/off and 0–15) on every side. |
| Chat | Talk with other HollowOS computers over any modem (protocol `hollow_chat`). |
| Browser | A text web browser: address bar and search, clickable links, back, bookmarks, and saving pages or programs to /downloads. |
| Colony | Your MineColonies colony: happiness, citizens, huts, work orders and requests, with requests filled from Refined Storage. **Send all** sends everything in stock and asks the network to craft the rest (also on the Colony monitor board). |
| Map | A live top-down map: players (with a Player Detector), waypoints and other HollowOS computers, with distances and directions. |
| Stargate | Remote control for your Stargate Command dialing computer (`sgc.lua`): gate status, iris, power, address book, Dial, Iris, Close, Stop, and a **Log** of recent gate activity. Star addresses with **\*** (or F) to keep them at the top, on the Stargate board and the pocket remote too. |
| DHD | Dial the Stargate glyph by glyph, like a Dial Home Device, and save new addresses to the gate's address book. |
| Gate Book | Every address with its glyphs, world and place: your gate's book plus the ones your other bases share. Dial, star, or copy another base's address into yours. |
| Gate Network | A map of every gate around yours, with the live connection glowing. Tap a gate to dial it. |
| Security | Base lockdown over redstone: sensors, lockdown outputs, auto-lock on incoming wormholes, siren, and a log. |
| Storage | Your Refined Storage (RS Bridge) or Applied Energistics 2 (ME Bridge) network: search, export, craft, and a watch list with low-stock alerts. Watched items can **auto-craft** back up to their minimum. |
| Fusion | Your Mekanism Fusion Reactor: status, output, plasma and casing temperature, fuel and coolant, injection rate, SCRAM, and auto-SCRAM safety. |
| Fission | Your Mekanism Fission Reactor: temperature, damage, coolant, heated coolant, fuel, waste and burn rate, Start and SCRAM, auto-SCRAM safety rules, and a MELTDOWN IMMINENT alarm. |
| Reactors | Every fusion reactor, fission reactor and Mekanism Industrial Turbine on one screen, with the total power they make and SCRAM all. Tap one to open its own app. |
| Turbines | Your Mekanism Industrial Turbines, one at a time in detail: power, steam flow, steam tank, energy buffer, build, tips, and what to do with extra steam. |
| Boilers | Mekanism Thermoelectric Boilers: steam made, temperature, water, steam and coolant tanks, with a warning when the water runs low. |
| SPS | Mekanism Supercritical Phase Shifters: polonium in, antimatter out, rate, and when the tank is full. |
| Digital Miner | Mekanism Digital Miners: blocks left, power, area; start, stop, reset, and change the radius, height range and silk touch. |
| Trains | Create Train Stations: which train is at each station, arriving or on its way, its schedule, arrivals and departures. Send a train somewhere, rename trains and stations. |
| Kinetics | Create Stressometers, Speedometers and Rotation Speed Controllers: stress against capacity (with an OVERSTRESSED alert), RPM, and setting speeds. |
| Power | Every battery, energy cell and Mekanism induction matrix the computer can see: totals, charge or drain in FE/t, and time until full or empty. **Graph** shows the last hour: stored % and power in/out. |
| Automate | "When this, do that" rules for redstone, lockdowns and alerts, and intruder alerts from a Player Detector. |
| Hollywood | Movie-style hacker screens: split panes of scrolling code, hex dumps, htop, the Matrix, logs, graphs and a radar. Great on a big monitor. |
| Calendar | Events on Minecraft days and times (once, daily or weekly) with a pop-up and chime when they start, and optionally an hour or 3 before. Shows the next two weeks. |
| Quests | Your modpack's Ember's Questing quest book (Chevron Ten built in): chapters, quests, descriptions, tasks and rewards, with your progress. Item tasks are checked against your storage (**ready** when you have enough, with a pop-up for pinned quests and the chapter you're on); tick the rest with **Done**. **Pin** quests to keep them in a list at the top, and **Search** by name or item. Progress is shared with every computer on your network, and there's a Quests monitor board. |
| Network | Every HollowOS computer, pocket and display with your network code (the Share code): who's signed in, version, online or not. **Update**, **Restart**, **Message** or **Copy my look** to one, or **Update all** / **Copy my look to all**. |
| Messages | Messages between HollowOS users on your network, with an inbox, a sent box and receipts (one tick: delivered, two: read). |
| App Store | Extra apps from the Darkmoon Hollow repo (Snake, Big Clock, Dice to start with). Each download is checked against the store's SHA-256 before it's installed into /hollow/store. |
| Radar | Create: Radars on a live scope: players, hostiles, ships and projectiles by distance and direction, alerts, a contact list, a contact log, a **perimeter** (an alert, and optionally a lockdown, when a player or ship gets too close) and a fire button for cannons. Works on monitors too. |
| Cameras | Security cameras from the Hollow Cameras mod: a grid of every camera, a big view you can turn and zoom, Who (what the camera sees), snapshots, motion alerts and a log. Watch your base's cameras from a pocket over the network. Works on monitors too. |
| Images | Import pictures (drag a PNG onto the screen, or paste any picture's web address) and view them in colour; .bimg and .nfp too. |
| Chests | Storage without Refined Storage: every chest and barrel on the wired network, searched together; **Get** pulls items into your output chest. |
| Turtles | Every turtle running HollowOS with your share code: fuel, items, GPS position; drive it (pad or W A S D, Space, Shift), dig, refuel, or run excavate / tunnel / go / turn. |
| To-do | A checklist for the base. |
| World | With an Advanced Peripherals Environment Detector: weather, time, moon phase, biome, dimension, light, slime chunks. |
| Timers | Countdown timers (real time) and daily alarms (in-game time) that pop up an alert, even while the app is closed. |
| Calc | A calculator: buttons or the keyboard, brackets, powers (^) and percentages. |
| Changes | What's New: the changelog for every version. Opens by itself after an update. |
| Notes | Quick notes: gate addresses, coordinates, things to build. Kept in backups. |
| Alerts | Every pop-up HollowOS has shown, newest first, and Discord alerts. |
| Announce | Base announcements: a PA chime on every speaker, a banner on every monitor, Minecraft chat and your other HollowOS computers. Automatic ones for incoming wormholes, lockdowns, meltdowns and raids. Also sets up in-game chat commands. |
| Monitors | Pick what each monitor shows: Stargate, security, storage, fusion, power, map, colony or clock boards, or the whole HollowOS desktop. |
| Settings | Accent colour (Moonfire, Magenta, Moonlight), computer name, username, password, login at boot, splash, **accounts** (admins, users and guests, each with their own password), **auto-lock when idle**, **alert sounds**, backups and updates. |

## Stargate

HollowOS works with both of Eclipse Gate's dialing programs and finds whichever one is running.
Neither needs changing. Check what the dialing computer runs: the launcher menu calls them
**SGC Dialing Screen** (`sgc`) and **Dial Server & Security** (`dialserver`).

- **`sgc`:** on the dialing computer's own keyboard (right-click the computer, not the
  monitor), press **K**. In Eclipse Gate's Stargate Command base, the dialing computer is the one
  labelled **Stargate Command** under the 5×3 screen on the control room's south wall, between two
  redstone lamps. The four **SGC Station** computers under the window don't run `sgc`, so K does
  nothing there. Its screen asks for a remote code; type one and press Enter. (Or tap
  REMOTE on the monitor's gate status page.)
- **`dialserver`:** there's no K. It uses a **PIN**: run `dialserver config` on it to set one
  (it starts as `1234`), then restart dialserver. Stargate Command's security computer runs it
  with a random PIN; `/eclipsegate stargate_command where` shows it.

Then:

1. Connect the two computers with modems: **wired modems on the same cable** network, or a
   **wireless or ender modem** on each (dialserver needs a wireless one). Ender modems reach any
   distance and other dimensions.
2. On HollowOS, open **Stargate**, press **Set code or PIN**, and type the code or PIN.

The header shows which program it found. Dialing asks first, and so does closing the gate.

A busy dialing computer misses some requests: while it waits on the Stargate, ComputerCraft
throws away other events. HollowOS expects that. It sends again, keeps showing the last status
(with "last heard …s ago" if it's been a while), retries Dial, Iris, Close and Stop until they're
answered, and only reports the dialing computer as gone after 45 seconds of silence.

## Security

SecurityCraft blocks only connect to computers through redstone: keypads, keycard readers, retinal
scanners and laser blocks give off a signal, and reinforced doors and alarms take one. HollowOS
works with that:

- **Sensors** are redstone inputs: name one, pick the side it's wired to, and choose whether it
  locks the base down when it trips. Every trip is logged and pops up on screen.
- **Outputs** switch when the base locks down. *On in lockdown* powers alarms, lights or pistons;
  *Off in lockdown* cuts a signal that's normally on, for example the one holding doors open.
- **Lock down** from the Status page. Lifting it needs your HollowOS password.
- **Options:** lock down on an incoming wormhole (on by default), lift it again when the wormhole
  closes, and a siren through a speaker.
- The **log** keeps the last 200 events, with the in-game day and time.

Wire sensors and outputs to the computer's own six sides, or to **Redstone Relays** connected
with wired modems if you need more. A lockdown survives restarts, and security keeps running
while the screen is locked.

## Storage (Refined Storage)

ComputerCraft can only read Refined Storage through **Advanced Peripherals' RS Bridge**. Put the
bridge on your RS network and connect it to the computer: next to it, or through wired modems.

Type to search. Select an item, then use **Export** to send some to a chest touching the
bridge (pick the side), **Craft** to start an autocrafting job, or **Watch** to pin it to the
storage board and get a warning when it drops below a number you choose.

## Browser

A text-mode web browser. Type an address, or words to search with DuckDuckGo, into the bar at
the top. Click links (cyan) to follow them.

- **Toolbar:** **←** back, **@** reload (**x** stops a page that's loading), **H** home,
  **\*** bookmark the page (or remove it). Your bookmarks are on the home page.
- **Keys:** Backspace goes back, arrows / Page Up / Page Down / Home / End scroll, F5 reloads.
- **Save** (bottom right) stores the page in `/downloads`, or anywhere if you type a path. That's
  handy for grabbing Lua programs straight off the web.
- Text files, Lua and JSON are shown as plain text; other files can only be saved.

It shows the words and links of a page: no images, styles or JavaScript, so sites built as web
apps (that need JavaScript) won't work. Simple sites, documentation and wikis read well.

Pages come through ComputerCraft's `http` API, so the server decides what it can reach. If it
says the internet is turned off, an admin can enable `http` in CC: Tweaked's server config. If it
says an address isn't allowed, the server's http rules block that site.

## Colony (MineColonies)

Place an Advanced Peripherals **Colony Integrator** inside your colony's borders and connect it
to the computer (touching it, or through wired modems). You need to be an officer or the owner
of the colony. Open **Colony**:

- **Status:** happiness, citizens, building sites, open requests and work orders, plus warnings
  for idle workers, hungry or hurt citizens, and graves to collect. A red banner shows during a
  raid or attack.
- **Citizens:** each one's job and what they're doing (idle in yellow, hurt in red).
- **Huts:** every building's level out of its maximum, and which are being built.
- **Requests:** what your citizens are asking for, and who for.
- **Work:** the builders' work orders: what, which level, and whether a builder has taken it.

**Filling requests from Refined Storage:** colonists only get items from the Warehouse (Couriers
deliver them), so send requests into the Warehouse. If a Warehouse rack or a Stash is connected to
the computer, HollowOS uses it by itself. Otherwise press **To:** and pick where the items go:

- **A Warehouse rack (best):** put a **wired modem** on one of the racks in your Warehouse, cable
  it to the computer's network and right-click the modem so it turns red. The rack shows up in
  the list, and items sent there go straight into the warehouse for couriers to deliver.
- **A Stash:** couriers carry whatever is put in it to the Warehouse. Place it touching the RS
  Bridge, or connect it with a wired modem.
- **Any chest on the network**, connected the same way (colonists won't take from it).
- **A chest touching the RS Bridge**, on the side you pick (up, down, north...).

Select a request and press **Send** to export what's needed, or turn **Auto** on to send every new
request as soon as it appears (each request once). Sends go in the security log. "No chest on the
RS Bridge's up side" means nothing is there to receive the items: pick another target.

Raids and attacks pop up on every screen and go in the security log. In **Security → Options**,
**Lock down on a colony raid** locks the base down by itself.

## Map

A live top-down map, north up, drawn over the land (see **Land** below). On top it shows the
things ComputerCraft can locate:

- **Players:** attach an Advanced Peripherals **Player Detector** (next to the computer or on a
  wired modem) and every online player appears as their initial, updated every 2 seconds.
  Players in another dimension are listed with that dimension instead.
- **Waypoints:** press **+ Waypoint**, name it, and give its coordinates. Click a spot on the map
  first to start from there. Pick a colour. Select one and press **Remove** to delete it.
- **This computer (@):** press **Set pos** and type its coordinates (F3 shows yours), or choose
  **Use GPS** if you've built a ComputerCraft GPS constellation. Set its dimension there too.
- **Other HollowOS computers:** with a modem, HollowOS computers share their positions, so a
  pocket computer running HollowOS shows where whoever carries it is.

**Land:** the ground comes from two places, and the Map draws both (scanned chunks win):

- **Your minimap.** Xaero's World Map and JourneyMap already know every block you've explored.
  On your PC, turn that into a map file with Python 3:

  ```
  python tools/xaero.py "<instance>/xaero/world-map/<server>/null/mw$<number>" base.hmap --around 2374,2044
  python tools/journeymap.py "<instance>/journeymap/data/mp/<server>" base.hmap --around 2374,2044
  ```

  (`null` is Xaero's overworld folder. `--around` is your base's X,Z; `--radius` sets how far
  around it to keep, 1024 blocks by default, which is about 200 KB.) Open the Map, drag
  `base.hmap` onto the window, and it's imported (or put it in the computer's folder and choose
  **Land → Import a map file**). The copy lives in the disk storage, so it survives updates.
  **Land → Remove the imported map** takes it away; make a new one as you explore more.
- **Geo Scanners.** An Advanced Peripherals Geo Scanner keeps the land around it up to date.

**Moving around:** **-** / **+** or the scroll wheel zoom, drag (or the arrow keys) to pan,
**All** fits everything, **Me** follows this computer, **Aa** turns names on and off. The list
on the right shows each marker's distance and direction; click one to jump to it. The dots
mark chunk corners (or bigger steps when zoomed out), and the scale is in the corner.

## Power

![Power](docs/preview-power.png)

Power finds every energy storage attached to the computer, next to it or through wired modems
(right-click each modem so it turns red):

- **Any Forge Energy block:** batteries, energy cells, capacitors, Mekanism energy cubes and more,
  read through CC: Tweaked in FE.
- **Mekanism induction matrix:** put a computer next to an **Induction Port**. Mekanism counts in
  joules; HollowOS converts to FE (2.5 J = 1 FE) and uses the matrix's own input and output.

The top shows the total stored, the net rate in FE/t and how long until it's full or empty; below
that is each storage with its own bar and rate. When everything drops below 10% and is still
draining, HollowOS raises an alert. There's a **Power** monitor board too.

## Demo (try it without the mods)

[HollowOS Demo](https://github.com/Darkmoon-Hollow-Development/HollowOS-Demo) is HollowOS with a
pretend Stargate, storage, power, fusion reactor, radar, colony, cameras and land built in, so every
app has something to show on any Advanced Computer, even in a fresh world or CraftOS-PC:

`wget run https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS-Demo/main/installer.lua`

It's built from this repo by `demo/make_demo.py` (the pretend devices are in `demo/`).

## Disk space

A ComputerCraft computer has about 1 MB, so HollowOS installs a **compact copy** of itself (`dist/`:
the same code without comments, indentation or spare spaces, made by `build.py` with
`tools/minify.py`; line numbers are kept, so errors still point at the right line of the source).
Updates download the compact copies too. Disk drives with floppy disks add room for your files
(pictures, the imported map, update backups), but HollowOS itself lives on the computer. If a
computer is still too full, a server owner can raise `computer_space_limit` in
`computercraft-server.toml`.

## Pocket computer (Advanced Ender Pocket Computer)

![Base app on a pocket computer](docs/preview-pocket.png)

**Easiest:** install [HollowOS Pocket](https://github.com/Darkmoon-Hollow-Development/HollowOS-Pocket),
the pocket edition, which opens Base on start:
`wget run https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS-Pocket/main/installer.lua`

Or install full HollowOS on a pocket computer with an **ender modem** (craft a pocket computer with an
ender modem: the Advanced Ender Pocket Computer). Then open **Base**:

1. On your base computer, open **Monitors > Set display code** and give it a wireless or ender
   modem.
2. On the pocket, enter the same code. It finds your base computer (and asks which one if
   there are several).
3. Tap the top-right of the pocket screen to pick what to show: any board (Base overview,
   Stargate, Security, Power, Colony, World...) or **any app** on the base computer. Tap the
   picture to use it.

Ender modems reach any distance and other dimensions, as long as the base's chunk is loaded.
The pocket also works with Shared alerts (Alerts > Share), Turtles and Chat like any HollowOS
computer.

## Automation

![Automation](docs/preview-automation.png)

**Automate** runs simple rules all the time, even when the app is closed or the screen is locked.
Press **Add**, pick a *when* and a *then*:

| When... | ...then |
|---|---|
| An incoming wormhole, or any wormhole is open | **Power an output** while it's true (lights, alarms) |
| The base is locked down | **Cut an output** while it's true (doors held open, machines) |
| An intruder is near | **Pulse an output** once (a door, a dispenser, a note block) |
| The colony is raided | **Alert me** with your own text (pop-up, log and Discord) |
| Power is below / above a % | **Lock the base down** |
| At a time of day (in-game, like 6:00 AM) | **Autocraft an item in RS** (again every 2 minutes while still true) |
| An item runs low in Refined Storage | **Dial a gate** from the dialing computer's address book |
| It's night / it's day | |
| A redstone input is on (this computer or a Redstone Relay) | |

Examples: *when Iron Ingot is below 5000, craft 64 Iron Ingot* (keeps it stocked);
*at 6:00 AM, dial Abydos*; *when an incoming wormhole opens, power the gate room's alarm*; *when it's night, power
the base lights*; *when power is below 20%, power the backup generator's enable line*. A green dot
shows which rules are true right now. Select a rule to turn it off or remove it. Give automation
outputs their own sides, separate from the Security app's outputs.

### Intruder alerts

On the **Intruders** tab, turn **Intruder alerts** on (it asks to add you to the trusted list
first). With an Advanced Peripherals **Player Detector** connected, anyone within the **radius** of
the detector who isn't **trusted** raises an alert (and a Discord message), and can lock the base
down. Add friends to the trusted list by their exact Minecraft names. "An intruder is near" is also
a *when* for rules.

## Notes

Write quick notes. **New** asks for a title and opens it in the editor (Ctrl for Save / Exit);
on wide screens the selected note shows on the right. Notes live in `/hollow/data/notes`, so they
go into backups.

## Alerts and Discord

Every pop-up is kept in **Alerts** (the last 100). Important ones (lockdowns, sensors, raids,
SCRAMs, low power, low stock) count towards the yellow badge on the top bar until you open Alerts.

**Discord:** HollowOS can post alerts to a Discord channel, so you hear about a raid or an
incoming wormhole when you're not in-game.

1. In Discord: channel settings → **Integrations** → **Webhooks** → **New Webhook** → **Copy Webhook URL**.
2. In HollowOS: **Alerts** → **Set up Discord**, paste the URL (Ctrl+V) and press Enter. A test
   message is sent straight away.
3. **Alerts only** sends red security-log entries; switch it to **Everything** for the whole log.

**Share between HollowOS computers:** in Alerts, press **Share**, set the same **share code** on
every computer, then turn on **Send this computer's alerts** on the base computers and **Show
other computers' alerts** where you want to see them, like a pocket computer. Each needs a modem
(wireless or ender for distance). Shared alerts show with the sending computer's name.

**Lock screen:** while locked, the bottom line shows unread alerts, lockdown, power, the gate and
any intruder, so you can check the base without unlocking.

The Discord part needs the server to allow HTTP to `discord.com` (it does by default). Keep the webhook URL
private: anyone with it can post to that channel.

## Backups

**Settings** → **Backup to disk** copies everything HollowOS keeps in `/hollow/data` (settings,
password, waypoints, bookmarks, security setup, monitor boards and logs) to a floppy disk in a
disk drive next to the computer. On another computer, put the disk in and choose **Restore from
the disk**; it replaces that computer's settings and restarts. Note the password goes with it.

## Quests (Ember's Questing)

ComputerCraft can't read Ember's Questing directly, so HollowOS reads a copy of the quest book from GitHub
and keeps its own progress. To update the book after changing the quests (or to make one for another pack):

```
python tools/questbook.py "<instance>/config/embersquesting" questbooks/<book_name>
```

**Progress you already have in game:** Ember's Questing keeps it in the world's
`data/embersquesting_progress.dat`. Copy that file to the HollowOS computer (drag it onto the computer's
screen while Quests is open, or put it in `world/computercraft/computer/<id>/` on the server) and press
Quests > **Import**. Run it again whenever you want to catch up.

Push the result. Chevron Ten's book is `questbooks/chevron_ten`, the default; for another book, open
Quests > **Book** > Another book and enter the folder's raw GitHub address (ending in `/`).

## Cameras (Hollow Cameras)

The Cameras app shows the security cameras from the Hollow Cameras mod (peripheral type
`hollow_camera`). Place a camera next to the computer, or connect it with a wired modem
(right-click the modem so it turns red), and open Cameras.

- **Grid:** every camera at once. Tap one to watch it big.
- **Turning:** tap the left, right, top or bottom edge of the picture (or use the arrow keys).
  Scroll, or **+** and **-**, zooms.
- **Who** lists what the camera sees. **Snap** saves the picture in Images. **Name** renames the camera.
- **Sharp / Fast:** Sharp uses ComputerCraft's block characters for six times the detail.
- **Alerts:** a player walking into view alerts and goes in the Security log (players you trust
  don't). Mobs only go in the **Log**. Alerts can also lock the base down when a stranger is seen.
- **From a pocket:** give the base computer and the pocket the same share code (Network), and the
  base's cameras show up in the pocket's Cameras app, with alerts.
- **Monitors:** choose the **Cameras** board for a wall of camera pictures.
- **Camera Screens (real pictures):** a ComputerCraft screen can only show coloured characters, so
  the pictures above are pixelated. The mod's **Camera Screen** block draws a camera's real in-game
  view. **Screens** (in the grid) or **Screen** (watching a camera) chooses what each screen shows.

## Radar (Create: Radars)

The Radar app reads any Create: Radars radar connected to the computer and shows what it sees.

1. Build a radar: a Radar Bearing with dishes on top (powered by Create rotation), or a stationary radar.
2. Put the computer right next to the radar, or connect them with a wired modem (right-click the modem on the radar so it turns red).
3. Open Radar. You need a Create: Radars version with ComputerCraft support.

| Letter | Type |
|---|---|
| P | Player (named, if a Player Detector is connected too) |
| H | Hostile mob |
| M | Other mob |
| a | Animal |
| S | Ship (Valkyrien Skies) |
| * | Projectile |
| C | Create contraption |

- Tap a contact to see its distance, direction, height, speed and coordinates.
- **List** shows contacts nearest first. **Zoom** goes in x2 and x4. **Show** hides types.
- **Alerts** picks which new contacts send a notice. Hostiles, players, projectiles and ships are on by default; players trusted in Security never alert.
- If a fire controller is connected, **Fire** starts every cannon after you confirm, and **CEASE FIRE** stops them.
- On a monitor: Monitors > pick the monitor > **Radar**.
- Automate has three radar triggers (hostile, player, ship) you can use to lock down, sound an alarm or turn on redstone.

## Announcements and chat commands

**Announce** makes an announcement across the whole base: a PA chime on every speaker, a banner
across every monitor board, a message in Minecraft chat (with an Advanced Peripherals **Chat
Box**), and a pop-up on your other HollowOS computers and pockets. Type one or pick a ready-made
one. Some happen by themselves (turn each on or off under **Automatic**): an incoming wormhole,
a lockdown and its all clear, a meltdown warning and a colony raid. Automate rules can announce too.

**Chat commands:** with a Chat Box connected, you and the players on Security's Trusted list can
type these in Minecraft chat. Start with `$` instead of `!` to hide the command from everyone else.
Replies only go to the player who asked, and anyone else's commands are ignored (and logged).

| Command | |
|---|---|
| `!status` | the gate, security, power, reactors and colony at a glance |
| `!gate`, `!dial <name>`, `!close`, `!iris`, `!abort` | the Stargate (no dialing during a lockdown) |
| `!power`, `!reactors`, `!scram` | power storage, reactors and turbines; SCRAM every reactor |
| `!lockdown [reason]`, `!unlock` | lock the base down or lift it |
| `!find <item>` | how many are in storage |
| `!announce <words>` | an announcement to the whole base |
| `!alerts on` / `off` | red alerts sent to you in chat (on for the owner by default) |

## Stargate extras: DHD, Gate Book and Gate Network

These need the **SGC dialing computer** (the Darkmoon Hollow SGC program, updated: run its
installer again), linked in the Stargate app. A Dial Server only dials addresses by name.

- **DHD**: press 6, 7 or 8 glyphs (the point of origin is added for you) and **DIAL**. If the
  address is in the book, its name shows as you type. **Save** adds it to the gate's address book,
  **Book** fills one in, and the arrow takes back the last glyph.
- **Gate Book**: the gate's whole address book with each address's glyphs, world and place.
  HollowOS computers with the same network code share their gates' books, so addresses from your
  other bases show too (in blue, "from ..."): dial them straight away, or **Add to this gate's
  book**. Star an address to keep it at the top.
- **Gate Network**: your gate in the middle and every address around it; starred gates are
  yellow, gates in your own world cyan, and the one being dialled or connected glows red. Tap one
  to dial it. Also a **Gate network map** monitor board.

## Create: trains and kinetics

Put a computer (or a wired modem) against a Create block that talks to ComputerCraft.

**Trains** (Train Station): each station shows its train and whether it's here, arriving or on
its way, plus the train's schedule. Tap a station to send its train somewhere (pick one or more
stops, once or over and over: it waits 5 seconds at each), or rename the train or the station.
**Log** lists arrivals and departures; **Pop-ups** tells you when a train arrives.

**Kinetics**: Stressometers show the stress used against capacity. When a network is
**overstressed** (everything on it stops) you get an alert, the Kinetics board flashes and the
Base overview wakes its monitors. Speedometers show RPM. Tap a Rotation Speed Controller to set its
speed, stop it or reverse it. Tap anything to give it a name (like "Mill line").

**Also:** the **Train departures** and **Create kinetics** monitor boards, tiles on the Base
overview, `!trains` in chat, and Automate triggers for a train arriving and an overstressed network.

## More Mekanism: boilers, SPS and Digital Miners

Each has its own app; with more than one, the arrows (or scrolling) switch between them, and
tapping the name renames one.

- **Boilers** (connect a Boiler Valve): steam made against the most it can make, temperature,
  and the water, steam and coolant tanks. It warns when the water is nearly gone (it stops making
  steam) or the steam tank is full, and says why it isn't boiling. Boilers also appear in
  **Reactors** with your reactors and turbines.
- **SPS** (connect an SPS Port): antimatter made a tick, polonium and antimatter tanks, and how
  long until the antimatter tank is full.
- **Digital Miner**: blocks left to mine, power, its area; **Start**, **Stop**, **Reset** and
  **Area** (radius, lowest and highest Y, silk touch: stop it first). You get a pop-up when it
  finishes.
- Base overview tiles for miners and the SPS; Automate triggers for a finished miner and a boiler
  low on water.

## Reactors and turbines (Mekanism)

**Reactors** shows everything that makes power in one place: the fusion reactor, the fission
reactor and every **Industrial Turbine** (connect a **Turbine Valve**: several valves on one
turbine count once). The header shows the total FE/t.

- Each one gets a card with its status, the numbers that matter and a bar: casing temperature for
  fusion, core temperature for fission, steam flow for turbines. MELTDOWN IMMINENT flashes here too.
- Each one still has its own app (**Fusion**, **Fission**, **Turbines**); tap a card to open it.
- **Turbines** shows one turbine at a time in detail (the arrows switch between them): power made
  and its maximum, steam flow, the steam tank, the energy buffer, blades, coils and vents, a tip
  when something's holding it back, and **Extra steam**: keep it, dump the extra, or dump it all.
- **SCRAM all** shuts down the fission reactor and stops the fusion reactor's fuel at once.
- Turbines warn when their steam tank is full (and nothing is dumping it) and when their energy
  buffer is full, so they've stopped making power.
- **Monitors:** the **Reactors & turbines** board, and a Turbines tile on the Base overview.

## Fission reactor (Mekanism)

Put a **Fission Reactor Logic Adapter** in the reactor's wall and connect it to the computer
(touching it, or on a wired modem). Open **Fission**.

A fission reactor takes damage above **1,200 K**, and at **100% damage it melts down** (with
meltdowns on, it explodes and leaves radiation). HollowOS watches it every second:

- **Auto-SCRAM** (on by default) shuts the reactor down as soon as a safety rule is broken: any
  damage, 1,000 K, under 10% coolant, over 95% heated coolant or over 90% waste. **Safety** changes
  the limits. Turning auto-SCRAM off asks first.
- **MELTDOWN IMMINENT**: when the reactor is close to 1,200 K, its damage is rising, it's out of
  coolant, or it's heating fast enough to reach 1,200 K within 30 seconds. The app flashes, the
  desktop and the Fission board show it, an alert pops up every 10 seconds, and it goes in the
  Security log. **Safety** can also lock the base down. The **SCRAM NOW** button doesn't ask.
- Keep the coolant flowing after a SCRAM: the core keeps heating for a while (decay heat).
- **Monitors:** the **Fission reactor** board, and a tile on the Base overview.

## Fusion reactor (Mekanism)

Put a **Fusion Reactor Logic Adapter** in the reactor's wall (a Fusion Reactor Port works too)
and connect it to the computer: touching it, or through wired modems. Open **Fusion**:

- The top line shows whether it's ignited and what it's producing. Mekanism reports joules;
  HollowOS shows FE at Mekanism's default 2.5 J per FE.
- **- / +** change the injection rate by 2 (Mekanism only allows even rates, 0 to 98);
  **Set rate** types one in.
- **SCRAM** sets injection to 0 so the reaction dies down.
- **Safety:** with auto-SCRAM on (the default, at 90%), HollowOS SCRAMs the reactor by itself
  when the casing reaches that share of its maximum temperature. It also warns you at 75% casing
  heat, when deuterium or tritium drops under 10%, and when the steam tank is full (steam isn't
  being taken out). Ignitions, stops and SCRAMs go into the security log.

The reactor counts as water cooled when it has water in it; the temperature limits follow that.
Ignition is read from the output and plasma temperature, because Mekanism doesn't report it
directly.

## Monitors

Use advanced monitors. Open **Monitors** and tap a monitor to choose what it shows:

- **Stargate status:** the gate state in big letters (flashing red for an incoming wormhole or a
  self-destruct), the chevrons lighting up as they lock, the address being dialled, iris, power,
  the address book and **recent activity** (dialling out, wormholes opening and closing, incoming,
  iris). Tap an address twice to dial it; the bottom row has **ABORT**, **CLOSE GATE** and
  **OPEN / CLOSE IRIS**. During a lockdown only the safe buttons work (abort, close the gate, close
  the iris). Wide monitors show the address book and recent activity side by side.

  ![Stargate board](docs/preview-gate-board.png)
- **Any app:** pick **An app...** and choose any HollowOS app (including ones added in later
  updates). It runs on the monitor itself, sized to fit; touching the monitor works like
  clicking. It keeps running in the background, so Timers, To-do, Map or Calculator stay live.
  Typing isn't possible on a monitor, so anything that asks you to type (a name, a search) is done
  on the computer. Apps that can change things ask first, since anyone at the monitor can use them.
- **Base overview:** a tile for each system this computer can see (Stargate, security,
  intruders, power, storage, fusion, colony, alerts) with its state and colour at a glance. Tap a
  tile to show that system's full board; it comes back to the overview after a minute untouched,
  or tap **◄ BACK**.

  ![Base overview](docs/preview-overview.png)
- **Security status:** SECURE or a flashing LOCKDOWN, every sensor, any intruder, and the recent
  events. **LOCK DOWN** on the bottom row (tap twice) locks the base from the monitor; lifting a
  lockdown still needs the password on the computer.
- **Storage:** RS energy and space used, then your watched items (♦, red when low) followed by
  everything else by amount. Tap the **◄ / ►** arrows on the bottom row to page through it;
  this works on wired and remote (HollowOS Display) monitors too.
- **Fusion reactor:** IGNITED / COLD / OVERHEATING / SCRAM in big letters, output in FE/t,
  plasma and casing temperature against their limits, fuel and coolant, and a graph of the
  last minute's output when the monitor is tall enough.
- **Map:** the live map, zoomed to fit everyone in this dimension, with names.
- **MineColonies:** citizens (or a flashing **RAID!**), happiness, and how many citizens are hurt,
  hungry or idle. Below that, tap **REQUESTS**, **WORK**, **HUTS** or **CITIZENS** to switch lists,
  and the arrows to page through them. Tap a request to send it from Refined Storage (it shows how
  many you have, and "sent" once it's gone). Citizens with problems are listed first, huts being
  built first. When nobody has touched the monitor for a minute it cycles through the lists by
  itself, 15 seconds each.
- **Power:** the total stored in big letters (flashing red when it's nearly empty and draining),
  the rate, the time until full or empty, and each storage.
- **Clock and name:** the in-game time and the computer's name.
- **HollowOS desktop:** the whole OS on the monitor, used by touch. Type on the computer. This
  applies after a restart.

Text size adjusts to the monitor. **Identify** shows each monitor's name on it.

### Monitors on modems

- **Wired modems:** connect monitors with wired modems and networking cable, and right-click each
  modem so it turns red. They show up in Monitors by their network name (like `monitor_0`) and
  work exactly like monitors next to the computer, including the HollowOS desktop.
- **Wireless or ender modems:** a monitor can't attach to a computer over the air, so put a
  second computer next to those monitors, with a wireless or ender modem, and run
  **HollowOS Display** on it:
  1. In HollowOS, open **Monitors** and press **Set display code**.
  2. On the other computer, get the installer and run `installer display`. It asks for the code
     the first time, and starts by itself when that computer boots.
  3. Its monitors appear in the Monitors app as **→ name / monitor**. Pick a board for each one.

  HollowOS draws the boards and sends the finished screens, so they look the same as local
  monitors and update about twice a second. One display computer can drive several monitors,
  and you can have as many display computers as you like. The HollowOS desktop itself can't run
  on a remote display; use a wired modem for that. Run `hollow-display reset` to change the code.

## Updates

HollowOS updates itself from this GitHub repo. About 20 seconds after it starts, and then every
6 hours, it reads `manifest.lua` from the repo. If there's a newer version:

1. It downloads every changed file into a staging folder, and checks each one against its
   SHA-256 in the manifest. If any file doesn't match, it stops and changes nothing.
2. It swaps the new files in, keeping the old ones in `/hollow/.backup`.
3. The top bar shows **Restart to update**. Click it to restart into the new version.

Your settings, password and logs (`/hollow/data`) are never touched. In **Settings → Updates**
choose **Automatic** (the default), **Ask first** (shows "Install …" in Settings), or **Only when
I check**. The **HollowOS x.y.z** row checks right away.

HollowOS Display computers update themselves from the same repo too.

**Releasing a version:** bump `VERSION` in `hollow/boot.lua`, run `python3 build.py` (it rebuilds
`installer.lua` and `manifest.lua`), and push. Every HollowOS computer picks it up within 6 hours,
or straight away from Settings. The repo must stay public: ComputerCraft can't sign in to GitHub.

## Safe shell

Press **S** during the boot splash to get the plain CraftOS shell. If a password is set you must
enter it first. If HollowOS ever crashes it shows the error; with a password set it restarts
instead of opening a shell.

Like every CC: Tweaked OS, the password protects the desktop but not the files: anyone who can
break the computer or boot it from a disk drive can still reach them.

## Customising

**Colours** live in `hollow/lib/theme.lua`. CC: Tweaked lets every one of the 16 terminal colours
be remapped to any RGB value, so the hex codes there are the real brand colours:

| Slot | Hex | Used for |
|---|---|---|
| black | `#16142B` | background (hollow-900) |
| gray | `#2A2650` | panels and cards |
| blue | `#3F257C` | top bar (moonfire-900) |
| purple | `#8656F3` | main accent (moonfire-500) |
| magenta | `#C93FB8` | logo magenta, alternate accent |
| lightBlue | `#BFD3FF` | moonlight: the moon, highlights |
| white | `#F3F1FA` | text (hollow-50) |
| lightGray | `#9D97BB` | dim text (hollow-300) |

**Adding an app:** put a Lua file in `hollow/apps/` and add a line to the `apps` table in
`hollow/boot.lua`. Background services live in `hollow/services/`. Apps get a `hollow` table with `hollow.ui` (drawing, buttons, dialogs),
`hollow.theme`, `hollow.launch(title, fn)`, `hollow.open(appId)`, `hollow.notify(text)`,
`hollow.setTitle(text)` and `hollow.config`.

**Rebuilding the installer** after changing files: `python3 build.py`.
