<p align="center">
  <img src="docs/images/banner.png" alt="Keyport, códigos MFA nativos para macOS" width="100%">
</p>

<p align="center">
  <a href="https://github.com/LucasrsRodrigues/keyport/releases/latest"><b>Baixar o .dmg</b></a> ·
  macOS 15 ou mais novo · Apple silicon e Intel · GPL-3.0
</p>

O **Keyport** é um autenticador de dois fatores (TOTP/HOTP) para macOS escrito em Swift e SwiftUI. Os códigos ficam organizados em grupos (Empresa, Pessoal, Clientes…), aparecem na barra de menus, no ⌘ Espaço e num atalho global, e os segredos vivem só no Keychain do Mac. Funciona offline e não tem servidor.

<p align="center">
  <img src="docs/images/lista.png" alt="Lista de contas com códigos e anel de tempo" width="80%">
</p>

## O que ele faz

- **Grupos** com cor, ícone e proteção própria: sem proteção, Touch ID uma vez por sessão ou a cada cópia. Dá para esconder um grupo da barra de menus ou do Spotlight e borrar os códigos até passar o mouse (bom para compartilhar a tela com cliente).
- **De qualquer app:** ⌘⇧2 abre uma busca flutuante; ↩ copia o código, ⌥↩ o e-mail, ⇧↩ a senha. Também no **⌘ Espaço** (Spotlight), em Atalhos e na Siri.
- **Contas de teste de clientes:** e-mail e senha opcionais por conta, cliente/projeto e validade (com aviso 7 dias antes). A **sequência** ⌘↩ cola e-mail → senha → código com ⌃⌘V, e **Digitar código** (⌃↩) serve para sites que bloqueiam colar.
- **Adicionar sem celular:** lê o QR que está na tela, de uma imagem, da área de transferência ou pela câmera do iPhone (Continuity Camera).
- **Importar** do Google Authenticator (QR de exportação), Proton Authenticator, 2FAS, Aegis (inclusive cifrado), Ente Auth, Sekura, Bitwarden e 1Password (com usuário, senha e URL). Authy e Microsoft Authenticator, que não exportam, têm um **recadastro guiado** com o progresso salvo.
- **Códigos de recuperação** guardados por conta, com “restam N de M”, e **Mostrar QR** para passar uma conta para o celular (fecha sozinho em 45 s e não aparece em gravações).
- **Saúde do cofre:** contas vencidas, duplicadas, com poucos ou nenhum código de recuperação e backup atrasado, cada alerta com a sua ação.
- **Backup cifrado** automático (diário, semanal ou ao alterar) para qualquer pasta, inclusive o iCloud Drive, e exportação de um grupo só.

<p align="center">
  <img src="docs/images/launcher.png" alt="Busca flutuante com ⌘⇧2" width="60%">
</p>

## Instalação

