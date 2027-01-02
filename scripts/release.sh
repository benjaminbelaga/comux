#!/bin/bash
# Release Comux: universal build, signature, notarization, DMG, checksum,
# GitHub release and Homebrew cask. Without --execute or --publish it only
# checks what a release needs and prints the plan: nothing is changed.
#
#   scripts/release.sh --version X.Y.Z [options]              dry run
#   scripts/release.sh --version X.Y.Z [options] --execute    build the files in the output folder
#   scripts/release.sh --version X.Y.Z [options] --publish    put those files online
#
# Options
#   --build N              build number (default 1)
#   --team ID              Apple developer team (or COMUX_TEAM_ID)
#   --notary-profile NAME  notarytool keychain profile (or COMUX_NOTARY_PROFILE)
#   --notary-key FILE      App Store Connect key, where the keychain cannot be
#   --notary-key-id ID     used (or COMUX_NOTARY_KEY, COMUX_NOTARY_KEY_ID and
#   --notary-issuer ID     COMUX_NOTARY_ISSUER); replaces --notary-profile
#   --denylist FILE        one extended regular expression per line that must not
#                          appear in the app (or COMUX_DENYLIST; default
#                          ~/.config/comux/publish-denylist); keep it out of git
#   --app PATH             package this Comux.app instead of building the last commit
#   --unsigned             ad hoc signature, no notarization; for a local DMG,
#                          never publishable
#   --archs "LIST"         default "arm64 x86_64"
#   --out DIR              default build/release-X.Y.Z
#   --repo OWNER/NAME      default benjaminbelaga/comux
#   --tap OWNER/NAME       default benjaminbelaga/homebrew-tap
#
# Apple receives the app and the DMG during --execute (notarization). Comux has
# no automatic updater: users update with `brew upgrade` or the next DMG.
set -euo pipefail

APP_NAME=Comux
SCHEME=Comux
BUNDLE_ID=app.comux.Comux

VERSION='' BUILD=1
TEAM="${COMUX_TEAM_ID:-}"
NOTARY_PROFILE="${COMUX_NOTARY_PROFILE:-}"
NOTARY_KEY="${COMUX_NOTARY_KEY:-}"
NOTARY_KEY_ID="${COMUX_NOTARY_KEY_ID:-}"
NOTARY_ISSUER="${COMUX_NOTARY_ISSUER:-}"
DENY="${COMUX_DENYLIST:-$HOME/.config/comux/publish-denylist}"
APP_IN='' OUT=''
UNSIGNED=0 EXECUTE=0 PUBLISH=0
ARCHS="arm64 x86_64"
REPO=benjaminbelaga/comux
TAP=benjaminbelaga/homebrew-tap

die() { echo "ERROR: $*" >&2; exit 1; }
step() { printf '\n== %s\n' "$*"; }
usage() { sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'; }

while [ $# -gt 0 ]; do
  case "$1" in
    --execute) EXECUTE=1; shift; continue ;;
    --publish) PUBLISH=1; shift; continue ;;
    --unsigned) UNSIGNED=1; shift; continue ;;
    -h|--help) usage; exit 0 ;;
    --version|--build|--team|--notary-profile|--notary-key|--notary-key-id|--notary-issuer|--denylist|--app|--archs|--out|--repo|--tap)
      [ $# -ge 2 ] || die "$1 needs a value" ;;
    *) die "unknown option: $1 (see --help)" ;;
  esac
  case "$1" in
    --version) VERSION="$2" ;;
    --build) BUILD="$2" ;;
    --team) TEAM="$2" ;;
    --notary-profile) NOTARY_PROFILE="$2" ;;
    --notary-key) NOTARY_KEY="$2" ;;
    --notary-key-id) NOTARY_KEY_ID="$2" ;;
    --notary-issuer) NOTARY_ISSUER="$2" ;;
    --denylist) DENY="$2" ;;
    --app) APP_IN="$2" ;;
    --archs) ARCHS="$2" ;;
    --out) OUT="$2" ;;
    --repo) REPO="$2" ;;
    --tap) TAP="$2" ;;
  esac
  shift 2
