"""Adds an App Store headline above each simulator screenshot.

    python3 scripts/frame_screenshots.py shots shots/framed

Output images keep the exact pixel size of the input, so they're valid App Store sizes
(for example 1320 x 2868 for the 6.9" iPhone and 2064 x 2752 for the 13" iPad).
Only English screenshots are framed; screens that aren't automated (Files app, password prompt,
share sheet) still need a screenshot from a real device. See docs/AppStore.md for all 8 headlines.
"""
import os
import sys

from PIL import Image, ImageDraw, ImageFont

# Screenshot name (after the device tag) -> headline, in App Store order.
HEADLINES = {
    "2-archive": "Open RAR, ZIP\n& 7z files",
    "4-password": "Unlock password\nRARs",
    "1-home": "No ads.\nNo subscription.",
    "5-create": "Make ZIP & 7z\narchives",
    "3-comic-reader": "Comic reader for\nCBR & CBZ",
}
ORDER = list(HEADLINES)

BACKGROUND = (20, 24, 38)
TEXT = (255, 255, 255)
FONTS = [
    "/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def font(size):
    for path in FONTS:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default(size)


def rounded(image, radius):
    mask = Image.new("L", image.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, image.width - 1, image.height - 1], radius, fill=255)
    out = image.copy()
    out.putalpha(mask)
    return out


def frame(src, dst, headline):
    shot = Image.open(src).convert("RGB")
    w, h = shot.size
    canvas = Image.new("RGB", (w, h), BACKGROUND)
    draw = ImageDraw.Draw(canvas)

    # Headline: top ~22% of the image.
    size = int(w * (0.085 if h > w * 1.6 else 0.06))
    f = font(size)
    top = int(h * 0.05)
    box = draw.multiline_textbbox((0, 0), headline, font=f, spacing=int(size * 0.25), align="center")
    draw.multiline_text(((w - (box[2] - box[0])) / 2, top), headline, font=f, fill=TEXT,
                        spacing=int(size * 0.25), align="center")
    text_bottom = top + (box[3] - box[1])

    # Screenshot below, scaled to fit, with rounded corners; bottom runs off the edge like a device.
    gap = int(h * 0.04)
    avail_h = h - text_bottom - gap
    scale = min(0.86, avail_h * 1.15 / h)
    sw, sh = int(w * scale), int(h * scale)
    small = rounded(shot.resize((sw, sh), Image.LANCZOS), int(sw * 0.06))
    canvas.paste(small, ((w - sw) // 2, text_bottom + gap), small)
    canvas.save(dst)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src_dir, out_dir = sys.argv[1], sys.argv[2]
    os.makedirs(out_dir, exist_ok=True)
    done = 0
    for name in sorted(os.listdir(src_dir)):
        if not name.endswith(".png"):
            continue
        tag, _, rest = name[:-4].partition("-")
        if rest not in HEADLINES:
            continue
        out = os.path.join(out_dir, f"{tag}-appstore-{ORDER.index(rest) + 1}.png")
        frame(os.path.join(src_dir, name), out, HEADLINES[rest])
        print("Framed", out)
        done += 1
    # The Pro screen for the in-app purchases' review information: App Store Connect refuses transparency.
    pro = os.path.join(src_dir, "iphonemax-6-pro.png")
    if os.path.exists(pro):
        Image.open(pro).convert("RGB").save(os.path.join(out_dir, "purchase-review-pro.png"))
    if not done:
        sys.exit("No screenshots to frame")


if __name__ == "__main__":
    main()
