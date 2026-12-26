#!/bin/bash
# Run after app/build.sh, using a separate bundle ID and defaults domain.
set -euo pipefail
cd "$(dirname "$0")/../.."
WORK="$(mktemp -d "$PWD/app/.build/desk-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/DeskProbe.app"
ditto app/赛博儿的.app "$APP"
plutil -replace CFBundleIdentifier -string "local.testing.desk.$(uuidgen)" "$APP/Contents/Info.plist"
sed '/^handleUpdateHelper(CommandLine.arguments)$/,$d' app/Sources/main.swift > "$WORK/main.swift"
cat app/Tests/KeyboardSmoke.swift >> "$WORK/main.swift"
echo 'try runDeskTests()' >> "$WORK/main.swift"
flags=()
if [[ -f app/.build/overlay.yaml ]]; then flags=(-vfsoverlay app/.build/overlay.yaml); fi
xcrun swiftc -target "$(uname -m)-apple-macosx13.0" "${flags[@]}" app/Sources/[A-Z]*.swift "$WORK/main.swift" -o "$APP/Contents/MacOS/CatPets"
codesign --force --deep --sign - "$APP"
"$APP/Contents/MacOS/CatPets" "${1:-app/.build/desk-previews}" "$APP/Contents/Resources/typing-desk"
