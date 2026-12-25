#!/bin/bash
# Signs a real RealGram ipa with RealGramInstaller and has Apple's codesign check it: ./check.sh [ipa].
# Without an ipa takes the last published one. Needs a Mac; the certificates are made up here and thrown away.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$(mktemp -d)"
KEYCHAIN="$WORK/check.keychain"
OPENSSL=/usr/bin/openssl
IDENTIFIER=com.someone.messenger

IPA="${1:-}"
if [ -z "$IPA" ]; then
    IPA="$WORK/RealGram.ipa"
    curl -fsSL -o "$IPA" "$(curl -fsSL https://raw.githubusercontent.com/lipoarf/RealGram-updates/main/updates.json | python3 -c 'import json, sys; print(json.load(sys.stdin)["package"]["url"])')" & download=$!
fi

swiftc -O -warnings-as-errors -target "$(uname -m)-apple-macos13.0" -o "$WORK/check" "$ROOT"/submodules/RealGram/RealGramInstaller/Sources/*.swift "$ROOT/realgram/installer/check/main.swift"
echo "RealGramInstaller: compiles for macOS"
"$WORK/check" small "$ROOT/realgram/install/com.masezev.realgram.plist"

# identity <folder> <issuer> <subject> <OU>
identity() {
    mkdir -p "$WORK/$1"
    printf '[req]\ndistinguished_name=dn\nprompt=no\nx509_extensions=ca\n[dn]\nO=%s\nCN=%s\n[ca]\nbasicConstraints=critical,CA:TRUE\n' "$2" "$2 CA" > "$WORK/$1/ca.cnf"
    printf '[req]\ndistinguished_name=dn\nprompt=no\n[dn]\nCN=%s\nOU=%s\nO=Somebody\n[leaf]\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning\n' "$3" "$4" > "$WORK/$1/leaf.cnf"
    $OPENSSL req -x509 -newkey rsa:2048 -nodes -days 30 -config "$WORK/$1/ca.cnf" -keyout "$WORK/$1/ca.key" -out "$WORK/$1/ca.pem" 2> /dev/null
    $OPENSSL req -new -newkey rsa:2048 -nodes -config "$WORK/$1/leaf.cnf" -keyout "$WORK/$1/key.pem" -out "$WORK/$1/leaf.csr" 2> /dev/null
    $OPENSSL x509 -req -days 30 -in "$WORK/$1/leaf.csr" -CA "$WORK/$1/ca.pem" -CAkey "$WORK/$1/ca.key" -set_serial 4660 -sha256 -extfile "$WORK/$1/leaf.cnf" -extensions leaf -out "$WORK/$1/cert.pem" 2> /dev/null
    $OPENSSL x509 -in "$WORK/$1/cert.pem" -outform der -out "$WORK/$1/cert.der"
    $OPENSSL rsa -in "$WORK/$1/key.pem" -outform der -out "$WORK/$1/key.der" 2> /dev/null
}
identity mine "Test" "RealGram Check" ABCDE12345
identity apple "Apple Inc." "iPhone Distribution: Somebody (ABCDE12345)" ABCDE12345

# The requirement codesign gives to a certificate from Apple.
# csreq groups the conditions in another order than codesign, so it is what they say that is compared.
csreq -r="identifier \"$IDENTIFIER\" and anchor apple generic and certificate leaf[subject.CN] = \"iPhone Distribution: Somebody (ABCDE12345)\" and certificate 1[field.1.2.840.113635.100.6.2.1] /* exists */" -t > "$WORK/requirement.txt"
"$WORK/check" requirement "$WORK/apple" "$IDENTIFIER" "$WORK/requirement"
csreq -r "$WORK/requirement" -t | tee "$WORK/requirement-ours.txt"
cmp "$WORK/requirement.txt" "$WORK/requirement-ours.txt"
echo "ok: requirement for a certificate from Apple"

