from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
APP_PNG = ROOT / "images" / "icon" / "NotDev-Icon.png"
TRAY_PNG = ROOT / "images" / "icon" / "tray.png"
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "app_icon_connected.ico"
SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def save_ico(source_path: Path, output_path: Path) -> None:
    if not source_path.is_file():
        raise SystemExit(f"Rendered NotDev icon is missing: {source_path}")
    with Image.open(source_path) as source:
        image = source.convert("RGBA")
        if image.width != image.height:
            raise SystemExit(f"NotDev icon must be square: {source_path}")
        image = image.resize((256, 256), Image.Resampling.LANCZOS)
        if image.getchannel("A").getbbox() is None:
            raise SystemExit(f"NotDev icon is fully transparent: {source_path}")
        image.save(output_path, format="ICO", sizes=SIZES)


save_ico(APP_PNG, ICO)
save_ico(TRAY_PNG, CONNECTED_ICO)
print(f"Generated NotDev Windows app icon: {ICO}")
print(f"Generated green connected-state icon from tray artwork: {CONNECTED_ICO}")
