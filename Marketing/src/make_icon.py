#!/usr/bin/env python3
"""Generates the app icon as vectors: a chip whose die shows a dot-matrix pulse.

Writes the Icon Composer layer (App/AppIcon.icon) and a flat SVG for artwork.
Run from the repository root."""
import json, pathlib

SIZE, UNIT = 1024, 16
def rect(x, y, w, h): return f'<rect x="{x:g}" y="{y:g}" width="{w:g}" height="{h:g}"/>'

shapes = []
# Die: a square outline.
lo, hi, t = 240, 784, 32
shapes += [rect(lo, lo, hi - lo, t), rect(lo, hi - t, hi - lo, t), rect(lo, lo, t, hi - lo), rect(hi - t, lo, t, hi - lo)]
# Pins: five per side.
length, width = 72, 32
for i in range(5):
    c = 512 + (i - 2) * 104 - width / 2
    shapes += [rect(c, lo - 32 - length + 32, width, length), rect(c, hi, width, length),
               rect(lo - length, c, length, width), rect(hi, c, length, width)]
# Pulse: columns of square dots, seven rows tall.
cols = [2, 3, 5, 7, 4, 1, 3, 2]
dot, pitch = 36, 52
x0 = 512 - (len(cols) * pitch - (pitch - dot)) / 2
base = 512 + (7 * pitch - (pitch - dot)) / 2
for i, h in enumerate(cols):
    for r in range(h):
        shapes.append(rect(x0 + i * pitch, base - dot - r * pitch, dot, dot))

body = "".join(shapes)
svg = lambda bg: f'<svg xmlns="http://www.w3.org/2000/svg" width="{SIZE}" height="{SIZE}" viewBox="0 0 {SIZE} {SIZE}">{bg}<g fill="#fff" shape-rendering="crispEdges">{body}</g></svg>\n'
icon = pathlib.Path("App/AppIcon.icon"); (icon / "Assets").mkdir(parents=True, exist_ok=True)
(icon / "Assets/chip.svg").write_text(svg(""))
(icon / "icon.json").write_text(json.dumps({
    "fill": {"solid": "srgb:0.00000,0.00000,0.00000,1.00000"},
    "groups": [{
        "layers": [{"image-name": "chip.svg", "name": "chip", "glass": False}],
        "shadow": {"kind": "none", "opacity": 0.5},
        "specular": False,
        "translucency": {"enabled": False, "value": 0.5},
    }],
    "supported-platforms": {"squares": ["macOS"]},
}, indent=2) + "\n")
pathlib.Path("Marketing/src/icon-flat.svg").write_text(svg(f'<rect width="{SIZE}" height="{SIZE}"/>'))
