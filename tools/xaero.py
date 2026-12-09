"""Turns Xaero's World Map into a HollowOS map file (.hmap) for the Map app's land.

    python tools/xaero.py "<instance>/xaero/world-map/<server>/null/mw$<number>" out.hmap [--res 4] [--around X,Z] [--radius 1024]

Needs only Python 3. "null" is the overworld folder; other dimensions have their own folders
(DIM-1 is the Nether). Reads the region .zip files Xaero writes as you explore, takes the block
seen from above in each column (water over the sea floor), and colours it the way HollowOS colours
Geo Scanner results. Each map dot is the most common colour in a res x res square of blocks.
Drag the .hmap onto a HollowOS computer while the Map is open (or put it in the computer's folder
and choose Land > Import). --around/--radius keep only the land near your base: a ComputerCraft
computer has about 1 MB, and a 2 km square at --res 4 is about 200 KB.
"""
import argparse, collections, glob, os, re, struct, zipfile

# --- the same block -> colour rules as hollow/lib/terrain.lua ------------------------------------
RULES = [("lava", "1"), ("water", "9"), ("kelp", "9"), ("seagrass", "9"), ("bubble_column", "9"),
    ("blue_ice", "3"), ("packed_ice", "3"), ("ice", "3"), ("powder_snow", "0"), ("snow", "0"),
    ("red_sand", "1"), ("terracotta", "1"), ("sandstone", "4"), ("sand", "4"), ("end_stone", "4"),
    ("maple_leaves", "e"), ("leaves", "d"), ("vine", "d"), ("cactus", "d"), ("lily_pad", "d"),
    ("grass_block", "5"), ("moss", "5"), ("mycelium", "a"), ("grass", "5"), ("fern", "5"), ("flower", "5"),
    ("farmland", "c"), ("podzol", "c"), ("dirt", "c"), ("mud", "c"), ("rooted", "c"),
    ("log", "c"), ("wood", "c"), ("planks", "c"), ("stripped", "c"), ("crop", "5"), ("wheat", "4"),
    ("netherrack", "e"), ("nether_wart", "e"), ("crimson", "e"), ("warped", "9"), ("magma", "1"),
    ("soul", "c"), ("basalt", "7"), ("blackstone", "7"), ("obsidian", "7"), ("deepslate", "7"),
    ("clay", "8"), ("gravel", "8"), ("stone", "8"), ("andesite", "8"), ("diorite", "8"),
    ("granite", "8"), ("cobble", "8"), ("tuff", "8"), ("calcite", "0"), ("ore", "8"), ("glass", "3")]
DYES = {"white": "0", "orange": "1", "magenta": "2", "light_blue": "3", "yellow": "4", "lime": "5", "pink": "6",
    "gray": "7", "light_gray": "8", "cyan": "9", "purple": "a", "blue": "b", "brown": "c", "green": "d", "red": "e", "black": "f"}
DYE_ORDER = ["light_gray", "light_blue", "white", "orange", "magenta", "yellow", "lime", "pink", "gray",
    "cyan", "purple", "blue", "brown", "green", "red", "black"]
_cache = {}
def colour_of(name):
    if name in _cache: return _cache[name]
    n = name.lower().split(":", 1)[-1]
    out = None
    for dye in DYE_ORDER:
        if n.startswith(dye + "_"): out = DYES[dye]; break
    if not out:
        for word, c in RULES:
            if word in n: out = c; break
    _cache[name] = out or "7"
    return _cache[name]

# --- Xaero region.xaero reader (format 6.x, as written by World Map 1.30+ for 1.20) ---------------
class Reader:
    def __init__(s, d): s.d, s.i = d, 0
    def byte(s): v = s.d[s.i]; s.i += 1; return v
    def int(s): v = struct.unpack_from(">i", s.d, s.i)[0]; s.i += 4; return v
    def ushort(s): v = struct.unpack_from(">H", s.d, s.i)[0]; s.i += 2; return v
    def utf(s): l = s.ushort(); v = s.d[s.i:s.i + l].decode("utf8", "replace"); s.i += l; return v

def nbt_payload(r, t):
    if t == 1: r.i += 1; return 0
    if t == 2: r.i += 2; return 0
    if t == 3: return r.int()
    if t in (4, 6): r.i += 8; return 0
    if t == 5: r.i += 4; return 0
    if t == 7: r.i += r.int(); return 0
    if t == 8: return r.utf()
    if t == 9: et = r.byte(); return [nbt_payload(r, et) for _ in range(r.int())]
    if t == 10:
        o = {}
        while True:
            tt = r.byte()
            if tt == 0: return o
            k = r.utf(); o[k] = nbt_payload(r, tt)
    if t == 11: r.i += 4 * r.int(); return 0
    if t == 12: r.i += 8 * r.int(); return 0
    raise ValueError("bad NBT tag %d" % t)

