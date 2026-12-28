"""Regenerate every Android icon from images/icon/NotDev-Icon-Mobile.png.

The source is the orange ND logo on white. Near-white pixels (the
background and the counters inside the letters) become transparent; the
logo's highlights are peach, well below that threshold, so they survive. Outputs, per density:
launcher + round (white background), adaptive foreground/background/
monochrome, the notification small icon (white silhouette), the Android 12
splash icon (logo on black), and the Flutter asset copies of the small icon.
"""

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "images" / "icon" / "NotDev-Icon-Mobile.png"
RES = ROOT / "android" / "app" / "src" / "main" / "res"
ASSETS = ROOT / "assets" / "icons"

# density -> scale over mdpi
DENSITIES = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}


def extract_logo() -> Image.Image:
    """The logo as RGBA with a transparent background."""
    rgb = np.asarray(Image.open(SOURCE).convert("RGB")).astype(np.int16)
    background = rgb.min(axis=2) >= 240
    alpha = np.where(background, 0, 255).astype(np.uint8)
    # Soften the cut edge, then un-multiply the white fringe out of the
    # semi-transparent edge pixels so the logo sits cleanly on black too.
    alpha_img = Image.fromarray(alpha).filter(ImageFilter.GaussianBlur(1.2))
    a = np.asarray(alpha_img).astype(np.float32) / 255.0
    out = np.zeros((*a.shape, 4), dtype=np.uint8)
    for channel in range(3):
        c = rgb[:, :, channel].astype(np.float32)
        out[:, :, channel] = np.clip(
            np.where(a > 0, (c - (1 - a) * 255) / np.maximum(a, 1e-3), 0), 0, 255
        )
    out[:, :, 3] = np.asarray(alpha_img)
    return Image.fromarray(out, "RGBA")


def place(logo: Image.Image, size: int, width_fraction: float,
          background: tuple | None) -> Image.Image:
    """Logo centered on a square canvas, spanning width_fraction of it."""
    bbox = logo.getbbox()
    cropped = logo.crop(bbox)
    target_w = round(size * width_fraction)
    target_h = round(cropped.height * target_w / cropped.width)
    if target_h > size:  # keep the whole logo inside the canvas
        target_h = size
        target_w = round(cropped.width * target_h / cropped.height)
    resized = cropped.resize((target_w, target_h), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (size, size), background or (0, 0, 0, 0))
    canvas.alpha_composite(resized, ((size - target_w) // 2, (size - target_h) // 2))
    return canvas


def silhouette(logo: Image.Image, size: int, width_fraction: float) -> Image.Image:
    """White silhouette of the logo (notification / monochrome icons)."""
    placed = place(logo, size, width_fraction, None)
    white = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    white.putalpha(placed.getchannel("A"))
    return white


def round_mask(image: Image.Image) -> Image.Image:
    size = image.width
    mask = Image.new("L", (size * 4, size * 4), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, size * 4, size * 4), fill=255)
    image.putalpha(mask.resize((size, size), Image.Resampling.LANCZOS))
    return image


def save(image: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path, format="PNG", optimize=True)
    print(path.relative_to(ROOT), image.size)


def main() -> None:
    logo = extract_logo()
    for density, scale in DENSITIES.items():
        launcher = round(48 * scale)       # legacy launcher icon
        adaptive = round(108 * scale)      # adaptive icon layers
        stat = round(24 * scale)           # notification small icon
        splash = round(144 * scale)        # Android 12 splash icon
        mipmap = RES / f"mipmap-{density}"
        drawable = RES / f"drawable-{density}"
        # Logo spans ~82% of the legacy icon, as before.
        save(place(logo, launcher, 0.82, (255, 255, 255, 255)), mipmap / "ic_launcher.png")
        save(round_mask(place(logo, launcher, 0.82, (255, 255, 255, 255))),
             mipmap / "ic_launcher_round.png")
        # Adaptive: the visible area is the center 72 of 108dp, so the logo
        # spans ~62% of the full layer to fill the visible area like legacy.
        save(place(logo, adaptive, 0.62, None), mipmap / "ic_launcher_foreground.png")
        save(Image.new("RGBA", (adaptive, adaptive), (255, 255, 255, 255)),
             mipmap / "ic_launcher_background.png")
        save(silhouette(logo, adaptive, 0.62), mipmap / "ic_launcher_monochrome.png")
        save(silhouette(logo, stat, 0.88), drawable / "ic_stat_vpn.png")
        # Splash: logo on black, as before.
        save(place(logo, splash, 0.72, (0, 0, 0, 255)), drawable / "splash_icon.png")
    # Flutter asset copies of the small icon (home page title): a 24dp
    # logical size, so 1.5x/2.0x/3.0x/4.0x are 36/48/72/96px; the base
    # file holds the 4.0x copy, as before.
    save(silhouette(logo, 96, 0.88), ASSETS / "ic_stat_vpn.png")
    for folder, size in [("1.5x", 36), ("2.0x", 48), ("3.0x", 72), ("4.0x", 96)]:
        save(silhouette(logo, size, 0.88), ASSETS / folder / "ic_stat_vpn.png")


if __name__ == "__main__":
    main()
