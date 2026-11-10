# Player IPTV Multiplataforma — Planejamento Técnico (Fase 1)

> Versão 1.0 · 10/11/2026 · Status: **aguardando aprovação**
> Nenhum código foi escrito ainda. Itens marcados com **(confirmar)** são informações que podem ter mudado e devem ser verificadas nas fontes oficiais antes da fase correspondente.

---

## 0. Resumo executivo (leia isto primeiro)

| Pergunta | Resposta curta |
|---|---|
| Tecnologia principal | **Flutter (linguagem Dart)** para Windows, Android, Android TV, iPhone e iPad |
| Player no Windows | **libmpv** (via pacote `media_kit`) — toca praticamente tudo que o FFmpeg toca |
| Player no Android/TV | Começa com libmpv; **Media3/ExoPlayer** como segundo motor, decidido por medições |
| Player no iOS | **AVPlayer** para HLS (padrão Apple) + libmpv como alternativa para formatos que o AVPlayer não aceita |
| LG webOS | **Aplicativo web separado** (HTML/CSS/TypeScript) usando o player nativo da TV. Flutter **não** é recomendado para webOS |
| O que é compartilhado | Toda a "lógica" (leitura de M3U, API Xtream, EPG, favoritos, histórico, busca) fica num **núcleo em Dart puro**, que pode ser **compilado para JavaScript** e reaproveitado no webOS |
| Monetização recomendada | **Freemium sem anúncios** (grátis + desbloqueio Premium). Anúncios têm risco alto de rejeição/banimento para players IPTV |
| Maior risco | Políticas das lojas para apps IPTV e limitações de formato do webOS/iOS — não de código |

**Por que não uma tecnologia só para tudo?** Porque não existe hoje uma tecnologia que rode bem nas seis plataformas *e* tenha um player capaz de tocar os formatos típicos de IPTV (MPEG-TS, áudio AC3, MPEG-2 etc.). O webOS só aceita, para apps da loja, aplicativos web — não é possível levar o libmpv para lá. A arquitetura abaixo aceita isso desde o primeiro dia, em vez de descobrir no final.

---

## 1. Arquitetura recomendada

### 1.1 Visão em camadas

```
┌──────────────────────────────────────────────────────────────────────┐
│  INTERFACE (por tipo de dispositivo)                                 │
│  ┌────────────────┐ ┌───────────────┐ ┌──────────────┐ ┌───────────┐ │
│  │ Desktop        │ │ Celular/Tablet│ │ TV (Android) │ │ TV webOS  │ │
│  │ mouse+teclado  │ │ toque         │ │ foco/controle│ │ foco/ctrl │ │
│  └───────┬────────┘ └──────┬────────┘ └──────┬───────┘ └─────┬─────┘ │
│          └──────── Flutter (mesmo projeto) ──┘               │ Web   │
├──────────────────────────────────────────────────────────────┼───────┤
│  ESTADO / CASOS DE USO  (Riverpod no Flutter)                │ TS    │
├──────────────────────────────────────────────────────────────┴───────┤
│  NÚCLEO "iptv_core" — Dart puro, SEM Flutter, SEM dart:io            │
│   • Modelos (Canal, Filme, Série, Episódio, Programa EPG…)           │
│   • Leitor M3U/M3U8 (em fluxo, para listas enormes)                  │
│   • Cliente da API Xtream (player_api.php)                           │
│   • Leitor XMLTV (EPG) em fluxo                                      │
│   • Regras: favoritos, histórico, "continuar assistindo", busca      │
│   • Interfaces abstratas: Armazenamento, Cofre de senhas, HTTP, Player│
│        → compila para Windows/Android/iOS  E  para JavaScript (webOS)│
├──────────────────────────────────────────────────────────────────────┤
│  ADAPTADORES POR PLATAFORMA (implementam as interfaces acima)        │
│   Banco: SQLite (Win/Android/iOS) · IndexedDB (webOS)                │
│   Cofre: DPAPI/Credential Manager · Android Keystore · iOS Keychain  │
│          · webOS: sem cofre nativo (ver riscos)                      │
│   Player: libmpv · Media3/ExoPlayer · AVPlayer · <video> do webOS    │
└──────────────────────────────────────────────────────────────────────┘
```

### 1.2 Princípios que protegem o futuro (principalmente o webOS)

