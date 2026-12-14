#!/bin/zsh
# Prepara e installa MakerDash sull'iPhone (via cavo o Wi-Fi), tutto in un comando.
set -e
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild -project MakerDash.xcodeproj -scheme MakerDash -configuration Debug \
  -destination 'id=00008020-001A19463446002E' -derivedDataPath build \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=54YS2RHJW4 build > build.log 2>&1 || { grep -E "error:" build.log | head -20; echo "BUILD FAILED"; exit 1; }
echo "BUILD OK"
out=$(xcrun devicectl device install app --device 00008020-001A19463446002E build/Build/Products/Debug-iphoneos/MakerDash.app 2>&1 || true)
echo "$out" | grep -E "App installed|rror" | head -3
# ricorda quando è stata installata (serve al rinnovo automatico della firma)
if echo "$out" | grep -q "App installed"; then mkdir -p build && date +%s > build/.last_install; else exit 1; fi
