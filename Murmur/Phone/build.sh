#!/bin/bash
# Builds Murmur for iPhone. Usage: ./build.sh sim|phone [build folder]
set -e; cd "$(dirname "$0")"; DD="${2:-$PWD/build}"
xcodegen generate --quiet
P=(${PACKAGES:+-clonedSourcePackagesDirPath "$PACKAGES"})
if [ "$1" = phone ]; then
  TEAM=$(defaults read com.apple.dt.Xcode IDEProvisioningTeamByIdentifier | sed -nE 's/.*teamID = "?([A-Z0-9]+)"?;/\1/p' | head -1)
  A=(-destination 'generic/platform=iOS' DEVELOPMENT_TEAM="$TEAM" -allowProvisioningUpdates); OUT=Release-iphoneos; C=Release
else A=(-destination 'generic/platform=iOS Simulator' ARCHS=arm64); OUT=Debug-iphonesimulator; C=Debug; fi
xcodebuild -project MurmurPhone.xcodeproj -scheme MurmurPhone -configuration $C "${A[@]}" "${P[@]}" -derivedDataPath "$DD" build > "$DD.log" 2>&1 || { grep -E "error:" "$DD.log" | sort -u | head -20; exit 1; }
echo "$DD/Build/Products/$OUT/MurmurPhone.app"
