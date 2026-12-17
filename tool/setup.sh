#!/usr/bin/env bash
set -euo pipefail
flutter create --platforms=android --org net.hythzx --project-name printer --no-pub .
python3 tool/configure.py
flutter pub get
