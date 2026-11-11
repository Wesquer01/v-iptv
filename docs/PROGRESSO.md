# Registro de progresso

## Feito
- 10/11/2026 — Fase 1: planejamento técnico entregue e aprovado (`docs/PLANEJAMENTO.md`).
- 10/11/2026 — Projeto movido de `Downloads\iptv` para `C:\dev\iptv`.
- 10/11/2026 — Fase 1.5 (ambiente Windows):
  - Git: já estava instalado.
  - VS Code: instalado (winget, apenas usuário atual).
  - Visual Studio 2022 Build Tools 17.14 + carga "C++ para desktop" + Windows SDK 10.0.26100.
  - Modo de Desenvolvedor do Windows: ativado pelo usuário.
  - Flutter 3.47.9 stable (Dart 3.13.7) em `C:\dev\flutter`, baixado do servidor oficial
    (`storage.googleapis.com`) com SHA-256 conferido contra o manifesto oficial.
    Observação: o clone pelo GitHub estava a ~0,1 MB/s; o zip oficial veio a ~0,65 MB/s.
  - `C:\dev\flutter\bin` adicionado ao PATH **do usuário** (não do sistema).
  - Telemetria do Flutter desativada (`flutter --disable-analytics`).
  - `flutter doctor`: Flutter ✅, Windows ✅, Visual Studio ✅, rede ✅.
    Android SDK ❌ e Chrome ❌ — não necessários agora (Android só na Fase 5; Edge serve para testes web).

- 10/11/2026 — Fase 1.5 (player): protótipo `spikes/player_spike` com libmpv testado no Windows.
  Resultados em `docs/testes/2026-11-10-player-libmpv-windows.md`. Decisão 0001 registrada
  (o app resolve HLS master). libmpv viável; troca de canal ainda não medida com canais reais.

- 10/11/2026 — Fase 1.5 (núcleo): leitor M3U em Dart puro (`spikes/core_spike`), 9 testes passando.
  100k itens em ~2,4–3,3 s com ~15–22 MB no Windows; compilado para JS (114 KB) dá resultado idêntico,
  ~3x mais lento. Achado: limite de 2^53 em JS → nova regra no planejamento.
  Resultados em `docs/testes/2026-11-10-nucleo-m3u-e-javascript.md`.

- 10/11/2026 — Fase 1.5 (assinatura real): teste Xtream executado pelo usuário. Canais reais abriram em
  2–5,5 s; troca de canal média 1,25 s; HLS abriu mais rápido que TS. Link M3U do provedor deu erro 522.
  Filmes completos = 118 s/35 MB → decisão 0002 (carga sob demanda). Um canal 50 fps sem áudio detectado
  (a investigar). Resultados em `docs/testes/2026-11-10-assinatura-real.md`.
  Observação: a assinatura de teste vence em 13/11/2026.

- 10/11/2026 — **Fase 2.1 iniciada**: monorepo (Dart pub workspace) em `C:\dev\iptv`, `.gitignore` que bloqueia
  dados privados (conferido arquivo a arquivo e por conteúdo), Git iniciado (branch `main`, **sem commits ainda**).
  Pacote `packages/iptv_core` (Dart puro) com:
  - leitor M3U (vindo do protótipo);
  - leitor de HLS master + escolha de variante (decisão 0001);
  - 22 testes passando no Windows **e** em JavaScript (Node.js).
  `tools/check_core.ps1` verifica: núcleo sem dart:io/Flutter, análise, testes VM e testes JS.

- 10/11/2026 — Fase 2.2: **cliente Xtream no núcleo** (`packages/iptv_core/lib/src/xtream/`):
  login com validação de conta; categorias; canais ao vivo; filmes e séries **por categoria** (decisão 0002);
  detalhes de filme/série (episódios em formato mapa ou lista); EPG curto (Base64 ou texto puro);
  URLs de reprodução (ao vivo TS/HLS, filme, episódio).
  Leitura tolerante de JSON (números como texto, vazios, listas como mapa). IDs tratados como texto (limite 2^53).
  Erros com mensagem em português por tipo (rede, 52x do provedor, senha, conta vencida, 404, HTML no lugar de JSON),
  testados para **nunca** conter usuário, senha ou servidor.
  Rede por "porta" (`HttpPort`): o núcleo continua sem `dart:io`. Total: **59 testes** passando na VM e em JS.
  Ainda NÃO testado contra o servidor real (precisa do adaptador HTTP do app).

- 10/11/2026 — Fase 2.3: **app Windows criado** (`apps/flutter_app`, Flutter + Riverpod), no mesmo workspace.
  - Núcleo: `SecretStore` (porta do cofre) e `SourcesRepository` (assinaturas salvas; senha em registro
    separado; atualiza em vez de duplicar). 69 testes no núcleo.
  - App: adaptador de rede (`http`) que classifica falhas sem guardar textos com endereço; adaptador do cofre
    (`flutter_secure_storage` → DPAPI no Windows, conferido no código do pacote: `CryptProtectData`,
    escopo do usuário do Windows, arquivo `flutter_secure_storage.dat`).
  - Telas: "Adicionar assinatura" (Xtream; só salva após login OK; senha escondida com botão de mostrar)
    e tela inicial (status, vencimento, conexões, total de canais, categorias com contagem; aviso de vencimento
    em até 7 dias; atualizar; adicionar outra; remover com confirmação).
  - 9 testes do app (fluxo completo com servidor simulado, inclusive "senha nunca aparece fora do campo").
  - 11/11/2026 — **testado pelo usuário com a assinatura real: funcionou** (login, salvar, tela inicial).
    Confirmado pelo usuário: título da janela "Player IPTV" e emojis dos nomes de categoria exibidos corretamente.
  - Ambiente: o build falhou por falta do componente **ATL** do C++ (`atlstr.h`, exigido pelo
    flutter_secure_storage_windows). Adicionado `Microsoft.VisualStudio.Component.VC.ATL` às Build Tools
    (o instalador exige rodar como administrador com `--passive`; sem isso sai com código 5007).

## Pendências do usuário
- Descobrir modelo e versão webOS da TV LG (Configurações → Suporte → Informações da TV).
- ~~Colocar canais reais~~ ✅ (gerado pelo `teste_real.ps1`).
- Rodar o teste longo de 1 h (soak) e verificar se o canal português tem som no modo interativo.

## Próximo (Fase 2)
1. ~~Cliente da API Xtream no núcleo~~ ✅ (falta validar contra o servidor real)
2. ~~Cofre de senhas e adaptadores HTTP/cofre~~ ✅ (banco SQLite ainda não)
3. ~~App Windows com tela "Adicionar assinatura"~~ ✅ — falta: lista de canais por categoria e o player
   (PlayerEngine + libmpv), usando a decisão 0001 para HLS.

## Fase 1.5 — testes de viabilidade (histórico)
1. ~~Protótipo de player com streams públicos~~ ✅ — falta repetir com canais reais e teste longo (soak).
2. ~~Lista M3U sintética com 100.000 itens~~ ✅
3. ~~Núcleo Dart → JavaScript~~ ✅ (falta rodar em navegador real e na TV)
4. Teste na TV LG (Developer Mode), quando o modelo for conhecido.

## Observações
- `C:\dev\_downloads\flutter_windows_3.47.9-stable.zip` (1,8 GB) pode ser apagado quando quiser; o Flutter já está extraído.
