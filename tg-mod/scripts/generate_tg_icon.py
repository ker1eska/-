#!/usr/bin/env python3
"""Generates a 1024x1024 emerald-obsidian icon for AyuCustomTG."""

from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 1024
OUT = Path(__file__).resolve().parents[1] / "ios-tg/AyuCustomTG/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

def main():
    img = Image.new("RGB", (SIZE, SIZE), (8, 12, 16))
    draw = ImageDraw.Draw(img)

    for y in range(SIZE):
        t = y / (SIZE - 1)
        r = int(10 + t * 8)
        g = int(42 - t * 24)
        b = int(32 - t * 14)
        draw.line([(0, y), (SIZE, y)], fill=(r, g, b))

    # Glowing emerald circle badge
    cx, cy = SIZE // 2, SIZE // 2
    draw.ellipse([156, 156, SIZE - 156, SIZE - 156], fill=(22, 163, 74))
    draw.ellipse([186, 186, SIZE - 186, SIZE - 186], fill=(34, 197, 94))

    # Stylized paper plane
    plane = [
        (728, 320),
        (256, 518),
        (414, 578),
        (652, 396),
        (468, 608),
        (472, 738),
        (548, 650),
        (652, 728),
    ]
    draw.polygon([plane[0], plane[1], plane[2], plane[3]], fill=(255, 255, 255))
    draw.polygon([plane[0], plane[4], plane[7]], fill=(240, 253, 244))
    draw.polygon([plane[3], plane[4], plane[5], plane[6]], fill=(187, 247, 208))

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, format="PNG")
    print(f"Generated {OUT}")

if __name__ == "__main__":
    main()
