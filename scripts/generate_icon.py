#!/usr/bin/env python3
"""Generates a faithful Apple iOS Calculator AppIcon (1024x1024 PNG)."""

from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 1024
OUT = Path(__file__).resolve().parents[1] / "ios/CalcVault/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

def main():
    img = Image.new("RGB", (SIZE, SIZE), (28, 28, 30))
    draw = ImageDraw.Draw(img)

    # Matte Apple Calculator charcoal body (#242426 -> #171719)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        r = int(38 - t * 18)
        g = int(38 - t * 18)
        b = int(40 - t * 18)
        draw.line([(0, y), (SIZE, y)], fill=(r, g, b))

    # Balanced iOS icon bezel & clean Apple Calculator proportions
    cols = 4
    rows = 4
    btn = 142
    gap = 28
    grid_w = cols * btn + (cols - 1) * gap  # 652
    x_margin = (SIZE - grid_w) / 2          # 186

    disp_h = 156
    disp_gap = 38
    total_h = disp_h + disp_gap + grid_w    # 846
    y_margin = (SIZE - total_h) / 2         # 89

    disp_top = y_margin
    disp_bottom = disp_top + disp_h
    grid_top = disp_bottom + disp_gap

    # Clean dark Apple LCD screen bar (solid deep charcoal/black, subtle top border)
    draw.rounded_rectangle(
        [x_margin, disp_top, SIZE - x_margin, disp_bottom],
        radius=34,
        fill=(6, 6, 8),
    )

    # Classic Apple Calculator button colors
    light_gray = (165, 165, 165)
    dark_gray = (72, 72, 74)
    orange = (255, 159, 10)

    for r in range(rows):
        for c in range(cols):
            x0 = x_margin + c * (btn + gap)
            y0 = grid_top + r * (btn + gap)
            x1 = x0 + btn
            y1 = y0 + btn

            # Wide '0' capsule button on bottom-left
            if r == 3 and c == 0:
                x1_wide = x_margin + 2 * btn + gap
                draw.rounded_rectangle([x0, y0, x1_wide, y1], radius=btn / 2, fill=dark_gray)
                continue
            if r == 3 and c == 1:
                continue

            if r == 0 and c < 3:
                color = light_gray
            elif c == 3:
                color = orange
            else:
                color = dark_gray

            draw.ellipse([x0, y0, x1, y1], fill=color)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, format="PNG")
    print(f"Generated {OUT}")

if __name__ == "__main__":
    main()
