# Fase 1 (MVP) em ondas

Cada onda termina com o app abrindo e algo novo funcionando de ponta a ponta. Telas de referência: Figma "MFA macOS — Design" (Keyport), página 06, telas 01–10, cada uma com o painel "Spec — Interações & Animações".

| Onda | Entrega | Telas do Figma | Critério de pronto |
|---|---|---|---|
| **1. Fundação** ✅ | Pacote do app (OTPKit da Fase 0, Vault, DesignSystem, AppUI, Brand) + app via XcodeGen (`Keyport`, `app.keyport.mac`, ad-hoc); tokens do Figma em código; modelos SwiftData (grupo, conta); segredos no Keychain; ícone do app e da barra de menu a partir do Figma; janela com sidebar de grupos (criar, renomear, cor, ícone, excluir), lista de contas com código ao vivo, anel de tempo e próximo código; clique copia com toast e limpeza da área de transferência; conta nova colando `otpauth://` ou digitando o segredo | 01 (sem inspector), 04 (nome, cor, ícone) | Cadastrar uma conta real, ver o mesmo código do app que você usa hoje, clicar e colar no site |
| **2. Adicionar e importar** ✅ | Sheet "Adicionar conta" completa: selecionar área do QR na tela, arrastar/colar imagem, colar link, manual, avançado (algoritmo, dígitos, período, HOTP, Steam), validação e aviso de duplicada; importar exportação do Google (vários lotes) com revisão; ícones offline pelo emissor (subconjunto do Simple Icons + monograma) | 03, 06a (só Google) | Migrar todas as suas contas do Google Authenticator e ler o QR de um site novo direto da tela |
| **3. Inspector e credenciais** ✅ | Inspector da conta (código grande, próximo, copiar); credenciais opcionais (e-mail/usuário, senha no Keychain, URL, notas) com aviso; códigos de recuperação (colar, marcar usado, restam N); favoritos, busca ⌘F (nome, emissor, e-mail, URL), arrastar conta entre grupos, arquivar, editar e excluir conta | 01 (inspector), 07 | Guardar uma conta de teste de cliente com e-mail e senha e achar tudo pela busca |
| **4. Barra de menu e launcher** ✅ | Ícone na barra de menu + painel launcher (NSPanel) com ⌘⇧2 global (reaproveitar hotkey/LauncherPanel do Shellport); busca, ↑↓, ↩ código, ⌥↩ e-mail, ⇧↩ senha, ⌘1–9; recentes; toast; só grupos com "Mostrar na barra de menu"; opção de rodar sem ícone no Dock | 02 (sem sequência) | Copiar qualquer código em ~2 s sem abrir a janela |
| **5. Segurança e backup** ✅ | Proteção por grupo (nenhuma / 1x por sessão / Touch ID a cada cópia; linha "Locked"); senha e códigos de recuperação sempre com Touch ID; bloqueio do app (inatividade, tela do Mac, ⌃⌘L); `sharingType = .none` em janelas e painéis; esconder códigos até hover; Ajustes (Geral, Segurança, Atalhos, Backup); backup `.keyportbackup` cifrado (exportar, restaurar, automático numa pasta) | 04 (completo), 09, 10 | Usar só o Keyport por uma semana, com backup automático ligado e restaurado uma vez num usuário de teste |

Critério de saída da Fase 1: o Keyport substitui o autenticador atual no dia a dia — todas as contas migradas, códigos batendo, backup testado.

**Status (30/11/2026):** Onda 1 no código — pacotes Vault (SwiftData + Keychain), DesignSystem (tokens, anel, ícone de serviço, toast, marca) e AppUI; app `Keyport.app` gerado pelo XcodeGen e compilando com assinatura ad-hoc; 28 testes (OTPKit 14, Vault 10 com um no Keychain real, AppUI 4). `swift run Brand` gera o AppIcon e o banner a partir do código; `swift run Snapshots <pasta>` renderiza a lista em claro/escuro. Critério de pronto confirmado pelo usuário: conta real com o mesmo código do autenticador atual.

