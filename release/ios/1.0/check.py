"""Check the 1.0 store materials and optionally a local Xcode archive. No network access."""

import argparse
import plistlib
import struct
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def materials():
    for locale in ("zh-Hans", "en-US"):
        folder = ROOT / "listing" / locale
        for field, limit in (("name", 30), ("subtitle", 30), ("description", 4000),
                             ("beta-description", 4000), ("what-to-test", 4000)):
            text = (folder / f"{field}.txt").read_text(encoding="utf-8").strip()
            require(2 <= len(text) <= limit, f"{locale}: {field} length")
        words = (folder / "keywords.txt").read_bytes().strip()
        require(0 < len(words) <= 100 and all(len(w.strip()) >= 2 for w in words.decode().split(",")),
                f"{locale}: keywords")
    require(0 < len((ROOT / "listing/review-notes.txt").read_bytes()) <= 4000, "Review notes")
    photos = sorted((ROOT / "screenshots/zh-Hans").glob("*.png"))
    require(len(photos) == 6, "Expected all six 1.0 screenshots")
    for photo in photos:
        raw = photo.read_bytes()
        require(raw.startswith(b"\x89PNG\r\n\x1a\n") and raw[12:16] == b"IHDR", photo.name)
        width, height, depth, color = struct.unpack(">IIBB", raw[16:26])
        require((width, height) == (1206, 2622) and depth == 8 and color == 2, photo.name)
    web = ROOT / "web/site"
    for asset in ("icon.png", "note.css"):
        require((web / asset).is_file(), f"Missing {asset}")
    for name in ("privacy", "support"):
        for locale in ("", "-en"):
            page = web / f"{name}{locale}.html"
            html = page.read_text(encoding="utf-8")
            other = "privacy" if name == "support" else "support"
            alt = "" if locale else "-en"
            for link in ("note.css", "icon.png", f"{other}{locale}.html", f"{name}{alt}.html"):
                require(f'href="{link}"' in html, f"{page.name} missing {link}")
            require('class="preview"' not in html and "mailto:zhangrhweb@gmail.com" in html,
                    f"Check publisher details in {page.name}")
    print(f"Two listing locales, review notes, four web pages and {len(photos)} RGB screenshots checked.")


def check_archive(archive):
    app = archive / "Products/Applications/CalorieNote.app"
    info = plistlib.loads((app / "Info.plist").read_bytes())
    require(info["CFBundleShortVersionString"] == "1.0" and info["CFBundleVersion"], "Check version")
    require(info["CFBundleSupportedPlatforms"] == ["iPhoneOS"] and info["UIDeviceFamily"] == [1],
            "Expected an iPhone device build")
    require(info["CFBundleIdentifier"] == "com.heji.CalorieNote", "Unexpected distribution bundle ID")
    require(not any(app.rglob("*.local.txt")), "Local configuration was packaged")
    binary = (app / info["CFBundleExecutable"]).read_bytes()
    for token in (b"OpenBackup", b"backup.autoUpload", b"CALORIE_TEST_BACKUP_URL", b"/api/calorienote/v1/backups"):
        require(token not in binary, "Legacy backup reference in executable")
    for item in ("Assets.car", "GRDB-LICENSE.txt", "GRDB_GRDB.bundle/PrivacyInfo.xcprivacy"):
        require((app / item).is_file(), f"Missing {item}")
    name = plistlib.loads((app / "zh-Hans.lproj/InfoPlist.strings").read_bytes())["CFBundleDisplayName"]
    require(name == "热量笔记", "Chinese display name")
    manifest = plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())
    require(manifest["NSPrivacyTracking"] is False and not manifest["NSPrivacyCollectedDataTypes"],
            "Revisit privacy declarations")
    uses = {r["NSPrivacyAccessedAPIType"]: r["NSPrivacyAccessedAPITypeReasons"]
            for r in manifest["NSPrivacyAccessedAPITypes"]}
    for category, reason in (("UserDefaults", "CA92.1"), ("FileTimestamp", "C617.1")):
        require(reason in uses.get("NSPrivacyAccessedAPICategory" + category, []), f"Missing {reason}")
    print(f"{name} 1.0 ({info['CFBundleVersion']}) / {info['CFBundleIdentifier']} resources checked.")
    require((app / "_CodeSignature").exists(), "Expected a signed archive")
    subprocess.run(["codesign", "--verify", "--strict", str(app)], check=True)
    print("Local signature verified. Check submission status separately in App Store Connect.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path)
    args = parser.parse_args()
    materials()
    if args.archive:
        check_archive(args.archive)
