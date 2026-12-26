#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
apk="${1:-app/build/outputs/apk/release/app-release.apk}"
tools="${ANDROID_HOME:-$HOME/Library/Android/sdk}/build-tools/35.0.0"
"$tools/apksigner" verify --verbose --print-certs "$apk"
"$tools/zipalign" -c 4 "$apk"
"$tools/aapt2" dump badging "$apk" > build/apk-badging.txt
"$tools/aapt2" dump xmltree "$apk" --file AndroidManifest.xml > build/apk-manifest.txt
grep -F "package: name='io.github.wobuhuienglish.gugutuantuanpets' versionCode='1' versionName='0.1.0'" build/apk-badging.txt
grep -F "application-label:'赛博儿的'" build/apk-badging.txt
for perm in SYSTEM_ALERT_WINDOW FOREGROUND_SERVICE FOREGROUND_SERVICE_SPECIAL_USE POST_NOTIFICATIONS REQUEST_IGNORE_BATTERY_OPTIMIZATIONS; do
    grep -F "name='android.permission.$perm'" build/apk-badging.txt
done
grep -F 'android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE' build/apk-manifest.txt
grep -E 'foregroundServiceType.*0x40000000' build/apk-manifest.txt
python3 - "$apk" <<'PY'
from pathlib import Path
import hashlib, sys, zipfile
root = Path('app/src/main/assets/cats')
installed = Path('/Applications/赛博儿的.app/Contents/Resources/cats')
index = {line[66:]:line[:64] for line in Path('app/src/test/assets.sha256').read_text().splitlines()}
prefix = 'assets/cats/'
with zipfile.ZipFile(sys.argv[1]) as apk:
    files = [f[len(prefix):] for f in apk.namelist() if f.startswith(prefix) and not f.endswith('/')]
    assert len(files) == len(index) and set(files) == set(index)
    for path in [root, installed]:
        if not path.exists() and path == installed: continue
        assert set(files) == {str(f.relative_to(path)) for f in path.rglob('*') if f.is_file()}
        for name in files:
            data = apk.read(prefix + name)
            assert data == (path / name).read_bytes(), name
            assert hashlib.sha256(data).hexdigest() == index[name], name
        print(path, '已逐文件核对', len(files), '项')
    print(sum(f.endswith('.png') for f in files), 'PNG', sum(f.endswith('.json') for f in files), 'JSON')
PY