**Status Onda 2 (30/11/2026):** no código — QRScanner (tela inteira via ScreenCaptureKit sem as janelas do Keyport, imagem, área de transferência, arrastar), sheet Adicionar com 3 modos + avançado (TOTP/HOTP/Steam, algoritmo, dígitos, período, contador) + aviso de duplicada, sheet Importar (Google em vários lotes, revisão com grupo por conta, duplicadas desmarcadas, MD5 ignorado), cores de marca embutidas por emissor. 34 testes. Teste manual confirmado pelo usuário (QR na tela, imagem e importação em 2 lotes).

**Decisões da Onda 2:**
- **Ler QR da tela sem selecionar área:** captura todos os monitores e lê todos os QR visíveis; se houver vários, o usuário escolhe. Mais rápido que arrastar um retângulo; a seleção de área fica como opção futura (Figma 03 atualizado).
- **Gravação de Tela com assinatura ad-hoc:** a permissão fica presa à assinatura do binário; cada build nova pode pedir de novo durante o desenvolvimento.
- **Ícones de serviço:** por enquanto monograma na cor da marca (tabela embutida em `IssuerCatalog`, ~80 serviços). Os glifos do Simple Icons (CC0) exigem baixar o pacote — entra quando o usuário aprovar o download.

**Status Onda 3 (30/11/2026):** no código — painel de detalhes (⌥⌘I) com código grande, copiar código/e-mail/senha, edição que salva sozinha, grupo, credenciais opcionais (e-mail, senha no Keychain com Touch ID para ver/copiar e remascarar em 10 s, URL com abrir, notas) e aviso de senha + MFA; códigos de recuperação (colar, marcar usado, copiar próximo, exportar .txt, aviso com ≤ 2); Favoritos e Arquivadas na barra lateral; busca ⌘F (serviço, conta, e-mail, URL, notas, grupo); arrastar conta para um grupo. 38 testes. Teste manual confirmado pelo usuário.

**Decisões da Onda 3:**
- **Clique na linha copia e seleciona** (abre os detalhes no painel). O Figma previa duplo clique para detalhes; com o painel sempre visível, um clique só faz as duas coisas.
- **Senha e códigos de recuperação sempre pedem Touch ID para ler** (item do Keychain marcado com presença), mesmo em grupo sem proteção. Gravar não pede. A contagem “restam N de M” fica no banco para não pedir Touch ID só para mostrar o número.

**Status Onda 4 (30/11/2026):** no código — ícone de template na barra de menu (MenuBarExtra em janela) com o launcher + Abrir Keyport / Adicionar conta / Ajustes / Sair; ⌘⇧2 global (Carbon, sem permissão de Acessibilidade) abre o mesmo launcher num NSPanel que não ativa o app (o foco volta para onde o código vai ser colado); busca com ranking (serviço, palavra, conta/e-mail, grupo, subsequência; bônus para uso recente e favoritos), seções Recentes/Favoritos/Contas, ↑↓, ↩ código, ⌥↩ e-mail, ⇧↩ senha, ⌘1–9; toast flutuante quando a cópia acontece fora da janela; “Mostrar na barra de menu” por grupo; Ajustes → Geral (Dock, barra de menu, ⌘⇧2, limpar área de transferência, copiar o próximo). Painéis com `sharingType = .none`. 41 testes; CPU 0% parado. Teste manual confirmado pelo usuário.

**Decisões da Onda 4:**
- **Janela única** (`Window` em vez de `WindowGroup`): “Abrir Keyport” traz a mesma janela.
- **Ajustes → Geral entrou agora** (estava na Onda 5) porque a opção “sem ícone no Dock” e o atalho precisavam de lugar. Segurança, Atalhos e Backup continuam na Onda 5.
- **Toast fora da janela** vira um HUD flutuante na parte de baixo da tela, que também não aparece em gravação de tela.

