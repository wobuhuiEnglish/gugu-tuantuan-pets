#!/bin/bash
set -u
umask 077
export PATH=/usr/bin:/bin:/usr/sbin:/sbin

pid=$1
target=$2
staged=$3
version=$4
requirement=$5
parent=${target%/*}
verification=${staged%/*}
cache=${verification%/*}
workspace=
old=
incoming=
swapped=0
opened=0
waited=0

[[ "$pid" =~ ^[0-9]+$ && "$pid" -gt 1 && "$target" == /*.app &&
   "$staged" == */verified-*/赛博儿的.app && "$cache" == */"$version" &&
   "$version" =~ ^[0-9]+(\.[0-9]+)*$ && -n "$requirement" ]] || exit 1
started=$(/bin/ps -p "$pid" -o lstart= 2>/dev/null)
[[ -d "$target/Contents" && ! -L "$target" && ! -L "$target/Contents" ]] || exit 1

cleanup() {
    local result=$?
    trap - EXIT HUP INT TERM
    if [[ "$swapped" == 1 && "$opened" == 0 ]]; then
        if ! "$workspace/swap" --swap-update-bundles "$old" "$incoming"; then
            # Leave both bundles on disk if a filesystem error prevents restoration.
            exit 1
        fi
    fi
    if [[ -n "$workspace" ]]; then /bin/rm -rf -- "$workspace"; fi
    if [[ "$opened" == 1 ]]; then
        /bin/rm -rf -- "$cache"
    elif [[ "$waited" == 1 ]]; then
        # A failed Launch Services open can leave the newer Info.plist cached at this path.
        /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
            -f "$target" >/dev/null 2>&1 || true
        if ! /usr/bin/open -n "$target"; then
            /usr/bin/nohup "$target/Contents/MacOS/CatPets" </dev/null >/dev/null 2>&1 &
        fi
    fi
    exit "$result"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

# A launch through an alias can give ps a different path from Bundle.main.
# Wait by PID and start time, even when comm cannot be resolved.
matches_pid() {
    local current
    kill -0 "$pid" 2>/dev/null || return 1
    current=$(/bin/ps -p "$pid" -o lstart= 2>/dev/null)
    if [[ -z "$current" || -z "$started" ]]; then
        kill -0 "$pid" 2>/dev/null
        return
    fi
    [[ "$current" == "$started" ]]
}

# Require positive identification before a timeout signal. An exit racing the
# signal is a successful wait and must still allow the relaunch.
signal_old() {
    local comm
    comm=$(/bin/ps -ww -p "$pid" -o comm= 2>/dev/null)
    matches_pid || return 0
    if [[ -z "$started" || ! "$comm" -ef "$target/Contents/MacOS/CatPets" ]]; then
        ! matches_pid
        return
    fi
    /bin/kill "-$1" "$pid" 2>/dev/null || ! matches_pid
}

for ((i = 0; i < 100; ++i)); do
    matches_pid || break
    /bin/sleep 0.1
done
if matches_pid; then
    signal_old TERM || exit 1
    for ((i = 0; i < 30; ++i)); do
        matches_pid || break
        /bin/sleep 0.1
    done
fi
if matches_pid; then
    signal_old KILL || exit 1
    for ((i = 0; i < 20; ++i)); do
        matches_pid || break
        /bin/sleep 0.1
    done
fi
matches_pid && exit 1
waited=1

# Authorize only the ownership change. All package reads, validation and replacement run as the desktop user.
uid=$(/usr/bin/id -u)
if [[ ! -O "$target" || ! -w "$target" || ! -w "$target/Contents" ]]; then
    /usr/bin/osascript - "$target" "$uid" <<'APPLESCRIPT' || exit 1
on run argv
    set appPath to item 1 of argv
    set userID to item 2 of argv
    set appPathQuoted to quoted form of appPath
    do shell script "/bin/test -d " & appPathQuoted & " && /bin/test ! -L " & appPathQuoted & " && /usr/sbin/chown -R -P -h " & quoted form of (userID & ":staff") & " " & appPathQuoted with administrator privileges
end run
APPLESCRIPT
fi

# A standard account can update its own bundle in /Applications by swapping Contents.
# The staging folder for the swap stays on the destination volume.
if [[ -w "$parent" ]]; then
    workspace=$(/usr/bin/mktemp -d "$parent/.catpets-update.XXXXXX") || exit 1
    old=$target
    incoming="$workspace/赛博儿的.app"
else
    staging_parent=$cache
    if [[ "$(/usr/bin/stat -f %d "$staging_parent")" != "$(/usr/bin/stat -f %d "$target")" ]]; then
        staging_parent=/private/tmp
    fi
    workspace=$(/usr/bin/mktemp -d "$staging_parent/.catpets-update.XXXXXX") || exit 1
    old="$target/Contents"
    incoming="$workspace/赛博儿的.app/Contents"
fi
prepared="$workspace/赛博儿的.app"
/bin/cp "$target/Contents/MacOS/CatPets" "$workspace/swap" || exit 1
/usr/bin/ditto "$staged" "$prepared" || exit 1

bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$prepared/Contents/Info.plist") || exit 1
bundle_version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$prepared/Contents/Info.plist") || exit 1
[[ "$bundle_id" == io.github.wobuhuienglish.gugu-tuantuan-pets ]] || exit 1
"$workspace/swap" --match-update-version "$bundle_version" "$version" || exit 1
/usr/bin/codesign --verify --deep --strict --all-architectures -R="$requirement" "$prepared" || exit 1

# Exchange both names in one filesystem operation. The former app remains in the staging folder
# until verification and launch succeed, so the same operation can restore it.
"$workspace/swap" --swap-update-bundles "$old" "$incoming" || exit 1
swapped=1
/usr/bin/xattr -dr com.apple.quarantine "$target" || exit 1
/usr/bin/codesign --verify --deep --strict --all-architectures -R="$requirement" "$target" || exit 1
/usr/bin/open -n "$target" || exit 1
opened=1
