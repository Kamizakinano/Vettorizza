#!/bin/zsh
# Compila MakerDash per il Mac (app per iPhone/iPad su Mac con chip Apple) e la installa in ~/Applications.
# Senza app group: sul Mac il widget usa i dati pubblici.
set -e
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild -project MakerDash.xcodeproj -scheme MakerDash -configuration Debug \
  -destination 'id=00008152-000A201830A14036,arch=arm64' -derivedDataPath build-mac \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=54YS2RHJW4 CODE_SIGN_ENTITLEMENTS= build > build-mac.log 2>&1 || { grep -E "error:" build-mac.log | head -20; echo "MAC BUILD FAILED"; exit 1; }
dest="$HOME/Applications/MakerDash.app"
pkill -f "Wrapper/MakerDash.app/MakerDash" 2>/dev/null || true
rm -rf "$dest"
mkdir -p "$dest/Wrapper"
cp -R build-mac/Build/Products/Debug-iphoneos/MakerDash.app "$dest/Wrapper/"
ln -s Wrapper/MakerDash.app "$dest/WrappedBundle"
mkdir -p build && date +%s > build/.last_mac_install
echo "MAC APP INSTALLED"
