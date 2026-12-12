"""Creates sample files for the simulator screenshots (no extra libraries needed)."""
import os, sys, struct, zlib, zipfile

out = sys.argv[1]
os.makedirs(out, exist_ok=True)

def png(path, w, h, top, bottom, label_band):
    rows = []
    for y in range(h):
        t = y / max(h - 1, 1)
        r, g, b = (int(top[i] * (1 - t) + bottom[i] * t) for i in range(3))
        band = label_band[0] <= y < label_band[1]
        row = bytearray([0])
        for x in range(w):
            if band and w * 0.12 < x < w * 0.88:
                row += bytes((250, 250, 250))
            else:
                row += bytes((r, g, b))
        rows.append(bytes(row))
    raw = b"".join(rows)
    def chunk(kind, data):
        c = struct.pack(">I", len(data)) + kind + data
        return c + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF)
    data = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    data += chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b"")
    open(path, "wb").write(data)

palette = [((124, 92, 255), (40, 20, 120)), ((255, 140, 80), (160, 40, 60)), ((60, 200, 180), (20, 80, 120)),
           ((250, 210, 70), (200, 100, 20)), ((90, 160, 255), (30, 50, 140)), ((230, 90, 160), (90, 30, 110))]

# A comic: 8 pages
with zipfile.ZipFile(os.path.join(out, "Space Cats Issue 1.cbz"), "w", zipfile.ZIP_STORED) as z:
    for i in range(8):
        p = os.path.join(out, f"page{i:02d}.png")
        top, bottom = palette[i % len(palette)]
        png(p, 400, 600, top, bottom, (60 + i * 50, 100 + i * 50))
        z.write(p, f"Space Cats/{i + 1:02d}.png")
        os.remove(p)

# A normal archive with folders
with zipfile.ZipFile(os.path.join(out, "Project Files.zip"), "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("Project Files/README.txt", "Welcome!\n" * 200)
    z.writestr("Project Files/Design/notes.md", "# Notes\n" + "Lorem ipsum dolor sit amet. " * 300)
    z.writestr("Project Files/Design/palette.json", '{"primary": "#6B4FE3"}\n' * 50)
    z.writestr("Project Files/Budget 2026.csv", "item,amount\n" + "coffee,120\n" * 400)
    for i in range(3):
        p = os.path.join(out, f"photo{i}.png")
        top, bottom = palette[(i + 2) % len(palette)]
        png(p, 640, 480, top, bottom, (200, 260))
        z.write(p, f"Project Files/Photos/IMG_10{i + 1}.png")
        os.remove(p)

# An "already extracted" folder so the home screen has content
folder = os.path.join(out, "Holiday Photos")
os.makedirs(folder, exist_ok=True)
for i in range(4):
    top, bottom = palette[(i + 3) % len(palette)]
    png(os.path.join(folder, f"Beach {i + 1}.png"), 320, 240, top, bottom, (100, 140))
print("samples ready")
