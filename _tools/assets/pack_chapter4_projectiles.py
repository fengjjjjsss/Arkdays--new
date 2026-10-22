"""Build binary-alpha enemy projectiles from attack artwork and the Pierce icon."""
from pathlib import Path
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'resources/texture/floor4/projectiles'


def pack():
    OUT.mkdir(parents=True, exist_ok=True)
    enemies = ROOT / 'resources/texture/floor4/enemies'
    for name, frame, size, box, target in [
        ('lungmen_police_ranged', 5, 64, (40, 33, 46, 35), 'crossbow'),
        ('rhodes_reserve_caster', 2, 256, (182, 119, 204, 143), 'spell'),
    ]:
        image = Image.open(enemies / f'{name}_attack.png').convert('RGBA')
        x, y, right, bottom = box
        image = image.crop((frame * size + x, y, frame * size + right, bottom))
        if target == 'spell':
            image = image.resize((8, 9), Image.Resampling.NEAREST)
            # Nearest reduction can separate a source spark from the main star.
            original = image.copy()
            for y in range(image.height):
                for x in range(image.width):
                    if original.getpixel((x, y))[3] and not any(
                        original.getpixel((nx, ny))[3]
                        for ny in range(max(0, y - 1), min(image.height, y + 2))
                        for nx in range(max(0, x - 1), min(image.width, x + 2))
                        if (nx, ny) != (x, y)
                    ):
                        image.putpixel((x, y), (0, 0, 0, 0))
        image.save(OUT / f'{target}.png')
    image = Image.new('RGBA', (11, 5))
    draw = ImageDraw.Draw(image)
    draw.polygon([(0, 2), (5, 0), (10, 2), (5, 4)], fill='#b98b2aff')
    draw.polygon([(2, 2), (5, 1), (9, 2), (5, 3)], fill='#f6d85cff')
    draw.line([(4, 2), (8, 2)], fill='#fff6c4ff')
    image.save(OUT / 'sniper.png')
    image.resize((7, 3), Image.Resampling.NEAREST).save(OUT / 'car_bullet.png')
    image = Image.open(ROOT / 'resources/pickups/icons/icon_pierce.png').convert('RGBA')
    image = image.crop(image.getbbox()).resize((7, 11), Image.Resampling.NEAREST)
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, a = image.getpixel((x, y))
            if a:
                value = max(r, g, b)
                image.putpixel((x, y), (value, round(value * .58), round(value * .24), 255))
    image.save(OUT / 'shell.png')
    print('Packed 5 projectile textures; source bolts/spells, yellow diamond, Pierce shell.')


if __name__ == '__main__':
    pack()
