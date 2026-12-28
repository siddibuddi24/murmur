#!/bin/bash
# Renews Murmur on the iPhone for 7 more days, and connects it to this Mac.
# Double-click it, or run it in Terminal.
#   --check     only says how long is left
#   --auto-on   renews by itself from now on; --auto-off stops that
#   --auto      what the background job runs every hour: does nothing until 3 days are left
set -u; cd "$(dirname "$0")"; export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
APP=app.murmurkb27.test; GROUP=group.app.murmurkb27.test
DATA="$HOME/Library/Application Support/Murmur"; CACHE="$HOME/Library/Caches/Murmur"; KEY="$DATA/sync.key"
PROFILES="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
HOME_COPY="$DATA/Renewal"; ENDS="$DATA/phone-ends"; TRIED="$CACHE/last-try"; LOG="$DATA/renewal.log"
JOB=app.murmur.renew; PLIST="$HOME/Library/LaunchAgents/$JOB.plist"; MODE="${1:-}"
mkdir -p "$CACHE" "$DATA"
# Only one renewal at a time.
if [ -z "${MURMUR_LOCKED:-}" ] && [[ "$MODE" == "" || "$MODE" == --auto ]]; then
  MURMUR_LOCKED=1 /usr/bin/lockf -s -t 0 "$CACHE/lock" "$PWD/renew.command" "$@"; R=$?
  [ $R = 75 ] && echo "Murmur is already being renewed. Try again in a few minutes."
  exit $R
fi
T=$(mktemp -d); mkdir -p "$T/old"; DONE=
# An old signature goes back if anything stops before a new one is in place.
trap '[ -n "$DONE" ] || mv -n "$T/old/"* "$PROFILES/" 2>/dev/null; rm -rf "$T"' EXIT
stop() {
  echo; echo "Stopped: $1"
  # In the background, speak up only when time is nearly out, once a day.
  if [ "$MODE" = --auto ] && [ "$(hours_left)" -lt 30 ] && [ -z "$(find "$CACHE/told" -mtime -20h 2>/dev/null)" ]; then
    touch "$CACHE/told"; osascript -e 'on run a' -e 'display notification (item 1 of a) with title "Murmur couldn’t renew on your iPhone"' -e 'end run' "$1" >/dev/null 2>&1
  fi
  exit 1
}
hours_left() { local e; e=$(cat "$ENDS" 2>/dev/null) && e=$(date -ju -f "%Y-%m-%dT%H:%M:%SZ" "$e" +%s 2>/dev/null) && echo $(( (e - $(date +%s)) / 3600 )) || echo 0; }
limit() { local n=$1; shift; perl -e 'alarm shift; exec @ARGV' "$n" "$@"; }
field() { security cms -D -i "$1" 2>/dev/null | plutil -extract "$2" raw - 2>/dev/null; }
when() { date -jf "%Y-%m-%dT%H:%M:%SZ %z" "$1 +0000" "+%A, %B %-d at %-I:%M %p"; }

[ -d /Applications/Xcode.app ] || xcode-select -p >/dev/null 2>&1 || stop "Xcode isn't installed."
command -v xcodegen >/dev/null || stop "xcodegen is missing. Run: brew install xcodegen"

BUILT="$CACHE/phone/Build/Products/Release-iphoneos/MurmurPhone.app"
case "$MODE" in
--check)
  E=$(cat "$ENDS" 2>/dev/null); [ -n "$E" ] && echo "Murmur on your iPhone works until $(when "$E")." || echo "Not renewed from this Mac yet."
  launchctl print "gui/$UID/$JOB" >/dev/null 2>&1 && echo "Automatic renewal is on." || echo "Automatic renewal is off."
  DONE=1; exit 0;;
--auto-off)
  launchctl bootout "gui/$UID/$JOB" 2>/dev/null; rm -f "$PLIST"; echo "Automatic renewal is off."; DONE=1; exit 0;;
--auto)
  DONE=1; [ "$(hours_left)" -lt 72 ] || exit 0
  [ -z "$(find "$TRIED" -mmin -170 2>/dev/null)" ] || exit 0
  DONE=; exec > "$LOG" 2>&1; date;;
--auto-on|"") ;;
*) DONE=1; echo "Use --check, --auto-on or --auto-off, or nothing to renew now."; exit 2;;
esac

