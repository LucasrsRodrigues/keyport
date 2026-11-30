# Keyport — plano

Autenticador nativo para macOS. Mesmo stack do Shellport: Swift 6, SwiftUI + AppKit, SwiftData (metadados), Keychain (segredos), Touch ID. macOS 15+. Design no Figma antes do código.

## Decisões fechadas (2026-11-30)

- **Grupos = pasta única.** Cada conta pertence a exatamente 1 grupo (Empresa, Pessoal, Clientes…). Grupo tem nome, cor, ícone, ordem e **política de proteção**.
- **Superfície principal = barra de menu + atalho global.** Busca rápida → Enter copia. Janela só para organizar, importar e configurar.
- **Importações (todas desejadas):** Google Authenticator, Proton Authenticator, Authy, 1Password/Bitwarden, Microsoft/outros (2FAS, Aegis, Ente).
- **Nome:** **Keyport** (2026-11-30), família Shellport. Bundle id `app.keyport.mac`, Keychain `app.keyport.secrets`, backup `.keyportbackup`. Ícone: escotilha do Shellport em violeta com fechadura âmbar e anel de tempo (Figma, página 03).
- **Credenciais opcionais por conta** (pedido 2026-11-30, pensado para contas de teste de clientes): e-mail/usuário e senha, nenhum obrigatório.

## Credenciais opcionais (e-mail/usuário + senha)

- Campos opcionais na conta: **E-mail ou usuário**, **Senha**; sugeridos também **URL de login** e **Notas** (ex.: "ambiente de homologação do cliente X").
- Senha fica no **Keychain**, como o segredo TOTP; e-mail/usuário e URL podem ficar no SwiftData (aparecem na busca).
- A senha segue a **proteção do grupo** e fica sempre mascarada; revelar ou copiar a senha pede Touch ID (mesmo em grupos sem proteção, a definir no Figma).
- **Copiar em sequência:** um atalho copia e-mail → senha → código, avançando a cada colagem (ideal para logar rápido em conta de teste).
- Na barra de menu: Enter copia o código; atalhos secundários copiam e-mail e senha (teclas a definir no Figma, evitando conflitos).
- Aviso discreto ao guardar senha + MFA juntos (deixa de ser "segundo fator" de verdade); faz sentido para contas de teste, não para contas pessoais críticas.
- Importadores do 1Password/Bitwarden passam a trazer usuário, senha e URL junto com o TOTP.
- Backup cifrado inclui as credenciais; exportação por grupo permite entregar o grupo de um cliente.
- Busca considera e-mail/usuário e URL, além de nome e emissor.

## Grupos — comportamento

| Propriedade | Opções |
|---|---|
| Proteção | Nenhuma · Desbloqueia 1x por sessão · Touch ID a cada cópia |
| Visível na barra de menu | sim / não (ex.: esconder Clientes) |
| Exportação | backup cifrado de um grupo só |

Grupos fixos na sidebar: `Todos`, `Favoritos`. Arrastar conta entre grupos.

## Spotlight (⌘ Espaço), Atalhos e Siri

- **App Intents** (Spotlight executa ações desde o macOS 26): "Copiar código", "Copiar e-mail", "Copiar senha", com a conta como parâmetro (AppEntity). Enter no Spotlight copia sem abrir janela. As mesmas ações aparecem no app Atalhos e na Siri.
- **Core Spotlight:** indexa a conta como resultado; Enter abre o app já nela.
- **Privacidade:** indexar só nome + emissor. Nunca e-mail, senha, segredo ou códigos de recuperação. Grupos escondidos não são indexados (e são removidos do índice ao serem escondidos). Grupos com Touch ID continuam pedindo Touch ID na ação.
- **Validado na Fase 0 (30 nov 2026):** as ações aparecem e funcionam no Spotlight com o app assinado ad-hoc.
- O launcher próprio (atalho global) continua: é mais rápido e mostra o anel de tempo.

## Extras escolhidos (2026-11-30)