done

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "--version X.Y.Z is required"
[[ "$BUILD" =~ ^[0-9]+$ ]] || die "--build must be an integer"
[ "$EXECUTE$PUBLISH" != 11 ] || die "run --execute, test the DMG, then run --publish"
[ "$UNSIGNED$PUBLISH" != 11 ] || die "an unsigned build is never published"

ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
if [ -n "$APP_IN" ]; then APP_IN="$(cd "$APP_IN" 2>/dev/null && pwd -P || echo "$APP_IN")"; fi
[ -n "$OUT" ] || OUT="$ROOT/build/release-$VERSION"
case "$OUT" in /*) ;; *) OUT="$PWD/$OUT" ;; esac
case "$DENY" in /*) ;; *) DENY="$PWD/$DENY" ;; esac
case "$NOTARY_KEY" in ''|/*) ;; *) NOTARY_KEY="$PWD/$NOTARY_KEY" ;; esac
cd "$ROOT"

if [ -n "$NOTARY_KEY" ]; then
  NOTARY_AUTH=(--key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER")
else
  NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
fi

APP="$OUT/$APP_NAME.app"
DMG="$OUT/$APP_NAME-$VERSION.dmg"
PB=/usr/libexec/PlistBuddy
LICENCE_FILES="LICENSE NOTICE.md THIRD-PARTY-NOTICES.md"
BUNDLED_LICENCES=Sources/App/Resources/ThirdPartyLicenses.txt

# ---------------------------------------------------------------- preflight

FAILED=0
check() { # check "label" command...
  local label="$1"; shift
  if "$@" >/dev/null 2>&1; then echo "  ok       $label"; else echo "  MISSING  $label"; FAILED=1; fi
}
has_files() { local f; for f in "$@"; do [ -s "$f" ] || return 1; done; }
licences_cover_lock() {
  local identity version i=0
  while identity="$(plutil -extract "pins.$i.identity" raw -o - Tuist/Package.resolved 2>/dev/null)"; do
    version="$(plutil -extract "pins.$i.state.version" raw -o - Tuist/Package.resolved 2>/dev/null ||
               plutil -extract "pins.$i.state.revision" raw -o - Tuist/Package.resolved)"
    grep -qxF "$identity $version" "$1" || { echo "$identity $version is missing from $1" >&2; return 1; }
    i=$((i + 1))
  done
  [ "$i" -gt 0 ]
}
has_deny_terms() { [ -f "$DENY" ] && grep -qvE '^[[:space:]]*(#|$)' "$DENY"; }
clean_tree() { [ -z "$(git status --porcelain)" ]; }
identity_of_team() {
  security find-identity -v -p codesigning |
    awk -v team="($TEAM)" '/"Developer ID Application:/ && index($0, team) { print $2; exit }'
}
has_identity() { [ -n "$TEAM" ] && [ -n "$(identity_of_team)" ]; }
has_notary() {
  [ -n "$NOTARY_PROFILE$NOTARY_KEY" ] && xcrun notarytool history "${NOTARY_AUTH[@]}"
}
has_changelog() { grep -q "^## \[$VERSION\]" CHANGELOG.md; }

preflight() {
  FAILED=0
  # shellcheck disable=SC2086
  check "licence files in the repository" has_files $LICENCE_FILES
  check "third-party licence texts match Tuist/Package.resolved" licences_cover_lock "$BUNDLED_LICENCES"
  if [ "$UNSIGNED" = 1 ]; then
    echo "  skipped  signature and notarization (--unsigned)"
  else
    check "clean working tree" clean_tree
    check "Developer ID Application identity for --team" has_identity
    check "notarytool access (--notary-profile or --notary-key)" has_notary
    check "denylist with at least one term: $DENY" has_deny_terms
    check "create-dmg (brew install create-dmg)" command -v create-dmg
    check "gitleaks (brew install gitleaks)" command -v gitleaks
  fi
  if [ -n "$APP_IN" ]; then
    check "app to package: $APP_IN" test -d "$APP_IN"
  else
    check "tuist (brew install tuist)" command -v tuist
    check "xcodebuild" xcodebuild -version
  fi
}

plan() {
  local source="build a Release archive" signature="sign, notarize and staple"
  [ -z "$APP_IN" ] || source="package $APP_IN"
  [ "$UNSIGNED" = 0 ] || signature="sign ad hoc"
  cat <<PLAN

Plan for $APP_NAME $VERSION ($BUILD), architectures: $ARCHS
  --execute  $source
             check bundle id, version, licence files, forbidden terms, home paths, architectures
             $signature
             DMG with an Applications link, SHA-256, Homebrew cask in $OUT
  --publish  GitHub release v$VERSION on $REPO, cask in $TAP
PLAN
}

# ---------------------------------------------------------------- build

build_app() {
  step "build (unsigned, $ARCHS)"
  # Some packages keep the path of their sources in the binary. Build the commit
  # in a neutral folder, so the app says nothing about the machine it came from.
  local link real proj sha src
  sha="$(git rev-parse HEAD)"
  src="$(mktemp -d /private/tmp/comux-build.XXXXXX)"
  git archive HEAD | tar -x -C "$src"
  cd "$src"
  tuist install
  # A shared package cache may leave symlinked checkouts, which break the
  # relative paths of the generated projects.
  for link in Tuist/.build/checkouts/*; do
    [ -L "$link" ] || continue
    real="$(cd "$link" && pwd -P)"
    unlink "${link:?}"
    cp -Rc "$real" "$link"
  done
  tuist generate --no-open
  ./scripts/fix-swiftterm-metal.sh
  # Same Xcode 27 adaptation as scripts/gate-xcode27.sh.
  for proj in Tuist/.build/tuist-derived/*/*.xcodeproj; do
    [ -d "$proj" ] || continue
    sed -i '' 's/MACOSX_DEPLOYMENT_TARGET = 1[0-3]\.[0-9]*/MACOSX_DEPLOYMENT_TARGET = 14.0/g' "$proj/project.pbxproj"
  done
  xcodebuild archive -workspace "$APP_NAME.xcworkspace" -scheme "$SCHEME" -configuration Release \
    -archivePath "$OUT/$APP_NAME.xcarchive" -destination 'generic/platform=macOS' \
    -derivedDataPath "$src/dd" -skipMacroValidation SWIFT_ENABLE_EXPLICIT_MODULES=NO \
    MODULE_CACHE_DIR="$src/module-cache" ARCHS="$ARCHS" ONLY_ACTIVE_ARCH=NO \
    ENABLE_DEBUG_DYLIB=NO DEPLOYMENT_POSTPROCESSING=YES STRIP_INSTALLED_PRODUCT=YES STRIP_STYLE=debugging \
    COMUX_GIT_SHA="$sha" COMUX_BUILD_UTC="$(date -u +%Y-%m-%dT%H:%M:%SZ)" COMUX_GIT_DIRTY=false \
    CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO
  cd "$ROOT"
  rm -rf "${src:?}"
  ditto "$OUT/$APP_NAME.xcarchive/Products/Applications/$APP_NAME.app" "$APP"
}

