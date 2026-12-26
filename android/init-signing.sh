#!/bin/bash
set -euo pipefail
umask 077
dir="$HOME/.config/catpets-android"
mkdir -p "$dir"
chmod 700 "$dir"
cd "$dir"
if [[ -e release.jks || -e release.pass ]]; then
    [[ -s release.jks && -s release.pass ]] || { echo '签名文件不完整，请先从备份恢复，拒绝生成替代密钥。' >&2; exit 1; }
else
    set -o noclobber
    openssl rand -hex 32 > release.pass
    keytool -genkeypair -storetype JKS -keystore release.jks -storepass:file release.pass \
        -keypass:file release.pass -alias catpets -keyalg RSA -keysize 3072 -validity 12000 \
        -dname 'CN=CatPets Android, OU=CatPets, O=Gugu Tuantuan'
fi
chmod 600 release.jks release.pass
keytool -list -keystore release.jks -storepass:file release.pass -alias catpets
