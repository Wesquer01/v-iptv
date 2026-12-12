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

- 12/11/2026 — **Pacote para compartilhar (Windows):** `tools/package_app.ps1` gera
  `dist/PlayerIPTV-<versão>-windows-x64.zip` (32 MB; 78 MB extraído). A pasta `dist/` é ignorada pelo Git.
  - O app Flutter é uma **pasta** (exe + 15 DLLs + `data`), não um arquivo único; o .exe sozinho não abre.
  - O pacote inclui as 3 DLLs do Visual C++ (msvcp140, vcruntime140, vcruntime140_1), para PCs que não as
    têm, e um LEIA-ME (extrair antes de abrir; aviso do SmartScreen porque o app ainda não tem assinatura digital).
  - Copia só exe/dll/data: a pasta Release tinha sobra de diagnóstico (`diag_engine.log`), que fica de fora.
  - Antes de compactar, o script procura no pacote (texto e UTF-16) o nome de usuário do Windows e trechos
    da assinatura, e para se achar algo. Hoje: nada encontrado. Assinaturas, senhas e favoritos nunca
    vão no pacote (ficam no cofre do Windows e em %LOCALAPPDATA% de cada PC).
  - **Ainda não:** instalador (um único `Setup.exe`, ex.: Inno Setup), assinatura digital (tira o aviso
    do SmartScreen; custa caro) e avisos de licença das bibliotecas (libmpv/FFmpeg são LGPL) antes de
    distribuir comercialmente.

- 13/11/2026 — **Nome do app: "V iptv"** (escolhido pelo usuário). Aparece no título da janela, na barra de
  tarefas, no Gerenciador de Tarefas (FileDescription), no pacote (`V-iptv-<versão>-windows-x64.zip`, com
  `V iptv.exe` e LEIA-ME) e no README.
  - **Mantidos de propósito:** `ProductName`/`CompanyName` do executável (o cofre de senhas do Windows fica em
    `%APPDATA%\<CompanyName>\<ProductName>`; mudar faria o app esquecer as assinaturas salvas), a pasta
    `%LOCALAPPDATA%\PlayerIPTV` (favoritos, histórico, configurações) e `iptv_app.exe` na pasta de
    desenvolvimento (as ferramentas usam esse nome). Se um dia mudarmos, fazer com migração dos dados.
  - Ícone: ver a entrada seguinte.

- 13/11/2026 — **Logo "V iptv"** (enviada pelo usuário; guardada em `branding/logo_original.jpg`):
  - `tools/make_branding.py` gera tudo a partir dela: `assets/branding/emblem.png` (emblema com fundo
    transparente), `assets/branding/background.jpg` (papel de parede) e o ícone do programa
    `windows/runner/resources/app_icon.ico` (16 a 256 px). Prévias em `branding/icon_preview_*.png`.
  - Ícone: emblema sobre quadrado escuro arredondado. Em 16 e 24 px os traços finos viravam borrão, por isso
    nesses tamanhos é um "V" grosso simplificado com o mesmo degradê roxo → ciano.
  - No app: tela de boas-vindas com fundo nas cores da marca (logo desfocada) + emblema + "Bem-vindo ao V iptv";
    tela de abertura (enquanto carrega pela 1ª vez) com a logo; emblema no topo do menu lateral; cores do tema
    ajustadas à logo (roxo `#8A6CFF`, ciano `#22E1F5`, fundo levemente azulado).
  - Memória: o fundo é decodificado em 1280 px (≈6 MB, em vez de 16 MB da imagem original) e o emblema no
    tamanho exibido.
  - Desenhar a imagem em 720p não trouxe ganho.


