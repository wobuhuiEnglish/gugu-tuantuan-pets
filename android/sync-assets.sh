#!/bin/bash
# 只读安装版，在工程内完成校验后同步受管理的 cats 目录。
set -euo pipefail
cd "$(dirname "$0")"
src="${1:-/Applications/赛博儿的.app/Contents/Resources}"
test -s "$src/cats/manifest.json"
test -s "$src/AppIcon.icns"
mkdir -p build app/src/main/assets/cats
scratch=$(mktemp -d "$PWD/build/sync.XXXXXX")
trap 'rm -rf "$scratch"' EXIT
iconutil --convert iconset "$src/AppIcon.icns" --output "$scratch/AppIcon.iconset"
master="$scratch/AppIcon.iconset/icon_512x512@2x.png"
[[ -s "$master" ]] || master="$scratch/AppIcon.iconset/icon_512x512.png"
for spec in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
    out="app/src/main/res/mipmap-${spec%:*}"
    mkdir -p "$out"
    sips --resampleHeightWidth "${spec#*:}" "${spec#*:}" "$master" --out "$out/ic_launcher.png" >/dev/null
done
python3 - "$src/cats" <<'PY'
import hashlib, json, pathlib, sys
src = pathlib.Path(sys.argv[1])
manifest = json.loads((src / "manifest.json").read_text())
actions = [a for c in manifest["cats"] for a in c["actions"].values()]
pairs = [p["action"] for p in manifest["pairs"]]
paths = sorted(f for f in src.rglob("*") if f.is_file())
for action in actions + pairs:
    for i, ms in action["seq"]:
        f = src / action["dir"] / f"f-{i}.png"
        if not f.is_file() or ms <= 0:
            sys.exit(f"损坏的帧或时长 {f}")
with open("app/src/test/assets.sha256", "w") as checksums:
    for f in paths:
        print(hashlib.sha256(f.read_bytes()).hexdigest(), f.relative_to(src), sep="  ", file=checksums)
print(f"{len(paths)} 个资源，{len(actions)} 个单猫动作，{len(pairs)} 个双猫动作")
PY
rsync -rc --delete "$src/cats/" app/src/main/assets/cats/
diff -qr "$src/cats" app/src/main/assets/cats