1. **O núcleo não conhece a interface.** Nada de regra de negócio dentro de telas. Isso é o que permite reaproveitar a lógica no webOS.
2. **O núcleo não usa `dart:io`, nem Flutter, nem pacotes nativos.** Só Dart puro e pacotes que também funcionam na web (ex.: `package:http`). Um teste automático vai compilar o núcleo para JavaScript a cada mudança — se alguém quebrar essa regra, o teste falha imediatamente.
3. **O player é uma interface (`PlayerEngine`), não uma biblioteca.** A interface diz "tocar, pausar, trocar faixa de áudio, legenda, eventos de erro/buffer"; cada plataforma tem seu motor. Trocar libmpv por ExoPlayer no Android não muda nenhuma tela.
4. **Foco e teclado desde o primeiro dia.** Mesmo no Windows, toda a interface deve ser navegável só com as setas + Enter + Esc. Isso torna Android TV quase "de graça" e serve de especificação para o webOS.
5. **A interface sabe que nem todo formato toca em todo lugar.** Erros de "formato não suportado neste aparelho" são tratados como caso normal, não como falha inesperada.
6. **Sem servidor intermediário.** O app conecta direto no servidor do usuário. (Um servidor pequeno só poderá existir no futuro para *licenças Premium*, nunca para vídeo.)
7. **Memória limitada é a regra, não a exceção.** Listas e EPG ficam em banco local com consulta paginada; nada de carregar 100 mil itens na memória.
8. **Nada de aritmética inteira acima de 2^53 no núcleo** (descoberto no teste de 10/11/2026: em JavaScript todo número é double; resultados mudariam no webOS). Os testes do núcleo rodam também compilados para JS.

---

## 2. Tecnologias escolhidas e motivos

| Camada | Escolha | Motivo |
|---|---|---|
| Interface (5 plataformas) | **Flutter** (Dart) | Um único projeto gera Windows, Android, Android TV, iOS e iPadOS. Desenha a própria interface (visual idêntico e fluido), bom desempenho, sistema de foco nativo para controle remoto, uma só linguagem para um iniciante aprender. |
| Player desktop | **libmpv via `media_kit`** | libmpv usa FFmpeg: toca HLS, MPEG-TS, MKV, MP4, AC3/E-AC3, HEVC, MPEG-2, legendas embutidas e externas, múltiplas faixas de áudio. Decodificação por hardware no Windows (D3D11). É o motor de players de referência como o mpv. |
| Player Android/TV | libmpv no início → **Media3 (ExoPlayer)** como 2º motor | Media3 é o player oficial do Google, muito eficiente em TV boxes fracas, com recursos de TV (taxa de quadros automática, áudio passthrough). Decidimos com medições reais na Fase 5. |
| Player iOS | **AVPlayer** + libmpv | AVPlayer é o player do sistema: melhor bateria, Picture-in-Picture, AirPlay, aceito sem questionamento pela Apple. Mas não toca MPEG-TS "cru" (fora de HLS), MKV etc. → libmpv cobre esses casos. |
| webOS | **HTML/CSS/TypeScript** + `<video>` nativo da TV, com `hls.js` como reserva; ferramentas oficiais LG (webOS TV CLI / extensão VS Code, Developer Mode) | É o único caminho oficial para apps na LG Content Store. O player nativo da TV usa o hardware de vídeo da TV (decodifica AC3, HEVC etc. conforme o modelo). |
| Núcleo no webOS | Núcleo Dart **compilado para JS** (dart2js) — ou, se o teste falhar, porta em TypeScript guiada pelos mesmos arquivos de teste | Evita escrever toda a lógica duas vezes. A decisão final é tomada com um teste real (ver Fase 1.5). |
| Estado | Riverpod | Padrão maduro em Flutter, testável, separa lógica de tela. |
| Banco local | SQLite via **drift** (com busca FTS5) | Rápido para listas com 100k+ itens, busca instantânea com índice de texto, funciona em Windows/Android/iOS. |
| Cofre de senhas | `flutter_secure_storage` | Usa o cofre de cada sistema: Windows (DPAPI/Credential Manager), Android (Keystore), iOS (Keychain). |
| Imagens | cache em disco com limite + decodificação no tamanho exibido | Capas e logos carregadas sob demanda, sem estourar memória. |
| Organização | Monorepo com *pub workspaces* do Dart + Git | Núcleo, player e app no mesmo repositório, com versões sempre compatíveis. |

