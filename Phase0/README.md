# Keyport — Fase 0

Provas descartáveis antes da interface. O que vale para o app de verdade fica em `../Sources/OTPKit`.

## Como rodar

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer   # xcode-select aponta para as CLT
cd ~/Developer/playground/keyport && swift test                      # OTPKit
cd Phase0 && swift build && .build/debug/otp                         # CLI de prova
cd IntentLab && xcodegen generate && xcodebuild -project IntentLab.xcodeproj -scheme IntentLab -derivedDataPath build.noindex build
open "build.noindex/Build/Products/Debug/Keyport IntentLab.app"
```

## Resultados (30 nov 2026)

| Prova | Resultado |
|---|---|
| TOTP/HOTP com CryptoKit (SHA1/256/512) | ✅ 28 vetores das RFCs 4226 e 6238 batem (14 testes, swift-testing) |
| Base32 tolerante (minúsculas, espaços, hífens, padding) | ✅ ida e volta para 0–39 bytes |
| `otpauth://` (TOTP, HOTP, Steam via `encoder=steam`, emissor no rótulo ou no parâmetro) | ✅ leitura, erros tipados e ida e volta |
| `otpauth-migration://` do Google (protobuf próprio, sem SwiftProtobuf) | ✅ ida e volta, lotes, “Emissor:conta” no nome, MD5 ignorado com aviso, campos desconhecidos ignorados |
| QR de imagem (Vision `VNDetectBarcodesRequest`) | ✅ lê QR simples e de exportação; ~25 ms por imagem (a 1ª chamada leva ~700 ms para carregar o Vision) |
| Gerar QR (CoreImage) | ✅ usado em “Mostrar QR” |
| QR da tela (ScreenCaptureKit) | ⏳ código pronto (`otp screen`); precisa da permissão de Gravação de Tela — rodar à mão |
| App Intents com assinatura ad-hoc | ✅ compila, metadados extraídos (`CopyCodeIntent`, `AccountEntity`, 1 App Shortcut), assinatura `adhoc` |
| Ação aparece no Spotlight (⌘ Espaço) | ✅ confirmado pelo usuário em 30 nov 2026: a ação aparece e copia o código certo, com assinatura ad-hoc |

## Testes manuais pendentes

1. **QR da tela:** abra um QR qualquer (ex.: `otp make-qr "otpauth://totp/Teste:eu?secret=JBSWY3DPEHPK3PXP" /tmp/qr.png && open /tmp/qr.png`) e rode `otp screen`. Na 1ª vez o macOS pede Gravação de Tela para o terminal; permita e rode de novo.
2. ~~**Spotlight:**~~ ✅ feito. com o *Keyport IntentLab* aberto pelo menos uma vez, ⌘ Espaço → digite “Copiar código” (ou “GitHub”). Deve aparecer a ação; escolha uma conta, cole e compare com o código mostrado na janela. O log fica em `~/Library/Logs/Keyport-IntentLab.log`.
3. **Sem abrir o app:** feche o IntentLab e repita o passo 2 — o código deve ser copiado sem a janela abrir (`openAppWhenRun = false`).

## Achados

- **Steam Guard** segue o algoritmo público (HMAC-SHA1, 5 caracteres de `23456789BCDFGHJKMNPQRTVWXY`), mas ainda não foi comparado com um código real do app da Steam.
- O tipo `otpauth://steam/` não é padrão; 2FAS/Aegis exportam `otpauth://totp/...&encoder=steam`. Os dois são aceitos.
- O Google pode dividir a exportação em vários QR (`batch_size`/`batch_index`): a tela de importação precisa juntar lotes pelo `batch_id`.
- `Data.base64EncodedString()` usa `+` e `/`; no URI de migração eles precisam ir percent-encoded, e na leitura `+` às vezes chega como espaço — tratado.