def nbt(r):
    t = r.byte(); r.utf(); return nbt_payload(r, t)

def read_region(path):
    """Returns a 512x512 list (z rows of x) of block names seen from above, None where unexplored."""
    d = zipfile.ZipFile(path).read("region.xaero")
    r = Reader(d)
    if r.byte() != 255: raise ValueError("old Xaero format")
    ver = r.int(); minor = ver & 0xFFFF
    if ver >> 16 != 6: raise ValueError("unknown Xaero format %d.%d" % (ver >> 16, minor))
    states, biomes = [], []
    grid = [[None] * 512 for _ in range(512)]
    def state():
        st = nbt(r); states.append(st.get("Name", "minecraft:air") if isinstance(st, dict) else "minecraft:air")
    while r.i < len(d):
        cc = r.byte(); tx, tz = cc >> 4, cc & 15
        for i in range(4):
            for j in range(4):
                p = r.int()
                if p == -1: continue
                for x in range(16):
                    for z in range(16):
                        if x or z: p = r.int()
                        name = "minecraft:grass_block"
                        if p & 1:
                            if p & (1 << 21): state(); name = states[-1]
                            else: name = states[r.int()]
                        if p & 64: r.byte()
                        if p & (1 << 24): r.byte()
                        if p & 2:
                            for _ in range(r.byte()):
                                o = r.int()
                                top = "minecraft:water"  # an overlay with no block of its own is water
                                if o & 1:
                                    if o & (1 << 10): state(); top = states[-1]
                                    else: top = states[r.int()]
                                name = top  # what's on top (water, ice) is what you see
                                if o & 8: r.int()
                        ct = (p >> 2) & 3
                        if ct == 3: r.int()
                        if (ct != 0 and ct != 3) or p & (1 << 20):
                            if p & (1 << 22): biomes.append(r.utf())
                            else: r.int()
                        grid[tz * 64 + j * 16 + z][tx * 64 + i * 16 + x] = name
                r.byte()                     # world interpretation version
                if minor >= 6: r.int(); r.byte()  # cave layer start and depth
    return grid

def rle(s):
    out, i = [], 0
    while i < len(s):
        j = i
        while j < len(s) and s[j] == s[i]: j += 1
        out.append(s[i] + str(j - i) + ","); i = j
    return "".join(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("world"); ap.add_argument("out")
    ap.add_argument("--res", type=int, default=4, help="blocks per map dot (2, 4, 8 or 16)")
    ap.add_argument("--around", default=None, help="X,Z to keep the map around (your base)")
    ap.add_argument("--radius", type=int, default=1024, help="blocks around --around to keep")
    ap.add_argument("--dim", default="minecraft:overworld")
    ap.add_argument("--name", default="Xaero's World Map")
    a = ap.parse_args()
    res, n = a.res, 512 // a.res
    around = tuple(int(v) for v in a.around.split(",")) if a.around else None
    tiles = {}
    for f in sorted(glob.glob(os.path.join(a.world, "*.zip"))):
        m = re.match(r"^(-?\d+)_(-?\d+)\.zip$", os.path.basename(f))
        if not m: continue
        rx, rz = int(m.group(1)), int(m.group(2))
        if around and (abs(rx * 512 + 256 - around[0]) > a.radius + 256 or abs(rz * 512 + 256 - around[1]) > a.radius + 256):
            continue
        try: grid = read_region(f)
        except Exception as e: print("skipped %s: %s" % (os.path.basename(f), e)); continue
        cells = []
        for cz in range(n):
            for cx in range(n):
                c = collections.Counter()
                for z in range(cz * res, cz * res + res):
                    row = grid[z]
                    for x in range(cx * res, cx * res + res):
                        if row[x]: c[colour_of(row[x])] += 1
                cells.append(c.most_common(1)[0][0] if sum(c.values()) * 4 >= res * res else " ")
        s = "".join(cells)
        if s.strip(): tiles["%d,%d" % (rx, rz)] = rle(s)
    body = ",".join('["%s"]="%s"' % (k, v) for k, v in sorted(tiles.items()))
    text = '{format="hollow-map",res=%d,dim="%s",name="%s",tiles={%s}}' % (res, a.dim, a.name.replace('"', ""), body)
    with open(a.out, "w", encoding="ascii") as fh: fh.write(text)
    print("wrote %d regions, %d KB, to %s" % (len(tiles), len(text) // 1024, a.out))

main()
