#!/usr/bin/env python3
"""Generate the KDE Connect Swift app icon set (macOS 16-1024 px)."""
from __future__ import annotations

import json
import math
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
ICONSET = ROOT / "Resources/Assets.xcassets/AppIcon.appiconset"
MASTER_SIZE = 2048


def linear_gradient(size: int, top_left: tuple[int, int, int], bottom_right: tuple[int, int, int]) -> Image.Image:
    y, x = np.mgrid[0:size, 0:size].astype(np.float32)
    t = (x + y) / (2.0 * (size - 1))
    t = np.clip(t, 0.0, 1.0)[..., None]
    start = np.array(top_left, dtype=np.float32)
    end = np.array(bottom_right, dtype=np.float32)
    rgb = (start * (1 - t) + end * t).astype(np.uint8)
    alpha = np.full((size, size, 1), 255, dtype=np.uint8)
    return Image.fromarray(np.concatenate([rgb, alpha], axis=2), "RGBA")


def rounded_mask(size: int, box: tuple[int, int, int, int], radius: int) -> Image.Image:
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle(box, radius=radius, fill=255)
    return mask


def round_line_arc(draw: ImageDraw.ImageDraw, center: tuple[int, int], radius: int, width: int, start: float, end: float, fill):
    cx, cy = center
    box = (cx - radius, cy - radius, cx + radius, cy + radius)
    draw.arc(box, start=start, end=end, fill=fill, width=width)
    # Round caps at both endpoints.
    cap = width / 2
    for angle in (start, end):
        rad = math.radians(angle)
        px = cx + radius * math.cos(rad)
        py = cy + radius * math.sin(rad)
        draw.ellipse((px - cap, py - cap, px + cap, py + cap), fill=fill)


def build_master() -> Image.Image:
    size = MASTER_SIZE
    # macOS-style inset rounded square with a rich blue/indigo gradient.
    box = (74, 74, size - 74, size - 74)
    radius = 430
    gradient = linear_gradient(size, (58, 133, 255), (16, 58, 196))
    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(gradient, (0, 0), rounded_mask(size, box, radius))

    # Soft top-left sheen for depth.
    sheen = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    sheen_draw = ImageDraw.Draw(sheen)
    sheen_draw.ellipse((-300, -520, 1700, 900), fill=(255, 255, 255, 42))
    sheen = sheen.filter(ImageFilter.GaussianBlur(130))
    canvas = Image.alpha_composite(canvas, Image.composite(sheen, Image.new("RGBA", (size, size), (0, 0, 0, 0)), rounded_mask(size, box, radius)))

    # Symbol layer: phone below + radiating pairing arcs above.
    symbol = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(symbol)
    white = (250, 252, 255, 255)
    transparent = (0, 0, 0, 0)

    # Phone body, screen cutout, speaker and home indicator.
    draw.rounded_rectangle((812, 1118, 1236, 1772), radius=98, fill=white)
    draw.rounded_rectangle((862, 1188, 1186, 1694), radius=54, fill=transparent)
    draw.rounded_rectangle((950, 1142, 1098, 1164), radius=11, fill=transparent)
    draw.rounded_rectangle((966, 1724, 1082, 1742), radius=9, fill=transparent)

    # Three concentric signal arcs with a dot (clean at 16 px too).
    center = (1024, 934)
    for arc_radius in (214, 374, 534):
        round_line_arc(draw, center, arc_radius, 76, 208, 332, white)
    draw.ellipse((center[0] - 64, center[1] - 64, center[0] + 64, center[1] + 64), fill=white)

    canvas = Image.alpha_composite(canvas, symbol)

    # Downsample to the 1024 px master with Lanczos.
    return canvas.resize((1024, 1024), Image.Resampling.LANCZOS)


def main() -> None:
    ICONSET.mkdir(parents=True, exist_ok=True)
    master = build_master()
    master.save(ICONSET / "AppIcon-1024.png", "PNG")

    # macOS AppIcon slots: (points, scale, pixel size)
    slots = [
        (16, 1, 16), (16, 2, 32),
        (32, 1, 32), (32, 2, 64),
        (128, 1, 128), (128, 2, 256),
        (256, 1, 256), (256, 2, 512),
        (512, 1, 512), (512, 2, 1024),
    ]
    images = []
    for points, scale, pixels in slots:
        filename = f"AppIcon-{points}x{points}@{scale}x.png"
        if pixels == 1024:
            # Reuse the master file for the largest slot.
            filename = "AppIcon-1024.png"
        else:
            master.resize((pixels, pixels), Image.Resampling.LANCZOS).save(ICONSET / filename, "PNG")
        images.append({
            "filename": filename,
            "idiom": "mac",
            "scale": f"{scale}x",
            "size": f"{points}x{points}",
        })
    contents = {"images": images, "info": {"author": "xcode", "version": 1}}
    (ICONSET / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")
    print(f"Wrote {len(slots)} icon files to {ICONSET}")


if __name__ == "__main__":
    main()
