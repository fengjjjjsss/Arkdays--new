"""Pack the Doctor's chibi standing sprite for the floor five finale room.

Source: art_source/generated/floor5/doctor/standing.webp, already transparent and facing left.
Like the other actors the sprite stays high resolution and is scaled down at runtime.
Run: python _tools/assets/pack_doctor_standing.py
"""
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "art_source" / "generated" / "floor5" / "doctor" / "standing.webp"
TARGET = ROOT / "resources" / "texture" / "floor5" / "doctor_standing.png"
HEIGHT = 460  # Runtime texture height, close to the other actors' source detail.


def main():
    image = Image.open(SOURCE).convert("RGBA")
    image = image.crop(image.getbbox())
    image = image.resize((round(image.width * HEIGHT / image.height), HEIGHT), Image.LANCZOS)
    image.save(TARGET)
    print("wrote", TARGET, image.size)


if __name__ == "__main__":
    main()
