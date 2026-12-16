-- HollowOS Demo's changelog, newest first. Shown in Changes (What's New).
return {
  {
    version = "1.3.0",
    summary = "Everything new in HollowOS since the last demo, and a much smaller install.",
    added = {
      { "New HollowOS apps", "Reactors, Turbines, Boilers, SPS, Digital Miner, Trains, Kinetics, Announce, DHD, Gate Book and Gate Network, from HollowOS 1.39 to 1.44." },
      { "Pretend gate book", "The pretend Stargate has glyphs, worlds and places for every address, so the DHD, Gate Book and Gate Network map all work." },
    },
    changed = {
      { "Smaller install", "The demo installs a compact copy of itself (no comments or indentation), about a quarter smaller." },
    },
    removed = {},
  },
  {
    version = "1.2.0",
    summary = "A pretend fission reactor, and a meltdown scenario: every 10 to 15 minutes its coolant pump fails and the reactor heads for a meltdown.",
    added = {
      { "Pretend fission reactor", "Burns 8 mB/t at about 850 K. Its temperature follows the burn rate and the coolant, it takes damage above 1,200 K and melts down at 100%." },
      { "Meltdown scenario", "The coolant pump fails for 45 seconds. The coolant runs out, the core heats up fast and MELTDOWN IMMINENT goes off. Auto-SCRAM shuts it down, decay heat takes it to about 1,190 K, then it cools. Two and a half minutes later the pump is fixed and the reactor starts again." },
      { "Real meltdowns", "Turn auto-SCRAM off and wait for the pump to fail: the reactor melts down and is gone for a minute before it's rebuilt." },
    },
    changed = {
      { "HollowOS 1.38.0", "Includes the new Fission app." },
    },
    removed = {},
  },
  {
    version = "1.1.0",
    summary = "Pretend security sensors, and random lockdowns: now and then an intruder sets off a laser and the base locks down.",
    added = {
      { "Pretend sensors", "Five sensors on two Redstone Relays: Front door keypad, Corridor motion sensor, Gate room laser, Vault laser grid and Vault door retinal scanner. The keypad, motion sensor and scanner go off every minute or two as people come and go." },
      { "Pretend outputs", "Alarm lights, Blast doors, Front door and Vault seal switch when the base locks down." },
      { "Random lockdowns", "Every 6 to 11 minutes an intruder trips the Gate room laser or the Vault laser grid, which locks the base down with the siren. A demo lockdown lifts itself after a minute if you don't lift it first." },
      { "Siren", "A pretend speaker, so lockdowns play the siren (silently)." },
    },
    changed = {
      { "Incoming wormholes", "A lockdown from an incoming wormhole ends when the wormhole closes." },
      { "HollowOS 1.37.1", "Includes the Security and Colony title bar fixes." },
    },
    removed = {},
  },
  {
    version = "1.0.0",
    summary = "HollowOS Demo: all of HollowOS, with a pretend Stargate, storage, power, fusion reactor, radar, colony, cameras and land, so every app has something to show without any mods.",
    added = {
      { "Pretend Stargate", "Dials any of 14 addresses a chevron a second, holds the wormhole open for 38 seconds, opens and closes the iris, and gets an incoming wormhole every few minutes." },
      { "Pretend storage", "A Refined Storage system with about 40 items from Minecraft, Create, Mekanism, Stargate Journey and ComputerCraft. Crafting finishes after a few seconds." },
      { "Pretend power", "An induction matrix that charges and drains, an energy cube, and a fusion reactor you can turn up and down." },
      { "Pretend radar", "Players, mobs, animals and a ship moving around the base, with alerts." },
      { "Pretend colony", "Moonhaven: nine citizens with jobs, buildings, work orders and requests." },
      { "Pretend cameras", "Three cameras (Front gate, Gate room, Vault) that turn and zoom, and someone walking past every couple of minutes." },
      { "Pretend land", "An island with a lake, forests, hills and a road around the base on the Map." },
    },
    changed = {},
    removed = {},
  },
}
