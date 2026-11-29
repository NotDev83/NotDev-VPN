from pathlib import Path

from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
APP_SOURCE = ROOT / "images" / "icon" / "NotDev-VPN.png"
TRAY_DISCONNECTED_SOURCE = ROOT / "images" / "icon" / "tray.jpg"
TRAY_CONNECTED_SOURCE = ROOT / "images" / "icon" / "Tray-Connected.png"
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "app_icon_connected.ico"
TRAY_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray.ico"
TRAY_CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "NotDev-Tray-Connected.ico"
SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def save_ico(source_path: Path, output_path: Path) -> None:
    if not source_path.is_file():
        raise SystemExit(f"NotDev icon source is missing: {source_path}")
    with Image.open(source_path) as source:
        image = source.convert("RGBA")
        # Preserve the complete source: no zoom, crop, backdrop removal, or recoloring.
        fitted = ImageOps.contain(image, (256, 256), method=Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
        canvas.alpha_composite(fitted, ((256 - fitted.width) // 2, (256 - fitted.height) // 2))
        if canvas.getchannel("A").getbbox() is None:
            raise SystemExit(f"NotDev icon is fully transparent: {source_path}")
        output_path.parent.mkdir(parents=True, exist_ok=True)
        canvas.save(output_path, format="ICO", sizes=SIZES)


save_ico(APP_SOURCE, ICO)
save_ico(TRAY_DISCONNECTED_SOURCE, TRAY_ICO)
save_ico(TRAY_CONNECTED_SOURCE, TRAY_CONNECTED_ICO)
save_ico(TRAY_CONNECTED_SOURCE, CONNECTED_ICO)
print(f"Generated original NotDev app icon: {ICO}")
print(f"Generated disconnected tray icon: {TRAY_ICO}")
print(f"Generated connected tray icon: {TRAY_CONNECTED_ICO}")
