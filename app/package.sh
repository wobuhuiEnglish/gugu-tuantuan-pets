#!/bin/bash
# Builds an installer (.pkg) that puts "赛博儿的.app" into /Applications, so it shows up in Launchpad.
set -euo pipefail
APP_DIR="$(cd "$(dirname "$0")" && pwd)"
OUT="${1:-$APP_DIR/../GuguTuantuan-Installer.pkg}"
WORK="$APP_DIR/.build/pkg"
rm -rf "$WORK"; mkdir -p "$WORK/root" "$WORK/scripts"
ditto "$APP_DIR/赛博儿的.app" "$WORK/root/赛博儿的.app"
# Always install into /Applications, even if an older copy sits somewhere else.
pkgbuild --analyze --root "$WORK/root" "$WORK/components.plist" >/dev/null
plutil -replace 0.BundleIsRelocatable -bool NO "$WORK/components.plist"
# Compare the installed and incoming code identities before replacing the app.
cat > "$WORK/scripts/preinstall" <<'SH'
#!/bin/bash
if [[ "$3" != / ]]; then exit 0; fi
app='/Applications/赛博儿的.app'
scripts="$(cd "$(dirname "$0")" && pwd)" || exit 1
installed_requirement=$(/usr/bin/codesign -d -r- "$app" 2>&1 | /usr/bin/sed -n 's/^#* *designated => //p')
if [[ -n "$installed_requirement" && "$installed_requirement" != "$(/bin/cat "$scripts/incoming-requirement")" ]]; then
  /usr/bin/touch "$scripts/reset-input-permissions"
fi
for pid in $(/usr/sbin/lsof -c CatPets -a -d txt -Fpn 2>/dev/null | /usr/bin/awk -v path="$app/Contents/MacOS/CatPets" '/^p/{pid=substr($0,2)} substr($0,2)==path{print pid}' | /usr/bin/sort -u); do
  /bin/kill -TERM "$pid" 2>/dev/null || true
done
exit 0
SH
cat > "$WORK/scripts/postinstall" <<'SH'
#!/bin/bash
if [[ "$3" != / ]]; then exit 0; fi
uid="$(/usr/bin/stat -f %u /dev/console)"
if ! [[ "$uid" =~ ^[0-9]+$ && "$uid" -ge 500 ]]; then exit 0; fi
app='/Applications/赛博儿的.app'
CONSOLE_USER="$(/usr/bin/stat -f %Su /dev/console)"
if [[ -n "$CONSOLE_USER" && "$CONSOLE_USER" != root &&
      "$(/usr/bin/id -u "$CONSOLE_USER" 2>/dev/null)" == "$uid" &&
      -d "$app" && ! -L "$app" ]]; then
  /usr/sbin/chown -R -P -h "$CONSOLE_USER:staff" "$app" || exit 1
fi
as_user() {
  /bin/launchctl asuser "$uid" /usr/bin/sudo -u "#$uid" "$@"
}
scripts="$(cd "$(dirname "$0")" && pwd)" || exit 1
installed_requirement=$(/usr/bin/codesign -d -r- "$app" 2>&1 | /usr/bin/sed -n 's/^#* *designated => //p')
privacy_pane=
if [[ -f "$scripts/reset-input-permissions" && -n "$installed_requirement" &&
      "$installed_requirement" == "$(/bin/cat "$scripts/incoming-requirement")" ]]; then
  app_id=io.github.wobuhuienglish.gugu-tuantuan-pets
  if as_user /usr/bin/tccutil reset Accessibility "$app_id"; then
    privacy_pane=Privacy_Accessibility
  fi
  if as_user /usr/bin/tccutil reset ListenEvent "$app_id"; then
    privacy_pane=Privacy_ListenEvent
  fi
fi
as_user /usr/bin/open "$app" || true
if [[ -n "$privacy_pane" ]]; then
  as_user /usr/bin/open "x-apple.systempreferences:com.apple.preference.security?$privacy_pane" || true
fi
exit 0
SH
# Capture the installed identity of the actual payload, after its final signing.
requirement=$({ /usr/bin/codesign -d -r- "$WORK/root/赛博儿的.app" 2>&1; } | /usr/bin/sed -n 's/^#* *designated => //p')
[[ -n "$requirement" ]]
printf '%s\n' "$requirement" > "$WORK/scripts/incoming-requirement"
chmod +x "$WORK/scripts/"*
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP_DIR/赛博儿的.app/Contents/Info.plist" 2>/dev/null || echo 1.0)
pkgbuild --root "$WORK/root" --component-plist "$WORK/components.plist" --scripts "$WORK/scripts" \
  --identifier io.github.wobuhuienglish.gugu-tuantuan-pets --version "$VERSION" \
  --install-location /Applications "$WORK/component.pkg" >/dev/null
cat > "$WORK/distribution.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
  <title>赛博儿的</title>
  <options customize="never" require-scripts="false" hostArchitectures="arm64,x86_64"/>
  <domains enable_localSystem="true"/>
  <choices-outline><line choice="default"><line choice="app"/></line></choices-outline>
  <choice id="default"/>
  <choice id="app" visible="false"><pkg-ref id="io.github.wobuhuienglish.gugu-tuantuan-pets"/></choice>
  <pkg-ref id="io.github.wobuhuienglish.gugu-tuantuan-pets" version="$VERSION" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
XML
productbuild --distribution "$WORK/distribution.xml" --package-path "$WORK" "$OUT" >/dev/null
echo "installer: $OUT"
