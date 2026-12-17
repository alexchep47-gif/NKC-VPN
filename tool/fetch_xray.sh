#!/usr/bin/env bash
# Downloads the official Xray server binary, same version as libXray and 3x-ui 3.12.
#   tool/fetch_xray.sh <folder>
set -euo pipefail
folder="$1"
mkdir -p "$folder"
url='https://github.com/XTLS/Xray-core/releases/download/v26.11.9/Xray-linux-64.zip'
curl --fail --location --silent --show-error "$url" --output "$folder/xray.zip"
curl --fail --location --silent --show-error "$url.dgst" --output "$folder/xray.dgst"
expected="$(sed -n 's/^SHA2-256= *//p' "$folder/xray.dgst" | tr -d '[:space:]')"
echo "$expected  $folder/xray.zip" | sha256sum --check --status
unzip -qo "$folder/xray.zip" xray -d "$folder"
