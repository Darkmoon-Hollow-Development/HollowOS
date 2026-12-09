"""Turns an Ember's Questing folder (config/embersquesting) into a HollowOS quest book.

    python tools/questbook.py "<instance>/config/embersquesting" questbooks/<book_id>

Writes <out>/index.lua (the book and its chapters) and one <chapter>.lua per chapter, small enough for a
ComputerCraft computer to download one chapter at a time. Run it again after changing the quests and push
the result; HollowOS's Quests app reads it from GitHub.
"""
import json, os, re, sys, unicodedata

src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)

SUBS = {"\u2019": "'", "\u2018": "'", "\u201c": '"', "\u201d": '"', "\u2014": "-", "\u2013": "-", "\u2026": "...",
        "\u2192": "->", "\u00d7": "x", "\u2022": "*", "\u00a0": " "}
def text(s):
    s = str(s)
    for a, b in SUBS.items(): s = s.replace(a, b)
    s = re.sub(r"[\u00a7&][0-9a-fk-or]", "", s)          # Minecraft formatting codes
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode()
    return s

def lua(v, ind=""):
    if isinstance(v, bool): return "true" if v else "false"
    if isinstance(v, (int, float)): return repr(v)
    if isinstance(v, str): return '"' + text(v).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(v, list): return "{" + ",".join(lua(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ",".join((k if re.match(r"^[A-Za-z_]\w*$", k) else "[" + lua(k) + "]") + "=" + lua(x) for k, x in v.items()) + "}"
    return "nil"

def load(p):
    with open(p, encoding="utf-8") as f: return json.load(f)

book = load(os.path.join(src, "book.json")) if os.path.exists(os.path.join(src, "book.json")) else {}
chapters = []
cdir = os.path.join(src, "chapters")
for cid in sorted(os.listdir(cdir)):
    p = os.path.join(cdir, cid)
    if not os.path.isdir(p): continue
    meta = load(os.path.join(p, "chapter.json")) if os.path.exists(os.path.join(p, "chapter.json")) else {}
    quests = []
    for n in sorted(os.listdir(p)):
        if not n.endswith(".json") or n == "chapter.json": continue
        q = load(os.path.join(p, n))
        tasks = []
        for t in q.get("tasks", []):
            ty = t.get("type")
            e = {"t": ty}
            if ty in ("item", "craft"): e.update(item=t.get("item"), n=t.get("count", 1))
            elif ty == "advancement": e.update(adv=t.get("advancement"))
            elif ty == "place_block": e.update(block=t.get("block"), n=t.get("count", 1))
            elif ty == "kill": e.update(entity=t.get("entity"), n=t.get("count", 1))
            elif ty == "location":
                for k in ("biome", "dimension", "structure"):
                    if t.get(k): e[k] = t[k]
            elif ty == "observe": e.update(block=t.get("block"))
            tasks.append(e)
        rewards = []
        for r in q.get("rewards", []):
            if r.get("type") == "xp": rewards.append({"t": "xp", "n": r.get("points", 0)})
            elif r.get("type") == "item": rewards.append({"t": "item", "item": r.get("item"), "n": r.get("count", 1)})
        deps = q.get("deps") or {}
        e = {"id": n[:-5], "title": q.get("title", n[:-5]), "desc": q.get("description", []),
             "x": q.get("x", 0), "y": q.get("y", 0), "tasks": tasks, "rewards": rewards}
        if deps.get("all"): e["deps"] = deps["all"]
        if deps.get("any"): e["any"] = deps["any"]
        if q.get("optional"): e["optional"] = True
        if q.get("icon"): e["icon"] = q["icon"]
        quests.append(e)
    # reading order: required quests before optional ones, then by depth in the chapter's dependency
    # tree, then left to right and top to bottom as they sit on the quest map
    ids = {q["id"]: q for q in quests}
    depth = {}
    def d(q, seen=()):
        if q["id"] in depth: return depth[q["id"]]
        best = 0
        for x in q.get("deps", []) + q.get("any", []):
            if x in ids and x not in seen: best = max(best, d(ids[x], seen + (q["id"],)) + 1)
        depth[q["id"]] = best
        return best
    for q in quests: d(q)
    quests.sort(key=lambda q: (bool(q.get("optional")), depth[q["id"]], q["x"], q["y"]))
    for q in quests: q.pop("x"); q.pop("y")
    chapters.append({"id": cid, "title": meta.get("title", cid), "icon": meta.get("icon"), "order": meta.get("order", 99),
                     "count": len(quests), "quests": quests})

chapters.sort(key=lambda c: (c["order"], c["title"]))
for c in chapters:
    with open(os.path.join(out, c["id"] + ".lua"), "w", encoding="ascii") as f:
        f.write("-- " + text(c["title"]) + " (made by tools/questbook.py)\n" + lua({"id": c["id"], "title": c["title"], "quests": c["quests"]}) + "\n")
index = {"title": book.get("title", "Quests"), "chapters": [{"id": c["id"], "title": c["title"], "icon": c["icon"], "count": c["count"]} for c in chapters]}
with open(os.path.join(out, "index.lua"), "w", encoding="ascii") as f:
    f.write("-- " + text(index["title"]) + " quest book (made by tools/questbook.py)\n" + lua(index) + "\n")
print("wrote", len(chapters), "chapters,", sum(c["count"] for c in chapters), "quests to", out)
