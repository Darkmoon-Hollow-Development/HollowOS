# HollowOS Demo

**All of HollowOS, with a pretend base.** HollowOS Demo is
[HollowOS](https://github.com/Darkmoon-Hollow-Development/HollowOS) with pretend devices built in,
so every app has something to show on any Advanced Computer, with no other mods: a fresh creative
world, a test server, or [CraftOS-PC](https://www.craftos-pc.cc/) on your own PC. Use it to try
HollowOS, test changes, or record videos and screenshots.

## Install

On an **Advanced Computer** in CC: Tweaked (Minecraft 1.20.1), type:

```
wget run https://raw.githubusercontent.com/Darkmoon-Hollow-Development/HollowOS-Demo/main/installer.lua
```

It updates itself from this repo after that. To run the real HollowOS instead, install it from
[its repo](https://github.com/Darkmoon-Hollow-Development/HollowOS); it replaces the demo.

## What's pretend

| | |
|---|---|
| **Stargate** | 14 addresses. Dialing locks a chevron a second, the wormhole stays open for 38 seconds, the iris opens and closes, and another gate dials in every few minutes. |
| **Storage** | A Refined Storage system with about 40 items from Minecraft, Create, Mekanism, Stargate Journey and ComputerCraft. Crafting finishes after a few seconds. |
| **Power** | An induction matrix that charges and drains, and an energy cube. |
| **Fusion** | A Mekanism fusion reactor you can turn up and down. |
| **Fission** | A Mekanism fission reactor. Every 10 to 15 minutes its coolant pump fails: MELTDOWN IMMINENT, auto-SCRAM, then it cools and restarts. With auto-SCRAM off it really melts down. |
| **Radar** | Players, mobs, animals and a ship moving around the base. |
| **Colony** | Moonhaven: nine citizens with jobs, buildings, work orders and requests. |
| **Cameras** | Front gate, Gate room and Vault. They turn and zoom, and someone walks past every couple of minutes. |
| **Map** | An island around the base, with players walking about. |
| **Security** | Five sensors (keypad, motion sensor, lasers, retinal scanner) and four outputs on Redstone Relays. People set off sensors every minute or two, and every 6 to 11 minutes an intruder trips a laser and the base locks down. A demo lockdown lifts itself after a minute. |
| **Weather** | An environment detector, for the World app. |

Nothing pretend touches the world: the demo only changes numbers in `hollow/demo/devices.lua`.
Real devices you connect still work alongside the pretend ones.

## How it's made

This repo is built from the HollowOS repo by `demo/make_demo.py`, so it has every HollowOS
feature. Don't edit it here: change HollowOS, then rebuild.

- `hollow/demo/devices.lua`: the pretend devices. `startup.lua` loads it before HollowOS starts.
- `hollow/services/sgclink.lua`: the pretend Stargate, in place of the link to a dialing computer.
- `hollow/services/demo.lua`: draws the land on the Map, says hello, and sends camera visitors.

Made by Darkmoon Hollow Development.