# ---------------------------------------------------------------- checks

plist() { "$PB" -c "Print :$1" "$APP/Contents/Info.plist" 2>/dev/null; }
setkey() {
  "$PB" -c "Set :$1 $2" "$APP/Contents/Info.plist" 2>/dev/null ||
    "$PB" -c "Add :$1 string $2" "$APP/Contents/Info.plist"
}
url_schemes() {
  plutil -convert json -o - "$APP/Contents/Info.plist" |
    ruby -rjson -e 'puts (JSON.parse(STDIN.read)["CFBundleURLTypes"] || []).flat_map { |t| t["CFBundleURLSchemes"] || [] }.join(" ")'
}

check_bundle() {
  step "bundle checks"
  local value f terms hits arch found
  [ -f "$APP/Contents/Info.plist" ] || die "no Info.plist in $APP"
  value="$(plist CFBundleIdentifier || true)"
  [ "$value" = "$BUNDLE_ID" ] || die "bundle id is '$value', expected $BUNDLE_ID"
  value="$(plist CFBundleExecutable || true)"
  [ "$value" = "$APP_NAME" ] && [ -x "$APP/Contents/MacOS/$APP_NAME" ] ||
    die "executable is '$value', expected $APP_NAME"
  for value in SUEnableAutomaticChecks SUAutomaticallyUpdate; do
    [ "$(plist "$value" || true)" != true ] || die "$value is on, but no automatic update is offered"
  done
  if [ "$UNSIGNED" = 0 ]; then
    value="$(plist ComuxGitSHA || true)"
    [ "$value" = "$(git rev-parse HEAD)" ] || die "the app was built from '$value', not from HEAD"
  fi
  value="$(url_schemes)"
  [ -z "$value" ] || [ "$value" = comux ] || die "URL schemes must be comux only, found: $value"

  setkey CFBundleShortVersionString "$VERSION"
  setkey CFBundleVersion "$BUILD"

  # The build puts ThirdPartyLicenses.txt in the app; the three others are copied here.
  f="$APP/Contents/Resources/ThirdPartyLicenses.txt"
  [ -s "$f" ] || die "licence file missing from the app: Contents/Resources/ThirdPartyLicenses.txt"
  licences_cover_lock "$f" || die "the licence file in the app does not match Tuist/Package.resolved"
  for f in $LICENCE_FILES; do
    [ -s "$f" ] || die "licence file missing from the repository: $f"
    cp "$f" "$APP/Contents/Resources/"
  done

  if has_deny_terms; then
    terms="$OUT/deny.terms"
    grep -vE '^[[:space:]]*(#|$)' "$DENY" > "$terms"
    hits="$(LC_ALL=C grep -raiEl -f "$terms" "$APP" || true)"
    unlink "${terms:?}"
    [ -z "$hits" ] || die "forbidden term in:
$hits"
  elif [ "$UNSIGNED" = 1 ]; then
    echo "WARNING: no denylist, forbidden terms are not checked" >&2
  else
    die "denylist $DENY is missing or empty"
  fi

  # Any user's home folder, plus this machine's home and checkout wherever they are.
  hits="$( { LC_ALL=C grep -rahoE '/Users/[A-Za-z0-9._-]+/' "$APP" | grep -vx '/Users/Shared/'
             LC_ALL=C grep -rahoF -e "$HOME/" -e "$ROOT/" "$APP"; } | sort -u || true)"
  [ -z "$hits" ] || die "home path in the app: $(echo "$hits" | tr '\n' ' ')
