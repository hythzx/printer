#!/usr/bin/env bash
set -euo pipefail
umask 077
for key in ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD; do
  if [[ -z "${!key:-}" ]]; then echo "::error::Missing repository secret $key"; exit 1; fi
done
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | base64 --decode > "$tmp/release.jks"
# Build with the generated Flutter template, then replace its temporary
# signature using the Android SDK tools. Never publish the intermediate APK.
flutter build apk --release --build-number="$((GITHUB_RUN_NUMBER + 2))"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
[[ -n "$sdk" ]]
tools="$(find "$sdk/build-tools" -mindepth 1 -maxdepth 1 -type d | sort -V | tail -1)"
"$tools/zipalign" -f -P 16 4 build/app/outputs/flutter-apk/app-release.apk "$tmp/aligned.apk"
"$tools/apksigner" sign --ks "$tmp/release.jks" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --out Printer-Android.apk "$tmp/aligned.apk"
"$tools/apksigner" verify --verbose --print-certs Printer-Android.apk > "$tmp/verified.txt"
# Compare the APK signer with the actual key entry (not the temporary debug signer).
expected="$(keytool -list -v -keystore "$tmp/release.jks" -alias "$ANDROID_KEY_ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD -J-Duser.language=en -J-Duser.country=US | awk '/SHA256:/{print $2;exit}' | tr -d ':' | tr '[:upper:]' '[:lower:]')"
actual="$(awk -F ': ' '/Signer #1 certificate SHA-256 digest:/{print $2;exit}' "$tmp/verified.txt" | tr '[:upper:]' '[:lower:]')"
[[ -n "$expected" && "$expected" == "$actual" ]] || { rm -f Printer-Android.apk; echo "::error::APK signer fingerprint mismatch"; exit 1; }
echo "Release certificate SHA-256: $actual"
rm -f Printer-Android.apk.idsig
