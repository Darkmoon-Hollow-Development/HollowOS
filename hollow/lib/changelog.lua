-- HollowOS changelog, newest first. Shown in the What's New app, and once after each update.
-- Each release: version, summary, and lists of { title, text } for added, changed and removed.
return {
  {
    version = "1.44.1",
    summary = "HollowOS takes up about a quarter less space, so updates fit again on a computer that's getting full.",
    added = {},
    changed = {
      { "Smaller install", "HollowOS now installs a compact copy of itself: the same code without comments, indentation or spare spaces (827 KB down to about 607 KB). It works exactly the same, and error messages still point at the right line." },
      { "Updates", "Updates download the compact copies too, so they need less room. A computer installed full-size gets its files swapped for the compact ones on its next update, which frees space." },
      { "What's New", "Keeps the 15 latest releases; older ones are in CHANGELOG.md on GitHub." },
    },
    removed = {},
  },
  {
    version = "1.44.0",
    summary = "Stargate extras: a DHD to dial glyph by glyph, a Gate Book shared between your bases, and a Gate Network map.",
    added = {
      { "DHD", "Press 6 to 8 glyphs and DIAL; the point of origin is added for you. An address that's in the book shows its name as you type. Save adds it to the gate's address book." },
      { "Gate Book", "Every address in your gate's book with its glyphs, world and place. Your other bases' books are shared over the network: dial their addresses straight away, or add them to your gate's book." },
      { "Gate Network", "A map of every gate around yours: starred ones yellow, ones in your world cyan, and the live connection glowing red. Tap a gate to dial it. Also a Gate network map monitor board." },
    },
    changed = {
      { "Gate errors", "When the dialing computer turns a command down (a bad address, one already in the book), HollowOS says why instead of showing the gate as disconnected." },
      { "SGC program", "These need the updated SGC dialing program (run its installer again): it now takes dialing by glyphs, sends its address book, and takes new addresses." },
    },
    removed = {},
  },
  {
    version = "1.43.0",
    summary = "More Mekanism: Boilers, SPS and Digital Miner apps.",
    added = {
      { "Boilers app", "Thermoelectric Boilers: steam made against the most it can make, temperature, and the water, steam and coolant tanks. Warns when the water is nearly gone or the steam tank is full, and says why it isn't boiling." },
      { "SPS app", "Supercritical Phase Shifters: antimatter made a tick, the polonium and antimatter tanks, and how long until it's full." },
      { "Digital Miner app", "Blocks left, power and area. Start, stop and reset it, and change its radius, height range and silk touch. A pop-up when it finishes." },
      { "Boilers in Reactors", "Reactors shows your boilers with your reactors and turbines." },
      { "Automate", "Triggers for a Digital Miner finishing and a boiler running low on water." },
      { "Overview tiles", "Digital Miners and the SPS on the Base overview." },
    },
    changed = {
      { "Missing readings", "If a reactor, turbine, radar or Create part doesn't have one of the readings HollowOS asks for (different mod versions differ), its service carries on without it instead of stopping." },
      { "Power app", "Boilers, SPS ports and Digital Miners aren't counted as batteries." },
    },
    removed = {},
  },
  {
    version = "1.42.0",
    summary = "Create: a Trains app for train stations, and a Kinetics app for stress, speeds and speed controllers.",
    added = {
      { "Trains app", "Each Create Train Station with its train: here, arriving or on its way, and its schedule. Tap a station to send its train to one or more stops (once or over and over), or to rename the train or the station." },
      { "Train log", "Every arrival and departure. Pop-ups (off to start with) tell you when a train arrives." },
      { "Kinetics app", "Stressometers (stress used against capacity), Speedometers (RPM) and Rotation Speed Controllers. Set a controller's speed, stop it or reverse it, and give anything a name." },
      { "Overstressed alert", "When a network is overstressed and its machines stop: an alert, the Kinetics board flashes, and the Base overview wakes its monitors." },
      { "Boards", "A Train departures board, a Create kinetics board, and Trains and Kinetics tiles on the Base overview." },
      { "Automate and chat", "Automate triggers for a train arriving and an overstressed network; !trains in chat." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.41.0",
    summary = "Base announcements over speakers, monitors, chat and the network, in-game chat commands, and new Automate triggers and actions.",
    added = {
      { "Announce", "A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go." },
      { "Automatic announcements", "An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off." },
      { "Chat commands", "With an Advanced Peripherals Chat Box, you and your trusted players can type commands in Minecraft chat: !status, !gate, !dial Abydos, !close, !iris, !power, !reactors, !scram, !lockdown, !unlock, !find iron, !announce and !help. Start with $ instead of ! to hide the command from everyone else. Replies only go to whoever asked; anyone else's commands are ignored and logged." },
      { "Alerts in chat", "Red alerts (lockdowns, meltdowns, raids, intruders) go to you privately in Minecraft chat. Trusted players turn them on with !alerts on." },
      { "New Automate triggers", "A fission meltdown is imminent, the fission reactor is SCRAMmed, a turbine's steam tank is full, a camera sees a stranger, a camera sees a hostile mob." },
      { "New Automate actions", "Make an announcement, SCRAM the reactors, close the iris, close the wormhole." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.40.0",
    summary = "Turbines gets its own app, like Fusion and Fission; Reactors still shows them all together.",
    added = {
      { "Turbines app", "One Industrial Turbine at a time in detail: power made and its maximum, steam flow, steam tank, energy buffer, steam coming in, blades, coils and vents. The arrows (or tapping the name) switch turbines." },
      { "Turbine tips", "Says what's holding a turbine back: a full steam tank, a full energy buffer, more steam coming in than it can use, or not enough steam." },
    },
    changed = {
      { "Reactors", "Tapping a turbine opens it in the Turbines app, like reactors open Fusion and Fission. Extra steam moved to the Turbines app." },
      { "Widgets", "The Turbines line opens the Turbines app." },
    },
    removed = {},
  },
  {
    version = "1.39.0",
    summary = "Reactors: every fusion reactor, fission reactor and Mekanism Industrial Turbine on one screen, with the total power they make.",
    added = {
      { "Reactors app", "A card for each fusion reactor, fission reactor and turbine with its status, key numbers and a bar, and the total FE/t in the header. Tap a reactor to open its own app." },
      { "Turbines", "HollowOS now reads Industrial Turbines through their Turbine Valves: power made and maximum, steam flow, steam tank and energy buffer. Several valves on one turbine count once." },
      { "Turbine steam setting", "Tap a turbine to keep extra steam, dump the extra, or dump it all." },
      { "Turbine warnings", "An alert when a turbine's steam tank is full with nothing dumping it, or its energy buffer is full so it has stopped making power." },
      { "SCRAM all", "Shuts down the fission reactor and stops the fusion reactor's fuel at once." },
      { "Reactors board", "A monitor board with every reactor and turbine, and a Turbines tile on the Base overview and in Widgets." },
    },
    changed = {
      { "Power app", "Turbine Valves are no longer counted as batteries (each valve was counted separately)." },
    },
    removed = {},
  },
  {
    version = "1.38.0",
    summary = "Fission: watch and run a Mekanism fission reactor, with auto-SCRAM safety rules and a MELTDOWN IMMINENT alarm.",
    added = {
      { "Fission app", "Temperature (with the 1,200 K damage line), how fast it's heating, damage, coolant, heated coolant, fuel, waste and burn rate. Start, SCRAM and set the burn rate." },
      { "Auto-SCRAM", "On by default: the reactor shuts down on any damage, at 1,000 K, under 10% coolant, over 95% heated coolant or over 90% waste. Safety changes the limits." },
      { "MELTDOWN IMMINENT", "When the reactor is near 1,200 K, its damage is rising, it's out of coolant, or it'll reach 1,200 K within 30 seconds: the app flashes, an alert pops up every 10 seconds and it's logged. Safety can also lock the base down. SCRAM NOW doesn't ask." },
      { "Reactor lost", "If the reactor stops answering during a meltdown, HollowOS says so and logs it." },
      { "Fission board", "A monitor board for the reactor, a tile on the Base overview, a desktop chip and a widget." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.37.1",
    summary = "Security and Colony show their warnings properly in the title bar, and Security's lists keep the important part visible.",
    added = {},
    changed = {
      { "LOCKDOWN in the title bar", "Security's red LOCKDOWN (and Colony's UNDER ATTACK) no longer covers the window's buttons or shows twice." },
      { "Sensor and output lists", "Long names no longer run into the wiring. When space is short, the wiring is shortened, so 'locks' and 'ON' always show." },
    },
    removed = {},
  },
  {
    version = "1.37.0",
    summary = "Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows.",
    added = {
      { "Camera Screens", "Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view." },
      { "Show on a screen", "Watching a camera, Screen puts it on a Camera Screen." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.36.0",
    summary = "Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
    added = {
      { "Cameras app", "Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it." },
      { "Sharp pictures", "Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers." },
      { "Who", "Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items." },
      { "Snap", "Saves what the camera sees as a picture in Images." },
      { "Motion alerts", "A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen." },
      { "Motion log", "Log shows everyone the cameras have seen, with the time, camera and distance." },
      { "Watch from anywhere", "Computers with the same share code (Network) can watch and turn each other's cameras, so you can watch your base from your pocket. Camera alerts reach them too." },
      { "Cameras board", "A new monitor board shows every camera on a wall of pictures, like a security room." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.35.0",
    summary = "The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
    added = {
      { "Import your minimap", "Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the Map window, or put it in the computer's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored." },
      { "Land menu", "The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks." },
    },
    changed = {
      { "Map zoom", "The Map starts zoomed in when it has land to show, and Me zooms in on this computer, so the ground is easy to read." },
      { "Land status", "When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet." },
      { "Maple leaves", "Maple leaves are red on the Map, like they are in game." },
      { "Map buttons", "On pocket computers the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu." },
    },
    removed = {},
  },
  {
    version = "1.34.0",
    summary = "The Map shows the land from above, like a minimap, and a new Phone layout made for pocket computers.",
    added = {
      { "Map terrain", "With an Advanced Peripherals Geo Scanner next to a HollowOS computer (or on a HollowOS turtle), the Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks." },
      { "Shared terrain", "Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels." },
      { "Land button", "The Map's Land button turns the terrain on and off. The Map monitor board shows it too." },
      { "Phone layout", "Settings > Layout > Phone: a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in." },
    },
    changed = {
      { "Pop-ups on phones", "In the Phone layout, pop-ups come down from the top as a banner." },
    },
    removed = {},
  },
  {
    version = "1.33.0",
    summary = "Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
    added = {
      { "Search everything", "Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files." },
      { "Calendar", "Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day." },
      { "App Store games", "2048 and Minesweeper." },
      { "Lock screen", "The lock screen shows the time and day above the card, and new messages and ready quests along the bottom." },
    },
    changed = {
      { "Start search", "Enter opens the first result of any kind, and an empty search says \"Nothing matches\"." },
    },
    removed = {},
  },
  {
    version = "1.32.1",
    summary = "The Widgets button shows on pocket-sized screens too.",
    added = {},
    changed = {
      { "Widgets on small screens", "The Widgets button (a sun next to Start) now fits on pocket computers and small monitors." },
    },
    removed = {},
  },
  {
    version = "1.32.0",
    summary = "A Widgets panel, a Recycle Bin, and screenshots.",
    added = {
      { "Widgets", "A Widgets button next to Start opens a panel of live cards: power, storage, quests, the Stargate, security, the colony, radar, the next timer, the network, new messages, alerts and disk space. Click one to open its app. Only what's connected shows." },
      { "Recycle Bin", "Files deleted in Files or Images go to the Recycle Bin first (on the same drive, so it takes no extra room) and can be put back where they were. Empty it, or delete things for good, from the Recycle Bin app." },
      { "Room for updates", "When the computer runs short of room (an update, a picture, an App Store app), the Recycle Bin is emptied oldest-first before anything else. Settings > Disk space > Clean up empties it too." },
      { "Screenshots", "Press F2, or Screenshot in the quick panel, to save the whole screen as a .bimg picture in Images (on a disk if the computer's short of room)." },
    },
    changed = {
      { "Deleting files", "Files and Images ask to move things to the Recycle Bin instead of deleting them for good." },
    },
    removed = {},
  },
  {
    version = "1.31.0",
    summary = "Disk drives add storage: floppy disks in attached drives hold pictures, App Store apps, a picture wallpaper and update backups when the computer is short of room.",
    added = {
      { "Disks as storage", "Put Disk Drives with floppy disks next to the computer (or on a wired modem). When the computer has less than 150K to spare (kept free for updates), new pictures, App Store apps, a picture wallpaper and the update backup are saved on the disk with the most room instead." },
      { "Pictures on disks", "Images lists pictures on every disk too, and says which disk they're on." },
      { "Move pictures to disks", "Settings > Disk space > Move pictures to disks frees the computer's room by moving your pictures onto disks." },
      { "Disk list", "Settings > Disk space lists every disk with its free space; pick one to name it. The Disk space row counts the disks' room too." },
    },
    changed = {
      { "Update backups", "When there's no room for the update backup on the computer, it goes on a disk rather than being skipped." },
    },
    removed = {},
  },
  {
    version = "1.30.0",
    summary = "Quests gets pins, search and ready alerts, and Settings shows your disk space with a clean-up.",
    added = {
      { "Pinned quests", "Pin a quest from its page. Pinned quests get their own list at the top of Quests, with a * next to them everywhere." },
      { "Search", "Quests > Search finds quests by words in their title or description, or by an item they need (like iron or omnitrix), across every chapter." },
      { "Ready alerts", "When storage gets everything a pinned quest (or one in the chapter you're on) needs, a pop-up tells you it's ready to hand in. Checked every 30 seconds." },
      { "Quests chip", "The desktop's bottom row shows Quests: N ready while quests are ready to hand in. Click it to open Quests." },
      { "Disk space", "Settings > Disk space shows how much room is left (in orange when it's low), clears an old update backup and leftovers, and lists the biggest files so you can delete pictures, programs and store apps you don't need. HollowOS's own files are kept." },
    },
    changed = {
      { "Quest pages", "\"Needs\" names the earlier quests even when they're in another chapter." },
    },
    removed = {},
  },
  {
    version = "1.29.2",
    summary = "The Base overview board shows your quests.",
    added = {
      { "Quests tile", "Base overview gets a QUESTS tile once you've used Quests on that computer: quests done out of the whole book, and the chapter you're on. It turns yellow when quests in that chapter are ready to hand in (storage has everything). Tap it to open the Quests board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.29.1",
    summary = "Quests can import the progress you already have in game.",
    added = {
      { "Import", "Quests > Import reads a copy of your world's data/embersquesting_progress.dat and ticks every quest you've finished in game (and shares them with your network). Drag the file onto the computer's screen while Quests is open, or put it in the computer's folder, then press Import. If the file has more than one player or team, you pick whose." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.29.0",
    summary = "A Quests app for your modpack's Ember's Questing quest book, starting with Chevron Ten.",
    added = {
      { "Quests", "Every chapter and quest from the Chevron Ten quest book: descriptions, tasks, rewards and which quests unlock which. Quests show as done, ready, to do or locked." },
      { "Storage checks", "Item tasks show how many you have in storage, and a quest is marked ready when storage has everything. Advancements, places and kills can't be seen from a computer, so you tick those with Done." },
      { "Shared progress", "Ticking a quest tells every computer on your network that uses the same book, so a team shares one quest log." },
      { "Next quest", "Jumps to the next quest you can do in the chapter (ready ones first)." },
      { "Quests board", "A monitor board with the book's progress, the current chapter and what's next. Tap the chapter to show the next one." },
      { "Other books", "Quests > Book can point at any quest book made with HollowOS's tools/questbook.py." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.28.1",
    summary = "Updates need much less disk space.",
    added = {},
    changed = {
      { "Smaller updates", "Updates used to need room for every changed file twice over (a download copy, then a backup), and the last update's backup was still taking up space while the next one checked. Now the old backup is cleared first, downloads are held in memory instead of on disk, and only the extra size of the new files has to fit. A backup is only kept when there's room for it." },
      { "Clearer message", "If there still isn't room, the message says how much is needed and how much is free." },
      { "Installer", "Running the installer again also clears an old update backup." },
    },
    removed = {},
  },
  {
    version = "1.28.0",
    summary = "Your HollowOS network in one place: see every computer, update or restart them, copy your look to all of them, and message other users. Plus an App Store and a screensaver for monitors.",
    added = {
      { "Network", "A new app listing every HollowOS computer, pocket and display with your network code (the same as the Share code): who's signed in, the version, and whether it's online. Update, restart, message or copy your colours and layout to one computer, or to all of them at once." },
      { "Messages", "Send messages to other HollowOS users on your network (or everyone). Sent messages show one tick when they arrive and two when they've been read; new ones pop up." },
      { "App Store", "Install extra apps from the Darkmoon Hollow repo: Snake, Big Clock and Dice to start with. They appear on the desktop and in Start, and can be updated or removed." },
      { "Monitor screensaver", "Monitors > Saver: after 2 to 30 minutes untouched, boards show drifting stars and the time. Lockdowns, the gate opening, raids and players on radar wake them; the first tap only wakes the board." },
      { "Remote control setting", "Network > More > Remote control: turn it off and other computers can only ask this one to check for updates." },
    },
    changed = {
      { "Colour schemes", "Changing the colours now also recolours apps that are already open." },
      { "Monitors buttons", "Saver sits next to Display code." },
    },
    removed = {},
  },
  {
    version = "1.27.0",
    summary = "Base tools: auto-crafting for low stock (and ME Bridge support), a one-hour power graph, Send all for colony requests, a radar perimeter, and starred Stargate addresses.",
    added = {
      { "Auto-craft", "When you watch an item with a minimum, Storage can ask the network to craft it back up when it runs low (at most once a minute, and not while it's already crafting)." },
      { "ME Bridge", "Storage (and everything that uses it) also works with Applied Energistics 2 through an Advanced Peripherals ME Bridge." },
      { "Power graph", "Power's Graph button shows the last hour: how full your storage was, and power in (green) and out (red)." },
      { "Send all", "Colony > Requests > Send all sends every request that's in storage and starts crafts for the rest. The Colony monitor board has a SEND ALL button too." },
      { "Radar perimeter", "Radar > Zone sets a distance. A player (not trusted) or a ship that comes closer sends an alert, even with their alerts off, and can lock the base down. The ring shows in red on the scope." },
      { "Starred addresses", "Star a Stargate address with * (or F) and it stays at the top of the address book, on the Stargate board and on the pocket's Base remote." },
    },
    changed = {
      { "Radar buttons", "Fire moved next to List so it's always on screen, and Zoom is shorter (x1, x2, x4)." },
      { "Pop-up fix", "After a pop-up closed by itself, clicks on that corner of the screen still opened Alerts. Fixed." },
    },
    removed = {},
  },
  {
    version = "1.26.0",
    summary = "More Windows touches: minimise and close buttons on title bars, Alt+Tab, new colour schemes (including Windows blue and Light), wallpapers, and a right-click menu on the desktop.",
    added = {
      { "Title bar buttons", "In the Windows layout, apps show _ (minimise to the desktop) and x (close) at the right of their title bar." },
      { "Alt+Tab", "Hold Alt and press Tab to switch to the next open app." },
      { "Colour schemes", "Darkmoon Hollow, Windows blue, Dark and Light. Pick one in Settings > Colours or from the desktop's right-click menu; apps and monitors switch straight away." },
      { "Wallpapers", "Stars, Moon, Plain or Gradient, or any PNG: pick it in Images and press Wallpaper. Picture wallpapers use the screen's own colours, so apps and icons keep theirs." },
      { "Desktop menu", "Right-click an empty spot on the desktop: Refresh, Wallpaper, Picture wallpaper, Colours, Layout, Settings and Unhide apps." },
    },
    changed = {
      { "Taskbar buttons", "Clicking the app you're already in minimises it, like Windows." },
      { "Images buttons", "Smooth and Colours show when no picture is picked; click an empty spot to un-pick one. A picked PNG gets a Wallpaper button." },
    },
    removed = {},
  },
  {
    version = "1.25.0",
    summary = "HollowOS now looks like Windows: a taskbar with a Start button along the bottom, a Start menu that opens upwards, desktop icons down the left, and pop-ups in the bottom-right corner.",
    added = {
      { "Taskbar", "The bar moved to the bottom of the screen, like Windows: Start on the left, a button for each open app (click it to switch, x to close it), and the alert badge and clock on the right." },
      { "Start menu", "Start opens a menu upwards from the taskbar, with your name at the top. Type to search it, and press Enter to open the first match. Desktop, Lock, Restart and Shut down are on the right." },
      { "Pop-up notifications", "Alerts appear as a box in the bottom-right corner, above the taskbar, instead of in the bar. Click the box to open Alerts, or its x to close it." },
      { "Layout setting", "Settings > Layout switches between Windows (the new default) and Classic (the Hollow bar at the top). It changes straight away, without a restart." },
    },
    changed = {
      { "Desktop icons", "In the Windows layout, icons run down the left in columns, like a Windows desktop." },
      { "Quick panel", "Clicking the clock opens the quick panel upwards from the taskbar." },
    },
    removed = {},
  },
  {
    version = "1.24.0",
    summary = "A new desktop layout: live status chips along the bottom, a quick panel on the clock, and a desktop you can arrange yourself. Radar also gets a contact log.",
    added = {
      { "Status chips", "The bottom of the desktop shows what's connected at a glance: LOCKDOWN, the Stargate (idle, dialing, open, incoming), power %, storage (OK or how many items are low), the colony (or RAID), radar contacts and running timers. They update every second; click one to open its app." },
      { "Quick panel", "Click the clock: sounds on or off, Quiet mode, the accent colour, Alerts, Settings, Lock, Restart and Shut down, all in one place." },
      { "Quiet mode", "Alerts still go in the list (and the badge still counts them), but they don't pop up over the bar or chime." },
      { "Arrange the desktop", "Right-click an app's tile to open it, move it left or right, move it to the front, or hide it. Hidden apps stay in the Hollow menu, and the menu gets an Unhide entry to bring them back." },
      { "Radar contact log", "Radar's third view, Log, lists everything that came into range with the time, type, distance and direction (newest first, the last 60)." },
    },
    changed = {
      { "Desktop bottom row", "The page arrows and your name moved to the right, to make room for the status chips." },
      { "Clock", "Clicking the clock while a pop-up is showing closes the pop-up and opens the quick panel." },
    },
    removed = {
      { "Signed in as", "The bottom row shows just your name now." },
    },
  },
  {
    version = "1.23.3",
    summary = "Fixes monitors flickering in and out, and the Radar no longer alerts for mobs.",
    added = {},
    changed = {
      { "Monitor flicker", "Monitors stopped flickering in and out. Setting a monitor's text size counts as resizing it in CC, and HollowOS took that as a reason to start the monitor over, which set the text size again, round and round. Apps on monitors (like Hollywood) kept restarting and boards kept redrawing. Now a monitor only starts over when it really changes size." },
      { "Remote displays", "The display program had the same loop and is fixed too. Run the installer on display computers to update it." },
      { "Radar alerts", "Mobs (hostile, other and animals) are only shown on the scope now and never send an alert. Players, projectiles and ships still do, and Alerts only lists those." },
      { "Radar boards", "The Radar board and the overview tile no longer flash red for hostile mobs; they show the count instead." },
    },
    removed = {},
  },
  {
    version = "1.23.2",
    summary = "Hollywood stops flashing on monitors.",
    added = {},
    changed = {
      { "Hollywood flashing", "Hollywood no longer flashes. When it rearranged its panes or a pane switched to something new, the pane sat blank for a moment before filling in. New panes now appear already full." },
    },
    removed = {},
  },
  {
    version = "1.23.1",
    summary = "No more flickering screens.",
    added = {},
    changed = {
      { "Screen flicker", "Screens no longer flicker. Everything is drawn off-screen first and shown in one go, so you never see an app half-way through redrawing (blank for a moment, then filled in). This covers the computer's screen, HollowOS on a monitor, monitor boards and apps on monitors." },
    },
    removed = {},
  },
  {
    version = "1.23.0",
    summary = "A Radar app for Create: Radars: see every contact your radar picks up on a live scope, on the computer or a monitor, with alerts when something hostile shows up.",
    added = {
      { "Radar", "A round scope with north at the top, range rings and the sweep following your Radar Bearing's real angle. Contacts are lettered and coloured by type: P players, H hostiles, M mobs, a animals, S ships (Valkyrien Skies), * projectiles, C contraptions. Tap one to see its distance, direction, height, speed and coordinates." },
      { "Contact list", "List shows everything nearest first, with distance, direction and speed." },
      { "Zoom and Show", "Zoom x1, x2 or x4 into the middle of the scope; Show hides the types you don't care about (like items and animals)." },
      { "Radar alerts", "A notice (and a Security log line) when a new hostile, player, projectile or ship comes into range. Players you've trusted in Security are left out, and Alerts picks which types count." },
      { "Fire button", "If a Create: Radars fire controller is connected, Fire starts every cannon (after you confirm) and CEASE FIRE stops them." },
      { "Radar monitor board", "Monitors > Radar puts the scope on a monitor, with a count of each type along the bottom." },
      { "Overview tile", "The Base overview board shows how many contacts there are, and flashes red when any are hostile." },
      { "Automate triggers", "Radar sees a hostile or projectile, Radar sees a player, and Radar sees a ship or contraption." },
    },
    changed = {
      { "Monitor picker", "\"An app (touch to use it)...\" is now second in the list, so it's on the first page." },
    },
    removed = {},
  },
  {
    version = "1.22.0",
    summary = "Hollywood: movie-style hacker technobabble for your screens, like the hollywood program for Linux terminals.",
    added = {
      { "Hollywood", "Split panes of busy nonsense on a black terminal: scrolling code (HollowOS's own), hex dumps, htop, the Matrix, a system log, a network graph, a file tree and a radar. Panes swap what they show every few seconds and the whole layout rearranges itself, with a byobu-style status bar. Tap or press a key to shuffle it." },
      { "On monitors", "Monitors > An app... > Hollywood fills a big monitor with more panes." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.21.1",
    summary = "Better-looking pictures in Images: smoother gradients, better colours, and all 16 colours on the computer too.",
    added = {
      { "Smooth (dithering)", "Mixes neighbouring colours in tiny patterns so skies, shading and photos look smooth instead of striped. Auto turns it on for photos and off for drawings and pixel art; the Smooth button sets it on or off yourself." },
      { "Colours button", "Colours: 16 gives the picture every colour (the top bar changes colour while you look); Colours: 12 keeps the top bar's own colours." },
    },
    changed = {
      { "Colour picking", "Each picture's 16 colours are fine-tuned to match it more closely." },
      { "Default", "Pictures now use all 16 colours on the computer by default." },
    },
    removed = {},
  },
  {
    version = "1.21.0",
    summary = "An Images app: import pictures and look at them, in colour, on the computer or a monitor.",
    added = {
      { "Images", "Shows pictures using CC's drawing characters (2 x 3 pixels per character) and the 16 colours that suit each picture best. Tap a picture twice (or select it and press View) to look at it; click or press any key to go back." },
      { "Import by dragging", "Drag a PNG file onto the computer's screen and it's saved in /images." },
      { "Import from the web", "Press URL and paste a picture's address. Any kind works (PNG, JPG, GIF, WebP): it's converted to a PNG of the right size on the way." },
      { "Other formats", "Also opens .bimg (sanjuuni) and .nfp (Paint) files, and pictures the Browser saved to /downloads." },
      { "On monitors", "Pick Images for a monitor in Monitors > An app..., then tap a picture: big screens show far more detail." },
    },
    changed = {
      { "Desktop colours", "The desktop puts the HollowOS colours back after an app changes them." },
    },
    removed = {},
  },
  {
    version = "1.20.2",
    summary = "Tapping LIFT LOCKDOWN without a monitor PIN now explains itself on the whole screen.",
    added = {},
    changed = {
      { "No PIN set", "Instead of a small line of text, the board shows NO PIN SET and where to set one. Tap OK to go back." },
    },
    removed = {},
  },
  {
    version = "1.20.1",
    summary = "The LIFT LOCKDOWN button always shows on the Security board during a lockdown.",
    added = {},
    changed = {
      { "LIFT LOCKDOWN", "Shows even before a monitor PIN is set. Without a PIN, tapping it says where to set one (Security > Options > Monitor PIN on the computer)." },
    },
    removed = {},
  },
  {
    version = "1.20.0",
    summary = "Lock down and lift a lockdown right from the Security monitor board, with a PIN keypad.",
    added = {
      { "Lift lockdown on a monitor", "During a lockdown the Security board shows LIFT LOCKDOWN. Tap it for a keypad and enter the monitor PIN. Three wrong tries lock the keypad for 30 seconds and log an alert." },
      { "Monitor PIN", "Security > Options > Monitor PIN (lift lockdown): 4 to 8 numbers, set after your password. Leave it empty to turn it off." },
    },
    changed = {
      { "Lock down button", "Still on the board when the base is secure (tap twice), so the board can both set and lift a lockdown." },
    },
    removed = {},
  },
  {
    version = "1.19.1",
    summary = "HollowOS Pocket now has its own repo, built from HollowOS.",
    added = {
      { "HollowOS Pocket", "A pocket edition in its own repo (Darkmoon-Hollow-Development/HollowOS-Pocket) for the Advanced Ender Pocket Computer: Base opens on start, plus Alerts, Turtles, Map, Chat and pocket tools. It updates from its own repo." },
      { "Editions", "HollowOS can be built as an edition with its own name, version, apps and services (pocket/profile.lua)." },
    },
    changed = {
      { "Alerts", "Discord settings only show where the Discord service runs." },
    },
    removed = {},
  },
  {
    version = "1.19.0",
    summary = "Advanced Ender Pocket Computer support: carry your base in your pocket.",
    added = {
      { "Base app", "On a pocket computer with an ender modem, Base connects to your base computer and shows any of its boards (overview, Stargate, security, power, colony...) or any of its apps, live. Tap to use them, from anywhere, even another dimension." },
      { "Pick from the pocket", "Tap the top bar to switch what's shown, or to switch to another base computer if you have more than one." },
      { "Display code", "Uses the base computer's display code (Monitors > Set display code), so only you can connect." },
    },
    changed = {
      { "Remote displays", "Apps running on remote displays keep going between check-ins instead of restarting." },
    },
    removed = {},
  },
  {
    version = "1.18.0",
    summary = "Every app can run on a monitor, including apps added in later updates.",
    added = {
      { "Apps on monitors", "In Monitors, pick a monitor, then An app... and any app. It runs right on the monitor, sized to fit, and touching the monitor works like clicking. It keeps running in the background, so a Timers, To-do, Calculator or Map monitor stays live." },
      { "Remote displays", "Apps also work on HollowOS Display monitors connected over wireless or ender modems." },
      { "Restart on tap", "If an app on a monitor stops, it says why; tap to start it again." },
    },
    changed = {
      { "Public apps", "Picking an app that can change things (Settings, Terminal, Lua, Security, Automate, Files, Editor, Redstone, Turtles) asks first, since anyone at the monitor can use it." },
    },
    removed = {},
  },
  {
    version = "1.17.1",
    summary = "A World board for monitors.",
    added = {
      { "World board", "Pick World in the Monitors app: the weather in big letters (flashing in a thunderstorm), time of day, moon phase, biome, dimension, light with a warning when mobs can spawn, slime chunk and whether you can sleep." },
      { "World tile", "The Base overview shows the weather too; tap it for the World board." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.17.0",
    summary = "Drive your turtles from any HollowOS computer, keep a to-do list for the base, and find apps by typing in the menu.",
    added = {
      { "Turtles", "Every turtle running HollowOS with your share code shows up with its fuel, items and GPS position. Drive it with the arrow pad or W A S D, Space and Shift; dig up, ahead or down; refuel from its inventory; or start excavate, tunnel, go, turn or refuel on it." },
      { "Turtle agent", "Turtles running HollowOS report themselves and take commands from your other computers, once Alerts > Share has the same share code on both. Each needs a wireless or ender modem." },
      { "To-do", "A checklist for the base: add, tick, edit, hide or clear done items. It notes who added each one." },
      { "Menu search", "Open the Hollow menu and start typing to find an app; Enter opens the first match." },
    },
    changed = {
      { "Menu", "Uses as many columns as it needs, so every app is listed." },
    },
    removed = {},
  },
  {
    version = "1.16.0",
    summary = "More than one account per computer, with admins, users and guests, and a World app for the weather, moon and biome.",
    added = {
      { "Accounts", "Settings > Accounts adds people. Admins can do everything; users can't change the computer (Settings, Terminal, Lua, Automate, Monitors, Devices, Redstone); guests only get harmless apps like Map, Chat and Notes. Each account can have its own password." },
      { "Switch user", "On the lock screen, click the name above the password to pick another account. Apps the new person can't use are closed." },
      { "World", "With an Environment Detector: weather, time, moon phase, biome, dimension, light (and whether mobs can spawn), slime chunks and whether you can sleep." },
      { "Weather in Automate", "New triggers: it's raining, a thunderstorm, clear weather." },
    },
    changed = {
      { "Safe shell", "Only admins can use the safe shell at boot." },
      { "Desktop pages", "When the apps don't fit on one screen, the desktop has pages: scroll, or use the arrows at the bottom." },
    },
    removed = {},
  },
  {
    version = "1.15.0",
    summary = "Storage for bases without Refined Storage, alert sounds through a speaker, and locking by itself when nobody's using the computer.",
    added = {
      { "Chests", "Every chest and barrel on the computer's wired network, searched together, with totals and how full they are. Pick an output chest, then select an item and press Get to pull it there." },
      { "Alert sounds", "With a speaker next to the computer (or on its network), red alerts play an alarm and other alerts a chime. Turn it off in Settings." },
      { "Auto-lock", "Settings > Auto-lock when idle locks the screen after 2 to 30 minutes with nobody using it. Needs a password." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.14.0",
    summary = "A What's New app so everyone can see what each update brings, plus Timers and a Calculator. The TARDIS app is gone.",
    added = {
      { "What's New", "This changelog. It opens by itself the first time HollowOS starts after an update, and any time from the desktop." },
      { "Timers", "Countdown timers (real minutes) and daily alarms (in-game time). They keep running while the app is closed or the screen is locked, and pop up an alert when they go off." },
      { "Calculator", "A calculator with buttons and keyboard input, including brackets, powers and percentages." },
    },
    changed = {
      { "Removed boards", "A monitor still set to a board that no longer exists shows the clock board instead of an error." },
    },
    removed = {
      { "TARDIS", "The TARDIS app, monitor board, overview tile and Automate triggers. The updater deletes the old files by itself." },
    },
  },
  {
    version = "1.13.0",
    summary = "TARDIS Refined support through the Flight Detector and a Create Display Link.",
    added = {
      { "TARDIS", "App, monitor board, overview tile, flight log, landing and low-fuel alerts, and Automate triggers." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.12.0",
    summary = "A Base overview board, a richer Security board and a Stargate activity log.",
    added = {
      { "Base overview board", "A tile per system (gate, security, intruders, power, storage, fusion, colony, alerts). Tap a tile to open that system's board." },
      { "Lock down button", "On the Security board: tap twice to lock the base down. Lifting it still needs the password." },
      { "Stargate log", "The Stargate app's Log button lists recent gate activity." },
    },
    changed = {
      { "Security board", "Shows recent events and intruders, and fits small monitors better." },
    },
    removed = {},
  },
  {
    version = "1.11.0",
    summary = "The Stargate monitor board shows the dial and can control the gate.",
    added = {
      { "Chevrons", "Light up as they lock, with the address being dialled." },
      { "Board controls", "Tap an address twice to dial; Abort, Close Gate and Iris buttons. Only the safe buttons work in a lockdown." },
      { "Recent activity", "Dialling out, wormholes opening and closing, incoming, iris." },
    },
    changed = {
      { "Status", "Reads INCOMING WORMHOLE, DIALING or WORMHOLE OPEN." },
    },
    removed = {},
  },
  {
    version = "1.10.0",
    summary = "More automation, alerts shared between computers, and status on the lock screen.",
    added = {
      { "Automate", "Triggers: at a time of day, an item runs low in RS. Actions: autocraft in RS, dial a gate." },
      { "Shared alerts", "Alerts > Share sends alerts between HollowOS computers with a share code." },
      { "Lock screen status", "Unread alerts, lockdown, power, gate and intruders while locked." },
    },
    changed = {
      { "Option lists", "Long lists scroll and fit long names." },
    },
    removed = {},
  },
  {
    version = "1.9.0",
    summary = "Automation rules, intruder alerts and Notes.",
    added = {
      { "Automate", "When-this-do-that rules for redstone, lockdowns and alerts." },
      { "Intruder alerts", "A Player Detector warns about untrusted players near the base." },
      { "Notes", "Quick notes, kept in backups." },
    },
    changed = {
      { "Desktop", "Fits more apps." },
    },
    removed = {},
  },
  {
    version = "1.8.0",
    summary = "Alerts, Discord, Power and backups.",
    added = {
      { "Alerts", "Every pop-up kept in a list, with an unread badge on the top bar." },
      { "Discord", "Important alerts posted to a Discord webhook." },
      { "Power", "Batteries, energy cells and induction matrices: totals, rates, time to full or empty." },
      { "Backups", "Settings copies HollowOS data to a floppy disk and restores it." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.7.0",
    summary = "MineColonies support.",
    added = {
      { "Colony", "Citizens, huts, requests and work orders; sending requests from Refined Storage; raid alerts." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.6.0",
    summary = "An in-game map.",
    added = {
      { "Map", "Players, waypoints and beacons on a map, on the computer and on monitors." },
    },
    changed = {},
    removed = {},
  },
  {
    version = "1.5.0",
    summary = "HollowOS with automatic updates from GitHub.",
    added = {
      { "Auto-update", "New versions install by themselves, checked against their checksums." },
    },
    changed = {},
    removed = {},
  },
}