| Extra | Onda | Notas |
|---|---|---|
| Próximo código | MVP | Nos últimos 5 s mostra o próximo; copiar nesse intervalo oferece o próximo. |
| Ícones automáticos | MVP | Pacote offline pelo emissor (ex.: Simple Icons, CC0); nada é buscado na internet. Fallback: monograma na cor do grupo. |
| Códigos de recuperação | MVP | Lista por conta no Keychain; marcar como usado; contador "restam N"; segue a proteção do grupo. |
| Detectar QR na área de transferência | v1 | Imagem com QR ou texto `otpauth://` copiado → o app oferece adicionar (só lê a área de transferência quando o app/launcher está ativo, sem monitorar em segundo plano). |
| Mostrar QR para transferir | v1 | Exibe o QR `otpauth://` da conta (Touch ID sempre); janela com `sharingType = .none`; fecha sozinho após N s. |
| Digitar o código (auto-type) | v1 | Digita no campo em foco via CGEvent; pede permissão de Acessibilidade; opcional por conta ou atalho. |
| Validade da conta de teste | v1 | Data de expiração e projeto/cliente por conta; aviso e sugestão de arquivar; grupo "Arquivadas". |
| Saúde do cofre | v1 | Contas duplicadas, sem códigos de recuperação, backup antigo; lembrete de exportar backup cifrado. |

## Escopo

**MVP**
- TOTP (RFC 6238) e HOTP (RFC 4226); SHA1/256/512; 6/8 dígitos; período 30/60 s; anel de tempo.
- Adicionar conta: QR da tela (seleção de área — ScreenCaptureKit + Vision), arrastar imagem, colar `otpauth://`, manual.
- Importar Google Authenticator (`otpauth-migration://`, protobuf).
- Copiar com limpeza da área de transferência após N s e tipo `org.nspasteboard.ConcealedType`.
- Segredo só no Keychain; SwiftData guarda nome, emissor, grupo, ícone, ordem.
- Bloqueio do app + Touch ID. Backup/exportação cifrada (senha).
- Barra de menu + atalho global e proteção por grupo (movidos da v1 em 30/11/2026 — ver ONDAS.md).

**v1**
- Spotlight/Atalhos/Siri (validado na Fase 0); sequência ⌃⌘V e Digitar código (Acessibilidade).
- Importadores: Proton Authenticator (JSON), 2FAS, Aegis, Ente, Bitwarden, 1Password.
- Authy e Microsoft não exportam → fluxo guiado de "recadastrar em lote" (checklist por conta).
- Continuity Camera para ler QR com o iPhone. Steam Guard.
- Backup automático cifrado numa pasta escolhida (ex.: iCloud Drive).

**v2**
- Cofre cifrado com chave no Secure Enclave.
- Integração com o Shellport (SSH keyboard-interactive pede o código ao MFA).
- Preencher código automático no Safari (extensão de credenciais — avaliar viabilidade).
- Sincronização pelo iCloud — bloqueada sem o Apple Developer Program pago (mesma situação do Shellport).

## Design

Figma: https://www.figma.com/design/PpFBNYpTUkFIHGOBBHlxvN (telas 01–05 + specs em 06; resumo técnico em 08). Atalho da sequência: ⌃⌘V cola e avança.

## Ordem de trabalho

1. **Fase 0** (em andamento 2026-11-30, ver `Phase0/README.md`): OTPKit pronto e testado; Spotlight com ad-hoc confirmado; falta só o teste manual do QR da tela.
   Escopo original: pacote `OTPKit` + testes com vetores das RFCs 4226/6238; parser `otpauth://` e `otpauth-migration://`; protótipo de QR da tela; protótipo de App Intent no Spotlight com assinatura ad-hoc.
2. **Figma:** arquivo novo com as páginas padrão (00 — Cover … 09 — Approval); telas: janela com grupos, barra de menu/launcher, adicionar conta, ajustes de grupo, importação; spec de interações em cada tela.
3. **Implementação em ondas:** ver `ONDAS.md` (5 ondas do MVP, concluídas em 30/11/2026).
4. **v1:** ver `V1.md` (ondas 6–10).
