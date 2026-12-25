#!/usr/bin/env python3
"""Publishes a RealGram build, so the app and the channel autopilot learn of it.

    python realgram/publish-update.py <GitHub Actions run id>             the build and the list of versions
    python realgram/publish-update.py --manifest-only                     only the list of versions and the AI rules

The versions come from RealGramReleasesData.swift; the newest one is the build's. The ipa becomes a release of
UPDATES_REPO, and updates.json there tells the app about it. realgram/ai-rules.txt, when there is one, holds rules for
the AI that reach the app without a new build (at most 1500 characters). install/<bundle id>.plist there is what iOS
reads when RealGram installs an update by itself; the file it points to is on the phone (RealGramInstaller).

UPDATES_REPO must be public: the app reads it without an account. Needs `gh`, signed in to the account that owns it.
"""
import base64
import json
import pathlib
import plistlib
import subprocess
import sys
import tempfile
import zipfile

BUILD_REPO = "lipoarf/RealGram"
UPDATES_REPO = "lipoarf/RealGram-updates"
ROOT = pathlib.Path(__file__).resolve().parent
RELEASES = ROOT.parent / "submodules/RealGram/RealGramCore/Sources/RealGramReleasesData.swift"


def gh(*args, check=True, stdin=None):
    result = subprocess.run(["gh", *args], capture_output=True, input=stdin)
    if check and result.returncode != 0:
        sys.exit(f"gh {' '.join(args[:3])}: {result.stderr.decode('utf-8', 'replace').strip()}")
    return result.stdout.decode("utf-8") if result.returncode == 0 else None


def compress(source, target):
    """The build's ipa is a zip with nothing compressed, three times the size it needs."""
    with zipfile.ZipFile(source) as old:
        with zipfile.ZipFile(target, "w") as new:
            for item in old.infolist():
                data = old.read(item.filename)
                item.compress_type = zipfile.ZIP_DEFLATED
                new.writestr(item, data, compresslevel=6)
        with zipfile.ZipFile(target) as new:
            if new.testzip() is not None or new.namelist() != old.namelist():
                sys.exit("The compressed ipa is damaged")


def put(path, content, message):
    """Writes a file of UPDATES_REPO."""
    current = gh("api", f"repos/{UPDATES_REPO}/contents/{path}", check=False)
    body = {"message": message, "content": base64.b64encode(content).decode("ascii")}
    # The repository is public: GitHub's own address, not the account's.
    user = json.loads(gh("api", "user"))
    body["author"] = body["committer"] = {"name": user["login"], "email": f"{user['id']}+{user['login']}@users.noreply.github.com"}
    if current:
        body["sha"] = json.loads(current)["sha"]
    gh("api", "-X", "PUT", f"repos/{UPDATES_REPO}/contents/{path}", "--input", "-", stdin=json.dumps(body).encode("utf-8"))


def install_manifest(ipa, version):
    """The bundle id of the ipa, and the plist by which iOS installs it from the phone's own address."""
    with zipfile.ZipFile(ipa) as file:
        info = plistlib.loads(file.read(next(name for name in file.namelist() if name.count("/") == 2 and name.endswith(".app/Info.plist"))))
    manifest = plistlib.loads((ROOT / "install/template.plist").read_bytes())
    manifest["items"][0]["metadata"].update({"bundle-identifier": info["CFBundleIdentifier"], "bundle-version": info["CFBundleShortVersionString"], "title": f"RealGram {version}"})
    return info["CFBundleIdentifier"], plistlib.dumps(manifest)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = RELEASES.read_text(encoding="utf-8")
    releases = json.loads(source[source.index('#"""') + 4:source.index('"""#')])
    newest = max(releases, key=lambda release: release["number"])
    current = gh("api", f"repos/{UPDATES_REPO}/contents/updates.json", check=False)
    current = json.loads(current) if current else None
    published = json.loads(base64.b64decode(current["content"])) if current else {}
    manifest = {"releases": releases}
    # RealGram for Windows reads the same file; its part is written by the script in RealGram-Desktop.
    if published.get("windows"):
        manifest["windows"] = published["windows"]

    if sys.argv[1] == "--manifest-only":
        if published.get("package"):
            manifest["package"] = published["package"]
    else:
        run = json.loads(gh("run", "view", sys.argv[1], "-R", BUILD_REPO, "--json", "conclusion,headSha"))
        if run["conclusion"] != "success":
            sys.exit(f"Run {sys.argv[1]} did not succeed: {run['conclusion']}")
        tag = f"v{newest['version']}"
        name = f"RealGram-{newest['version']}.ipa"
        with tempfile.TemporaryDirectory() as folder:
            print("Downloading the build…")
            gh("run", "download", sys.argv[1], "-R", BUILD_REPO, "-n", "RealGram-ipa", "-D", folder)
            ipa = pathlib.Path(folder) / name
            compress(pathlib.Path(folder) / "RealGram.ipa", ipa)
            size = ipa.stat().st_size
            identifier, install = install_manifest(ipa, newest["version"])
            notes = f"## {newest['title']}\n\n" + "\n".join(f"- **{item['title']}.** {item['text']}" for item in newest["items"])
            print(f"Publishing {tag} ({size // 1024 // 1024} MB)…")
            if gh("release", "view", tag, "-R", UPDATES_REPO, check=False) is None:
                gh("release", "create", tag, str(ipa), "-R", UPDATES_REPO, "--title", f"RealGram {newest['version']}", "--notes", notes)
            else:
                gh("release", "upload", tag, str(ipa), "-R", UPDATES_REPO, "--clobber")
        put(f"install/{identifier}.plist", install, f"RealGram {newest['version']}: how to install it")
        manifest["package"] = {"number": newest["number"], "url": f"https://github.com/{UPDATES_REPO}/releases/download/{tag}/{name}", "size": size}

    rules = ROOT / "ai-rules.txt"
    if rules.exists():
        manifest["aiRules"] = rules.read_text(encoding="utf-8").strip()[:1500]

    # Last: the app must not hear of a build that is not there yet.
    put("updates.json", json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8"), f"RealGram {newest['version']}")
    print(f"RealGram {newest['version']} is published.")


if __name__ == "__main__":
    main()
