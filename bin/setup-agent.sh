#!/usr/bin/env bash
# Build <Name>.app (notification sender) + dialog icon from an image you choose; name the agent. macOS only.
# Usage: setup-agent.sh [-y] [image] [name]   Env: AGENT_NAME, AGENT_APP_DIR, AGENT_ICON_OUT, AGENT_NAME_FILE, AGENT_PERSONA_FILE, AGENT_YES=1, AGENT_NO_OPEN=1
set -euo pipefail

APP_DIR="${AGENT_APP_DIR:-$HOME/Applications}"
ICON_OUT="${AGENT_ICON_OUT:-$HOME/.claude/dialog-icon.png}"
NAME_FILE="${AGENT_NAME_FILE:-$HOME/.claude/agent-name}"
PERSONA_FILE="${AGENT_PERSONA_FILE:-$HOME/.claude/persona.md}"
DEFAULT_NAME=Claude
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
PLISTBUDDY=/usr/libexec/PlistBuddy
die() { echo "error: $*" >&2; exit 1; }

# Args: optional -y (skip brew prompt), then image path and agent name; prompt for what is missing.
IMG=""
NAME="${AGENT_NAME:-}"
npos=0
for arg in "$@"; do
  case "$arg" in
    -y) AGENT_YES=1 ;;
    *) npos=$((npos + 1)); if [ "$npos" = 1 ]; then IMG="$arg"; else NAME="$arg"; fi ;;
  esac
done
[ -n "$IMG" ] || read -r -p "Image path for the agent icon: " IMG
IMG=${IMG//\\ / }                                  # drag-and-drop escapes spaces
case "$IMG" in "~"*) IMG="$HOME${IMG#"~"}" ;; esac
if [ -z "$NAME" ] && [ "${AGENT_YES:-}" != 1 ]; then read -r -p "Agent name [$DEFAULT_NAME]: " NAME; fi
NAME="${NAME:-$DEFAULT_NAME}"
# Name ends up in a path, a bundle id and a plist: letters/digits/space/-, <= 20 chars, no leading space/dash.
[[ "$NAME" =~ ^[A-Za-z0-9][A-Za-z0-9\ -]{0,19}$ ]] || die "invalid name '$NAME' (letters, digits, space, '-'; max 20 chars)"
[ -f "$IMG" ] || die "image not found: $IMG"
[ "$(uname)" = Darwin ] || die "macOS only"
# sips exits 0 with "<nil>" for non-images, so require numeric dimensions.
W=$(sips -g pixelWidth "$IMG" 2>/dev/null | awk '/pixelWidth/ {print $2}') || true
H=$(sips -g pixelHeight "$IMG" 2>/dev/null | awk '/pixelHeight/ {print $2}') || true
case "$W$H" in ''|*[!0-9]*) die "not an image: $IMG" ;; esac

# Need Homebrew terminal-notifier as the app template.
command -v brew >/dev/null || die "Homebrew is required (https://brew.sh)"
if ! brew --prefix terminal-notifier >/dev/null 2>&1 || [ ! -d "$(brew --prefix terminal-notifier)/terminal-notifier.app" ]; then
  if [ "${AGENT_YES:-}" != 1 ]; then
    read -r -p "terminal-notifier is not installed. Install via brew? [y/N] " ans
    case "$ans" in y|Y) ;; *) die "terminal-notifier is required" ;; esac
  fi
  brew install terminal-notifier
fi
SRC_APP="$(brew --prefix terminal-notifier)/terminal-notifier.app"
[ -d "$SRC_APP" ] || die "template app missing: $SRC_APP"

# Temp dir: only removed when it is non-empty and under a known temp root.
WORK="$(mktemp -d)"
case "$WORK" in
  /var/folders/*|/private/var/folders/*|/tmp/*|/private/tmp/*) ;;
  *) die "unexpected temp dir: '$WORK'" ;;
esac
trap 'rm -rf "$WORK"' EXIT

# Square crop: centered horizontally, anchored to the top (keeps faces on portraits).
SIDE=$(( W < H ? W : H ))
SQUARE="$WORK/square.png"
sips -s format png -c "$SIDE" "$SIDE" --cropOffset 0 $(( (W - SIDE) / 2 )) "$IMG" --out "$SQUARE" >/dev/null

# Iconset -> icns.
SET="$WORK/agent.iconset"
mkdir "$SET"
for s in 16 32 128 256 512; do
  sips -z "$s" "$s" "$SQUARE" --out "$SET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$SQUARE" --out "$SET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o "$WORK/agent.icns"

# Replace only $APP_DIR/<Name>.app (name already validated: no slashes).
APP="$APP_DIR/$NAME.app"
[ -n "$APP_DIR" ] && [ "$APP_DIR" != / ] || die "bad app dir: '$APP_DIR'"
mkdir -p "$APP_DIR"
[ -d "$APP" ] && rm -rf "$APP"
cp -R "$SRC_APP" "$APP"

PLIST="$APP/Contents/Info.plist"
ICON_NAME=$("$PLISTBUDDY" -c "Print :CFBundleIconFile" "$PLIST")
cp "$WORK/agent.icns" "$APP/Contents/Resources/${ICON_NAME%.icns}.icns"
USER_ID=$(id -un | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9')
NAME_SLUG=$(printf '%s' "$NAME" | tr 'A-Z' 'a-z' | tr -cd 'a-z0-9')
[ -n "$NAME_SLUG" ] || die "name needs a letter or digit: '$NAME'"
set_plist() { "$PLISTBUDDY" -c "Set :$1 $2" "$PLIST" 2>/dev/null || "$PLISTBUDDY" -c "Add :$1 string $2" "$PLIST"; }
set_plist CFBundleIdentifier "com.$USER_ID.$NAME_SLUG.notifier"
set_plist CFBundleName "$NAME"
set_plist CFBundleDisplayName "$NAME"
codesign --force --deep -s - "$APP" >/dev/null 2>&1
codesign -v "$APP"

# Dialog icon (NSAlert), agent name for the hooks (hook-lib.sh), persona template (never overwritten).
mkdir -p "$(dirname "$ICON_OUT")" "$(dirname "$NAME_FILE")" "$(dirname "$PERSONA_FILE")"
sips -z 256 256 "$SQUARE" --out "$ICON_OUT" >/dev/null
printf '%s\n' "$NAME" > "$NAME_FILE"
if [ ! -e "$PERSONA_FILE" ]; then
  printf '%s\n' "Chat persona (this user only): my name is $NAME. Work output, commits, MR text, docs stay neutral. If sincerely asked what I am, I say honestly I'm Claude." > "$PERSONA_FILE"
fi

if [ "${AGENT_NO_OPEN:-}" != 1 ]; then
  "$LSREGISTER" -f "$APP"
  open -a "$APP" --args -title "$NAME" -message "$NAME is ready"
  open "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
fi

echo "$NAME.app : $APP"
echo "Dialog icon: $ICON_OUT"
echo "Agent name : $NAME (saved to $NAME_FILE)"
echo "Next: System Settings > Notifications > $NAME > enable Allow Notifications + Banners."
echo "Optional: 'brew uninstall terminal-notifier' (the app is a standalone copy)."
