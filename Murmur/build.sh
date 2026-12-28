#!/bin/bash
# Builds Murmur. Usage: ./build.sh [build folder]
set -e; cd "$(dirname "$0")"; DD="${1:-$PWD/build}"
xcodegen generate --quiet
# The signing team comes from Xcode's account, so it isn't stored here.
TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | sed -nE 's/.*teamID = "?([A-Z0-9]+)"?;/\1/p' | head -1)
xcodebuild -project Murmur.xcodeproj -scheme Murmur -configuration Release -destination 'platform=macOS,arch=arm64' DEVELOPMENT_TEAM="$TEAM" -derivedDataPath "$DD" ${PACKAGES:+-clonedSourcePackagesDirPath "$PACKAGES"} build > "$DD.log" 2>&1 || { grep -E "error:" "$DD.log" | sort -u | head -20; exit 1; }
echo "$DD/Build/Products/Release/Murmur.app"
