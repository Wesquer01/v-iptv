# Teste de viabilidade: player libmpv (media_kit) no Windows

- Data: 10/11/2026
- Código: `spikes/player_spike` (protótipo descartável) · medição: `spikes/player_spike/run_measure.ps1`
- Versões: Flutter 3.47.9 · media_kit 1.2.6 · media_kit_video 2.0.1 · media_kit_libs_video 1.0.7
- Build: release. Pasta do executável: 73 MB (libmpv-2.dll = 28 MB)

## Máquina de teste (pior caso realista)
- CPU de 2 núcleos (sem hyper-threading), 3,5 GB de RAM, Intel HD Graphics (driver de 2016), Windows 10 Pro 22H2
- Internet instável: de ~2,2 MB/s a < 0,1 MB/s durante a sessão

## Resultados

### Compatibilidade de formatos
| Stream | Resultado |
|---|---|
| HLS master com 5 qualidades, segmentos TS (Mux) | ✅ toca, mas **50 s** até a imagem |
| HLS master com 30 variantes fMP4 (Apple) | ❌ falhou: FFmpeg sondou todas as variantes (~45 s) e o servidor derrubou a conexão TLS |
| HLS master TS com faixas de áudio/legenda alternativas (Apple bipbop) | ❌ falhou (mesmo motivo; erro ao abrir legenda WebVTT) |
| MPEG-TS direto (arquivo .ts) | ✅ ~9,5–12 s até a imagem |
| HLS variante única 720p60 (Mux) | ✅ ~10 s |
| HLS variante única 540p30 com legenda (Apple gear3) | ✅ ~9,5 s, 1 faixa de legenda detectada |

Decodificação por hardware: ativa (`d3d11va-copy`). O modo sem cópia (`d3d11va`) não funciona nesta GPU/driver com a renderização do media_kit ("Could not create device"); o modo cópia custa CPU.

### Troca de canal (6 trocas entre as 2 variantes únicas)
| Perfil mpv | Tempos (ms) | Média |
|---|---|---|
| A — padrão | 5291, 6156, 8813, 9688, 6702, 9319 | 7,7 s |
| B — análise FFmpeg curta (0,5 s / 500 KB) | 12155, 9876, 5418, 6548, 8521, 8588 | 8,5 s |
| C — B + `probe-info=nostreams` | 6568, 7598, 7607, 7566, 8275, 6617 | 7,4 s |

Linha do tempo de uma troca (log do mpv): fechar canal anterior ~0,9 s · baixar playlist ~0,6 s · abrir HLS/TLS ~1 s · **baixar/analisar 2 segmentos de 10 s ~3,8 s** · configurar imagem ~0,6 s.

### CPU e memória (processo inteiro, % da máquina de 2 núcleos)
| Situação | CPU média | Memória (Working Set) |
|---|---|---|
| App aberto, sem vídeo | ~0–1 % | ~40–60 MB |
| TS 720p60 tocando | ~26 % | até ~185 MB |
| HLS 720p60 tocando | ~43 % | ~227 MB |
| HLS 540p30 tocando | ~43 % | ~165–230 MB |
| Depois de parar o vídeo | — | ~165–190 MB (memória não volta ao inicial) |

Quadros descartados: 260–301 em 15 s de vídeo 720p **60 fps**; 17 em 540p **30 fps** → esta máquina não sustenta 60 fps pela rota de renderização atual.

## Conclusões
1. **libmpv é viável no Windows**: tocou HLS (TS), MPEG-TS direto e legendas, com aceleração de hardware, sem travar ou fechar sozinho.
2. **Achado importante:** passar uma playlist HLS *master* direto ao libmpv é muito lento (o FFmpeg sonda todas as qualidades). → **Decisão: o app lerá a playlist master e entregará ao player apenas uma variante** (ver `docs/decisoes/0001-hls-master-resolvido-pelo-app.md`).
3. Ajustes de sondagem do FFmpeg (perfis B/C) **não mostraram ganho mensurável** nesta rede; a troca de canal aqui é limitada pela internet e pelos segmentos de 10 s dos streams de teste. **Precisa ser medido com canais reais da assinatura** antes de qualquer conclusão sobre tempo de troca.
4. CPU de ~43 % praticamente igual em 540p30 e 720p60 sugere um **custo fixo de renderização** (cópia da GPU + composição do Flutter). Investigar na Fase 4.
5. Memória após parar o vídeo não volta ao nível inicial (~+120 MB). Pode ser cache normal ou vazamento — **verificar com teste longo (soak)** antes de afirmar qualquer coisa.

## Pendências deste teste
- [ ] Repetir com 2–3 canais reais (arquivo `local_streams.txt`, ignorado pelo Git).
- [ ] Testar HLS fMP4 em variante única.
- [ ] Teste longo: `--soak=60 --stream=N` (1 h) e depois 8 h.
- [ ] Medir em uma máquina mais comum (4+ núcleos), se possível, para separar limitação do hardware.
