#!/usr/bin/env bash
# Compila o Keyport e assina com o certificado local (ver scripts/sign.sh).
# Uso: ./build.sh [Debug|Release]   → build.noindex/local/Build/Products/<config>/Keyport.app
set -euo pipefail
cd "$(dirname "$0")"
[ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
CONFIG="${1:-Debug}"
xcodegen generate --quiet
xcodebuild -project Keyport.xcodeproj -scheme Keyport -configuration "$CONFIG" -derivedDataPath build.noindex/local build -quiet
APP="build.noindex/local/Build/Products/$CONFIG/Keyport.app"
scripts/sign.sh "$APP"
echo "$APP"
