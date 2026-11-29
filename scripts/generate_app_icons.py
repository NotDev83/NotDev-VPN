from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
APP_SOURCE = ROOT / "images" / "icon" / "NotDev-Icon-all.jpg"
TRAY_CONNECTED_SOURCE = ROOT / "images" / "icon" / "NotDev-Tray-Connect.jpg"
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
TRAY_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray.ico"
TRAY_CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray-Connected.ico"
SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def save_ico(source_path: Path, output_path: Path) -> None:
    if not source_path.is_file():
        raise SystemExit(f"NotDev icon source is missing: {source_path}")
    with Image.open(source_path) as source:
        # Keep the entire supplied image and its background; do not crop, zoom, or recolor.
        image = source.convert("RGBA")
        fitted = ImageOps.contain(image, (256, 256), method=Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        canvas.alpha_composite(fitted, ((256 - fitted.width) // 2, (256 - fitted.height) // 2))
        if canvas.getchannel("A").getbbox() is None:
            raise SystemExit(f"NotDev icon is fully transparent: {source_path}")
        output_path.parent.mkdir(parents=True, exist_ok=True)
        canvas.save(output_path, format="ICO", sizes=SIZES)


# The all-purpose image is used by the EXE, installer, desktop shortcut and taskbar.
save_ico(APP_SOURCE, ICO)
# The tray uses the same image while disconnected, and the connected artwork only while online.
save_ico(APP_SOURCE, TRAY_ICO)
save_ico(TRAY_CONNECTED_SOURCE, TRAY_CONNECTED_ICO)

print(f"Generated application / installer / taskbar icon: {ICO}")
print(f"Generated disconnected tray icon: {TRAY_ICO}")
print(f"Generated connected tray icon: {TRAY_CONNECTED_ICO}")