---

## 3. Comparação com as alternativas

Notas de 1 (ruim) a 5 (ótimo), considerando **este** projeto (Windows primeiro, IPTV, 6 plataformas).

| Critério | **Flutter + libmpv** (recomendado) | React Native | Electron/Tauri + web | Kotlin Multiplatform + Compose | Nativo puro por plataforma | .NET MAUI |
|---|---|---|---|---|---|---|
| Player no Windows (formatos IPTV) | **5** | 2 | 2 (Chromium não decodifica AC3/MPEG-2) | 3 (VLC via vlcj) | 5 | 3 |
| Android / Android TV | 4 | 4 | 1 | **5** | 5 | 2 |
| iOS / iPad | 4 | 4 | 1 | 4 | 5 | 3 |
| webOS | 2 (só a lógica) | 3 (lógica em JS reaproveita) | **4** (UI web reaproveita) | 3 (lógica compila p/ JS) | 2 | 1 |
| Consumo de memória | 4 | 3 | 1 (Electron) / 3 (Tauri) | 3 (JVM no desktop) | **5** | 3 |
| Compartilhamento de código | **4** | 4 | 3 | 4 | 1 | 3 |
| Facilidade p/ iniciante | **4** | 3 | 4 | 2 | 1 | 3 |
| Maturidade / estabilidade | 4 | 4 | 4 | 3 | 5 | 3 |
| **Total** | **31** | 27 | 20–22 | 27 | 29 | 21 |

Resumo das alternativas:

