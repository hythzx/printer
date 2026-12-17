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
# Hash the exported DER certificate directly: independent of keytool locale or formatting.
keytool -exportcert -keystore "$tmp/release.jks" -alias "$ANDROID_KEY_ALIAS" \
  -storepass:env ANDROID_KEYSTORE_PASSWORD -file "$tmp/signer.der"
expected="$(sha256sum "$tmp/signer.der" | cut -d ' ' -f 1)"
actual="$(awk -F ': ' '/^Signer #1 certificate SHA-256 digest:/{print $2;exit}' "$tmp/verified.txt" | tr -d '[:space:]:' | tr '[:upper:]' '[:lower:]')"
signer_count="$(grep -Ec '^Signer #[0-9]+ certificate SHA-256 digest:' "$tmp/verified.txt" || true)"
echo "Expected certificate SHA-256: $expected"
echo "APK certificate SHA-256: ${actual:-unavailable}; signer count: $signer_count"
[[ "$signer_count" == 1 ]] || { rm -f Printer-Android.apk; echo "::error::Expected exactly one APK signer"; exit 1; }
[[ -n "$expected" && "$expected" == "$actual" ]] || { rm -f Printer-Android.apk; echo "::error::APK signer fingerprint mismatch"; exit 1; }
echo "Release certificate SHA-256: $actual"
rm -f Printer-Android.apk.idsig