1. Baixe o `Keyport-<versão>.dmg` na página de [Releases](https://github.com/LucasrsRodrigues/keyport/releases/latest).
2. Abra o `.dmg` e arraste o **Keyport** para **Aplicativos**.
3. Na primeira vez, o macOS bloqueia a abertura (veja abaixo).

### Por que o macOS avisa na primeira vez

O Keyport ainda não é assinado com um certificado Developer ID nem notarizado pela Apple (isso exige a conta paga do Apple Developer Program). O app é assinado com um certificado próprio, que a Apple não reconhece, então o Gatekeeper mostra que não consegue verificá-lo. Para liberar:

1. Abra o Keyport uma vez e feche o aviso.
2. Vá em **Ajustes do Sistema → Privacidade e Segurança**, role até o aviso sobre o Keyport e clique em **Abrir Mesmo Assim**.

Ou, pelo Terminal:

```bash
xattr -dr com.apple.quarantine /Applications/Keyport.app
```

Confira o arquivo baixado com o `.sha256` publicado junto:

```bash
shasum -a 256 -c Keyport-1.0.4.dmg.sha256
```

A partir da 1.0.4 todas as versões saem com o mesmo certificado, então o Keychain, a Gravação de Tela (ler QR da tela) e a Acessibilidade (colar na sequência e digitar o código) não pedem a senha nem a permissão de novo a cada atualização. Quem vem da 1.0.3 ou de uma versão anterior vê esse pedido uma última vez por item do Keychain: escolha **Sempre Permitir**.

## Segurança

- **Segredos só no Keychain do macOS.** A semente do MFA, a senha e os códigos de recuperação nunca vão para o banco do app; o banco guarda nomes, grupos e referências.
- **Touch ID** para desbloquear o app, para grupos protegidos e sempre para ver senha, códigos de recuperação e o QR de transferência. Bloqueio ao abrir, por inatividade e junto com a tela do Mac.
- **Área de transferência** marcada como sensível (gerenciadores de clipboard ignoram) e limpa depois de 15, 30 ou 60 s, só se o conteúdo ainda for o que o Keyport copiou.
- **Janelas fora de gravações** e de compartilhamento de tela (opção em Ajustes → Segurança).
- **Spotlight indexa só serviço e grupo**, nunca códigos, e-mails ou senhas.
- **Backup** com AES-256-GCM e chave derivada da senha com PBKDF2-SHA256 (600 mil iterações).
- **Nada sai do Mac.** Sem conta, sem servidor, sem telemetria; os ícones das marcas vêm embutidos.

Guardar senha e MFA no mesmo lugar deixa de ser “segundo fator”. Os campos de e-mail e senha existem para contas de teste de clientes; evite usá-los em contas pessoais críticas.

## Atalhos

| Onde | Ação | Atalho |
|---|---|---|
| De qualquer app | Busca flutuante | ⌘⇧2 (configurável) |
| Busca | Copiar código · e-mail · senha | ↩ · ⌥↩ · ⇧↩ |
| Busca | Sequência e-mail → senha → código · Digitar código | ⌘↩ · ⌃↩ |
| Durante a sequência | Colar e avançar · Encerrar | ⌃⌘V · esc |
| Janela | Adicionar · Importar · Buscar | ⌘N · ⇧⌘I · ⌘F |
| Janela | Detalhes · Saúde do cofre | ⌥⌘I · ⇧⌘H |
| App | Bloquear agora · Ajustes | ⌃⌘L · ⌘, |

## Compilar a partir do código

Requisitos: macOS 15 ou mais novo, Xcode 16 ou mais novo e [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
git clone https://github.com/LucasrsRodrigues/keyport.git
```

```bash
cd keyport && xcodegen generate && open Keyport.xcodeproj
```

Se o `xcode-select` apontar para as Command Line Tools, exporte `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` antes dos comandos.

### Testes

```bash
swift test
```

Os testes do OTPKit usam os vetores das RFCs 4226 e 6238; os do scrypt, os da RFC 7914. O teste da sequência usa a área de transferência de verdade e a limpa no fim.

### Gerar o .dmg

```bash
scripts/release.sh
```

Compila em modo Release para Apple silicon e Intel e cria `dist/Keyport-<versão>.dmg` e o `.sha256`. A versão vem de `CFBundleShortVersionString` em `project.yml`.

### Ferramentas de desenvolvimento

```bash
swift run Snapshots ~/Desktop/shots
```

Renderiza a lista e a busca em PNG (claro e escuro) para comparar com o design no Figma.

```bash
swift run Brand
```

Regera o ícone do app, as imagens do README e o fundo do `.dmg` a partir das views da marca em `Sources/DesignSystem/Brand.swift`.

## Estrutura

| Caminho | O que é |
|---|---|
| `App/` | Alvo do app (`@main`, App Intents do Spotlight, ícone e Info.plist). Projeto gerado pelo XcodeGen a partir de `project.yml`. |
| `Sources/OTPKit` | TOTP, HOTP e Steam Guard, Base32, `otpauth://` e a exportação do Google (protobuf) — sem dependências |
| `Sources/Vault` | SwiftData (grupos e contas), cofre no Keychain, backup cifrado e Saúde do cofre |
| `Sources/Importers` | Arquivos de outros apps: Proton, 2FAS, Aegis (com scrypt próprio), Ente, Sekura, Bitwarden e 1Password |
| `Sources/AppUI` | Telas SwiftUI, barra de menus, busca flutuante, sequência, leitura de QR e atalhos globais |
| `Sources/DesignSystem` | Cores, componentes, a marca e os glifos das marcas de serviço |
| `Sources/Snapshots`, `Sources/Brand` | Ferramentas de desenvolvimento (capturas, ícone, banner e fundo do .dmg) |
| `Phase0/` | Testes de viabilidade (RFCs, QR da tela, App Intents no Spotlight) |

Planos e decisões de cada fase: [PLANO.md](PLANO.md), [ONDAS.md](ONDAS.md) (MVP) e [V1.md](V1.md).

## Roadmap

- [x] MVP: grupos, barra de menus, atalho global, Touch ID, backup cifrado, importação do Google
- [x] v1: Spotlight, sequência e digitar código, contas de teste, outros importadores, Saúde do cofre
- [ ] Chave do cofre no Secure Enclave
- [ ] Integração com o [Shellport](https://github.com/LucasrsRodrigues/Shellport) (código MFA no login SSH)
- [ ] Preencher o código no Safari
- [ ] Sync entre Macs pelo iCloud e assinatura Developer ID (dependem da conta do Apple Developer Program)

## Licença

[GPL-3.0](LICENSE). Os ícones das marcas vêm do [Simple Icons](https://simpleicons.org) (CC0-1.0); as marcas pertencem aos seus donos e aparecem só para identificar cada serviço.
