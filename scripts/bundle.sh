#!/usr/bin/env bash
# Builds build/mypetil.app (menu-bar app, no Dock icon).
#
#   scripts/bundle.sh              for this Mac, signed for development
#   scripts/bundle.sh --debug      the same without optimization; builds much faster
#   scripts/bundle.sh --release    for all Macs (arm64 + x86_64), signed for distribution
#
# macOS ties the Accessibility permission to the code signature. An ad-hoc signature is just a
# hash of the binary, so every rebuild would look like a new app and the permission would
# silently stop working. Signing with a real certificate keeps the identity stable across
# rebuilds. Override with MYPETIL_SIGN_IDENTITY=<name or hash>.
set -euo pipefail
cd "$(dirname "$0")/.."

CERTIFICATE="Apple Development:"
CONFIGURATION=release
ARCHS=()
SIGN_OPTIONS=()
if [[ "${1:-}" == "--release" ]]; then
    CERTIFICATE="Developer ID Application:"
    ARCHS=(--arch arm64 --arch x86_64)
    SIGN_OPTIONS=(--options runtime --timestamp)   # both required for notarization
elif [[ "${1:-}" == "--debug" ]]; then
    CONFIGURATION=debug
fi

xcrun swift build -c "$CONFIGURATION" ${ARCHS[@]+"${ARCHS[@]}"} --product mypetil
BINARY="$(xcrun swift build -c "$CONFIGURATION" ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/mypetil"

APP=build/mypetil.app
CONTENTS="$APP/Contents"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BINARY" "$CONTENTS/MacOS/mypetil"
cp -R Resources/*.lproj Resources/MenuBarIcon.svg "$CONTENTS/Resources/"

cp Resources/Info.plist "$CONTENTS/Info.plist"
plutil -replace CFBundleShortVersionString -string "$(cat VERSION)" "$CONTENTS/Info.plist"
plutil -replace CFBundleVersion -string "$(git rev-list --count HEAD)" "$CONTENTS/Info.plist"

# Layered icon for macOS 26 and later (Assets.car) and a flat one for older systems (icns).
xcrun actool Resources/AppIcon.icon --compile "$CONTENTS/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 14.0 \
    --output-partial-info-plist build/icon.plist --errors --output-format human-readable-text >/dev/null

IDENTITY="${MYPETIL_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
    | awk -v certificate="\"$CERTIFICATE" 'index($0, certificate) { print $2; exit }')}"
if [[ -z "$IDENTITY" ]]; then
    if [[ "${1:-}" == "--release" ]]; then
        echo "error: no “$CERTIFICATE” certificate found." >&2
        exit 1
    fi
    echo "warning: no signing certificate found, signing ad-hoc." >&2
    echo "         The Accessibility permission must be re-granted after every rebuild." >&2
    IDENTITY="-"
fi
codesign --force ${SIGN_OPTIONS[@]+"${SIGN_OPTIONS[@]}"} --sign "$IDENTITY" "$APP"
echo "Built $APP $(cat VERSION)"