in:
$(LC_ALL=C grep -raEl '/Users/[A-Za-z0-9._-]+/' "$APP" || true)"

  found=" $(lipo -archs "$APP/Contents/MacOS/$APP_NAME") "
  for arch in $ARCHS; do
    case "$found" in *" $arch "*) ;; *) die "the app has no $arch slice (has:$found)" ;; esac
  done
  echo "  ok       identity, version, licences, forbidden terms, home paths,$found"
}

# ---------------------------------------------------------------- sign, notarize, DMG

sign() {
  if [ "$UNSIGNED" = 1 ]; then
    codesign --force --options runtime --sign - "$@"
  else
    codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"
  fi
}

sign_app() {
  step "sign, from the inside out"
  [ ! -d "$APP/Contents/PlugIns" ] && [ ! -d "$APP/Contents/Extensions" ] ||
    die "app extension present: add its signing step first"
  local sparkle="$APP/Contents/Frameworks/Sparkle.framework" nested f
  if [ -d "$sparkle" ]; then
    for nested in Versions/B/XPCServices/Installer.xpc Versions/B/XPCServices/Downloader.xpc \
                  Versions/B/Autoupdate Versions/B/Updater.app; do
      if [ -e "$sparkle/$nested" ]; then sign --preserve-metadata=entitlements "$sparkle/$nested"; fi
    done
  fi
  for f in "$APP"/Contents/Frameworks/*.framework "$APP"/Contents/Frameworks/*.dylib "$APP"/Contents/MacOS/*.dylib; do
    if [ -e "$f" ]; then sign "$f"; fi
  done
  sign --entitlements Sources/App/entitlements.plist "$APP"
  codesign --verify --deep --strict --verbose=2 "$APP"
}

notarize() {
  xcrun notarytool submit "$1" "${NOTARY_AUTH[@]}" --wait --timeout 30m \
    --output-format json > "$OUT/notary.json" || true
  [ "$(plutil -extract status raw -o - "$OUT/notary.json" 2>/dev/null)" = Accepted ] ||
    die "notarization not accepted, see $OUT/notary.json and: xcrun notarytool log <id>"
}

make_dmg() {
  step "DMG"
  local stage="$OUT/dmg" mount="$OUT/mount" good=1
  mkdir "$stage" "$mount"
  ditto "$APP" "$stage/$APP_NAME.app"
  if command -v create-dmg >/dev/null; then
    create-dmg --volname "$APP_NAME" --window-pos 200 120 --window-size 600 400 --icon-size 100 \
      --icon "$APP_NAME.app" 150 185 --hide-extension "$APP_NAME.app" --app-drop-link 450 185 \
      --no-internet-enable "$DMG" "$stage"
  else # --unsigned only: preflight requires create-dmg for a signed release
    ln -s /Applications "$stage/Applications"
    hdiutil create -volname "$APP_NAME" -srcfolder "$stage" -format UDZO -fs HFS+ "$DMG"
  fi
  [ -f "$DMG" ] || die "DMG not created"
  hdiutil attach -nobrowse -readonly -mountpoint "$mount" "$DMG" >/dev/null
  [ -d "$mount/$APP_NAME.app" ] && [ "$(readlink "$mount/Applications")" = /Applications ] || good=0
  hdiutil detach "$mount" >/dev/null
  rmdir "$mount"
  rm -rf "${stage:?}"
  [ "$good" = 1 ] || die "the DMG lacks $APP_NAME.app or the Applications link"
}

write_checksum_and_cask() {
  step "checksum and cask"
  (cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
  local sha cask="$OUT/comux.rb"
  sha="$(awk '{print $1}' "$DMG.sha256")"
  sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$sha/" packaging/comux.rb > "$cask"
  case " $ARCHS " in
    *" x86_64 "*) ;;
    *) sed -i '' 's/^  depends_on macos: .*/  depends_on arch: :arm64\
&/' "$cask" ;;
  esac
  ruby -c "$cask" >/dev/null
  cat "$DMG.sha256"
}

