#!/usr/bin/env bash
# Runs TunnelTest on the connected Android device against a real Xray on this machine.
#   tool/android_tunnel_test.sh <xray binary>
set -euo pipefail
cd "$(dirname "$0")/.."
xray="$1"
work="$(mktemp -d)"
python -m server.integration_real_xray "$xray" --serve "$work/profile.json" &
server=$!
# Logcat is captured from the start: if adb or the device stops answering,
# what was written before is still available.
adb logcat -c || true
adb logcat -v time 'NkcVpnService:*' 'GoLog:*' 'AndroidRuntime:E' 'TestRunner:*' '*:S' > "$work/logcat.txt" 2>&1 &
logcat=$!
finish() {
  status=$?
  if [[ $status -ne 0 ]]; then
    echo "----- Android log (app, Xray, test runner) -----"
    grep -E 'NkcVpnService|TestRunner' "$work/logcat.txt" | grep -v 'TestRunner.*diagnosis' | tail -n 120 || true
    echo "(full log: artifact android-tunnel-report, logcat.txt)"
  else
    echo "----- Steps seen on the phone -----"
    grep -iE 'NkcVpnService|TestRunner.*(attempt|another app|diagnosis)|dns' "$work/logcat.txt" || true
  fi
  kill "$logcat" 2>/dev/null || true
  # The whole log goes with the test report artifact.
  mkdir -p build/app/reports/androidTests
  cp "$work/logcat.txt" build/app/reports/androidTests/logcat.txt 2>/dev/null || true
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
  rm -rf "$work"
  exit "$status"
}
trap finish EXIT

for _ in $(seq 1 60); do
  [[ -s "$work/profile.json" ]] && break
  kill -0 "$server" || { echo "The test server did not start"; exit 1; }
  sleep 1
done
profile="$(base64 -w0 "$work/profile.json" | tr '+/' '-_')"
# A hung test must still end, so that the log above is printed.
(cd android && timeout --signal=INT --kill-after=30s 15m ./gradlew :app:connectedDebugAndroidTest --console=plain \
  -Ptarget-platform=android-x64 \
  "-Pandroid.testInstrumentationRunnerArguments.profile=$profile")

bytes="$("$xray" api statsquery --server 127.0.0.1:62789 --pattern 'user>>>' \
  | python -c 'import json, sys; print(sum(int(item.get("value", 0)) for item in json.load(sys.stdin).get("stat", [])))')"
echo "Traffic counted by the server for this phone: $bytes bytes"
test "$bytes" -gt 10000
