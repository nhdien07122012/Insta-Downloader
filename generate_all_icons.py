import json
import math
import os
from PIL import Image, ImageDraw


def bezier_point(p0, p1, p2, p3, t):
    return (
        (1 - t) ** 3 * p0[0] + 3 * (1 - t) ** 2 * t * p1[0] + 3 * (1 - t) * t ** 2 * p2[0] + t ** 3 * p3[0],
        (1 - t) ** 3 * p0[1] + 3 * (1 - t) ** 2 * t * p1[1] + 3 * (1 - t) * t ** 2 * p2[1] + t ** 3 * p3[1],
    )


def create_icon(bg_color, petal_colors, size=1024):
    # Supersampling 2x (2048x2048 -> 1024x1024 LANCZOS) within ~70% safe zone
    hires_size = size * 2
    scale = (size / 512.0) * 2.0 * 0.94
    hires = Image.new("RGBA", (hires_size, hires_size), bg_color)

    base_pts = []
    for i in range(60):
        t = i / 59.0
        base_pts.append(
            bezier_point(
                (0 * scale, -190 * scale),
                (28 * scale, -190 * scale),
                (42 * scale, -125 * scale),
                (0 * scale, -62 * scale),
                t,
            )
        )
    for i in range(60):
        t = i / 59.0
        base_pts.append(
            bezier_point(
                (0 * scale, -62 * scale),
                (-42 * scale, -125 * scale),
                (-28 * scale, -190 * scale),
                (0 * scale, -190 * scale),
                t,
            )
        )

    cx, cy = hires_size / 2.0, hires_size / 2.0
    for angle_deg, color in petal_colors:
        rad = math.radians(angle_deg)
        cos_a = math.cos(rad)
        sin_a = math.sin(rad)

        rot_pts = []
        for x, y in base_pts:
            rx = x * cos_a - y * sin_a + cx
            ry = x * sin_a + y * cos_a + cy
            rot_pts.append((rx, ry))

        petal_img = Image.new("RGBA", (hires_size, hires_size), (0, 0, 0, 0))
        p_draw = ImageDraw.Draw(petal_img)
        p_draw.polygon(rot_pts, fill=color)
        hires = Image.alpha_composite(hires, petal_img)

    return hires.resize((size, size), Image.Resampling.LANCZOS)


# 1. Colors Light (Soft refined light background, RGB opaque)
colors_light = [
    (0, (255, 45, 85, 232)),
    (45, (255, 149, 0, 232)),
    (90, (255, 204, 0, 232)),
    (135, (52, 199, 89, 232)),
    (180, (50, 173, 230, 232)),
    (225, (0, 122, 255, 232)),
    (270, (88, 86, 214, 232)),
    (315, (175, 82, 222, 232)),
]

# 2. Colors Dark (Vibrant petals on transparent background RGBA for dark glass)
colors_dark = [
    (0, (255, 55, 95, 242)),
    (45, (255, 159, 10, 242)),
    (90, (255, 214, 10, 242)),
    (135, (48, 209, 88, 242)),
    (180, (100, 210, 255, 242)),
    (225, (10, 132, 255, 242)),
    (270, (94, 92, 230, 242)),
    (315, (191, 90, 242, 242)),
]

# 3. Colors Tinted (Monochrome white/silver luminosity mask on transparent RGBA background)
colors_tinted = [
    (0, (255, 255, 255, 242)),
    (45, (226, 226, 230, 235)),
    (90, (250, 250, 252, 242)),
    (135, (218, 218, 224, 235)),
    (180, (255, 255, 255, 242)),
    (225, (222, 222, 228, 235)),
    (270, (248, 248, 250, 242)),
    (315, (214, 214, 220, 235)),
]

script_dir = os.path.dirname(os.path.abspath(__file__))
icon_dir = os.path.join(script_dir, "ios-photo-app/ios/App/App/Assets.xcassets/AppIcon.appiconset")
app_dir = os.path.join(script_dir, "ios-photo-app/ios/App/App")
os.makedirs(icon_dir, exist_ok=True)

# Remove obsolete legacy icon PNGs in AppIcon.appiconset and App/
for fname in os.listdir(icon_dir):
    if fname.lower().endswith(".png"):
        os.remove(os.path.join(icon_dir, fname))

for stale in [
    "AppIcon-Dark.png",
    "AppIcon-Tinted.png",
    "AppIcon60x60@2x.png",
    "AppIcon60x60@3x.png",
    "iTunesArtwork@2x.png",
]:
    p = os.path.join(app_dir, stale)
    if os.path.exists(p):
        os.remove(p)

# Generate 1024x1024 masters
icon_light = create_icon((248, 249, 252, 255), colors_light, 1024).convert("RGB")
icon_dark = create_icon((0, 0, 0, 0), colors_dark, 1024)
icon_tinted = create_icon((0, 0, 0, 0), colors_tinted, 1024)

light_path = os.path.join(icon_dir, "AppIcon-Light.png")
dark_path = os.path.join(icon_dir, "AppIcon-Dark.png")
tinted_path = os.path.join(icon_dir, "AppIcon-Tinted.png")

icon_light.save(light_path, "PNG")
icon_dark.save(dark_path, "PNG")
icon_tinted.save(tinted_path, "PNG")

contents = {
    "images": [
        {
            "filename": "AppIcon-Light.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        },
        {
            "appearances": [{"appearance": "luminosity", "value": "dark"}],
            "filename": "AppIcon-Dark.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        },
        {
            "appearances": [{"appearance": "luminosity", "value": "tinted"}],
            "filename": "AppIcon-Tinted.png",
            "idiom": "universal",
            "platform": "ios",
            "size": "1024x1024",
        },
    ],
    "info": {"author": "xcode", "version": 1},
}

with open(os.path.join(icon_dir, "Contents.json"), "w", encoding="utf-8") as f:
    json.dump(contents, f, indent=2)

# Self-verify outputs
for path, expected_mode in [
    (light_path, "RGB"),
    (dark_path, "RGBA"),
    (tinted_path, "RGBA"),
]:
    with Image.open(path) as im:
        assert im.size == (1024, 1024), f"{path} unexpected size {im.size}"
        assert im.mode == expected_mode, f"{path} expected {expected_mode}, got {im.mode}"
        corner = im.getpixel((0, 0))
        if expected_mode == "RGBA":
            assert corner[3] == 0, f"{path} corner is not transparent: {corner}"
        print(f"Verified {os.path.basename(path)}: size={im.size}, mode={im.mode}, corner={corner}")
