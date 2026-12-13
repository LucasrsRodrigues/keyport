#!/usr/bin/env bash
# Assina o Keyport.app com o certificado local "Meetport Local Development" (chaveiro próprio,
# o mesmo do Meetport e do Clipport). Uso: scripts/sign.sh caminho/Keyport.app
#
# Por que não ad-hoc: o Keychain clássico do macOS liga cada item (semente, senha, códigos de
# recuperação) à assinatura exata do app. Com ad-hoc ela muda a cada build e, depois de cada
# atualização, o macOS pedia a senha do Mac uma vez por item. Com um certificado fixo o requisito
# do app fica “identificador + certificado” e vale para todas as versões.
set -euo pipefail
APP="$1"
IDENTITY="Meetport Local Development"
KC="$HOME/Library/Keychains/meetport-dev.keychain-db"
PASS_FILE="$HOME/Library/Application Support/Meetport-Lab/.dev-keychain-password"
ENTITLEMENTS="$(dirname "$0")/../App/Keyport.entitlements"

if [ ! -f "$KC" ] || [ ! -f "$PASS_FILE" ]; then
  echo "Certificado local não encontrado ($KC)." >&2
  echo "Sem ele o app sai ad-hoc e o Keychain volta a pedir a senha a cada atualização." >&2
  [ "${KEYPORT_ADHOC:-}" = 1 ] && { echo "KEYPORT_ADHOC=1: mantendo a assinatura ad-hoc." >&2; exit 0; }
  exit 1
fi
security unlock-keychain -p "$(cat "$PASS_FILE")" "$KC"
codesign --force --deep --options runtime --entitlements "$ENTITLEMENTS" --keychain "$KC" --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict "$APP"
codesign -dr - "$APP" 2>&1 | grep designated