- 13/11/2026 — **Android: primeiro APK** (Fase 5 começou).
  - Ferramentas no PC: Android SDK em `C:\dev\android-sdk` (cmdline-tools 23.0 com SHA-1 conferido,
    platform-tools, plataformas 35/36, build-tools 36, NDK 28.2, CMake 3.22 — os dois últimos baixados pelo
    próprio Gradle) e JDK 21. Licenças do SDK aceitas com autorização do usuário.
    Dica: no Windows o `sdkmanager.bat` quebra nomes com `;` — usar `android.exe --sdk=... sdk install ...`.
  - Projeto: `android/` criado com `flutter create --platforms=android --org dev.iptvplayer`.
    `applicationId` = `dev.iptvplayer.iptv_app` (**nunca mudar**: o Android trataria como outro app).
    Manifesto: permissão de internet, nome "V iptv", tráfego HTTP liberado (muitos servidores IPTV não usam
    HTTPS), e entrada no menu da **Android TV** (`LEANBACK_LAUNCHER` + banner 320×180); toque e leanback marcados
    como opcionais, então o mesmo APK instala em celular, TV box e Android TV.
  - Ícones: `make_branding.py` agora gera também os ícones do Android (normais e adaptativos) e o banner da TV.
  - Código: pasta de dados passou a vir de `app_paths.dart` (Windows continua `%LOCALAPPDATA%\PlayerIPTV`;
    Android usa a pasta privada do app via `path_provider`). Decodificação "Placa de vídeo" no Android usa o
    padrão do media_kit (`auto-safe`); "Processador" força software, como no Windows.
  - Saída (`flutter build apk --release --split-per-abi`), copiada para `dist/`:
    `V-iptv-0.1.0-android-arm64.apk` (33 MB, aparelhos 64 bits) e `V-iptv-0.1.0-android-arm32.apk` (30 MB,
    TV boxes e celulares antigos de 32 bits). Varredura de dados pessoais nos dois: nada encontrado.
    A primeira compilação levou ~78 min (download do Gradle/NDK); as próximas são bem mais rápidas.
  - `flutter analyze` sem problemas e 27 testes do app passando.
  - **Ainda não feito:** teste num aparelho real (a assinatura venceu em 13/11 — precisa renovada ou outra),
    navegação por controle remoto (D-pad) na TV, layout de celular em pé, e chave de assinatura própria
    (hoje o APK de release é assinado com a chave de depuração — serve para testar, não para a Play Store).

- 17/11/2026 — **Primeiro teste no celular** (Poco M5s, Xiaomi), pelo usuário: app instalou e abriu, visual
  aprovado. **Bug:** durante a reprodução os controles sumiam e nenhum toque os trazia de volta (sem trocar
  episódio, legenda, áudio ou mexer na linha do tempo).
  - Causa: os controles só reapareciam com o mouse se mexendo sobre o vídeo (`MouseRegion.onHover`); dedo na tela
    não gera "passar o mouse". No filme, o toque ainda era tratado como clique de mouse (pausar).
  - Correção (players ao vivo e de filmes/séries): toque de dedo no vídeo **mostra/esconde os controles**; clique de
    mouse continua como antes (pausa no filme). Enquanto o dedo estiver encostado nos controles (ex.: arrastando a
    linha do tempo) eles não somem. Em tela estreita (celular em pé) a barrinha de volume é escondida para caber
    (volume pelos botões do aparelho).
  - Testes novos simulando toque de dedo (filme e ao vivo); 29 testes do app passando. APKs refeitos em `dist/`.
  - ✅ Confirmado pelo usuário no Poco M5s em 17/11/2026 ("Agora tá perfeito").

