"""Boots iPad and iPhone simulators, installs the app with sample files, and takes screenshots."""
import json, os, platform, subprocess, sys, time, shutil, urllib.parse

from PIL import Image, ImageChops, ImageStat

APP = sys.argv[1]           # path to RarExtractor.app (simulator build)
SAMPLES = sys.argv[2]       # folder with sample files
OUT = sys.argv[3]           # where to save PNGs
BUNDLE = "app.unboxr"
os.makedirs(OUT, exist_ok=True)

def run(*args, check=True):
    print("+", " ".join(args), flush=True)
    return subprocess.run(args, check=check, capture_output=True, text=True).stdout

runtimes = [r for r in json.loads(run("xcrun", "simctl", "list", "runtimes", "-j"))["runtimes"]
            if r.get("isAvailable") and r["identifier"].startswith("com.apple.CoreSimulator.SimRuntime.iOS")]
if not runtimes:
    sys.exit("No iOS simulator runtime installed")
runtime = sorted(runtimes, key=lambda r: [int(x) for x in r["version"].split(".")])[-1]
print("Runtime:", runtime["name"])
supported = {d["identifier"]: d["name"] for d in runtime.get("supportedDeviceTypes", [])}
if not supported:
    supported = {d["identifier"]: d["name"] for d in json.loads(run("xcrun", "simctl", "list", "devicetypes", "-j"))["devicetypes"]}

def pick(preferences, fallback_word):
    for pref in preferences:
        for ident, name in supported.items():
            if pref in name:
                return ident, name
    for ident, name in supported.items():
        if fallback_word in name:
            return ident, name
    return None

devices = [("ipad", pick(["iPad Pro 13-inch", "iPad Pro (12.9-inch)", "iPad Air 13-inch"], "iPad")),
           ("iphonemax", pick(["iPhone 17 Pro Max", "iPhone 16 Pro Max", "iPhone 15 Pro Max"], "Pro Max")),
           ("iphone", pick(["iPhone 17 Pro", "iPhone 16 Pro", "iPhone 15 Pro"], "iPhone"))]

for tag, choice in devices:
    if not choice:
        print("No device type for", tag); continue
    ident, name = choice
    print("Device:", name)
    udid = run("xcrun", "simctl", "create", f"Shots-{tag}", ident, runtime["identifier"]).strip()
    run("xcrun", "simctl", "boot", udid)
    run("xcrun", "simctl", "bootstatus", udid, "-b")
    run("xcrun", "simctl", "status_bar", udid, "override", "--time", "9:41", "--batteryState", "discharging",
        "--batteryLevel", "100", "--wifiBars", "3", "--dataNetwork", "wifi", "--cellularMode", "active",
        "--cellularBars", "4", check=False)
    run("xcrun", "simctl", "install", udid, APP)
    container = run("xcrun", "simctl", "get_app_container", udid, BUNDLE, "data").strip()
    docs = os.path.join(container, "Documents")
    os.makedirs(docs, exist_ok=True)
    for item in os.listdir(SAMPLES):
        src = os.path.join(SAMPLES, item)
        dst = os.path.join(docs, item)
        if os.path.isdir(src):
            shutil.copytree(src, dst, dirs_exist_ok=True)
        else:
            shutil.copy2(src, dst)
    comics = os.path.join(docs, "Comics")
    os.makedirs(comics, exist_ok=True)
    shutil.copy2(os.path.join(SAMPLES, "Space Cats Issue 1.cbz"), comics)

    def shot(name, wait=6):
        """Waits for the screen to finish loading: not blank, and unchanged for a few seconds."""
        # Intel runners emulate slowly, so sheets and alerts can take half a minute to appear.
        time.sleep(wait * 5 if platform.machine() == "x86_64" else wait)
        path = os.path.join(OUT, f"{tag}-{name}.png")
        last, same = None, 0
        for _ in range(25):
            run("xcrun", "simctl", "io", udid, "screenshot", path)
            image = Image.open(path).convert("L")
            w, h = image.size
            body = image.crop((0, h // 12, w, h))   # without the status bar
            blank = ImageStat.Stat(body).stddev[0] < 3
            same = same + 1 if last and not blank and not ImageChops.difference(body, last).getbbox() else 0
            if same >= 2:
                return
            last = body
            time.sleep(3)
        print("Warning: screen never settled for", tag, name, flush=True)

    run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES")
    shot("0-welcome", 10)
    run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
    run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES", "-hasSeenWelcome", "YES")
    shot("1-home", 8)
    run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
    run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES", "-screenshotOpen", "Project Files.zip")
    shot("2-archive", 8)
    run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
    run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES", "-screenshotOpen", "Space Cats Issue 1.cbz",
        "-screenshotReadComic", "YES")
    shot("3-comic-reader", 10)
    def relaunch(*args):
        run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
        run("xcrun", "simctl", "launch", udid, BUNDLE, *args)

    # A real RAR with an encrypted file list, so UnboxR asks for the password.
    relaunch("-screenshotPro", "YES", "-screenshotOpen", "Family Videos.rar")
    shot("4-password", 8)
    relaunch("-screenshotPro", "YES", "-hasSeenWelcome", "YES", "-screenshotScreen", "create")
    shot("5-create", 8)
    if tag == "iphonemax":
        # The Pro screen before buying, for the in-app purchases' review information (not for the store page).
        relaunch("-hasSeenWelcome", "YES", "-screenshotScreen", "pro", "-screenshotPrice", "₹199")
        shot("6-pro", 8)
    if tag == "iphone":
        # Hindi, to check the translations.
        hindi = ["-AppleLanguages", "(hi)", "-AppleLocale", "hi_IN"]
        run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
        run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES", *hindi, "-hasSeenWelcome", "YES")
        shot("4-hindi-home", 8)
        run("xcrun", "simctl", "terminate", udid, BUNDLE, check=False)
        run("xcrun", "simctl", "launch", udid, BUNDLE, "-screenshotPro", "YES", *hindi, "-screenshotOpen", "Project Files.zip")
        shot("5-hindi-archive", 8)
    run("xcrun", "simctl", "shutdown", udid, check=False)

print("Screenshots:", sorted(os.listdir(OUT)))
