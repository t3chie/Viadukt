#!/usr/bin/env python3
"""Writes the layers of the app icon: a viaduct above the fog, the same bridge as the icon in the menu bar.

tools/make-icon.py       writes App/Resources/AppIcon.icon
tools/make-icon.py -V    prints the version
"""
import json, pathlib, sys

if "-V" in sys.argv:
    print("make-icon.py 1.0")
    sys.exit()
if len(sys.argv) > 1:
    print(__doc__)
    sys.exit()

folder = pathlib.Path(__file__).resolve().parent.parent / "App/Resources/AppIcon.icon"
(folder / "Assets").mkdir(parents=True, exist_ok=True)


def svg(name, body):
    (folder / "Assets" / name).write_text(f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">\n{body}</svg>\n')


# The bridge runs through the whole icon: half an arch, two whole ones, half an arch.
top, deck, spring, bottom, width, radius = 330, 430, 560, 1024, 324, 112
openings = ""
for middle in (26, 26 + width, 26 + 2 * width, 26 + 3 * width):
    openings += f"M{middle - radius} {bottom}V{spring}A{radius} {radius} 0 0 1 {middle + radius} {spring}V{bottom}Z"
svg("bridge.svg", f'  <path fill="#ffffff" fill-rule="evenodd" d="M-200 {top}H1224V{bottom}H-200Z{openings}"/>\n')
svg("fog-back.svg", '  <path fill="#bfe3ee" fill-opacity="0.75" d="M0 700C150 640 290 650 430 700S720 770 1024 670V1024H0Z"/>\n')
svg("fog-front.svg", '  <path fill="#e9f6fa" fill-opacity="0.92" d="M0 830C190 890 330 760 540 800S850 880 1024 800V1024H0Z"/>\n')


def group(name, shadow):
    return {
        "layers": [{"image-name": f"{name}.svg", "name": name}],
        "shadow": {"kind": shadow, "opacity": 0.5},
        "translucency": {"enabled": False, "value": 0.5},
    }


icon = {
    "fill": {"linear-gradient": ["srgb:0.12157,0.43137,0.55686,1.00000", "srgb:0.05098,0.18039,0.30980,1.00000"]},
    # The first group is in front.
    "groups": [group("fog-front", "none"), group("fog-back", "none"), group("bridge", "neutral")],
    "supported-platforms": {"squares": ["macOS"]},
}
(folder / "icon.json").write_text(json.dumps(icon, indent=2) + "\n")
print(f"→ {folder}")