- 17/11/2026 — **Preparação para a Play Store** (o usuário decidiu deixar Android TV e celular em pé para
  atualizações futuras).
  - Assinatura: `android/app/build.gradle.kts` lê a chave própria de `C:\dev\iptv-chave-android\key.properties`
    (fora do projeto; outro lugar via variável `V_IPTV_KEY_PROPERTIES`). Sem a chave, APK continua com a chave de
    desenvolvimento, e o `.aab` da loja **recusa** gerar, com mensagem explicando.
  - `tools/criar_chave_android.ps1`: o usuário cria a chave (nome + senha digitados só por ele; nunca substitui
    uma chave existente; lembra de fazer backup).
  - Testado com uma chave de teste temporária (senha aleatória, apagada depois): sem chave → recusa; com chave →
    `.aab` (74,5 MB) assinado com ela (conferido com `keytool -printcert`). O `.aab` de teste foi apagado.
  - Imagens da loja em `branding/play_store/` (ícone 512×512 e destaque 1024×500), geradas por `make_branding.py`.
  - Documentos em `docs/loja/`: política de privacidade (falta o e-mail de contato e publicar num link),
    textos da página da loja e passo a passo do Play Console (conta, teste fechado com 12 testadores por 14 dias
    para contas pessoais novas, formulários, riscos da política do Google para apps de IPTV).
  - **Achado:** o `.aab` (diferente dos APKs) levava o **nome do usuário do Windows** em `resources.pb` — caminhos do
    cache do Gradle (`C:\Users\<nome>\.gradle\caches\...`) que o aapt2 grava como origem dos recursos das
    bibliotecas. Correção: `tools/build_playstore.ps1` compila com `GRADLE_USER_HOME=C:\dev\gradle-home`, confere
    dentro de cada arquivo do `.aab` (nome do usuário, `C:\Users\`, padrões da assinatura) e só então copia para
    `dist/V-iptv-<versão>-playstore.aab`; se achar algo, apaga e para.
  - **Falta (usuário):** criar a chave, criar a conta no Play Console, publicar a política, tirar capturas de tela,
    lista de teste com transmissões livres para o revisor do Google.

- 11/12/2026 — **Busca global (lupa)**, pedida pelo usuário (achar "One Piece" sem saber a categoria). Começo
  da etapa da TV LG: a busca foi feita no núcleo para a TV já nascer com ela (depois vai para celular e PC).
  - `packages/iptv_core/lib/src/search/`: `searchKey` (sem acento/maiúscula/pontuação), `searchCatalog` (todas as
    palavras em qualquer ordem; mais parecidos primeiro), `SearchEntry` (o mínimo de cada item, formato compacto
    para salvar) e `SearchIndexer` (índice de filmes/séries montado categoria por categoria, 3 de cada vez, com
    resultados aparecendo enquanto monta; salvo no aparelho e refeito após 24 h). Decisão 0004.
  - 20 testes novos (166 no núcleo), passando no Windows e em JavaScript. Inclui: 50 mil itens buscados em menos de
    0,5 s, limite de pedidos simultâneos, interrupção ao sair, falha de categoria/sem internet sem estragar o
    índice salvo, e privacidade (índice sem usuário/senha/servidor).
  - Ainda não está nas telas: guardar o índice no aparelho (SQLite/IndexedDB) e a lupa entram com o app da TV e,
    depois, no celular e no PC.

- 11/12/2026 — **Fase 6 iniciada: protótipo LG webOS** em `apps/webos/`.
  - Feito em JavaScript puro, compatível com o Chromium antigo da TV (sem `?.`/`??`).
  - Tem: assinatura Xtream (aceita colar o link M3U), categorias e canais ao vivo com lista virtual, player `<video>` nativo (HLS com reserva TS), "abriu em X s", navegação pelo controle e Modo demonstração.
  - Ainda não usa o núcleo Dart compilado para JS.
  - Testado no navegador do PC com o modo demonstração (navegação, lista de 3.000 itens, player, erro de canal, erro de login).
  - Pacote gerado com `tools/package_webos.ps1` (CLI `@webos-tools/cli` 3.2.6).
  - Instalado e aberto na TV via Developer Mode (`ares-install`/`ares-launch` OK). A TV informa sdkVersion 6.6.0 e firmware 03.60.96.
  - Teste na TV (v0.1.0):
    - login Xtream OK (R4 não apareceu);
    - HLS abre;
    - os canais que caíam em MPEG-TS não abriam;
    - sem travamentos e com som normal.
  - v0.1.1: sequência de modos (HLS nativo → mpegts.js → hls.js → TS nativo), com o modo que funcionou guardado por canal. Detalhes em `docs/testes/2026-12-11-tv-lg-prototipo.md`.
  - ✅ v0.1.1 na TV: os canais MPEG-TS passaram a abrir. **Protótipo webOS viável** (R2 e R4 resolvidos com este provedor).
  - ✅ **v0.2.0 testada na TV pelo usuário com a assinatura real (11/12/2026): funcionou tudo.**
    - abas Ao vivo / Filmes / Séries / Buscar;
    - filmes com detalhes e continuar de onde parou;
    - séries com temporadas, episódios, "Continuar/Próximo" e próximo episódio automático;
    - player de VOD com barra, avanço acelerado e progresso salvo;
    - **busca global** em todas as categorias (regras portadas de `catalog_search.dart`, índice no IndexedDB com validade de 24 h, decisões 0002/0004).
    - Testada no navegador em modo demonstração. Os vídeos de exemplo do Google passaram a dar 403 e foram trocados por test-videos.co.uk e pelo trailer de Sintel.
  - **v0.3.0 (instalada na TV, aguardando teste):**
    - abas **Favoritos** e **Histórico**, com filtro por tipo;
    - para favoritar: segurar OK (o Magic Remote não tem botões coloridos) ou botão colorido. Funciona na lista, na série, no player ao vivo e no botão do filme;
    - histórico com os últimos 60 itens e último episódio da série, guardado no `localStorage`, por assinatura, sem credenciais.
    - Testada no navegador em modo demonstração.
  - **Próximo:** EPG. Depois, ligar o núcleo Dart compilado para JS. Também falta copiar `apps/webos` para o repositório `C:\dev\iptv` e enviar ao GitHub.

## Pendências do usuário
- ~~Descobrir modelo e versão webOS da TV LG~~ ✅ 11/12/2026: **50UP7550PSF** (linha 2021), **webOS 6.5.3** — acima do mínimo planejado (webOS 5).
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
