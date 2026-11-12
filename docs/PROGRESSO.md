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

- 11/11/2026 — Fase 2.4: **TV ao vivo com player** no app Windows.
  - Núcleo: `PlayerEngine` (interface do motor) e `PlaybackController` (regras iguais para todas as
    plataformas): resolve HLS master antes de tocar (decisão 0001, até 1080p, com cache); reconexão de canal
    ao vivo com esperas 1-2-4-8-15-15 s (6 tentativas), detecção de travamento (15 s carregando) e de abertura
    lenta (25 s); contador zera após 30 s tocando bem; troca de canal cancela tudo do canal anterior;
    filmes não reconectam sozinhos. 23 testes com relógio manual (92 no núcleo).
  - App: motor libmpv (`MpvEngine`). Decisões tiradas do código do media_kit 1.2.6: "terminou" vem de
    `eof-reached` (troca de canal não gera falso fim); o fluxo `error` do media_kit são linhas de log
    (inclui erros NÃO fatais e pode conter a URL) → não é usado; falha real de abertura = mpv volta a
    `idle-active`.
  - Telas: categoria → lista de canais (logo, número, pesquisa sem acento) → player (nome do canal,
    "Abrindo…/Carregando…/Reconectando… (n de 6)", erro com "Tentar de novo", ↑↓/PgUp/PgDn troca canal com
    espera de 350 ms, ←→ volume, M mudo, A áudio, L legenda, Esc volta; menus de áudio/legenda com o mouse).
  - Formato: HLS (m3u8) quando a conta permite — no teste real abriu mais rápido que TS (1 canal medido).
  - Cache de imagens limitado (600 imagens / 60 MB); logos decodificados em tamanho pequeno.
  - 12 testes do app. Achado durante os testes: o encerramento do motor estava encadeado ao do controle;
    no ambiente de teste de tela (relógio falso) a cadeia não terminava. Em Dart real termina (4 testes
    novos no núcleo). Mesmo assim os dois passaram a ser liberados de forma independente (mais robusto).
  - 11/11/2026 — **testado pelo usuário com a assinatura real: "funcionou bem"** (reprodução no app).
    Usuário assistiu por **mais de 15 minutos** sem relatar problemas.
    Canal sem áudio (TV portuguesa, 50 fps): segundo o usuário, **o problema é do servidor**, não do app → item encerrado.
    Ainda não medido de forma objetiva: tempo de abertura no app, RAM/CPU durante a reprodução, sessões de horas.
    Tela cheia: ainda não.
  - Pasta Release: 75 MB (inclui libmpv). Memória ao abrir com assinatura salva: 154 MB (login + 2.094 canais
    + libmpv carregada), contra 42 MB sem player — medir com calma na Fase 4.
  - Observação: o teste automático de abertura usou a assinatura que estava salva no app (login normal do app).
    A partir daqui, testes de abertura com assinatura salva ficam com o usuário.

- 11/11/2026 — Fase 2.5/3: **tela cheia e "Agora/Depois" (EPG curto)** no player.
  - Núcleo: `NowNextService` — cache por canal (10 min), pedidos simultâneos do mesmo canal viram um,
    falha não quebra (espera 2 min antes de tentar de novo), cache limitado a 300 canais (sai o usado há mais
    tempo), busca antes do prazo só quando toda a grade em cache já acabou. `pickNowNext` escolhe atual e
    próximo mesmo com a lista fora de ordem e com "buracos". 15 testes.
  - **Bug encontrado nos testes:** `whenComplete(() => _inFlight.remove(id))` devolvia o próprio Future em
    andamento e o `whenComplete` esperava por ele mesmo → travamento. Corrigido; nenhum outro uso do padrão no projeto.
  - App: "Agora 14:00–15:00 Título" + barra de progresso + "Depois 15:00 Título" no topo do player; ao zapear
    mostra o que já está em cache na hora; atualiza a cada 30 s (do cache).
  - Tela cheia nativa do media_kit_video (sem biblioteca nova): F, clique duplo no vídeo ou botão; Esc sai da
    tela cheia antes de sair do player; sair do player em tela cheia devolve a janela ao normal. 15 testes do app.
  - 11/11/2026 — **testado pelo usuário com a assinatura real: "funcionou bem"** (tela cheia e Agora/Depois).
    Horários do EPG conferidos pelo usuário: batem com o horário de Brasília (conversão UTC → hora local OK).

