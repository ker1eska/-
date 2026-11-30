#!/usr/bin/env python3
"""Generates an authentic 1024x1024 iOS Calculator AppIcon PNG."""

from pathlib import Path
from PIL import Image, ImageDraw

SIZE = 1024
OUT = Path(__file__).resolve().parents[1] / "ios/CalcVault/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"

def main():
    img = Image.new("RGB", (SIZE, SIZE), (28, 28, 30))
    draw = ImageDraw.Draw(img)

    for y in range(SIZE):
        t = y / (SIZE - 1)
        r = int(44 - t * 26)
        g = int(44 - t * 26)
        b = int(48 - t * 26)
        draw.line([(0, y), (SIZE, y)], fill=(r, g, b))

    cols = 4
    rows = 4
    btn = 150
    gap = 28
    grid_w = cols * btn + (cols - 1) * gap  # 684
    x_margin = (SIZE - grid_w) / 2          # 170

    disp_h = 144
    disp_gap = 34
    total_h = disp_h + disp_gap + grid_w    # 862
    y_margin = (SIZE - total_h) / 2         # 81

    disp_top = y_margin
    disp_bottom = disp_top + disp_h
    grid_top = disp_bottom + disp_gap

    draw.rounded_rectangle(
        [x_margin, disp_top, SIZE - x_margin, disp_bottom],
        radius=34,
        fill=(14, 14, 16),
    )

    ring_h = disp_h * 0.56
    ring_w = ring_h * 0.72
    rx1 = SIZE - x_margin - 32
    rx0 = rx1 - ring_w
    ry0 = (disp_top + disp_bottom - ring_h) / 2
    ry1 = ry0 + ring_h
    draw.rounded_rectangle([rx0, ry0, rx1, ry1], radius=ring_w / 2, outline=(245, 245, 247), width=12)

    light_gray = (165, 165, 165)
    dark_gray = (68, 68, 72)
    orange = (255, 159, 10)
    white = (255, 255, 255)
    black = (18, 18, 20)

    for r in range(rows):
        for c in range(cols):
            x0 = x_margin + c * (btn + gap)
            y0 = grid_top + r * (btn + gap)
            x1 = x0 + btn
            y1 = y0 + btn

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

            cx = (x0 + x1) / 2
            cy = (y0 + y1) / 2
            arm = btn * 0.22
            stroke = max(8, int(btn * 0.085))
            if c == 3:
                if r == 0:
                    draw.line([(cx - arm, cy), (cx + arm, cy)], fill=white, width=stroke)
                    dot = stroke * 0.65
                    draw.ellipse([cx - dot, cy - arm * 0.72 - dot, cx + dot, cy - arm * 0.72 + dot], fill=white)
                    draw.ellipse([cx - dot, cy + arm * 0.72 - dot, cx + dot, cy + arm * 0.72 + dot], fill=white)
                elif r == 1:
                    d = arm * 0.75
                    draw.line([(cx - d, cy - d), (cx + d, cy + d)], fill=white, width=stroke)
                    draw.line([(cx - d, cy + d), (cx + d, cy - d)], fill=white, width=stroke)
                elif r == 2:
                    draw.line([(cx - arm, cy), (cx + arm, cy)], fill=white, width=stroke)
                elif r == 3:
                    off = arm * 0.42
                    draw.line([(cx - arm, cy - off), (cx + arm, cy - off)], fill=white, width=stroke)
                    draw.line([(cx - arm, cy + off), (cx + arm, cy + off)], fill=white, width=stroke)
            elif r == 0 and c == 0:
                draw.line([(cx - arm * 0.65, cy), (cx + arm * 0.65, cy)], fill=black, width=stroke)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, format="PNG")
    print(f"Generated {OUT}")

if __name__ == "__main__":
    main()