# The background job runs from its own copy, refreshed here whenever Murmur is renewed by hand.
if [ "$MODE" != --auto ] && [ "$PWD" != "$HOME_COPY" ]; then
  rsync -a --delete --exclude .build --exclude build --exclude .swiftpm --exclude '*.xcodeproj' App Core Phone Shared SharedUI Speech renew.command "$HOME_COPY/" || stop "Couldn't copy what the renewal needs."
fi
if [ "$MODE" = --auto-on ]; then
  mkdir -p "$(dirname "$PLIST")"; rm -f "$PLIST"
  plutil -create xml1 "$PLIST"
  plutil -insert Label -string "$JOB" "$PLIST"
  plutil -insert ProgramArguments -json '[]' "$PLIST"
  plutil -insert ProgramArguments.0 -string /bin/bash "$PLIST"; plutil -insert ProgramArguments.1 -string "$HOME_COPY/renew.command" "$PLIST"; plutil -insert ProgramArguments.2 -string --auto "$PLIST"
  plutil -insert StartInterval -integer 3600 "$PLIST"; plutil -insert RunAtLoad -bool true "$PLIST"
  launchctl bootout "gui/$UID/$JOB" 2>/dev/null; sleep 1
  DONE=1; launchctl bootstrap "gui/$UID" "$PLIST" || stop "macOS wouldn't start the background job."
  echo "Automatic renewal is on."; exit 0
fi

echo "1 of 4  Looking for your iPhone…"
find_phone() {
  limit 30 xcrun devicectl list devices --json-output "$T/devices.json" >/dev/null 2>&1
  PHONE=$(/usr/bin/python3 -I - "$T/devices.json" <<'P'
import json, sys
try: all = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: all = []
ok = [d for d in all if d.get("hardwareProperties", {}).get("deviceType") == "iPhone" and d.get("hardwareProperties", {}).get("reality", "physical") == "physical" and d.get("connectionProperties", {}).get("pairingState") == "paired" and d.get("connectionProperties", {}).get("tunnelState") != "unavailable"]
print(ok[0]["identifier"] if ok else "")
P
)
}
for _ in 1 2 3; do find_phone; [ -n "$PHONE" ] && break; sleep 3; done
[ -n "$PHONE" ] || stop "Can't reach your iPhone. Unlock it, and put it on the same Wi-Fi or plug it in."

touch "$TRIED"
echo "2 of 4  Getting a new signature and building. This can take a few minutes the first time…"
# Building again reuses the old signature and its old end date, so set it aside.
OLD=
for f in "$PROFILES"/*.mobileprovision; do
  case "$(field "$f" Entitlements.application-identifier)" in *".$APP"|*".$APP.keyboard") OLD=$(field "$f" ExpirationDate); mv "$f" "$T/old/";; esac
done
if ! PACKAGES="$CACHE/packages" Phone/build.sh phone "$CACHE/phone" > "$T/out" 2>&1; then
  grep -qiE "account|session|log in|sign in|No profiles" "$T/out" && stop "Apple didn't give a new signature. Check the internet, then Xcode, Settings, Apple Accounts, and sign in again if it asks."
  cat "$T/out"; stop "The app didn't build. The details are in $CACHE/phone.log"
fi
NEW=$(field "$BUILT/embedded.mobileprovision" ExpirationDate)
[ -n "$NEW" ] || stop "The new signature has no end date."
DONE=1
[[ "$NEW" > "$OLD" ]] || echo "        Apple gave back the same end date. Try again in a day or two."

echo "3 of 4  Installing…"
limit 120 xcrun devicectl device install app --device "$PHONE" "$BUILT" > "$T/out" 2>&1 || { grep -m1 -oE "error: .*|NSLocalizedDescription = .*" "$T/out"; stop "It didn't install. Unlock your iPhone and run this again."; }
echo "$NEW" > "$ENDS"; rm -f "$TRIED" "$CACHE/told"

echo "4 of 4  Connecting it to this Mac…"
if [ ! -s "$KEY" ]; then mkdir -p "$DATA"; (umask 077; openssl rand -base64 32 > "$KEY"); fi
limit 60 xcrun devicectl device copy to --device "$PHONE" --source "$KEY" --destination "Library/Application Support/sync.key" --domain-type appGroupDataContainer --domain-identifier "$GROUP" > "$T/out" 2>&1 \
  || echo "        Couldn't connect it for syncing. Unlock your iPhone and run this again. The app itself is renewed."

echo; echo "Done. Murmur works until $(when "$NEW")."
echo "If the keyboard is missing in an app, close that app fully and open it again."
