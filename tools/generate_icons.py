#!/usr/bin/env python3
"""Generates G7X Studio camera-lens app icons across all required iPhone sizes."""

import math
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter


def build_master_icon(size: int = 2048) -> Image.Image:
    # Render at 2048x2048 and downsample to 1024x1024 for crisp anti-aliased edges.
    img = Image.new("RGBA", (size, size), (12, 12, 15, 255))
    draw = ImageDraw.Draw(img)
    cx, cy = size // 2, size // 2

    # Subtle anodized aluminum diagonal sheen on body
    for y in range(size):
        t = y / size
        shade = int(13 + 11 * (1.0 - abs(t - 0.35)))
        draw.line([(0, y), (size, y)], fill=(shade, shade, shade + 3, 255))

    # Top-right subtle red recording tally / Canon G-series accent dot
    dot_r = int(size * 0.032)
    dot_x, dot_y = int(size * 0.83), int(size * 0.17)
    draw.ellipse(
        [dot_x - dot_r, dot_y - dot_r, dot_x + dot_r, dot_y + dot_r],
        fill=(229, 45, 56, 255),
    )

    # Outer knurled control ring bezel
    outer_r = int(size * 0.41)
    draw.ellipse(
        [cx - outer_r, cy - outer_r, cx + outer_r, cy + outer_r],
        fill=(26, 27, 32, 255),
        outline=(58, 60, 68, 255),
        width=int(size * 0.008),
    )

    # Precision knurling ticks around control ring
    tick_inner = int(size * 0.382)
    tick_outer = int(size * 0.404)
    for deg in range(0, 360, 6):
        rad = math.radians(deg)
        x1 = cx + math.cos(rad) * tick_inner
        y1 = cy + math.sin(rad) * tick_inner
        x2 = cx + math.cos(rad) * tick_outer
        y2 = cy + math.sin(rad) * tick_outer
        w = int(size * 0.0045) if deg % 30 == 0 else int(size * 0.0025)
        col = (140, 144, 156, 255) if deg % 30 == 0 else (68, 71, 80, 255)
        draw.line([(x1, y1), (x2, y2)], fill=col, width=max(1, w))

    # Signature Canon-inspired crimson anodized ring
    red_r = int(size * 0.358)
    draw.ellipse(
        [cx - red_r, cy - red_r, cx + red_r, cy + red_r],
        fill=(20, 21, 26, 255),
        outline=(225, 37, 53, 255),
        width=int(size * 0.017),
    )

    # Stepped inner lens barrel
    for ratio, col in [
        (0.325, (17, 18, 23, 255)),
        (0.285, (25, 27, 34, 255)),
        (0.252, (12, 14, 20, 255)),
    ]:
        r = int(size * ratio)
        draw.ellipse(
            [cx - r, cy - r, cx + r, cy + r],
            fill=col,
            outline=(45, 48, 58, 255),
            width=int(size * 0.004),
        )

    # Multi-coated f/1.8 optical glass element
    glass_r = int(size * 0.228)
    glass = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glass)
    gdraw.ellipse(
        [cx - glass_r, cy - glass_r, cx + glass_r, cy + glass_r],
        fill=(10, 24, 38, 255),
    )

    # 9-blade iris diaphragm geometry (G7 X Mark III has a 9-blade f/1.8-2.8 iris)
    blade_outer = int(size * 0.215)
    blade_inner = int(size * 0.105)
    blades = 9
    for i in range(blades):
        a0 = math.radians(i * (360 / blades) + 12)
        a1 = math.radians((i + 1) * (360 / blades) + 12)
        am = math.radians((i + 0.62) * (360 / blades) + 12)
        pts = [
            (cx + math.cos(a0) * blade_outer, cy + math.sin(a0) * blade_outer),
            (cx + math.cos(a1) * blade_outer, cy + math.sin(a1) * blade_outer),
            (cx + math.cos(am) * blade_inner, cy + math.sin(am) * blade_inner),
        ]
        shade = 22 + (i % 3) * 5
        gdraw.polygon(pts, fill=(shade, shade + 6, shade + 14, 230), outline=(48, 58, 74, 180))

    # Deep center pupil
    pupil_r = int(size * 0.095)
    gdraw.ellipse(
        [cx - pupil_r, cy - pupil_r, cx + pupil_r, cy + pupil_r],
        fill=(6, 10, 18, 255),
        outline=(36, 76, 108, 200),
        width=int(size * 0.004),
    )

    # Optical coating reflections (amber/magenta + cyan/emerald multi-coating)
    coat = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    cdraw = ImageDraw.Draw(coat)
    cdraw.ellipse(
        [
            cx - int(size * 0.18),
            cy - int(size * 0.19),
            cx + int(size * 0.02),
            cy - int(size * 0.01),
        ],
        fill=(56, 189, 248, 85),
    )
    cdraw.ellipse(
        [
            cx + int(size * 0.01),
            cy + int(size * 0.02),
            cx + int(size * 0.17),
            cy + int(size * 0.16),
        ],
        fill=(245, 158, 11, 70),
    )
    cdraw.ellipse(
        [
            cx - int(size * 0.115),
            cy - int(size * 0.125),
            cx - int(size * 0.055),
            cy - int(size * 0.075),
        ],
        fill=(255, 255, 255, 175),
    )
    coat = coat.filter(ImageFilter.GaussianBlur(radius=size * 0.018))

    img = Image.alpha_composite(img, glass)
    img = Image.alpha_composite(img, coat)

    # Opaque RGB output (iOS App Store / Xcode asset catalog requires no alpha channel on 1024 icon)
    final_1024 = img.resize((1024, 1024), Image.Resampling.LANCZOS).convert("RGB")
    return final_1024


def main() -> None:
    out_dir = Path(__file__).resolve().parents[1] / "App" / "Assets.xcassets" / "AppIcon.appiconset"
    out_dir.mkdir(parents=True, exist_ok=True)

    master = build_master_icon()
    specs = {
        "Icon-20@2x.png": 40,
        "Icon-20@3x.png": 60,
        "Icon-29@2x.png": 58,
        "Icon-29@3x.png": 87,
        "Icon-40@2x.png": 80,
        "Icon-40@3x.png": 120,
        "Icon-60@2x.png": 120,
        "Icon-60@3x.png": 180,
        "Icon-1024.png": 1024,
    }
    for filename, px in specs.items():
        resized = master if px == 1024 else master.resize((px, px), Image.Resampling.LANCZOS)
        resized.save(out_dir / filename, format="PNG")
        print(f"Generated {filename} ({px}x{px})")


if __name__ == "__main__":
    main()
