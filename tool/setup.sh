#!/usr/bin/env bash
set -euo pipefail
flutter create --platforms=android --org net.hythzx --project-name printer --no-pub .
python3 tool/configure.py
# The Flutter template generates a counter-app test when absent.
# Remove only the generated test; retain repository tests.
if [[ -f test/widget_test.dart ]] && grep -q 'MyApp()' test/widget_test.dart; then
  rm test/widget_test.dart
fi
python3 tool/fonts.py
flutter pub get
