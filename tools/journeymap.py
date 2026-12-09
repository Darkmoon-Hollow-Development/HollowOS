"""Turns a JourneyMap world map into a HollowOS map file (.hmap) for the Map app's land.

    python tools/journeymap.py "<instance>/journeymap/data/mp/<server folder>" out.hmap [--res 8] [--around X,Z] [--radius 1536]

Needs Python 3 and Pillow (pip install pillow). Reads overworld/day/*.png (JourneyMap's 512x512 region
tiles), averages each res x res square of blocks, and picks the nearest of the colours HollowOS uses
for land. Drag the .hmap onto a HollowOS computer while the Map is open (or put it in the computer's
folder and choose Land > Import). --around/--radius keep only the regions near your base, which keeps
the file small (a ComputerCraft computer has about 1 MB).
"""
import argparse, glob, os, re
from PIL import Image

# ComputerCraft's default colours (blit character -> RGB). Blue, purple and black are left out:
# HollowOS's themes use those slots for the screen itself.
PALETTE = {
    "0": (240, 240, 240), "1": (242, 178, 51), "2": (229, 127, 216), "3": (153, 178, 242), "4": (222, 222, 108),
    "5": (127, 204, 25), "6": (242, 178, 204), "7": (76, 76, 76), "8": (153, 153, 153), "9": (76, 153, 178),
    "c": (127, 102, 76), "d": (87, 166, 78), "e": (204, 76, 76),
}

def nearest(rgb):
    r, g, b = rgb
    # water shows as cyan: JourneyMap's water is a strong blue, which would otherwise go grey
    if b > r + 40 and b > g + 10: return "9"
    best, bd = None, None
    for k, (pr, pg, pb) in PALETTE.items():
        d = (r - pr) ** 2 * 3 + (g - pg) ** 2 * 4 + (b - pb) ** 2 * 2
        if bd is None or d < bd: best, bd = k, d
    return best

def rle(s):
    out, i = [], 0
    while i < len(s):
        j = i
        while j < len(s) and s[j] == s[i]: j += 1
        out.append(s[i] + str(j - i) + ",")
        i = j
    return "".join(out)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("world"); ap.add_argument("out")
    ap.add_argument("--res", type=int, default=8, help="blocks per map dot (4, 8 or 16)")
    ap.add_argument("--around", default=None, help="X,Z to keep the map around (your base)")
    ap.add_argument("--radius", type=int, default=1536, help="blocks around --around to keep")
    ap.add_argument("--dim", default="overworld")
    a = ap.parse_args()
    res = a.res
    n = 512 // res
    folder = os.path.join(a.world, a.dim, "day")
    if not os.path.isdir(folder): folder = os.path.join(a.world, a.dim)
    files = glob.glob(os.path.join(folder, "*.png"))
    around = tuple(int(v) for v in a.around.split(",")) if a.around else None
    tiles = {}
    for f in files:
        m = re.match(r"^(-?\d+),(-?\d+)\.png$", os.path.basename(f))
        if not m: continue
        rx, rz = int(m.group(1)), int(m.group(2))
        if around:
            cx, cz = rx * 512 + 256, rz * 512 + 256
            if abs(cx - around[0]) > a.radius + 256 or abs(cz - around[1]) > a.radius + 256: continue
        im = Image.open(f).convert("RGBA")
        px = im.load()
        w, h = im.size
        cells = []
        for cz in range(n):
            for cx in range(n):
                rs = gs = bs = cnt = 0
                for dz in range(0, res, max(1, res // 4)):
                    for dx in range(0, res, max(1, res // 4)):
                        x, y = cx * res + dx, cz * res + dz
                        if x < w and y < h:
                            r, g, b, al = px[x, y]
                            if al > 128: rs += r; gs += g; bs += b; cnt += 1
                cells.append(nearest((rs // cnt, gs // cnt, bs // cnt)) if cnt else " ")
        s = "".join(cells)
        if s.strip(): tiles["%d,%d" % (rx, rz)] = rle(s)
    dimname = "minecraft:" + a.dim if ":" not in a.dim else a.dim
    body = ",".join('["%s"]="%s"' % (k, v) for k, v in sorted(tiles.items()))
    text = '{format="hollow-map",res=%d,dim="%s",name="%s",tiles={%s}}' % (res, dimname, os.path.basename(os.path.normpath(a.world)).replace('"', ""), body)
    with open(a.out, "w", encoding="ascii") as fh: fh.write(text)
    print("wrote %d regions, %d KB, to %s" % (len(tiles), len(text) // 1024, a.out))

main()
