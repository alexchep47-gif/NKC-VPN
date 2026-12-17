#!/usr/bin/env bash
# The wrapper is not committed: generate it with the Gradle installed by CI.
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -f android/gradlew && -f android/gradle/wrapper/gradle-wrapper.jar ]] && exit 0
temporary="$(mktemp -d)"
trap 'rm -rf "$temporary"' EXIT
printf "rootProject.name = 'nkc-wrapper'\n" > "$temporary/settings.gradle"
gradle -p "$temporary" wrapper --gradle-version 9.5.0 --distribution-type all
cp "$temporary/gradlew" android/gradlew
cp "$temporary/gradle/wrapper/gradle-wrapper.jar" android/gradle/wrapper/gradle-wrapper.jar
chmod +x android/gradlew