- 11/11/2026 — Fase 3: **Filmes e Séries** (priorizados porque a assinatura de teste vence em 13/11 e
  precisam do servidor real).
  - Núcleo: `PlayerEngine` ganhou pausar/continuar/pular e fluxo de posição/duração; `AsyncCache` genérico
    (prazo, pedidos simultâneos viram um, erro não fica guardado, tamanho limitado); `VodCatalog` (categorias,
    filmes/séries por categoria e detalhes, em cache, sob demanda — decisão 0002).
  - Controle: filmes têm 45 s de paciência carregando (avançar em servidor lento) antes de falhar;
    "Tentar de novo" em filme continua de onde parou; `play(startAt:)` para retomada. 118 testes no núcleo.
  - App: menu lateral TV ao vivo / Filmes / Séries; categorias com pesquisa; grade de capas responsiva
    (decodificadas em 300 px); detalhe do filme (sinopse, duração, gênero, ano, nota, elenco) e da série
    (temporadas + episódios); player de filmes com barra arrastável, tempo, Espaço pausa, ←/→ 10 s, ↑/↓ volume,
    N próximo episódio, tela cheia, áudio/legenda; "Terminou" com "Próximo episódio".
  - Peças de player compartilhadas entre TV ao vivo e filmes (`features/player/player_widgets.dart`);
    pesquisa sem acento unificada (`normalizeForSearch`).
  - 18 testes do app (3 novos fluxos: filmes, controles do player, séries).
  - **Ainda não:** "continuar assistindo" entre sessões (precisa do banco local), favoritos, histórico.
  - 11/11/2026 — teste do usuário com a assinatura real: **todos os controles funcionam, inclusive
    "Próximo episódio"**, mas todo filme/episódio mostrava "Não foi possível abrir o canal." com o vídeo
    tocando. **Causa comprovada e corrigida** — ver `docs/testes/2026-11-11-falso-erro-ao-abrir-filme.md`
    (falha detectada por um aviso inicial do mpv; também corrigido um "tocando" falso que desligava o vigia
    de abertura lenta). Ferramenta nova: `apps/flutter_app/tool/diag_engine_main.dart`. 120 testes no núcleo.
    **Confirmado pelo usuário em 11/11/2026: a mensagem sumiu nos filmes e episódios.**

- 11/11/2026 — Preparação do **teste longo (estabilidade)** antes do vencimento da assinatura:
  - App: registro local de eventos de reprodução (`%LOCALAPPDATA%\PlayerIPTV\logs\playback.log`):
    horário, ao vivo/filme, estado, tentativa e id — **sem URLs/credenciais**; limitado a ~1 MB; desligado
    nos testes automáticos.
  - `tools/monitor_app.ps1`: espera o app abrir, mede memória (working set e privada), CPU, handles e threads
    a cada minuto, detecta app fechado/caído, e resume: início/fim/máximo, **tendência em MB/hora** (total e
    após 10 min de aquecimento), CPU média e quedas/reconexões do registro de eventos. Saída em `private/`
    (ignorado pelo Git). Resumo validado com dados sintéticos (tendência de +60 MB/h calculada corretamente).
  - Achado: **Windows PowerShell 5.1 lê .ps1 sem BOM como ANSI**; o "—" em UTF-8 vira um caractere de aspas e
    quebra o script (e acentos aparecem errados). Todos os .ps1 do projeto regravados em UTF-8 com BOM.
  - **Resultado (1 h, rodado pelo usuário):** app não caiu, 1 reconexão real recuperada sozinha (3 tentativas),
    CPU média 22 % da máquina (2 núcleos). Memória em platôs (≈340 MB, depois ≈364 MB após a reconexão):
    sem subida contínua, mas há um degrau de ~23 MB a confirmar com teste de reconexões repetidas.
    Ver `docs/testes/2026-11-11-teste-longo-estabilidade.md`.
  - **40 reconexões seguidas (diagnóstico com vídeo público, `tool/diag_reconnect_main.dart`): sem vazamento**
    (+3 MB da 1ª à 40ª; ao parar, devolve ~150 MB). O degrau era o buffer reenchendo. Ajuste do buffer → Fase 4.

- 11/11/2026 — **Biblioteca pessoal: favoritos, histórico, continuar assistindo** (decisão 0003):
  - Núcleo (`iptv_core/lib/src/library/`): modelos, porta `LibraryStore` (+ versão em memória), regras
    `WatchPolicy` (terminado = faltam < 90 s ou passou de 95 %; retomar = posição − 5 s; < 30 s começa do início),
    `Library` (favoritar, continuar assistindo com só o último episódio de cada série) e `WatchRecorder`
    (grava ao abrir, a cada 15 s, ao pausar e ao sair; troca de item sem misturar posições; erro de gravação
    nunca para o vídeo). 17 testes novos (VM e JavaScript).
  - Novo pacote `packages/iptv_data`: SQLite via drift, SQL à mão, migrações numeradas, WAL. Mesmo conjunto de
    testes roda na versão em memória e no SQLite (22 testes), incluindo reabrir o arquivo (= reiniciar o app).
    **Achado:** sem WAL, 1000 gravações levaram > 30 s; com WAL, 2,5 s.
  - Banco no Windows: `%LOCALAPPDATA%\PlayerIPTV\data\biblioteca.sqlite`. Guarda só ids, nomes, capas e
    posições — **nunca URLs** (contêm usuário/senha).
  - App: estrela nos canais, filmes e séries; "Canais favoritos" e "Vistos recentemente" na TV ao vivo;
    "Continuar assistindo" e "Favoritos" no topo de Filmes e Séries; filme com "Continuar de 19:55" / "Do início";
    série com "Continuar T1 E1" ou "Próximo: T1 E2" e marca de progresso/assistido em cada episódio.
    Remover a assinatura apaga os favoritos e o histórico dela.
  - **Bug encontrado pelo teste novo e corrigido:** o botão "Continuar" (série) e "Continuar de" (filme) era
    criado na tela de baixo enquanto o player gravava a posição e, com foco automático, **roubava o teclado do
    player** (Esc, espaço e setas paravam de funcionar). Agora o foco automático só vale com a tela na frente.
  - 21 testes do app (3 novos fluxos: canais favoritos/recentes, filme retomado, série continuar/próximo).
  - **Ainda não:** cópia local das listas para abrir na hora (próximo passo, migração v2 do banco).
  - 12/11/2026 — **testado pelo usuário com a assinatura real: funcionou** (favoritos, recentes, continuar
    assistindo em filmes e séries, dados mantidos após fechar e abrir o app).

