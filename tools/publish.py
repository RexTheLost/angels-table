"""Ship a new version of Angel's Table.

  python tools/publish.py "short notes for the update"          (Windows only since 0.24.0, + the Sheet Maker zip)
  python tools/publish.py "notes" --only windows                 (or android, quest)
  python tools/publish.py "notes" --no-build                     (reuse build/ files)

Steps: reads the version from project.godot (bump it first: application/config/version, and
the Android preset's version/code + version/name), builds the Windows exe and the Android APK,
uploads each to the relay (the in-app update checker offers it on the next start), pushes the
code to the private repo and makes a GitHub release vX.Y.Z there with both files, and the same
release in the PUBLIC builds repo (download page https://rexthelost.github.io/angels-table-builds/,
source D:/AI/angels-table-site) with fixed names AngelsTable-windows.zip / AngelsTable-android.apk
so the page's .../releases/latest/download/<name> links always get the newest. Code stays private.
The relay admin key is ANGELS_TABLE_ADMIN_KEY in D:/AI/.env (never printed).
"""
import json, re, shutil, subprocess, sys, urllib.request, zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
GODOT = r"D:\AI\tools\godot\Godot_v4.7.2-stable_win64_console.exe"
RELAY = "https://angels-table-relay.pinball-leaderboard.workers.dev"
REPO = "RexTheLost/angels-table"            # public: code + versioned files
PUBLIC = "RexTheLost/angels-table-builds"    # public: download page + builds only
SITE = Path("D:/AI/angels-table-site")
PART = 20 * 1024 * 1024       # KV values are limited to 25 MiB
UA = {"User-Agent": "angels-table-tools"}


def admin_key() -> str:
    for line in open(r"D:\AI\.env", encoding="utf8"):
        if line.startswith("ANGELS_TABLE_ADMIN_KEY="):
            return line.split("=", 1)[1].strip()
    sys.exit("ANGELS_TABLE_ADMIN_KEY is missing from D:/AI/.env")


def version() -> str:
    m = re.search(r'config/version="([^"]+)"', (ROOT / "project.godot").read_text(encoding="utf8"))
    return m.group(1)


def build_windows() -> Path:
    subprocess.run([sys.executable, str(ROOT / "tools" / "build_exe.py")], check=True)
    exe = ROOT / "build" / "Angels Table.exe"
    z = ROOT / "build" / f"AngelsTable-{version()}-windows.zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as f:
        f.write(exe, "Angels Table.exe")
    return z


