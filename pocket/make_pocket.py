"""Builds the HollowOS Pocket repo (../HollowOS-Pocket by default) from this HollowOS repo.
The pocket edition is the same code with pocket/profile.lua choosing its apps and services,
so fixes in HollowOS reach it the next time this runs.

    python3 pocket/make_pocket.py [path-to-HollowOS-Pocket-checkout]
"""
import os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
MAIN = os.path.dirname(HERE)
OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(MAIN, "..", "HollowOS-Pocket"))

# what the profile asks for
prof = open(os.path.join(HERE, "profile.lua")).read()
def lua_list(key):
    m = re.search(key + r"\s*=\s*\{([^}]*)\}", prof)
    return re.findall(r'"([^"]+)"', m.group(1)) if m else []
apps = lua_list("apps")
services = lua_list("services") + lua_list("extraServices")

SERVICE_FILES = {"Share": "share.lua", "Timers": "timers.lua", "Sounds": "sounds.lua", "Map": "map.lua",
                 "Updater": "updater.lua", "Startapp": "startapp.lua", "Discord": "discord.lua",
                 "Automation": "automation.lua", "Power": "power.lua", "Network": "network.lua", "Calendar": "calendar.lua",
                 "Cameras": "cameras.lua",
                 "Announce": "announce.lua"}

# start clean (keep .git)
os.makedirs(OUT, exist_ok=True)
for n in os.listdir(OUT):
    if n == ".git": continue
    p = os.path.join(OUT, n)
    shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)

src = os.path.join(MAIN, "hollow")
dst = os.path.join(OUT, "hollow")
os.makedirs(os.path.join(dst, "apps")); os.makedirs(os.path.join(dst, "services"))
shutil.copy(os.path.join(src, "boot.lua"), dst)
shutil.copytree(os.path.join(src, "lib"), os.path.join(dst, "lib"))
for a in apps:
    shutil.copy(os.path.join(src, "apps", a + ".lua"), os.path.join(dst, "apps"))
for s in services:
    shutil.copy(os.path.join(src, "services", SERVICE_FILES[s]), os.path.join(dst, "services"))
shutil.copy(os.path.join(HERE, "profile.lua"), os.path.join(dst, "profile.lua"))
shutil.copy(os.path.join(HERE, "changelog.lua"), os.path.join(dst, "lib", "changelog.lua"))
for f in ("startup.lua", "build.py", ".gitignore"):
    shutil.copy(os.path.join(MAIN, f), OUT)
shutil.copy(os.path.join(HERE, "README.md"), os.path.join(OUT, "README.md"))
os.makedirs(os.path.join(OUT, "docs"), exist_ok=True)
for img in ("preview-pocket.png",):
    if os.path.exists(os.path.join(MAIN, "docs", img)): shutil.copy(os.path.join(MAIN, "docs", img), os.path.join(OUT, "docs"))
# the compactor build.py uses for the installed copies
os.makedirs(os.path.join(OUT, "tools"), exist_ok=True)
shutil.copy(os.path.join(MAIN if "MAIN" in globals() else os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools", "minify.py"), os.path.join(OUT, "tools", "minify.py"))
subprocess.run([sys.executable, os.path.join(OUT, "build.py")], check=True)
print("HollowOS Pocket written to", OUT)
