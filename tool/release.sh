#!/usr/bin/env bash
set -euo pipefail
umask 077
for key in ANDROID_KEYSTORE_BASE64 ANDROID_KEYSTORE_PASSWORD ANDROID_KEY_ALIAS ANDROID_KEY_PASSWORD; do
  if [[ -z "${!key:-}" ]]; then echo "::error::Missing repository secret $key"; exit 1; fi
done
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
printf '%s' "$ANDROID_KEYSTORE_BASE64" | tr -d '[:space:]' | base64 --decode > "$tmp/release.jks"
# Build with the generated Flutter template, then replace its temporary
# signature using the Android SDK tools. Never publish the intermediate APK.
flutter build apk --release --build-number="$((GITHUB_RUN_NUMBER + 2))"
sdk="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-}}"
[[ -n "$sdk" ]]
signer="$(find "$sdk/build-tools" -name apksigner -type f | sort -V | tail -1)"
[[ -x "$signer" ]] || { echo "::error::apksigner missing"; exit 1; }
jar="$(dirname "$signer")/lib/apksigner.jar"
[[ -f "$jar" ]] || { echo "::error::apksigner.jar missing"; exit 1; }
expected="$(keytool -exportcert -keystore "$tmp/release.jks" -alias "$ANDROID_KEY_ALIAS" -storepass:env ANDROID_KEYSTORE_PASSWORD | sha256sum | cut -d ' ' -f 1)"
"$signer" sign --ks "$tmp/release.jks" --ks-key-alias "$ANDROID_KEY_ALIAS" \
  --ks-pass env:ANDROID_KEYSTORE_PASSWORD --key-pass env:ANDROID_KEY_PASSWORD \
  --out "$tmp/signed.apk" build/app/outputs/flutter-apk/app-release.apk
"$signer" verify "$tmp/signed.apk"
java -cp "$jar" tool/VerifyApk.java "$tmp/signed.apk" "$expected"
mv "$tmp/signed.apk" Printer-Android.apk