- **React Native** — Excelente em Android/iOS e a lógica em JS seria reaproveitada no webOS. **Porém o Windows (react-native-windows) tem player fraco**, baseado no Media Foundation, sem bom suporte a AC3/MPEG-2/MKV e sem integração madura com libmpv. Como o Windows é a primeira versão, seria começar pelo ponto fraco.
- **Electron / Tauri + interface web** — Reaproveitaria a interface no webOS. Mas o vídeo HTML5 do Chromium/WebView2 **não toca boa parte dos streams IPTV** (AC3, MPEG-2, alguns TS). Integrar libmpv por baixo de uma janela web é frágil. Electron ainda consome 150–300 MB só para abrir — contrário ao objetivo de baixo consumo.
- **Kotlin Multiplatform + Compose** — Tecnicamente forte (melhor Android TV, lógica compila para JS). Desktop roda sobre JVM (mais RAM, inicialização mais lenta) e o player no Windows dependeria de VLC. Curva de aprendizado alta para iniciante (Gradle, Kotlin, várias toolchains).
- **Nativo puro** (C#/WinUI, Kotlin, Swift, web) — Melhor desempenho possível, mas são **4 aplicativos diferentes** para manter. Inviável para uma pessoa começando.
- **.NET MAUI** — Sem webOS, Android TV fraco, ecossistema de player limitado.
- **VLC (libVLC)** — Alternativa válida ao libmpv. Escolhemos libmpv por ter integração Flutter mais madura em todas as plataformas desktop/mobile. VLC continua como plano B atrás da interface `PlayerEngine`.
- **Flutter no webOS** — Existe trabalho da LG/comunidade com Flutter em webOS OSE (versão de código aberto), mas **não é um caminho oficial e documentado para apps de TV comerciais na LG Content Store (confirmar)**. Flutter Web dentro do navegador da TV seria pesado e TVs antigas usam versões antigas do Chromium. **Não apostar nisso.**

---

## 4. Estratégia por plataforma

### Windows (1ª versão)
- Flutter Desktop + libmpv. Suporte a Windows 10 e 11 (você usa Windows 10 Pro).
- Interface: barra lateral, atalhos de teclado (setas, PgUp/PgDn para canal, F = tela cheia, M = mudo), clique duplo = tela cheia, rolagem com mouse.
- Distribuição: Microsoft Store (recomendado, dispensa certificado próprio) e/ou instalador próprio assinado.

### Android (celular/tablet)
- Mesmo projeto Flutter, layout por toque (abas inferiores, gestos no player: deslizar para volume/brilho).
- Permissões mínimas: Internet; tráfego HTTP sem criptografia precisa ser liberado (muitos servidores IPTV não usam HTTPS).

### Android TV
- **Mesmo aplicativo Android** (um único pacote na Play Store), com layout de TV detectado automaticamente.
- Requisitos: aparecer no launcher de TV (Leanback), banner 320×180, não exigir tela de toque, navegação 100% por D-pad, botão Voltar sempre funcional.
- Telas próprias de TV: fileiras horizontais estilo "Netflix", foco ampliado com destaque, guia EPG em grade.

### iPhone / iPad
- Mesmo projeto Flutter. iPad com layout de duas colunas.
- Requer **Mac** (ou serviço de compilação em nuvem com macOS) e conta Apple Developer.
- Exige exceção de segurança de rede (ATS) para servidores HTTP, com justificativa na revisão da Apple.
- Picture-in-Picture e AirPlay só funcionam com AVPlayer → mais um motivo para o motor duplo.

### LG webOS
- Aplicativo web empacotado (`.ipk`) criado com as ferramentas oficiais (webOS TV SDK / CLI `ares-*` ou extensão VS Code), testado via Developer Mode na TV.
- Interface leve própria para TV (TypeScript + biblioteca leve de navegação espacial, ou o framework oficial **Enact** da LG — decidir pelo consumo de memória em TV real).
- Lógica: núcleo Dart compilado para JS **ou** porta TypeScript (decidido por teste).
- Player: `<video>` nativo → usa o hardware da TV. `hls.js` como reserva.
- Versão mínima sugerida: **webOS 5 (TVs 2020) ou superior** — a confirmar após testes. TVs mais antigas usam Chromium muito antigo.

---

## 5. Estratégia de reprodução (motores)

Interface única `PlayerEngine` (abrir, tocar, pausar, buscar posição, volume, listar/selecionar faixas de áudio e legenda, eventos: carregando / tocando / erro / fim). Motor escolhido por plataforma **e** por tipo de conteúdo.

| Plataforma | Motor principal | Reserva | HLS | MPEG-TS direto | MKV/MP4 | AC3/E-AC3 | Limitações reais |
|---|---|---|---|---|---|---|---|
| Windows | libmpv | — | ✅ | ✅ | ✅ | ✅ | HEVC por hardware depende da GPU; codec raro → decodificação por CPU |
| Android/TV | libmpv → avaliar Media3 | o outro | ✅ | ✅ | ✅ | Media3: depende do aparelho (passthrough p/ receiver ou extensão FFmpeg) | TV boxes baratas têm pouca RAM e CPU fraca; MPEG-2 por hardware nem sempre existe em celulares |
| iOS/iPad | AVPlayer (HLS) | libmpv | ✅ | ❌ AVPlayer / ✅ libmpv | MP4 ✅ / MKV só libmpv | ✅ dentro de HLS | Sem PiP no libmpv; bateria pior no libmpv; políticas de rede HTTP |
| webOS | `<video>` nativo | hls.js | ✅ | ✅ na maioria dos modelos (confirmar por versão) | depende do modelo | ✅ (hardware da TV) | **Sem libmpv/FFmpeg possível**; suporte varia por ano/modelo; seleção de faixa de áudio/legenda depende da API do sistema |

Comportamentos comuns a todos os motores (implementados no núcleo, não em cada motor):
- **Reconexão**: em TV ao vivo, se travar por X segundos ou cair, reabre o stream com espera crescente (1s, 2s, 4s… até um limite) e mostra "Reconectando…". Em filmes, retoma da posição.
- **Troca rápida de canal**: reaproveitar a instância do player (não destruir e recriar), cancelar o carregamento anterior imediatamente, mostrar nome/logo do canal enquanto carrega.
- **Buffer ajustável** (pequeno para canal ao vivo = troca rápida; maior para filmes = estabilidade).
- **Nada de contornar DRM.** Streams com DRM que o sistema não suporta exibem mensagem clara.

---

## 6. Principais riscos técnicos

| # | Risco | Prob. | Impacto | Mitigação |
|---|---|---|---|---|
| R1 | **Rejeição/remoção nas lojas** por "facilitar pirataria" (Google e Apple já removeram muitos apps IPTV) | Alta | Muito alto | Nenhum conteúdo pré-carregado, nenhuma lista de exemplo, screenshots só com conteúdo próprio/livre, termo de uso claro, nome e descrição sem "IPTV grátis"/"canais"; evitar a marca "Xtream Codes" (empresa encerrada em processo de pirataria em 2019) → usar "login por servidor/usuário/senha" |
| R2 | **webOS não toca algum formato** comum nas listas do usuário | Média | Alto | Teste em TV real logo no início (Fase 1.5); mensagem de "não suportado neste aparelho" |
| R3 | **webOS sem cofre seguro** para senhas em apps web (confirmar) | Alta | Médio | Criptografar com chave derivada do aparelho (proteção parcial, documentada honestamente); opção "não salvar senha" |
| R4 | **CORS/restrições de rede no webOS** ao chamar a API Xtream direto da TV | Média | Alto | Testar no primeiro protótipo webOS; sem servidor intermediário |
| R5 | Senha Xtream **vai na URL** (protocolo do próprio Xtream) e muitos servidores usam **HTTP sem criptografia** | Certa | Médio | Remover credenciais de todos os logs/relatórios de erro; avisar o usuário quando o servidor é HTTP; isso é limitação do servidor, não do app |
| R6 | Manutenção do `media_kit` (pacote Flutter do libmpv) mais lenta que o ideal | Média | Alto | Isolado atrás de `PlayerEngine`; plano B: `fvp`/mdk (licença comercial a verificar) ou VLC; podemos manter um "fork" próprio se necessário |
| R7 | **Licença LGPL** do libmpv/FFmpeg (e GPL se compilado com certas opções) | Média | Alto | Usar builds LGPL, linkagem dinâmica onde possível, créditos e textos de licença no app; no iOS exige atenção especial (confirmar com orientação jurídica antes de vender) |
| R8 | Listas enormes (100k+ itens) e EPG XMLTV de centenas de MB travando o app / estourando memória (crítico em TV) | Alta | Alto | Leitura em fluxo em segundo plano (isolate/Web Worker), gravação direta no banco, janela de EPG limitada (ex.: −1 dia a +3 dias), testes com listas sintéticas gigantes |
| R9 | Vazamento de memória em sessões longas (TV ligada horas) | Média | Alto | Testes de 8h/24h com medição automática de RAM/CPU e registro dos resultados |
| R10 | Anúncios: redes como AdMob proíbem/limitam apps que facilitam conteúdo não autorizado — **banimento afeta a conta inteira** | Alta | Alto | Recomendação: não depender de anúncios (ver seção 10) |
| R11 | iOS exige Mac + US$ 99/ano | Certa | Médio | Deixar iOS por último; avaliar compilação em nuvem |
| R12 | Diferenças de fuso horário/offset no EPG | Alta | Baixo | Tratamento explícito de fuso no leitor XMLTV, testes com fixtures |

### ⚠️ Decisões que dificultariam o webOS (evitar a todo custo)
1. Colocar lógica de negócio dentro de telas Flutter.
2. Usar `dart:io`, `File`, sockets ou plugins nativos dentro do núcleo.
3. Desenhar a experiência assumindo que "tudo toca" (verdade só com libmpv).
4. Carregar lista/EPG inteiros na memória (funciona no PC, quebra na TV).
5. Interface só para mouse (hover, menus de clique direito sem alternativa por teclado).
6. Depender de servidor intermediário (proibido pelo projeto e quebraria o modelo).
7. Assumir que haverá cofre de senha em todas as plataformas.
8. Escolher um modelo de monetização que não exista na LG (ex.: rede de anúncios só mobile).
9. Imagens grandes sem redimensionar (TVs têm pouca memória gráfica para a interface).

---

## 7. Estimativa de complexidade

Escala relativa (1 = simples, 5 = muito complexo). O prazo depende muito do seu tempo disponível e de testes em aparelhos reais; a coluna "esforço relativo" serve para comparar plataformas, **não é promessa de prazo**.

| Plataforma | Complexidade | Esforço relativo | Por quê |
|---|---|---|---|
| Windows (inclui núcleo + todas as funções) | 4 | ██████████ (base: 100%) | É onde se constrói tudo pela primeira vez: núcleo, banco, player, interface, funcionalidades |
| Android (celular) | 2 | ███ (~25–35%) | Reaproveita quase tudo; novo layout por toque, ajustes de player e permissões |
| Android TV | 3 | ████ (~30–40%) | Layout próprio de TV, foco, testes em TV boxes fracas, possível 2º motor (Media3) |
| iPhone / iPad | 3 | ████ (~30–40%) | AVPlayer + motor duplo, exigências Apple, Mac, revisão rigorosa |
| LG webOS | 5 | ████████ (~60–80%) | Interface e player reescritos em web, memória limitada, variações entre versões do webOS, TV física obrigatória |
| Comercialização (todas) | 3 | ████ | Compras nas lojas, contas, políticas, privacidade, materiais de loja |

---

## 8. Estrutura inicial de pastas

```
iptv/
├─ docs/
│  ├─ PLANEJAMENTO.md          ← este documento
│  ├─ PROGRESSO.md             ← registro do que foi feito / o que falta
│  ├─ decisoes/                ← uma nota por decisão técnica (ADR)
│  └─ testes/                  ← resultados de testes de memória, CPU, estabilidade
├─ packages/
│  ├─ iptv_core/               ← Dart puro (compila também para JS)
│  │  ├─ lib/src/models/       ← Canal, Filme, Série, Episódio, Programa…
│  │  ├─ lib/src/m3u/          ← leitor M3U/M3U8 em fluxo
│  │  ├─ lib/src/xtream/       ← cliente da API Xtream
│  │  ├─ lib/src/epg/          ← leitor XMLTV
│  │  ├─ lib/src/library/      ← favoritos, histórico, continuar assistindo, busca
│  │  ├─ lib/src/ports/        ← interfaces: Storage, SecretVault, HttpClient, PlayerEngine
│  │  └─ test/
│  ├─ iptv_data/               ← implementação SQLite (drift) das interfaces de armazenamento
│  ├─ iptv_player/             ← PlayerEngine + motores (mpv, media3, avplayer)
│  └─ iptv_ui/                 ← tema escuro, cores, tipografia, componentes com foco
├─ apps/
│  ├─ flutter_app/             ← app único: Windows, Android, Android TV, iOS
│  │  ├─ lib/app/              ← inicialização, rotas, tema
│  │  ├─ lib/features/         ← sources (login/listas), live, movies, series, epg,
│  │  │                           player, search, favorites, settings
│  │  ├─ lib/layouts/          ← desktop / mobile / tv
│  │  ├─ windows/ android/ ios/
│  │  └─ test/
│  └─ webos/                   ← (Fase 6) app web TypeScript para LG
├─ shared/
│  ├─ fixtures/                ← listas M3U, respostas Xtream e XMLTV SINTÉTICAS (sem conteúdo real nem senhas)
│  └─ design-tokens/           ← cores/espaçamentos em JSON, usados por Flutter e webOS
├─ tools/                      ← gerador de listas gigantes, scripts de medição de RAM/CPU
├─ .gitignore                  ← bloqueia arquivos de senha, listas reais, builds
└─ README.md
```

Regra: **listas reais, senhas e URLs da sua assinatura nunca entram no repositório.** Para testes reais, ficam num arquivo local ignorado pelo Git.

---

## 9. Planejamento detalhado das etapas

Cada etapa termina com **critérios de aceite** testados. Não avançamos com falhas conhecidas sem registrá-las.

### Fase 1 — Planejamento ✅ (este documento) → aguarda aprovação

### Fase 1.5 — Preparação e testes de viabilidade (novo, recomendado)
Objetivo: eliminar os maiores riscos **antes** de construir o app.
1. Instalar ferramentas no Windows (com sua autorização a cada passo): Git, Flutter SDK, Visual Studio 2022 Build Tools com "Desenvolvimento para desktop com C++", VS Code. Nada além disso.
2. Protótipo descartável: janela Flutter tocando 3 streams (HLS público de teste, um MPEG-TS, um canal da sua assinatura) com libmpv; medir RAM/CPU.
3. Gerar lista M3U sintética de 100.000 itens e medir tempo de leitura e memória.
4. Compilar um trecho do núcleo para JavaScript (prova de que o webOS poderá reaproveitá-lo).
5. **Se você tiver TV LG**: ativar Developer Mode, instalar um "olá mundo" que toca um stream da sua lista e chama a API Xtream (testa R2 e R4).
- Aceite: os 3 streams tocam no Windows; 100k itens leem sem travar a interface; núcleo compila para JS; (opcional) TV toca stream.

### Fase 2 — Versão Windows (base)
- 2.1 Estrutura do monorepo, Git, testes automáticos, regra "núcleo compila para JS".
- 2.2 Modelos + leitor M3U (URL e arquivo local, categorias, `tvg-logo`, `tvg-id`, `group-title`) com testes.
- 2.3 Cliente Xtream (autenticação, categorias, ao vivo, filmes, séries, info de série, EPG curto) com testes usando respostas sintéticas.
- 2.4 Banco SQLite + cofre de senhas + tela "Adicionar fonte" (M3U ou servidor/usuário/senha), edição e remoção.
- 2.5 Player: `PlayerEngine` + motor libmpv; tela cheia, volume, áudio, legendas, carregando, erros, reconexão.
- 2.6 Interface base escura, navegação por mouse **e** teclado.
- Aceite: com sua assinatura real, adicionar fonte, navegar categorias, tocar canal, trocar canal, trocar áudio/legenda.

### Fase 3 — Funcionalidades
- TV ao vivo com categorias, logos, troca rápida, mini-guia (agora/próximo).
- EPG: Xtream e XMLTV (URL `url-tvg` da M3U), grade de programação.
- Filmes: catálogo com capas, sinopse, "continuar assistindo".
- Séries: temporadas, episódios, "continuar do último episódio".
- Favoritos, histórico, pesquisa instantânea (FTS5), atualização manual e automática das listas.
- Aceite: cada função testada com a assinatura real e com fixtures; nada só "visual".

### Fase 4 — Otimização e estabilidade
- Medições documentadas em `docs/testes/`: RAM em repouso, RAM tocando, CPU tocando (HLS/TS, SD/HD/FHD), tempo de abertura do app, tempo de troca de canal.
- Teste de longa duração: 8h e 24h tocando canal ao vivo, com registro de RAM a cada minuto.
- Listas de 10k / 50k / 100k / 200k itens; EPG grande.
- Simulação de rede ruim (queda e volta da conexão).
- Correção dos problemas e registro de limitações encontradas.

### Fase 5 — Android e Android TV
- Layouts toque e TV, navegação D-pad, banner/Leanback.
- Testar libmpv vs Media3 em aparelhos reais (celular + pelo menos 1 TV box/Google TV) e decidir motor.
- Testes de longa duração na TV.

### Fase 6 — LG webOS
- Decidir: núcleo Dart→JS ou porta TypeScript (com base na Fase 1.5).
- Interface web de TV, player nativo, IndexedDB, limites de memória.
- Testes em TV física; verificar versões de webOS disponíveis (emulador oficial ajuda, mas não substitui TV real).

### Fase 7 — iOS / iPadOS
- AVPlayer + libmpv, layouts iPhone/iPad, ATS, PiP.
- Mac ou compilação em nuvem; TestFlight.

### Fase 8 — Comercialização
- Implementar o modelo aprovado, identidade visual, política de privacidade, termos de uso, páginas das lojas, publicação gradual (testes fechados → produção).

---

## 10. Monetização e publicação

### 10.1 Redes de anúncio por plataforma (não existe uma que sirva para todas)

| Plataforma | Opções realistas | Observação |
|---|---|---|
| Android / Android TV | AdMob, AppLovin, Unity Ads… | Políticas proíbem anúncios em apps que facilitam conteúdo não autorizado; apps IPTV são frequentemente sinalizados. Em TV, anúncios em app são raros e restritos |
| iOS | AdMob, AppLovin… | Exige consentimento ATT para rastreamento; mesma questão de política |
| Windows | **Praticamente nenhuma rede oficial** — o SDK de anúncios da Microsoft para apps foi descontinuado em 2020 | Anúncios no Windows seriam soluções improvisadas |
| webOS | Muito limitadas (LG Ad Solutions é voltada a parceiros; SDKs web de vídeo como Google IMA podem funcionar tecnicamente — confirmar política) | Não planejar receita de anúncios aqui |

### 10.2 Avaliação dos modelos

| Modelo | Viabilidade | Prós | Contras |
|---|---|---|---|
| **A — Grátis com anúncios** | **Baixa** | Fácil de atrair usuários | Risco alto de banimento da conta de anúncios; não funciona no Windows/webOS; contraria a proposta "sem anúncios invasivos"; receita por usuário baixa; exige consentimento (LGPD/GDPR, ATT) |
| **B — Premium (pago)** | **Alta** | Simples, alinhado com privacidade, funciona em todas as lojas via compra no app | Menos downloads se o app inteiro for pago |
| **C — Híbrido** | Média-baixa | Maior receita potencial | Soma a complexidade e os riscos de A e B |

**Recomendação: variante de B — "Freemium sem anúncios"**: app grátis e totalmente funcional no essencial; **Premium** (compra única ou assinatura barata) libera extras reais, por exemplo: várias listas simultâneas, EPG completo em grade, gravação de histórico ilimitada, perfis, temas, PiP, sincronização futura. Anúncios, se um dia existirem, só em área não intrusiva e só nas plataformas onde a política permitir.

Pontos importantes:
- Apple e Google **exigem** o sistema de pagamento delas para desbloqueios digitais (comissão de 15% para pequenos desenvolvedores nos programas de redução, 30% padrão — confirmar). Microsoft Store permite sistema próprio para apps (não jogos).
- Uma compra Premium valendo em *todas* as plataformas exige um sistema de contas próprio (pequeno servidor de licenças). Isso fica para depois; começamos com compra por loja.

### 10.3 Publicação nas lojas (valores e regras a confirmar na Fase 8)

| Loja | Custo de cadastro | Exigências principais |
|---|---|---|
| Google Play (Android + Android TV) | US$ 25, pagamento único | Verificação de identidade; contas pessoais novas precisam de **teste fechado com 12+ testadores por 14 dias** antes da produção; formulário "Segurança dos dados"; política de privacidade; TV passa por revisão de qualidade separada |
| Apple App Store (iPhone/iPad) | US$ 99 por ano | Mac/Xcode; "rótulos de privacidade"; justificativa de HTTP (ATS); revisão rigorosa para apps IPTV; contas de demonstração podem ser solicitadas pelo revisor (fornecer conteúdo próprio/livre) |
| LG Content Store | Cadastro no LG Seller Lounge (gratuito — confirmar) | Revisão de QA funcional e de conteúdo, requisitos de navegação por controle, política de privacidade; disponibilidade de apps pagos varia por país (confirmar Brasil) |
| Windows — Microsoft Store | Gratuito para pessoa física desde 2025 (confirmar) | Empacotamento MSIX, política de privacidade, certificação |
| Windows — distribuição direta | Certificado de assinatura de código (assinatura mensal em nuvem ou certificado anual) | Sem assinatura, o Windows mostra alerta "SmartScreen" assustando usuários |

**Privacidade (todas as lojas):** política publicada, coleta mínima (idealmente nenhuma), sem rastreamento, LGPD/GDPR. Relatórios de falha (se houver) sem senhas/URLs e com consentimento.

**Nenhuma aprovação é garantida.** O risco R1 é o maior risco comercial do projeto.

---

## 11. Respostas recebidas (10/11/2026)

| # | Resposta | Consequência |
|---|---|---|
| 1 | Arquitetura aprovada. Tem TV LG, modelo desconhecido | Descobrir modelo/versão webOS (Configurações → Suporte → Informações da TV) |
| 2 | Celular Android (sem Android TV) | Android TV testado no emulador; antes de publicar para TV, testar em um aparelho real (ex.: Google TV barato) |
| 3 | Tem iPhone, sem Mac | Fase 7 exigirá Mac ou compilação em nuvem |
| 4 | Tem assinatura autorizada | Usada só em arquivo local fora do Git |
| 5 | Instalações autorizadas | Git (já existia), VS Code, Build Tools C++, Flutter |
| 6 | Mover projeto | Projeto agora em `C:\dev\iptv`; Flutter em `C:\dev\flutter` |

## 11.1 Perguntas originais

1. Você aprova **Flutter + libmpv** como base, e webOS como app web separado?
2. Você tem uma **TV LG**? Qual modelo/ano (para saber a versão do webOS)?
3. Tem aparelho **Android TV / Google TV** e celular Android para testes?
4. Tem **Mac / iPhone**? (só relevante na Fase 7)
5. Tem uma **assinatura IPTV autorizada** (M3U e/ou servidor/usuário/senha) para os testes reais?
6. Autoriza, na Fase 1.5, a instalação de: Git, Flutter SDK, Visual Studio Build Tools (C++), VS Code? (Cada instalação será explicada antes.)
7. Prefere manter o projeto em `Downloads\iptv` ou mover para uma pasta fixa (ex.: `C:\dev\iptv`)? Pastas como Downloads às vezes são limpas automaticamente.
