#!/usr/bin/env bash
# Downloads the official libXray for Android and checks its pinned fingerprint.
set -euo pipefail
cd "$(dirname "$0")/.."
archive="$(mktemp)"
trap 'rm -f "$archive"' EXIT
curl --fail --location --silent --show-error \
  'https://github.com/XTLS/libXray/releases/download/v26.11.9/libxray-android.zip' --output "$archive"
echo "1b1aa12124a7112af983a6cea74c77f27aadc6b650acf3c5a57019619ba9fa48  $archive" | sha256sum --check --status
python3 - "$archive" <<'PY'
from io import BytesIO
from pathlib import Path
from sys import argv
from zipfile import ZipFile

with ZipFile(argv[1]) as package:
    matches = [name for name in package.namelist() if name.split('/')[-1] == 'libXray.aar']
    if len(matches) != 1:
        raise SystemExit('Expected exactly one libXray.aar in the official archive')
    content = package.read(matches[0])
with ZipFile(BytesIO(content)) as aar:
    present = {name.split('/')[1] for name in aar.namelist() if name.startswith('jni/') and name.endswith('.so')}
missing = {'armeabi-v7a', 'arm64-v8a', 'x86', 'x86_64'} - present
if missing:
    raise SystemExit(f'libXray.aar missing ABI(s): {sorted(missing)}')
target = Path('android/app/libs/libXray.aar')
target.parent.mkdir(parents=True, exist_ok=True)
target.write_bytes(content)
PY