$OPENSSL pkcs12 -export -inkey "$WORK/mine/key.pem" -in "$WORK/mine/cert.pem" -certfile "$WORK/mine/ca.pem" -passout pass:1 -out "$WORK/mine/identity.p12"

# Every way a .p12 is written.
MODERN="$(brew --prefix openssl@3)/bin/openssl"
# p12 <name> <password> <more for openssl>
p12() {
    "$MODERN" pkcs12 -export -inkey "$WORK/mine/key.pem" -in "$WORK/mine/cert.pem" -certfile "$WORK/mine/ca.pem" -passout "pass:$2" -out "$WORK/$1.p12" "${@:3}"
    "$WORK/check" p12 "$WORK/$1.p12" "$2" "$WORK/mine/cert.der"
}
"$WORK/check" p12 "$WORK/mine/identity.p12" 1 "$WORK/mine/cert.der"
p12 modern 1
p12 legacy 1 -legacy
p12 tripledes "long password 123" -legacy -keypbe PBE-SHA1-3DES -certpbe PBE-SHA1-3DES
p12 aes128 "пароль" -keypbe AES-128-CBC -certpbe AES-128-CBC -macalg sha512
p12 rc2 1 -legacy -keypbe PBE-SHA1-RC2-128 -certpbe PBE-SHA1-2DES
p12 empty ""
p12 empty-legacy "" -legacy
p12 unchecked 1 -nomac
p12 plain-certificate 1 -certpbe NONE
mkdir "$WORK/zip"
cp "$WORK/modern.p12" "$WORK/zip/Some certificate.p12"
echo "not it" > "$WORK/zip/read me.txt"
(cd "$WORK/zip" && zip -qr "$WORK/certificate.zip" .)
"$WORK/check" p12 "$WORK/certificate.zip" 1 "$WORK/mine/cert.der"
# As the keychain exports it.
security create-keychain -p check "$WORK/export.keychain"
security unlock-keychain -p check "$WORK/export.keychain"
security import "$WORK/mine/identity.p12" -k "$WORK/export.keychain" -P 1 -A > /dev/null
security set-key-partition-list -S apple-tool:,apple: -k check "$WORK/export.keychain" > /dev/null
security export -k "$WORK/export.keychain" -t identities -f pkcs12 -P 1 -o "$WORK/keychain.p12"
security delete-keychain "$WORK/export.keychain"
"$WORK/check" p12 "$WORK/keychain.p12" 1 "$WORK/mine/cert.der"

security create-keychain -p check "$KEYCHAIN"
security set-keychain-settings "$KEYCHAIN"
security unlock-keychain -p check "$KEYCHAIN"
security import "$WORK/mine/identity.p12" -k "$KEYCHAIN" -P 1 -T /usr/bin/codesign > /dev/null
security set-key-partition-list -S apple-tool:,apple: -k check "$KEYCHAIN" > /dev/null
security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
SIGN="$($OPENSSL x509 -in "$WORK/mine/cert.pem" -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)"

[ -n "${download:-}" ] && wait "$download"

# The copy a signing app would have installed: another identifier, a profile of its own, one extension left out.
mkdir "$WORK/installed"
ditto -x -k "$IPA" "$WORK/installed"
INSTALLED="$WORK/installed/Payload/Telegram.app"
python3 - "$INSTALLED" "$WORK/mine/cert.der" "$IDENTIFIER" "$WORK" <<'PYTHON'
import datetime, pathlib, plistlib, shutil, sys
app, certificate, identifier, work = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2]), sys.argv[3], pathlib.Path(sys.argv[4])
shutil.rmtree(app / "PlugIns/WidgetExtension.appex")
profile = b"0\x82signed" + plistlib.dumps({"Name": "Check", "DeveloperCertificates": [certificate.read_bytes()], "ExpirationDate": datetime.datetime(2040, 1, 1)}) + b"tail"
old = plistlib.loads((app / "Info.plist").read_bytes())["CFBundleIdentifier"]
for bundle in [app, *(app / "PlugIns").iterdir()]:
    path = bundle / "Info.plist"
    info = plistlib.loads(path.read_bytes())
    info["CFBundleIdentifier"] = info["CFBundleIdentifier"].replace(old, identifier)
    if bundle == app:
        info["CFBundleDisplayName"] = "Моё имя"
    path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    (bundle / "embedded.mobileprovision").write_bytes(profile)
