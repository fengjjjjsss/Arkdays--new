"""Rebuild combat sprite sheets from source paintings and pixel drawings.

All timings and registrations refer to the original cels, never a previous export.
Run with --check to compare decoded pixels, including sheet dimensions.
"""
from pathlib import Path
import argparse
import hashlib
from PIL import Image
from strike_blade_poses import blades, thrusts
from strike_burst_poses import shared, grenade
from strike_contact_poses import impacts, pulses
from strike_field_poses import fields

OUT = Path(__file__).resolve().parents[2] / "resources/fx"


BUILD = {"strike_impacts": impacts, "strike_blades": blades, "strike_thrusts": thrusts,
         "strike_pulses": pulses, "strike_shared": shared,
         "strike_grenade": grenade, "strike_fields": fields}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    for name, build in BUILD.items():
        atlas = build()
        path = OUT / (name + ".png")
        if args.check:
            saved = Image.open(path).convert("RGBA")
            if saved.size != atlas.size or saved.tobytes() != atlas.tobytes():
                raise SystemExit(f"Out of date: {path}")
        else:
            atlas.save(path)
        print(name, atlas.size, hashlib.sha256(atlas.tobytes()).hexdigest()[:12])
