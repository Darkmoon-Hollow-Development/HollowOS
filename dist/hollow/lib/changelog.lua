

return{
{
version="1.44.1",
summary="HollowOS takes up about a quarter less space, so updates fit again on a computer that's getting full.",
added={},
changed={
{"Smaller install","HollowOS now installs a compact copy of itself: the same code without comments, indentation or spare spaces (827 KB down to about 607 KB). It works exactly the same, and error messages still point at the right line."},
{"Updates","Updates download the compact copies too, so they need less room. A computer installed full-size gets its files swapped for the compact ones on its next update, which frees space."},
{"What's New","Keeps the 15 latest releases; older ones are in CHANGELOG.md on GitHub."},
},
removed={},
},
{
version="1.44.0",
summary="Stargate extras: a DHD to dial glyph by glyph, a Gate Book shared between your bases, and a Gate Network map.",
added={
{"DHD","Press 6 to 8 glyphs and DIAL; the point of origin is added for you. An address that's in the book shows its name as you type. Save adds it to the gate's address book."},
{"Gate Book","Every address in your gate's book with its glyphs, world and place. Your other bases' books are shared over the network: dial their addresses straight away, or add them to your gate's book."},
{"Gate Network","A map of every gate around yours: starred ones yellow, ones in your world cyan, and the live connection glowing red. Tap a gate to dial it. Also a Gate network map monitor board."},
},
changed={
{"Gate errors","When the dialing computer turns a command down (a bad address, one already in the book), HollowOS says why instead of showing the gate as disconnected."},
{"SGC program","These need the updated SGC dialing program (run its installer again): it now takes dialing by glyphs, sends its address book, and takes new addresses."},
},
removed={},
},
{
version="1.43.0",
summary="More Mekanism: Boilers, SPS and Digital Miner apps.",
added={
{"Boilers app","Thermoelectric Boilers: steam made against the most it can make, temperature, and the water, steam and coolant tanks. Warns when the water is nearly gone or the steam tank is full, and says why it isn't boiling."},
{"SPS app","Supercritical Phase Shifters: antimatter made a tick, the polonium and antimatter tanks, and how long until it's full."},
{"Digital Miner app","Blocks left, power and area. Start, stop and reset it, and change its radius, height range and silk touch. A pop-up when it finishes."},
{"Boilers in Reactors","Reactors shows your boilers with your reactors and turbines."},
{"Automate","Triggers for a Digital Miner finishing and a boiler running low on water."},
{"Overview tiles","Digital Miners and the SPS on the Base overview."},
},
changed={
{"Missing readings","If a reactor, turbine, radar or Create part doesn't have one of the readings HollowOS asks for (different mod versions differ), its service carries on without it instead of stopping."},
{"Power app","Boilers, SPS ports and Digital Miners aren't counted as batteries."},
},
removed={},
},
{
version="1.42.0",
summary="Create: a Trains app for train stations, and a Kinetics app for stress, speeds and speed controllers.",
added={
{"Trains app","Each Create Train Station with its train: here, arriving or on its way, and its schedule. Tap a station to send its train to one or more stops (once or over and over), or to rename the train or the station."},
{"Train log","Every arrival and departure. Pop-ups (off to start with) tell you when a train arrives."},
{"Kinetics app","Stressometers (stress used against capacity), Speedometers (RPM) and Rotation Speed Controllers. Set a controller's speed, stop it or reverse it, and give anything a name."},
{"Overstressed alert","When a network is overstressed and its machines stop: an alert, the Kinetics board flashes, and the Base overview wakes its monitors."},
{"Boards","A Train departures board, a Create kinetics board, and Trains and Kinetics tiles on the Base overview."},
{"Automate and chat","Automate triggers for a train arriving and an overstressed network; !trains in chat."},
},
changed={},
removed={},
},
{
version="1.41.0",
summary="Base announcements over speakers, monitors, chat and the network, in-game chat commands, and new Automate triggers and actions.",
added={
{"Announce","A new app for base announcements: type one, or pick a ready-made one (offworld activation, SG team to the gate room, all clear...). It plays a PA chime on every speaker, puts a banner across every monitor board, posts it in Minecraft chat and sends it to your other HollowOS computers. Where chooses where they go."},
{"Automatic announcements","An incoming wormhole (\"Unscheduled offworld activation\"), a lockdown and its all clear, a meltdown warning and a colony raid are announced by themselves. Automatic turns each one on or off."},
{"Chat commands","With an Advanced Peripherals Chat Box, you and your trusted players can type commands in Minecraft chat: !status, !gate, !dial Abydos, !close, !iris, !power, !reactors, !scram, !lockdown, !unlock, !find iron, !announce and !help. Start with $ instead of ! to hide the command from everyone else. Replies only go to whoever asked; anyone else's commands are ignored and logged."},
{"Alerts in chat","Red alerts (lockdowns, meltdowns, raids, intruders) go to you privately in Minecraft chat. Trusted players turn them on with !alerts on."},
{"New Automate triggers","A fission meltdown is imminent, the fission reactor is SCRAMmed, a turbine's steam tank is full, a camera sees a stranger, a camera sees a hostile mob."},
{"New Automate actions","Make an announcement, SCRAM the reactors, close the iris, close the wormhole."},
},
changed={},
removed={},
},
{
version="1.40.0",
summary="Turbines gets its own app, like Fusion and Fission; Reactors still shows them all together.",
added={
{"Turbines app","One Industrial Turbine at a time in detail: power made and its maximum, steam flow, steam tank, energy buffer, steam coming in, blades, coils and vents. The arrows (or tapping the name) switch turbines."},
{"Turbine tips","Says what's holding a turbine back: a full steam tank, a full energy buffer, more steam coming in than it can use, or not enough steam."},
},
changed={
{"Reactors","Tapping a turbine opens it in the Turbines app, like reactors open Fusion and Fission. Extra steam moved to the Turbines app."},
{"Widgets","The Turbines line opens the Turbines app."},
},
removed={},
},
{
version="1.39.0",
summary="Reactors: every fusion reactor, fission reactor and Mekanism Industrial Turbine on one screen, with the total power they make.",
added={
{"Reactors app","A card for each fusion reactor, fission reactor and turbine with its status, key numbers and a bar, and the total FE/t in the header. Tap a reactor to open its own app."},
{"Turbines","HollowOS now reads Industrial Turbines through their Turbine Valves: power made and maximum, steam flow, steam tank and energy buffer. Several valves on one turbine count once."},
{"Turbine steam setting","Tap a turbine to keep extra steam, dump the extra, or dump it all."},
{"Turbine warnings","An alert when a turbine's steam tank is full with nothing dumping it, or its energy buffer is full so it has stopped making power."},
{"SCRAM all","Shuts down the fission reactor and stops the fusion reactor's fuel at once."},
{"Reactors board","A monitor board with every reactor and turbine, and a Turbines tile on the Base overview and in Widgets."},
},
changed={
{"Power app","Turbine Valves are no longer counted as batteries (each valve was counted separately)."},
},
removed={},
},
{
version="1.38.0",
summary="Fission: watch and run a Mekanism fission reactor, with auto-SCRAM safety rules and a MELTDOWN IMMINENT alarm.",
added={
{"Fission app","Temperature (with the 1,200 K damage line), how fast it's heating, damage, coolant, heated coolant, fuel, waste and burn rate. Start, SCRAM and set the burn rate."},
{"Auto-SCRAM","On by default: the reactor shuts down on any damage, at 1,000 K, under 10% coolant, over 95% heated coolant or over 90% waste. Safety changes the limits."},
{"MELTDOWN IMMINENT","When the reactor is near 1,200 K, its damage is rising, it's out of coolant, or it'll reach 1,200 K within 30 seconds: the app flashes, an alert pops up every 10 seconds and it's logged. Safety can also lock the base down. SCRAM NOW doesn't ask."},
{"Reactor lost","If the reactor stops answering during a meltdown, HollowOS says so and logs it."},
{"Fission board","A monitor board for the reactor, a tile on the Base overview, a desktop chip and a widget."},
},
changed={},
removed={},
},
{
version="1.37.1",
summary="Security and Colony show their warnings properly in the title bar, and Security's lists keep the important part visible.",
added={},
changed={
{"LOCKDOWN in the title bar","Security's red LOCKDOWN (and Colony's UNDER ATTACK) no longer covers the window's buttons or shows twice."},
{"Sensor and output lists","Long names no longer run into the wiring. When space is short, the wiring is shortened, so 'locks' and 'ON' always show."},
},
removed={},
},
{
version="1.37.0",
summary="Camera Screens: show a camera's real in-game picture, not pixels, on the Hollow Cameras mod's screen blocks, and choose what each screen shows.",
added={
{"Camera Screens","Screens lists every Camera Screen from the Hollow Cameras mod (here and on your other computers) and picks which camera each one shows, or turns it off. The screen draws the camera's real in-game view."},
{"Show on a screen","Watching a camera, Screen puts it on a Camera Screen."},
},
changed={},
removed={},
},
{
version="1.36.0",
summary="Security cameras: watch, turn and zoom the cameras from the Hollow Cameras mod, get an alert when someone walks into view, and save snapshots.",
added={
{"Cameras app","Watch security cameras from the Hollow Cameras mod. Every camera shows in a grid; tap one to watch it big. Tap the edges of the picture (or use the arrow keys) to turn it, scroll or use + and - to zoom, and Name renames it."},
{"Sharp pictures","Pictures use ComputerCraft's block characters for six times the detail. Sharp switches to Fast (one dot per character) for slow servers."},
{"Who","Lists everyone and everything the camera can see, nearest first: players, hostile mobs, animals and items."},
{"Snap","Saves what the camera sees as a picture in Images."},
{"Motion alerts","A player walking into view pops up an alert and goes in the Security log. Mobs only go in the camera log, like the radar. Alerts sets what alerts, and can lock the base down when a stranger is seen."},
{"Motion log","Log shows everyone the cameras have seen, with the time, camera and distance."},
{"Watch from anywhere","Computers with the same share code (Network) can watch and turn each other's cameras, so you can watch your base from your pocket. Camera alerts reach them too."},
{"Cameras board","A new monitor board shows every camera on a wall of pictures, like a security room."},
},
changed={},
removed={},
},
{
version="1.35.0",
summary="The Map can show everything you've explored: import your Xaero's World Map or JourneyMap map and the land fills in like your minimap.",
added={
{"Import your minimap","Land > Import a map file reads a .hmap file made from Xaero's World Map (tools/xaero.py) or JourneyMap (tools/journeymap.py) on your PC. Drag it onto the Map window, or put it in the computer's folder. Water, grass, autumn trees, sand, stone, roads and buildings show in colour under the players and waypoints, as far as you've explored."},
{"Land menu","The Land button now opens a menu: turn the land on or off, import a map, remove the imported map, or forget scanned chunks."},
},
changed={
{"Map zoom","The Map starts zoomed in when it has land to show, and Me zooms in on this computer, so the ground is easy to read."},
{"Land status","When there's no land, the bottom line says why: no position set, a scanner problem, or nothing scanned or imported yet."},
{"Maple leaves","Maple leaves are red on the Map, like they are in game."},
{"Map buttons","On pocket computers the Map's Land button was cut off the toolbar. It fits now, and turning names on and off moved into the Land menu."},
},
removed={},
},
{
version="1.34.0",
summary="The Map shows the land from above, like a minimap, and a new Phone layout made for pocket computers.",
added={
{"Map terrain","With an Advanced Peripherals Geo Scanner next to a HollowOS computer (or on a HollowOS turtle), the Map fills in the ground around it: grass, water, sand, trees, stone, snow and buildings, in colour, under the players and waypoints. It scans every 20 seconds and keeps up to 400 chunks."},
{"Shared terrain","Every HollowOS computer shares what it has scanned over rednet, so maps on other computers and pockets show it too. A turtle with a scanner and GPS maps the ground as it travels."},
{"Land button","The Map's Land button turns the terrain on and off. The Map monitor board shows it too."},
{"Phone layout","Settings > Layout > Phone: a status bar on top (tap it for the notification shade with quick settings and the latest alerts), a home screen with a search bar, pages of app icons and a dock, and back, home and recent-apps buttons at the bottom. Back closes the app you're in."},
},
changed={
{"Pop-ups on phones","In the Phone layout, pop-ups come down from the top as a banner."},
},
removed={},
},
{
version="1.33.0",
summary="Start searches everything, a new Calendar app with reminders, a richer lock screen, and two more games in the App Store.",
added={
{"Search everything","Typing in Start now finds settings, your files and folders (on the computer and disks) and quests, as well as apps. Files open in the right app: text in the Editor, pictures in Images, anything else in Files."},
{"Calendar","Plan events on Minecraft days and times, once, daily or weekly. A pop-up and chime tell you when one starts, and optionally an hour or 3 (game time) before. The next two weeks show at the top; tap a day to see just that day."},
{"App Store games","2048 and Minesweeper."},
{"Lock screen","The lock screen shows the time and day above the card, and new messages and ready quests along the bottom."},
},
changed={
{"Start search","Enter opens the first result of any kind, and an empty search says \"Nothing matches\"."},
},
removed={},
},
{
version="1.32.1",
summary="The Widgets button shows on pocket-sized screens too.",
added={},
changed={
{"Widgets on small screens","The Widgets button (a sun next to Start) now fits on pocket computers and small monitors."},
},
removed={},
},
}