execute() {
  [ ! -e "$OUT" ] || die "$OUT already exists"
  if [ "$UNSIGNED" = 0 ]; then
    scripts/secret-scan.sh HEAD   # the whole history that --publish puts online
    IDENTITY="$(identity_of_team)"
  fi
  mkdir -p "$OUT"
  if [ -n "$APP_IN" ]; then ditto "$APP_IN" "$APP"; else build_app; fi
  check_bundle
  sign_app
  if [ "$UNSIGNED" = 0 ]; then
    step "notarize and staple the app"
    ditto -c -k --keepParent "$APP" "$OUT/notarize.zip"
    notarize "$OUT/notarize.zip"
    unlink "$OUT/notarize.zip"
    xcrun stapler staple "$APP"
    spctl --assess --type execute --verbose=2 "$APP"
  fi
  make_dmg
  if [ "$UNSIGNED" = 0 ]; then
    step "sign, notarize and staple the DMG"
    codesign --timestamp --sign "$IDENTITY" "$DMG"
    notarize "$DMG"
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
  fi
  write_checksum_and_cask
  # --publish accepts only a signed build, and only for the commit it came from.
  [ "$UNSIGNED" = 1 ] || git rev-parse HEAD > "$OUT/signed-commit"
  printf '\nBuilt, not published: %s\n' "$OUT"
}