# An extension may be without one.
(app / "PlugIns/ShareExtension.appex/embedded.mobileprovision").unlink()
(work / "entitlements.plist").write_bytes(plistlib.dumps({
    "application-identifier": "ABCDE12345." + identifier, "com.apple.developer.team-identifier": "ABCDE12345", "get-task-allow": True,
    "keychain-access-groups": ["ABCDE12345.*", "com.apple.token"], "com.apple.security.application-groups": ["group." + identifier], "beta-reports-active": False,
    "check.number": 300, "check.nested": {"b": "2", "a": [True, "ё"]}
}))
PYTHON
for bundle in "$INSTALLED"/Frameworks/*.framework; do codesign -f -s "$SIGN" --keychain "$KEYCHAIN" "$bundle" 2> /dev/null; done
for bundle in "$INSTALLED"/PlugIns/*.appex "$INSTALLED"; do codesign -f -s "$SIGN" --keychain "$KEYCHAIN" --entitlements "$WORK/entitlements.plist" "$bundle" 2> /dev/null; done
echo "installed copy: ready"

"$WORK/check" refuse "$IPA" "$INSTALLED" "$WORK/apple"
"$WORK/check" sign "$IPA" "$INSTALLED" "$WORK/mine" "$WORK/signed.ipa"
unzip -tq "$WORK/signed.ipa"
mkdir "$WORK/signed"
ditto -x -k "$WORK/signed.ipa" "$WORK/signed"
APP="$WORK/signed/Payload/Telegram.app"

codesign --verify --strict --verbose=2 "$INSTALLED" && echo "codesign accepts its own signature (so the check means something)"
for bundle in "$APP"/Frameworks/*.framework "$APP"/PlugIns/*.appex "$APP"; do codesign --verify --strict --verbose=2 "$bundle"; done
codesign --verify --deep --strict "$APP"
codesign -dvvv --entitlements - --xml "$APP" 2>&1 | head -40
[ -x "$APP/Telegram" ]
[ ! -e "$APP/PlugIns/WidgetExtension.appex" ]
[ ! -e "$APP/PlugIns/ShareExtension.appex/embedded.mobileprovision" ]
[ "$(plutil -extract CFBundleDisplayName raw "$APP/Info.plist")" = "Моё имя" ]
echo "ok: codesign accepts everything, the installed copy's name and identifiers are kept"

# Apple's codesign on the very same files, one bundle at a time: everything but the first page has to come out the same.
compare() {
    rm -rf "$WORK/control"
    cp -Rp "$WORK/signed" "$WORK/control"
    local bundle="$WORK/control/Payload/Telegram.app/$1"
    codesign -f -s "$SIGN" --keychain "$KEYCHAIN" "${@:3}" "$bundle" 2> /dev/null
    cmp "$APP/$1/_CodeSignature/CodeResources" "$bundle/_CodeSignature/CodeResources"
    echo "ok: $2: the same list of files"
    "$WORK/check" compare "$2" "$APP/$1/$2" "$bundle/$2"
}
compare Frameworks/TelegramUIFramework.framework TelegramUIFramework
compare PlugIns/ShareExtension.appex ShareExtension --entitlements "$WORK/entitlements.plist"
compare . Telegram --entitlements "$WORK/entitlements.plist"

security delete-keychain "$KEYCHAIN"
rm -rf "$WORK"
echo "RealGramInstaller: all good"
