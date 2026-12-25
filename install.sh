#!/bin/sh
# Builds Deadwax and installs it on a connected iPhone. Songs and playlists already there are kept.
# Usage: ./install.sh <iPhone id> <Apple team id>
cd "$(dirname "$0")" && xcodegen generate --quiet || exit 1
xcodebuild build -project Deadwax.xcodeproj -scheme Deadwax -configuration Release -destination "id=$1" -derivedDataPath build-phone \
  -allowProvisioningUpdates DEVELOPMENT_TEAM="$2" -quiet > install.log 2>&1 || { grep -E "error|Error" install.log | sort -u | head -20; exit 1; }
xcrun devicectl device install app --device "$1" build-phone/Build/Products/Release-iphoneos/Deadwax.app
