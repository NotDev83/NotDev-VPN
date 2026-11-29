from collections import deque
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
APP_PNG = ROOT / "images" / "icon" / "NotDev-VPN.png"
TRAY_PNG = ROOT / "images" / "icon" / "Tray-Connected.png"
ICO = ROOT / "windows" / "runner" / "resources" / "app_icon.ico"
CONNECTED_ICO = ROOT / "windows" / "runner" / "resources" / "app_icon_connected.ico"
SIZES = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)]


def square_zoom(image: Image.Image, scale: float) -> Image.Image:
    width, height = image.size
    side = int(min(width, height) / scale)
    left = (width - side) // 2
    top = (height - side) // 2
    return image.crop((left, top, left + side, top + side))


def remove_outer_backdrop(image: Image.Image) -> Image.Image:
    """Remove only dark pixels connected to the canvas edge; retain the original N/D artwork."""
    image = image.convert("RGBA")
    pixels = image.load()
    width, height = image.size

    # Estimate the navy canvas color from the outermost edge, excluding occasional bright glints.
    edge_samples = []
    for x in range(width):
        edge_samples.extend((pixels[x, 0][:3], pixels[x, height - 1][:3]))
    for y in range(height):
        edge_samples.extend((pixels[0, y][:3], pixels[width - 1, y][:3]))
    dark = [p for p in edge_samples if max(p) < 100]
    if not dark:
        raise SystemExit("Tray source has no detectable dark outer background.")
    base = tuple(sorted(p[i] for p in dark)[len(dark) // 2] for i in range(3))

    def is_backdrop(x, y):
        r, g, b, _ = pixels[x, y]
        distance = sum((c - base[i]) ** 2 for i, c in enumerate((r, g, b))) ** 0.5
        # A conservative color-distance limit prevents erasing the blue-shaded N/D strokes.
        return distance < 48 and max(r, g, b) < 105

    seen = bytearray(width * height)
    queue = deque()

    def add(x, y):
        index = y * width + x
        if not seen[index] and is_backdrop(x, y):
            seen[index] = 1
            queue.append((x, y))

    for x in range(width):
        add(x, 0)
        add(x, height - 1)
    for y in range(height):
        add(0, y)
        add(width - 1, y)

    while queue:
        x, y = queue.popleft()
        pixels[x, y] = (pixels[x, y][0], pixels[x, y][1], pixels[x, y][2], 0)
        if x: add(x - 1, y)
        if x + 1 < width: add(x + 1, y)
        if y: add(x, y - 1)
        if y + 1 < height: add(x, y + 1)

    alpha = image.getchannel("A")
    bounds = alpha.getbbox()
    if not bounds:
        raise SystemExit("Tray background removal erased the complete icon.")
    return image.crop(bounds)


def save_ico(source_path: Path, output_path: Path, zoom: float = 1.0,
             transparent_backdrop: bool = False) -> None:
    if not source_path.is_file():
        raise SystemExit(f"Rendered NotDev icon is missing: {source_path}")
    with Image.open(source_path) as source:
        image = source.convert("RGBA")
        if image.width != image.height:
            raise SystemExit(f"NotDev icon must be square: {source_path}")
        if transparent_backdrop:
            image = remove_outer_backdrop(image)
            # Fit the isolated original artwork tightly into the tray canvas.
            image.thumbnail((248, 248), Image.Resampling.LANCZOS)
            canvas = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
            canvas.alpha_composite(image, ((256 - image.width) // 2, (256 - image.height) // 2))
            image = canvas
        else:
            image = square_zoom(image, zoom)
        image = image.resize((256, 256), Image.Resampling.LANCZOS)
        if image.getchannel("A").getbbox() is None:
            raise SystemExit(f"NotDev icon is fully transparent: {source_path}")
        image.save(output_path, format="ICO", sizes=SIZES)


# Keep the existing app artwork unchanged; only enlarge its occupancy slightly in the taskbar.
save_ico(APP_PNG, ICO, zoom=1.10)
# Tray keeps the original green N/D and orbital artwork, but removes the outer navy tile.
save_ico(TRAY_PNG, CONNECTED_ICO, transparent_backdrop=True)
print(f"Generated zoomed NotDev Windows app icon: {ICO}")
print(f"Generated transparent, tightly-fitted green tray icon: {CONNECTED_ICO}")