**Status Onda 5 (30/11/2026):** no código — proteção por grupo (nenhuma / 1x por sessão / Touch ID a cada cópia, código revelado por 30 s; mudar a proteção pede Touch ID), linhas “••• •••” com Touch ID na lista, no inspector e no launcher; esconder códigos até passar o mouse; bloqueio do app (ao abrir, após N min sem uso pelo tempo ocioso do sistema, junto com a tela do Mac, ⌃⌘L) com tela de bloqueio e launcher bloqueado mantendo a busca; janelas e Ajustes com `sharingType = .none`; Ajustes com Segurança (mudanças pedem Touch ID), Atalhos (gravador do atalho do launcher) e Backup; `.keyportbackup` (PBKDF2-SHA256 600 mil + AES-256-GCM) para exportar tudo ou um grupo, restaurar pulando duplicadas e backup automático numa pasta (diário, semanal ou 1 min depois de alterar; mantém os N mais novos; senha própria no Keychain). 50 testes. Teste manual confirmado pelo usuário; falta a semana de uso (critério de saída da Fase 1).

**Decisões da Onda 5:**
- **A proteção por grupo é da interface, não do Keychain:** a semente continua num item sem presença; o app decide quando mostrar/copiar e pede Touch ID com `LAContext`. Mesma limitação do Shellport sem equipe paga.
- **Backup automático lê senhas e códigos de recuperação sem Touch ID** (`readSkippingPresence`), porque roda sozinho; a senha do backup fica no Keychain. Exportar manualmente pede Touch ID.
- **Bloquear ao abrir vem ligado** (só quando já há contas).

## O que muda em relação ao PLANO.md

- **Barra de menu + launcher e proteção por grupo sobem da v1 para o MVP** (ondas 4 e 5): são a superfície principal e o motivo dos grupos; sem eles o MVP não é o produto.
- **Ficam para a v1:** sequência e-mail → senha → código com ⌃⌘V e "Digitar código" (precisam da permissão de Acessibilidade), Spotlight/Atalhos/Siri (já validado na Fase 0, entra fácil como Onda 6), importadores além do Google e recadastro guiado (06b), Mostrar QR (08), QR na área de transferência, validade de contas de teste, Saúde do cofre, Continuity Camera.

## Decisões de ambiente (30/11/2026)

- **Antes da Onda 1:** criar o repositório git (e, se quiser, no GitHub como o Shellport). Licença a decidir (o Shellport é GPL-3.0).
- **Projeto Xcode via XcodeGen** (`project.yml` → `Keyport.xcodeproj`, gerado, não versionar). O alvo do app só tem o `@main`; telas, dados e lógica vivem no pacote Swift (`Sources/`). Mesma divisão do Shellport.
- **Assinatura ad-hoc**, como no Shellport. A Fase 0 provou que App Intents e Spotlight funcionam assim.
- **Touch ID:** mesma limitação do Shellport — o Keychain com ACL biométrica exige uma equipe paga. Até lá, segredos ficam no keychain de login e o app pede Touch ID com `LAContext` antes de ler; a troca fica atrás de um protocolo `SecretVault`.
- **Keychain:** serviço `app.keyport.secrets`; uma entrada por item (`otp:<id>`, `password:<id>`, `recovery:<id>`). O SwiftData guarda só o que não é segredo: nome, emissor, grupo, parâmetros do código, e-mail, URL, notas, ícone, ordem, favoritos, último uso.
- **HOTP:** o contador avança e é salvo a cada cópia.
- **Backup:** AES-GCM (CryptoKit) com chave derivada da senha por PBKDF2-HMAC-SHA256 (CommonCrypto, 600 mil iterações) em vez de scrypt — scrypt não existe nos frameworks da Apple e o núcleo continua sem dependências. Specs do Figma já atualizadas.
- **Fontes:** no app, SF Pro e SF Mono do sistema (no Figma estão Inter e Roboto Mono como substitutos).
- **macOS 15** como mínimo (igual ao Shellport; `IndexedEntity` também pede 15).
