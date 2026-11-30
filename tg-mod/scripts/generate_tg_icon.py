#!/usr/bin/env python3
"""Generates a 1024x1024 retro pixel-art racing car icon for Pixel Racer (AyuCustomTG)."""

from pathlib import Path
from PIL import Image, ImageDraw

GRID = 32
SIZE = 1024
SCALE = SIZE // GRID
OUT = Path(__file__).resolve().parents[1] / "ios-tg/AyuCustomTG/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

PALETTE = {
    ".": (22, 24, 30),      # dark pixel asphalt
    "g": (26, 92, 42),      # trackside pixel turf
    "w": (245, 247, 250),   # pixel curb / headlight glow
    "k": (16, 18, 22),      # tire / outline black
    "r": (225, 36, 42),     # bright car red
    "d": (158, 20, 26),     # shaded car red
    "h": (255, 118, 112),   # highlight red
    "s": (245, 245, 245),   # racing stripe
    "b": (44, 152, 232),    # tinted pixel windshield
    "c": (132, 210, 255),   # windshield specular highlight
    "y": (250, 204, 21),    # pixel headlights
    "a": (38, 42, 52),      # road divider dash
}

# 32x32 crisp pixel art grid (red racer on vertical pixel highway)
SPRITE = [
    "ggggw..a................a..wgggg",
    "ggggr..a................a..rgggg",
    "ggggw......................wgggg",
    "ggggr......................rgggg",
    "ggggw......kkkkkkkkkk......wgggg",
    "ggggr.....krrrrrrrrrrk.....rgggg",
    "ggggw....kyrhhhhhhhhryk....wgggg",
    "ggggr..kkkrhrrrrrrrrhrkkk..rgggg",
    "ggggw..kkkrhrrssssrrhrkkk..wgggg",
    "ggggr..kkkrhrrssssrrhrkkk..rgggg",
    "ggggw..kkkrhrrssssrrhrkkk..wgggg",
    "ggggr.....krrrrrrrrrrk.....rgggg",
    "ggggw.....krrssbbssrrk.....wgggg",
    "ggggr..a..krcbbbbbbcrk..a..rgggg",
    "ggggw..a..krcbbbbbbcrk..a..wgggg",
    "ggggr.....kddbbssbbddk.....rgggg",
    "ggggw.....kddssssssddk.....wgggg",
    "ggggr.....krrrrrrrrrrk.....rgggg",
    "ggggw..kkkrddssssssddrkkk..wgggg",
    "ggggr..kkkrddssssssddrkkk..rgggg",
    "ggggw..kkkrddssssssddrkkk..wgggg",
    "ggggr..kkkrddddssddddrkkk..rgggg",
    "ggggw.....kddddssddddk.....wgggg",
    "ggggr.....kddddddddddk.....rgggg",
    "ggggw......kkddddddkk......wgggg",
    "ggggr.......kkkkkkkk.......rgggg",
    "ggggw..a................a..wgggg",
    "ggggr..a................a..rgggg",
    "ggggw......................wgggg",
    "ggggr......................rgggg",
    "ggggw..a................a..wgggg",
    "ggggr..a................a..rgggg",
]


def main():
    assert len(SPRITE) == GRID
    for row in SPRITE:
        assert len(row) == GRID

    img = Image.new("RGB", (SIZE, SIZE))
    draw = ImageDraw.Draw(img)

    for gy, row in enumerate(SPRITE):
        for gx, ch in enumerate(row):
            color = PALETTE[ch]
            x0 = gx * SCALE
            y0 = gy * SCALE
            draw.rectangle([x0, y0, x0 + SCALE - 1, y0 + SCALE - 1], fill=color)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, format="PNG")
    print(f"Generated {OUT}")


if __name__ == "__main__":
    main()
