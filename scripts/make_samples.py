"""Creates sample files for the simulator screenshots (needs Pillow)."""
import math, os, random, shutil, sys, zipfile

from PIL import Image, ImageDraw, ImageFont

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

FONTS = ["/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
         "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"]


def font(size):
    for path in FONTS:
        if os.path.exists(path):
            return ImageFont.truetype(path, size)
    return ImageFont.load_default(size)


def gradient(w, h, top, bottom):
    strip = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(h - 1, 1)
        strip.putpixel((0, y), tuple(int(top[i] * (1 - t) + bottom[i] * t) for i in range(3)))
    return strip.resize((w, h))


# ---- Photos: simple landscapes -------------------------------------------------------------

def landscape(path, w, h, sky, sun, hills, seed):
    rnd = random.Random(seed)
    img = gradient(w, h, *sky)
    d = ImageDraw.Draw(img)
    r = h // 9
    cx, cy = int(w * rnd.uniform(0.25, 0.75)), int(h * 0.32)
    d.ellipse([cx - r, cy - r, cx + r, cy + r], fill=sun)
    for n, color in enumerate(hills):
        base = h * (0.52 + 0.16 * n)
        phase = rnd.uniform(0, 6)
        pts = [(x, base + math.sin(x / w * (5 + n) + phase) * h * 0.06 + math.sin(x / w * 13 + phase) * h * 0.015)
               for x in range(0, w + 8, 8)]
        d.polygon(pts + [(w, h), (0, h)], fill=color)
    # A little noise, so files have believable sizes.
    noise = Image.effect_noise((w, h), 14).convert("RGB")
    Image.blend(img, noise, 0.05).save(path, quality=93)


SCENES = [(((90, 150, 230), (250, 214, 165)), (255, 244, 200), [(96, 130, 160), (60, 100, 110), (34, 66, 70)]),
          (((255, 150, 110), (255, 220, 160)), (255, 250, 220), [(200, 110, 110), (140, 70, 95), (80, 42, 75)]),
          (((60, 90, 170), (170, 200, 235)), (250, 250, 255), [(90, 140, 120), (50, 105, 85), (26, 66, 56)]),
          (((40, 40, 90), (235, 130, 120)), (255, 225, 170), [(110, 70, 120), (70, 45, 95), (35, 25, 60)])]


# ---- Comic: our own space cats ---------------------------------------------------------------

INK = (24, 20, 48)


