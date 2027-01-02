#!/bin/bash
# Runs scripts/release.sh on a small fake Comux.app: the dry run, every refusal
# of the bundle checks, and an unsigned DMG. Nothing is built, uploaded or
# published. Needs the Xcode command line tools.
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd -P)"
TMP="$(mktemp -d)"
TMP="$(cd "$TMP" && pwd -P)"
trap 'rm -rf "${TMP:?}"' EXIT
PASS=0 FAIL=0
ok() { PASS=$((PASS + 1)); echo "ok   $1"; }
ko() { FAIL=$((FAIL + 1)); echo "FAIL $1"; tail -15 "$TMP/log" | sed 's/^/     /'; }

printf 'int main(void){return 0;}\n' > "$TMP/main.c"
printf '#include <stdio.h>\nint main(void){puts("%s");return 0;}\n' "/Users/someone/project/main.swift" > "$TMP/home.c"
clang -arch arm64 -arch x86_64 -o "$TMP/universal" "$TMP/main.c"
clang -arch arm64 -o "$TMP/arm" "$TMP/main.c"
clang -arch arm64 -arch x86_64 -o "$TMP/withhome" "$TMP/home.c"
printf '# terms\nsecret-private-term\n' > "$TMP/deny"

fake() { # fake NAME: a complete app that passes every check
  local app="$TMP/$1/Comux.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$TMP/universal" "$app/Contents/MacOS/Comux"
  cp "$REPO/Sources/App/Resources/ThirdPartyLicenses.txt" "$app/Contents/Resources/"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.comux.Comux</string>
<key>CFBundleExecutable</key><string>Comux</string>
<key>CFBundleName</key><string>Comux</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLSchemes</key><array><string>comux</string></array></dict></array>
</dict></plist>
PLIST
  echo "$app"
}
set_key() { /usr/libexec/PlistBuddy -c "$2" "$1/Contents/Info.plist"; }

release() { # release NAME extra-args...
  local name="$1"; shift
  "$REPO/scripts/release.sh" --version 1.0.0 --unsigned --denylist "$TMP/deny" \
    --app "$TMP/$name/Comux.app" --out "$TMP/$name/out" "$@" > "$TMP/log" 2>&1
}
refused() { # refused NAME "expected message"
  if release "$1" --execute; then ko "$1 was accepted"; return; fi
  if grep -qF "$2" "$TMP/log" && [ ! -e "$TMP/$1/out/Comux-1.0.0.dmg" ]; then ok "refuses: $1"; else ko "$1"; fi
}

fake dryrun >/dev/null
if release dryrun && [ ! -e "$TMP/dryrun/out" ] && grep -q 'nothing changed' "$TMP/log"; then
  ok "dry run by default writes nothing"; else ko "dry run"; fi

a="$(fake bundle-id)"; set_key "$a" "Set :CFBundleIdentifier com.example.Other"
refused bundle-id "bundle id is 'com.example.Other'"
a="$(fake url-scheme)"; set_key "$a" "Add :CFBundleURLTypes:0:CFBundleURLSchemes:1 string other"
refused url-scheme "URL schemes must be comux only"
a="$(fake auto-update)"; set_key "$a" "Add :SUEnableAutomaticChecks bool true"
refused auto-update "SUEnableAutomaticChecks is on"
a="$(fake no-licence)"; unlink "$a/Contents/Resources/ThirdPartyLicenses.txt"
refused no-licence "licence file missing from the app"
a="$(fake stale-licence)"; echo "nothing" > "$a/Contents/Resources/ThirdPartyLicenses.txt"
refused stale-licence "does not match Tuist/Package.resolved"
a="$(fake forbidden-term)"; echo "a Secret-Private-Term here" > "$a/Contents/Resources/note.txt"
refused forbidden-term "forbidden term in"
a="$(fake home-path)"; cp "$TMP/withhome" "$a/Contents/MacOS/Comux"
refused home-path "home path in the app: /Users/someone/"
a="$(fake one-arch)"; cp "$TMP/arm" "$a/Contents/MacOS/Comux"
refused one-arch "no x86_64 slice"

fake good >/dev/null
out="$TMP/good/out"
mkdir "$TMP/mnt"
if release good --execute; then
  if (cd "$out" && shasum -a 256 -c Comux-1.0.0.dmg.sha256 >/dev/null) &&
    hdiutil attach -nobrowse -readonly -mountpoint "$TMP/mnt" "$out/Comux-1.0.0.dmg" >/dev/null &&
    [ "$(readlink "$TMP/mnt/Applications")" = /Applications ] &&
    codesign --verify --deep --strict "$TMP/mnt/Comux.app" &&
    [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$TMP/mnt/Comux.app/Contents/Info.plist")" = 1.0.0 ] &&
    [ -s "$TMP/mnt/Comux.app/Contents/Resources/LICENSE" ] &&
    grep -q "$(awk '{print $1}' "$out/Comux-1.0.0.dmg.sha256")" "$out/comux.rb"; then
    ok "unsigned DMG, checksum, Applications link, licences, cask"
  else ko "good app: wrong output"; fi
  hdiutil detach "$TMP/mnt" >/dev/null 2>&1 || true
else ko "good app refused"; fi

if "$REPO/scripts/release.sh" --version 1.0.0 --publish --out "$out" > "$TMP/log" 2>&1; then
  ko "unsigned build published"
elif grep -q 'no signed build' "$TMP/log"; then ok "refuses to publish an unsigned build"
else ko "publish refusal"; fi

echo "$PASS passed, $FAIL failed"
[ "$FAIL" = 0 ]
