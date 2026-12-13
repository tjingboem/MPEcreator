#!/usr/bin/env python3
"""Makes MPEcreator_layout.lua (the positions of the widgets of the main page) from a layout file saved in ReaLayout.

    python3 tools/make_layout_lua.py ../ReaLayout/projects/MPEcreator/mpecreator_layout_3.json

The json has the elements of the project MPEcreator/mpecreator of ReaLayout, states '*' (always), 'freehand' and 'connect'. Positions are in
window pixels with the title bar included (ImGui's SetCursorPos). A text element shows its label (a trailing ' (label)' is cut off). An
element whose label starts with 'Separator' is a line; one whose label starts with 'Status line' is the red status line. 16 Dec 2026.
"""
import json, sys
src = sys.argv[1]
setsrc = sys.argv[2] if len(sys.argv) > 2 else None
els = json.load(open(src))
FIX = {"which note connect to which note": "which note connects to which note", "which note get no connection": "which notes get no connection", "Pitchbend range (semitines)": "Pitchbend range (semitones)"}
out = {"common": {}, "freehand": {}, "connect": {}}
seps = {"common": [], "freehand": [], "connect": []}
width = 360
for e in els:
    st = {"*": "common"}.get(e["state"], e["state"])
    if st not in out: continue
    lab = e["label"]
    if e["id"] == "titlebar": width = e["w"]; continue
    if e["id"] == "window" or lab.startswith("Window ("): continue
    if lab.startswith("Separator"):
        seps[st].append(dict(x=round(e["x"]), y=round(e["y"]), w=round(e["w"]))); continue
    key = "status" if lab.startswith("Status line") else e["id"]
    d = dict(x=round(e["x"]), y=round(e["y"]), w=round(e["w"]), h=round(e["h"]))
    if e["shape"] == "text" and key != "status":
        t = lab[:-8] if lab.endswith(" (label)") else lab
        d["text"] = FIX.get(t, t)
    out[st][key] = d
def lua(v, ind=1):
    pad = "  " * ind
    if isinstance(v, dict):
        if all(not isinstance(x, (dict, list)) for x in v.values()):
            return "{ " + ", ".join("%s = %s" % (k, lua(x)) for k, x in v.items()) + " }"
        return "{\n" + "".join("%s  %s = %s,\n" % (pad, k, lua(x, ind + 1)) for k, x in v.items()) + pad + "}"
    if isinstance(v, list):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    if isinstance(v, str): return json.dumps(v)
    return str(v)
for s in out: out[s]["seps"] = seps[s]
sw = 360; sset = {}; sseps = []
if setsrc:
    for e in json.load(open(setsrc)):
        lab = e["label"]
        if e["id"] == "titlebar": sw = e["w"]; continue
        if lab.startswith("Separator"):
            sseps.append(dict(x=round(e["x"]), y=round(e["y"]), w=round(e["w"]))); continue
        if lab.startswith("Status line"): continue
        d = dict(x=round(e["x"]), y=round(e["y"]), w=round(e["w"]), h=round(e["h"]))
        if e["shape"] == "text": t = lab[:-8] if lab.endswith(" (label)") else lab; d["text"] = FIX.get(t, t)
        sset[e["id"]] = d
    sset["seps"] = sseps; sset["width"] = sw
text = ("-- The positions of the widgets on the main page of MPEcreator (window pixels, title bar included). Made by tools/make_layout_lua.py\n"
        "-- from a layout saved in ReaLayout (%s); do not edit by hand: change the layout there and run the script again.\n"
        "return { width = %d,\n" % (src.split("/")[-1], width))
for s in ("common", "freehand", "connect"):
    text += "  %s = %s,\n" % (s, lua(out[s], 2))
if setsrc: text += "  settings = %s,\n" % lua(sset, 2)
text += "}\n"
open("MPEcreator_layout.lua", "w").write(text)
print("MPEcreator_layout.lua:", sum(len(out[s]) for s in out), "entries, width", width)
