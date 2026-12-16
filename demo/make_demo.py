"""Builds the HollowOS Demo repo (../hollowos-demo by default) from this HollowOS repo.

    python3 demo/make_demo.py [path-to-HollowOS-Demo-checkout]

The demo is all of HollowOS plus demo/devices.lua (pretend peripherals, loaded by the demo's
startup.lua before HollowOS starts), demo/sgclink.lua (a pretend Stargate in place of the link to a
dialing computer) and demo/demo.lua (the Demo service: land on the Map, camera visitors).
"""
import os, re, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
MAIN = os.path.dirname(HERE)
OUT = os.path.abspath(sys.argv[1] if len(sys.argv) > 1 else os.path.join(MAIN, "..", "hollowos-demo"))

os.makedirs(OUT, exist_ok=True)
for n in os.listdir(OUT):
    if n in (".git", ".gitattributes"): continue
    p = os.path.join(OUT, n)
    shutil.rmtree(p) if os.path.isdir(p) else os.remove(p)

src, dst = os.path.join(MAIN, "hollow"), os.path.join(OUT, "hollow")
shutil.copytree(src, dst, ignore=shutil.ignore_patterns("data"))
os.makedirs(os.path.join(dst, "demo"))
shutil.copy(os.path.join(HERE, "devices.lua"), os.path.join(dst, "demo", "devices.lua"))
shutil.copy(os.path.join(HERE, "sgclink.lua"), os.path.join(dst, "services", "sgclink.lua"))
shutil.copy(os.path.join(HERE, "demo.lua"), os.path.join(dst, "services", "demo.lua"))
shutil.copy(os.path.join(HERE, "changelog.lua"), os.path.join(dst, "lib", "changelog.lua"))

# every service title in boot.lua, so the demo runs them all (plus its own)
boot = open(os.path.join(src, "boot.lua")).read()
titles = re.findall(r'\{ title = "([^"]+)", path = svc \.\. "[^"]+" \}', boot)
prof = open(os.path.join(HERE, "profile.lua")).read().replace("SERVICES", ", ".join('"%s"' % t for t in titles))
open(os.path.join(dst, "profile.lua"), "w").write(prof)

for f in ("build.py", ".gitignore", "hollow-display.lua"):
    if os.path.exists(os.path.join(MAIN, f)): shutil.copy(os.path.join(MAIN, f), OUT)
shutil.copy(os.path.join(HERE, "startup.lua"), os.path.join(OUT, "startup.lua"))
shutil.copy(os.path.join(HERE, "README.md"), os.path.join(OUT, "README.md"))
# the compactor build.py uses for the installed copies
os.makedirs(os.path.join(OUT, "tools"), exist_ok=True)
shutil.copy(os.path.join(MAIN if "MAIN" in globals() else os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "tools", "minify.py"), os.path.join(OUT, "tools", "minify.py"))
subprocess.run([sys.executable, os.path.join(OUT, "build.py")], check=True)
print("HollowOS Demo written to", OUT)
