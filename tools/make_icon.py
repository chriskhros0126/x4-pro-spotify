#!/usr/bin/env python3
"""Generate app/icon.png (96x96 crisp 1-bit-friendly monochrome icon for Ink App grid)."""
import math
import os
from PIL import Image, ImageDraw

OUT_PATH = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))),
    'app',
    'icon.png',
)


def make_icon(path=OUT_PATH, size=96):
    img = Image.new('L', (size, size), 255)
    d = ImageDraw.Draw(img)

    # Outer rounded frame + bold circle
    cx, cy = size / 2.0, size / 2.0
    r_outer = 38
    d.ellipse(
        (cx - r_outer, cy - r_outer, cx + r_outer, cy + r_outer),
        fill=0,
    )

    # Three curved white sound-wave arcs inside the circle (Spotify-inspired remote badge)
    # Drawn as thick white arcs using sampled polylines for crisp 1-bpp thresholding.
    arcs = [
        (36, -34, 34, -14, 7),
        (28, -32, 32, -3, 6),
        (20, -30, 30, 8, 5),
    ]
    for radius, deg_start, deg_end, y_off, width in arcs:
        pts = []
        steps = 28
        for i in range(steps + 1):
            ang = math.radians(-90 + deg_start + (deg_end - deg_start) * (i / steps))
            x = cx + radius * math.cos(ang)
            y = (cy + y_off + 24) + radius * math.sin(ang)
            pts.append((x, y))
        d.line(pts, fill=255, width=width, joint='curve')
        # Round end-caps
        cap_r = width / 2.0
        for px, py in (pts[0], pts[-1]):
            d.ellipse((px - cap_r, py - cap_r, px + cap_r, py + cap_r), fill=255)

    # Convert cleanly to thresholded 1-bit L-mode image
    bw = img.point(lambda p: 0 if p < 128 else 255, mode='L')
    os.makedirs(os.path.dirname(path), exist_ok=True)
    bw.save(path)
    return path


if __name__ == '__main__':
    p = make_icon()
    print(f'Generated {p}')