def build_sheetmaker() -> Path:
    """Angel's Sheet Maker (the creator on its own, printable PDF sheets): a zip for the releases."""
    subprocess.run([sys.executable, str(ROOT / "tools" / "build_sheetmaker.py")], check=True)
    exe = ROOT / "build" / "Angels Sheet Maker.exe"
    z = ROOT / "build" / f"AngelsSheetMaker-{version()}-windows.zip"
    with zipfile.ZipFile(z, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as f:
        f.write(exe, "Angels Sheet Maker.exe")
    return z


def build_android() -> Path:
    apk = ROOT / "build" / "AngelsTable.apk"
    subprocess.run([GODOT, "--headless", "--path", str(ROOT), "--export-debug", "Android", str(apk)], check=True)
    out = ROOT / "build" / f"AngelsTable-{version()}.apk"
    out.write_bytes(apk.read_bytes())
    return out


def build_quest() -> Path:
    # Gradle build (android/ holds the build template; ~10 min the first time). The Godot process
    # can hang on the Gradle daemon after the APK is written, so wait for the file instead.
    import time
    apk = ROOT / "build" / "AngelsTable-quest.apk"
    if apk.exists():
        apk.unlink()
    p = subprocess.Popen([GODOT, "--headless", "--path", str(ROOT), "--export-debug", "Quest", str(apk)])
    t0 = time.time()
    while p.poll() is None:
        time.sleep(5)
        if apk.exists() and time.time() - apk.stat().st_mtime > 20:
            p.kill()
            break
        if time.time() - t0 > 1800:
            p.kill()
            sys.exit("Quest export timed out")
    if not apk.exists():
        sys.exit("Quest export failed")
    out = ROOT / "build" / f"AngelsTable-{version()}-quest.apk"
    out.write_bytes(apk.read_bytes())
    return out


def call(method: str, path: str, data: bytes = b"", ctype="application/octet-stream") -> dict:
    req = urllib.request.Request(RELAY + path, data=data if method != "GET" else None, method=method,
                                 headers={**UA, "Content-Type": ctype})
    with urllib.request.urlopen(req, timeout=600) as r:
        return json.loads(r.read() or b"{}")


def upload(platform: str, f: Path, notes: str) -> None:
    key, ver = admin_key(), version()
    data = f.read_bytes()
    parts = (len(data) + PART - 1) // PART
    for i in range(parts):
        call("PUT", f"/upload?key={key}&platform={platform}&version={ver}&part={i}", data[i * PART:(i + 1) * PART])
        print(f"  {platform}: part {i + 1}/{parts}")
    call("POST", f"/publish?key={key}&platform={platform}",
         json.dumps({"version": ver, "notes": notes, "parts": parts, "size": len(data), "file": f.name}).encode(), "application/json")
    print(f"  {platform}: {ver} published ({len(data) // 1024 // 1024} MB)")


def main() -> None:
    args = sys.argv[1:]
    if not args or args[0].startswith("--"):
        sys.exit(__doc__)
    notes = args[0]
    # Windows only since 0.24.0 (Quest and Android paused until the user resumes them)
    only = args[args.index("--only") + 1] if "--only" in args else "windows"
    files = []
    for platform, builder, pattern in [("windows", build_windows, "AngelsTable-{}-windows.zip"), ("android", build_android, "AngelsTable-{}.apk"),
                                       ("quest", build_quest, "AngelsTable-{}-quest.apk")]:
        if only and only != platform:
            continue
        f = ROOT / "build" / pattern.format(version()) if "--no-build" in args else builder()
        upload(platform, f, notes)
        files.append(str(f))
    if only == "windows" and "--no-sheetmaker" not in args:
        # the Sheet Maker rides along with every Windows release (download page only, no relay)
        sm = ROOT / "build" / f"AngelsSheetMaker-{version()}-windows.zip"
        sm = sm if "--no-build" in args and sm.exists() else build_sheetmaker()
        upload("sheetmaker", sm, notes)      # the Sheet Maker's own update channel on the relay
        files.append(str(sm))
    subprocess.run(["git", "-C", str(ROOT), "push", "origin", "main"], check=True)
    tag = "v" + version()
    exists = subprocess.run(["gh", "release", "view", tag, "--repo", REPO], capture_output=True).returncode == 0
    if exists:
        subprocess.run(["gh", "release", "upload", tag, *files, "--repo", REPO, "--clobber"], check=True)
    else:
        subprocess.run(["gh", "release", "create", tag, *files, "--repo", REPO, "--title", f"Angel's Table {version()}",
                        "--notes", notes, "--target", "main"], check=True)
    # public builds repo: fixed names, newest marked latest
    pub = []
    for f in files:
        fixed = ROOT / "build" / ("AngelsSheetMaker-windows.zip" if "SheetMaker" in f else "AngelsTable-windows.zip" if f.endswith(".zip") else
                                  "AngelsTable-quest.apk" if f.endswith("-quest.apk") else "AngelsTable-android.apk")
        shutil.copyfile(f, fixed)
        pub.append(str(fixed))
    if subprocess.run(["gh", "release", "view", tag, "--repo", PUBLIC], capture_output=True).returncode == 0:
        subprocess.run(["gh", "release", "upload", tag, *pub, "--repo", PUBLIC, "--clobber"], check=True)
    else:
        subprocess.run(["gh", "release", "create", tag, *pub, "--repo", PUBLIC, "--title", f"Angel's Table {version()}",
                        "--notes", notes, "--latest"], check=True)
    # the page shows the newest version
    vj = SITE / "version.json"
    if vj.exists():
        vj.write_text(json.dumps({"version": version(), "page": "https://rexthelost.github.io/angels-table-builds/"}), encoding="utf8")
        subprocess.run(["git", "-C", str(SITE), "commit", "-qam", f"v{version()}"])
        subprocess.run(["git", "-C", str(SITE), "push", "-q", "origin", "main"])
    print("done:", tag)


if __name__ == "__main__":
    main()
