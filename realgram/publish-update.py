#!/usr/bin/env python3
"""Publishes a RealGram build, so the app and the channel autopilot learn of it.

    python realgram/publish-update.py <GitHub Actions run id>             the build and the list of versions
    python realgram/publish-update.py --manifest-only                     only the list of versions and the AI rules
    python realgram/publish-update.py --check                             only what is published against the versions here

The versions come from RealGramReleasesData.swift; the newest one is the build's. The ipa becomes a release of
UPDATES_REPO, and updates.json there tells the app about it. realgram/ai-rules.txt, when there is one, holds rules for
the AI that reach the app without a new build (at most 1500 characters). install/<bundle id>.plist there is what iOS
reads when RealGram installs an update by itself; the file it points to is on the phone (RealGramInstaller).
`--check` writes nothing: it reads what is published and says what it gets wrong, such as a `package` still naming the
previous version — the app offers an update by the package, not by the list of versions, and a hand-edited
updates.json is how the two come apart.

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


def read_manifest():
    """The manifest as it is in UPDATES_REPO now, or None."""
    current = gh("api", f"repos/{UPDATES_REPO}/contents/updates.json", check=False)
    return json.loads(base64.b64decode(json.loads(current)["content"])) if current else None


def check(releases):
    """Says what the published manifest, its release and the install plist would make an app get wrong."""
    newest = max(releases, key=lambda release: release["number"])
    tag = f"v{newest['version']}"
    name = f"RealGram-{newest['version']}.ipa"
    published = read_manifest()
    if published is None:
        sys.exit("updates.json is not readable")
    problems = []
    known = {release["number"]: release for release in published.get("releases", [])}
    if newest["number"] not in known:
        problems.append(f"updates.json has no version {newest['number']} ({newest['version']})")
    elif known[newest["number"]] != newest:
        problems.append(f"version {newest['number']} in updates.json differs from the one here")
    package = published.get("package")
    if not package:
        problems.append("updates.json has no package, so the app offers no update to anybody")
    elif package["number"] != newest["number"]:
        problems.append(f"package is version {package['number']}, the newest here is {newest['number']} ({newest['version']}): the app will not offer it")
    elif package["url"] != f"https://github.com/{UPDATES_REPO}/releases/download/{tag}/{name}":
        problems.append(f"package.url is {package['url']}, wanted the {tag} release's {name}")
    release = gh("api", f"repos/{UPDATES_REPO}/releases/tags/{tag}", check=False)
    if release is None:
        problems.append(f"release {tag} is not there")
    else:
        assets = {asset["name"]: asset["size"] for asset in json.loads(release)["assets"]}
        if name not in assets:
            problems.append(f"release {tag} has no {name}: it has {', '.join(assets) or 'nothing'}")
        elif package and package["number"] == newest["number"] and assets[name] != package["size"]:
            problems.append(f"{name} is {assets[name]} bytes, package.size says {package['size']}")
        for other in assets:
            if other != name:
                problems.append(f"release {tag} also has {other} ({assets[other] // 1024 // 1024} MB), which no app downloads")
    plists = gh("api", f"repos/{UPDATES_REPO}/contents/install", check=False)
    for entry in json.loads(plists) if plists else []:
        content = gh("api", f"repos/{UPDATES_REPO}/contents/{entry['path']}", check=False)
        if content and f"<string>RealGram {newest['version']}</string>" not in base64.b64decode(json.loads(content)["content"]).decode("utf-8"):
            problems.append(f"{entry['path']} is not about {newest['version']}")
    print("\n".join(problems) if problems else f"RealGram {newest['version']} is published as it is written here.")
    if problems:
        sys.exit(1)


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    source = RELEASES.read_text(encoding="utf-8")
    releases = json.loads(source[source.index('#"""') + 4:source.index('"""#')])
    if sys.argv[1] == "--check":
        check(releases)
        return
    newest = max(releases, key=lambda release: release["number"])
    published = read_manifest() or {}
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
