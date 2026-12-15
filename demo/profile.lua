-- HollowOS Demo: HollowOS with pretend devices, for testing and showing it off.
-- Built from the HollowOS repo by demo/make_demo.py; this file decides what's in it.
return {
  name = "HollowOS Demo",
  version = "1.1.0",
  repo = "Darkmoon-Hollow-Development/HollowOS-Demo",
  -- every service HollowOS has (make_demo.py fills this in), plus the demo's own
  services = { SERVICES },
  extraServices = { "Demo" },
  defaults = {},
}
