from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
ICON_DIR = ROOT / "images" / "icon"
APP_SOURCE = ICON_DIR / "NotDev-Icon-all.png"
TRAY_DISCONNECTED_SOURCE = ICON_DIR / "NotDev-Tray-Disconnected.png"
TRAY_CONNECTED_SOURCE = ICON_DIR / "NotDev-Tray-Connected.png"
TRAY_FIREFOX_CONNECTED_SOURCE = ICON_DIR / "NotDev-Tray-Connected-Firefox.png"

# Windows shell / executable resources.
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
TRAY_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray.ico"
TRAY_CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray-Connected.ico"
TRAY_FIREFOX_CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray-Connected-Firefox.ico"

# Flutter still references these raster asset paths. Generate them from the
# replacement PNG sources before pub get/analyze/build, rather than expecting old PNGs.
APP_PNG = ICON_DIR / "NotDev-Icon.png"
TRAY_PNG = ICON_DIR / "tray.png"
LEGACY_FLUTTER_PNG = ROOT / "assets" / "icons" / "ic_stat_vpn.png"

SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def load_source(path: Path) -> Image.Image:
    if not path.is_file():
        raise SystemExit(f"NotDev icon source is missing: {path}")
    with Image.open(path) as source:
        source.load()
        return source.convert("RGBA")


def save_png(source_path: Path, output_path: Path) -> None:
    image = load_source(source_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    image.save(output_path, format="PNG", optimize=True)


def save_ico(source_path: Path, output_path: Path, zoom: float = 1.0) -> None:
    image = load_source(source_path)
    if zoom > 1.0:
        crop_width = max(1, round(image.width / zoom))
        crop_height = max(1, round(image.height / zoom))
        left = (image.width - crop_width) // 2
        top = (image.height - crop_height) // 2
        image = image.crop((left, top, left + crop_width, top + crop_height))
    fitted = ImageOps.contain(image, (256, 256), method=Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
    canvas.alpha_composite(fitted, ((256 - fitted.width) // 2, (256 - fitted.height) // 2))
    output_path.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output_path, format="ICO", sizes=SIZES)


# Generate every raster asset path consumed by Flutter from the replacement PNG.
# Always derive the Windows app/EXE/installer icon from the current NotDev-Icon-all.png.
save_png(APP_SOURCE, APP_PNG)
save_png(APP_SOURCE, TRAY_PNG)
save_png(APP_SOURCE, LEGACY_FLUTTER_PNG)

# Main app icon is used for EXE, installer, desktop shortcut and taskbar.
# Tray artwork is generated independently for disconnected, normal connected,
# and Firefox-connected states.
save_ico(APP_SOURCE, ICO)
save_ico(TRAY_DISCONNECTED_SOURCE, TRAY_ICO, zoom=1.25)
save_ico(TRAY_CONNECTED_SOURCE, TRAY_CONNECTED_ICO, zoom=1.25)
save_ico(TRAY_FIREFOX_CONNECTED_SOURCE, TRAY_FIREFOX_CONNECTED_ICO, zoom=1.25)

print(f"Generated Flutter app icon asset: {APP_PNG}")
print(f"Generated Flutter tray icon asset: {TRAY_PNG}")
print(f"Generated Flutter status icon asset: {LEGACY_FLUTTER_PNG}")
print(f"Generated executable / installer / shortcut / taskbar icon: {ICO}")
print(f"Generated disconnected tray icon: {TRAY_ICO}")
print(f"Generated connected tray icon: {TRAY_CONNECTED_ICO}")
print(f"Generated Firefox-connected tray icon: {TRAY_FIREFOX_CONNECTED_ICO}")