def cat(d, cx, cy, s, fur, mood="happy"):
    """A cat's head in a round helmet, about 2*s wide."""
    line = max(3, int(s * 0.05))
    d.ellipse([cx - s, cy - s, cx + s, cy + s], fill=(214, 236, 255), outline=INK, width=line)
    f = s * 0.66
    for side in (-1, 1):
        d.polygon([(cx + side * f * 0.92, cy - f * 1.05), (cx + side * f * 0.2, cy - f * 0.72), (cx + side * f * 0.95, cy - f * 0.05)],
                  fill=fur, outline=INK, width=line)
    d.ellipse([cx - f, cy - f * 0.8, cx + f, cy + f * 0.95], fill=fur, outline=INK, width=line)
    for side in (-1, 1):
        ex, ey, e = cx + side * f * 0.4, cy - f * 0.05, f * (0.24 if mood == "wow" else 0.18)
        d.ellipse([ex - e, ey - e * 1.2, ex + e, ey + e * 1.2], fill=INK)
        d.ellipse([ex - e * 0.1, ey - e * 0.8, ex + e * 0.5, ey - e * 0.2], fill="white")
        for k in (-1, 1):
            d.line([(cx + side * f * 0.45, cy + f * 0.4), (cx + side * f * 1.05, cy + f * (0.4 + 0.14 * k))], fill=INK, width=max(2, line // 2))
    d.polygon([(cx - f * 0.1, cy + f * 0.25), (cx + f * 0.1, cy + f * 0.25), (cx, cy + f * 0.38)], fill=(235, 110, 130))
    if mood == "wow":
        d.ellipse([cx - f * 0.13, cy + f * 0.45, cx + f * 0.13, cy + f * 0.75], fill=INK)
    else:
        for side in (-1, 1):
            d.arc([cx + min(0, side * f * 0.32), cy + f * 0.25, cx + max(0, side * f * 0.32), cy + f * 0.6], 20, 160, fill=INK, width=line)
    d.arc([cx - s * 0.82, cy - s * 0.82, cx + s * 0.82, cy + s * 0.82], 200, 245, fill="white", width=line * 2)


def bubble(d, box, text, size, tail):
    x0, y0, x1, y1 = box
    mx = (x0 + x1) / 2
    d.polygon([(mx - 24, y1 - 12), (mx + 24, y1 - 12), tail], fill="white", outline=INK, width=5)
    d.rounded_rectangle(box, 38, fill="white", outline=INK, width=5)
    d.polygon([(mx - 20, y1 - 16), (mx + 20, y1 - 16), (mx, y1 - 4)], fill="white")
    d.multiline_text((mx, (y0 + y1) / 2), text, font=font(size), fill=INK, anchor="mm", align="center", spacing=8)


def space(w, h, top, bottom, seed):
    img = gradient(w, h, top, bottom)
    d = ImageDraw.Draw(img)
    rnd = random.Random(seed)
    for _ in range(int(w * h / 9000)):
        x, y, r = rnd.randrange(w), rnd.randrange(h), rnd.choice([1, 2, 2, 3])
        d.ellipse([x - r, y - r, x + r, y + r], fill=(255, 255, 235))
    return img


def cover(w, h):
    img = space(w, h, (64, 44, 150), (18, 12, 54), 1)
    d = ImageDraw.Draw(img)
    d.ellipse([w * 0.52, h * 0.60, w * 1.25, h * 1.09], fill=(255, 150, 96), outline=INK, width=8)
    for x, y, r in [(0.72, 0.72, 50), (0.88, 0.80, 80), (0.66, 0.88, 38)]:
        d.ellipse([w * x - r, h * y - r, w * x + r, h * y + r], fill=(232, 118, 72))
    d.text((w / 2, h * 0.115), "SPACE CATS", font=font(int(w * 0.135)), fill=(255, 214, 84), anchor="mm", stroke_width=10, stroke_fill=INK)
    d.text((w / 2, h * 0.19), "Issue 1: The Lost Moon", font=font(int(w * 0.05)), fill="white", anchor="mm")
    cat(d, w * 0.40, h * 0.50, w * 0.31, (255, 178, 92))
    cat(d, w * 0.76, h * 0.72, w * 0.17, (176, 178, 200), "wow")
    return img


def page(w, h, n, colors, lines):
    img = Image.new("RGB", (w, h), (250, 247, 238))
    m = 40
    half = (h - 3 * m) // 2
    for k in (0, 1):
        top, bottom = colors[k]
        pw, ph = w - 2 * m, half
        panel = space(pw, ph, top, bottom, n * 10 + k)
        d = ImageDraw.Draw(panel)
        left = (n + k) % 2 == 0
        fur = [(255, 178, 92), (176, 178, 200)][(n + k) % 2]
        cx = pw * (0.30 if left else 0.70)
        d.ellipse([pw * 0.1, ph * 0.86, pw * 0.9, ph * 1.4], fill=(120, 110, 170), outline=INK, width=6)
        cat(d, cx, ph * 0.63, ph * 0.29, fur, "wow" if k else "happy")
        box = (pw * 0.36, ph * 0.07, pw * 0.95, ph * 0.29) if left else (pw * 0.05, ph * 0.07, pw * 0.64, ph * 0.29)
        bubble(d, box, lines[k], int(w * 0.042), (cx + (70 if left else -70), ph * 0.37))
        d.rectangle([0, 0, pw - 1, ph - 1], outline=INK, width=8)
        img.paste(panel, (m, m + k * (half + m)))
    return img


PAGES = [("Captain, the moon\nis missing!", "Again?!"), ("Did you look\nunder the sofa?", "In space?"),
         ("Follow that\nball of yarn!", "Engines on!"), ("I smell...\ntuna.", "Focus, Whiskers."),
         ("There it is!", "It's so shiny."), ("Do we give\nit back?", "After a nap."), ("Mission\ncomplete.", "Purrfect.")]
TINTS = [((58, 74, 170), (22, 20, 70)), ((150, 70, 150), (46, 22, 84)), ((30, 120, 140), (14, 36, 74)), ((190, 90, 90), (70, 26, 70))]

with zipfile.ZipFile(os.path.join(out, "Space Cats Issue 1.cbz"), "w", zipfile.ZIP_STORED) as z:
    p = os.path.join(out, "page.jpg")
    cover(1200, 1800).save(p, quality=92)
    z.write(p, "Space Cats/01.jpg")
    for i, lines in enumerate(PAGES):
        page(1200, 1800, i, (TINTS[i % 4], TINTS[(i + 1) % 4]), lines).save(p, quality=92)
        z.write(p, f"Space Cats/{i + 2:02d}.jpg")
    os.remove(p)

# A normal archive with folders
with zipfile.ZipFile(os.path.join(out, "Project Files.zip"), "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("Project Files/README.txt", "Welcome!\n" * 200)
    z.writestr("Project Files/Design/notes.md", "# Notes\n" + "Lorem ipsum dolor sit amet. " * 300)
    z.writestr("Project Files/Design/palette.json", '{"primary": "#6B4FE3"}\n' * 50)
    z.writestr("Project Files/Budget 2026.csv", "item,amount\n" + "coffee,120\n" * 400)
    for i in range(3):
        p = os.path.join(out, f"photo{i}.jpg")
        landscape(p, 2400, 1800, *SCENES[i], seed=i)
        z.write(p, f"Project Files/Photos/IMG_10{i + 1}.jpg")
        os.remove(p)

# An "already extracted" folder so the home screen has content
folder = os.path.join(out, "Holiday Photos")
os.makedirs(folder, exist_ok=True)
for i in range(4):
    landscape(os.path.join(folder, f"Hills {i + 1}.jpg"), 1600, 1200, *SCENES[(i + 1) % 4], seed=10 + i)

# A RAR whose file list is encrypted, to show the password prompt (from the RarKit tests)
fixtures = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../Packages/RarKit/Tests/RarKitTests/fixture")
shutil.copy2(os.path.join(fixtures, "encrypted-header.rar"), os.path.join(out, "Family Videos.rar"))
print("samples ready")