# ---------------------------------------------------------------- publish

publish() {
  step "publish checks"
  [ -f "$OUT/signed-commit" ] && [ -f "$DMG" ] && [ -f "$OUT/comux.rb" ] ||
    die "no signed build in $OUT: run --execute first"
  clean_tree || die "working tree is not clean"
  git fetch --quiet origin main
  local commit; commit="$(cat "$OUT/signed-commit")"
  [ "$(git rev-parse HEAD)" = "$commit" ] && [ "$(git rev-parse origin/main)" = "$commit" ] ||
    die "the build ($commit), HEAD and origin/main must be the same commit"
  has_changelog || die "CHANGELOG.md has no [$VERSION] section"
  (cd "$OUT" && shasum -a 256 -c "$(basename "$DMG").sha256")
  grep -q "$(awk '{print $1}' "$DMG.sha256")" "$OUT/comux.rb" || die "the cask does not carry the DMG checksum"
  xcrun stapler validate "$DMG"
  [ "$(gh repo view "$REPO" --json visibility --jq .visibility)" = PUBLIC ] ||
    die "$REPO is not public: brew could not download the DMG"
  # A release that carries this very DMG means an earlier run stopped at the tap: go on from there.
  local released=0
  if gh release view "v$VERSION" -R "$REPO" >/dev/null 2>&1; then
    gh release download "v$VERSION" -R "$REPO" --pattern "$(basename "$DMG").sha256" --output - 2>/dev/null |
      cmp -s - "$DMG.sha256" || die "release v$VERSION already exists with another DMG"
    released=1
  fi
  scripts/extract-changelog.sh "$VERSION" > "$OUT/notes.md"
  [ -s "$OUT/notes.md" ] || die "empty release notes"

  step "GitHub release"
  # The same file under a fixed name, for releases/latest/download/Comux.dmg.
  cp "$DMG" "$OUT/$APP_NAME.dmg"
  if [ "$released" = 1 ]; then
    echo "already online, with the same DMG"
  else
    gh release create "v$VERSION" -R "$REPO" --target "$commit" --title "$APP_NAME $VERSION" \
      --notes-file "$OUT/notes.md" "$DMG" "$OUT/$APP_NAME.dmg" "$DMG.sha256"
  fi

  step "Homebrew tap"
  gh repo view "$TAP" >/dev/null 2>&1 || gh repo create "$TAP" --public --add-readme --description "Homebrew tap"
  local work email; work="$(mktemp -d)"
  # The tap is public: commit with the GitHub noreply address, not the local one.
  email="$(gh api user --jq '"\(.id)+\(.login)@users.noreply.github.com"')"
  gh repo clone "$TAP" "$work/tap"
  mkdir -p "$work/tap/Casks"
  cp "$OUT/comux.rb" "$work/tap/Casks/comux.rb"
  git -C "$work/tap" add Casks/comux.rb
  git -C "$work/tap" diff --cached --quiet ||
    GIT_AUTHOR_EMAIL="$email" GIT_COMMITTER_EMAIL="$email" git -C "$work/tap" commit -m "comux $VERSION"
  git -C "$work/tap" push origin HEAD
  rm -rf "${work:?}"

  local owner="${TAP%%/*}" name="${TAP##*/}"
  printf '\nPublished. Install: brew install %s/%s/comux\n' "$owner" "${name#homebrew-}"
}

# ----------------------------------------------------------------

if [ "$PUBLISH" = 1 ]; then publish; exit 0; fi
step "preflight"
preflight
if [ "$EXECUTE" = 0 ]; then
  plan
  if [ "$FAILED" = 0 ]; then printf '\nDry run: nothing changed. Add --execute to build.\n'; exit 0; fi
  printf '\nDry run: nothing changed. Fix what is MISSING first.\n'
  exit 1
fi
[ "$FAILED" = 0 ] || die "preflight failed"
execute