- 12/11/2026 — **Abrir na hora: cópia local da lista de TV ao vivo** (decisão 0003, complemento; banco v2):
  - Ao abrir, a lista salva aparece imediatamente; a atual vem do servidor por trás e substitui (aviso fino
    "Atualizando a lista…"). Sem internet: continua com a salva e avisa a data dela. Remover a assinatura
    apaga também a lista salva.
  - Núcleo: `LiveCatalogLoader` + porta `CatalogCacheStore` (6 testes). Banco: tabelas v2, gravação em lote,
    migração v1→v2 testada sem perder favoritos, teste que procura usuário/senha dentro do arquivo (7 testes).
    **Medido:** 100.000 canais = gravar 2,9 s · ler 1,9 s · 11 MB (em outra thread).
  - App: 4 testes novos (1ª vez salva; com lista salva aparece antes do servidor responder; sem internet;
    sem internet e sem lista). **Achado nos testes:** o aviso "Atualizando…" passava da borda em janela
    estreita — corrigido.
  - 12/11/2026 — **testado pelo usuário com a assinatura real: funcionou** (2ª abertura mostra a lista na hora
    e atualiza por trás; favoritos e "continuar assistindo" mantidos após a migração para o banco v2).

- 12/11/2026 — **Fase 4 (otimização), parte 1: buffer e decodificação** — ver
  `docs/testes/2026-11-12-ajuste-buffer-e-decodificacao.md` (ferramenta `tool/diag_tuning_main.dart`, vídeos públicos):
  - Buffer do mpv de 32+32 MB para **16 MB à frente + 4 MB para trás** (aplicado): −46 MB de memória, mesma CPU.
  - **Achado:** nesta máquina a decodificação pela placa (d3d11va-copy) economiza CPU mas mostra menos quadros
    (1080p30: ~18 de 30/s pela placa, ~26 de 30/s pelo processador, que também usa ~110 MB a menos).
    O modo sem cópia não funciona neste driver. Depende do computador → o usuário escolheu ter uma
    **opção nas configurações** (feita, abaixo).
  - **Tela de Configurações** (engrenagem na tela inicial): "Decodificação de vídeo: Placa de vídeo
    (recomendado) / Processador", com o padrão na placa. Vale a partir do próximo vídeo aberto. Guardada no
    banco (v3: tabela `settings`; um valor desconhecido volta para o padrão). Modelo `AppSettings` no núcleo
    (3 testes); banco 30 testes (v1→v3); app 2 testes novos.
  - 12/11/2026 — **teste do usuário com canal real: "Processador" ficou mais fluido** neste PC (confirma a medição).
  - **Bug achado pelo usuário e corrigido:** o ícone da engrenagem aparecia em branco. Causa comprovada: a
    fonte de ícones do app compilado era de uma compilação anterior (10:31, antes da engrenagem existir) —
    o Flutter não a recriou ao alternar a compilação entre `tool/diag_*.dart` e o app na mesma pasta.
    Correção: apagar a fonte velha e recompilar (agora 54 ícones, engrenagem incluída). Prevenção:
    **`tools/build_app.ps1`** (apaga a fonte antes e, no fim, roda `tools/check_icons.py`, que confere se
    todo `Icons.*` usado no código está na fonte compilada). Usar sempre esse script para gerar o app.
    Confirmado pelo usuário em 12/11/2026: a engrenagem aparece.
  - Desenhar a imagem em 720p não trouxe ganho.


## Pendências do usuário
- Descobrir modelo e versão webOS da TV LG (Configurações → Suporte → Informações da TV).
- ~~Colocar canais reais~~ ✅ (gerado pelo `teste_real.ps1`).
- ~~Rodar o teste longo de 1 h (soak)~~ ✅ 11/11/2026. (Som do 24 Kitchen: problema do servidor.)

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
