# Ajuste do buffer e da decodificação de vídeo — Windows — 12/11/2026

**Ferramenta:** `apps/flutter_app/tool/diag_tuning_main.dart`, uma configuração por processo. As médias
ignoram o primeiro minuto. Rodado por mim, só com vídeos públicos (Mux e Apple), sem a assinatura.
**Máquina:** a mesma do teste de 10/11: 2 núcleos, Intel HD Graphics com driver de 2016, 3,5 GB de RAM.
Pior caso realista.

**Ponto de partida, lido no código do media_kit 1.2.6:**
- No Windows já se usa `hwdec=auto`, que nesta máquina vira `d3d11va-copy`: a placa decodifica e cada quadro
  é copiado de volta para a memória.
- `bufferSize` vale tanto para o buffer à frente quanto para o de trás. Com 32 MB, são **64 MB** de cache.

## Rodada 1 — vídeo 1080p a 60 quadros/s, 3 min cada
| Config. | Decodificação | Buffer (frente+trás) | Memória privada | CPU (máquina) | Quadros perdidos/s |
|---|---|---|---|---|---|
| A (atual) | placa (d3d11va-copy) | 32+32 MB | 373 MB | 22,8 % | ~44 |
| B | processador | 32+32 MB | 276 MB | **74,9 %** | ~32 |
| C | placa | **16+4 MB** | **327 MB** | 21,8 % | ~44 |
| D | placa | 8+2 MB | 315 MB | 22,3 % | ~44 |
| E | placa, imagem em 720p | 32+32 MB | 374 MB | 21,9 % | ~44 |

- **Buffer:** 16+4 MB economiza **46 MB** com a mesma CPU e manteve 5–20 s de vídeo guardado. 8+2 MB
  economiza só mais 12 MB e às vezes ficou com 0,3 s guardado, o que é arriscado com internet instável.
- **Desenhar a imagem menor (720p) não ajudou** em nada.

## Rodada 2 — com buffer 16+4 MB, 2 min cada
| Config. | Vídeo | Decodificação | Memória | CPU | Quadros mostrados |
|---|---|---|---|---|---|
| F | 720p 60 fps | placa (d3d11va-copy) | 233 MB | 33,3 % | ~24 de 60/s |
| G | 1080p 60 fps | `d3d11va` (sem cópia) | — | — | **não funciona** nesta placa: caiu para o processador |
| H | 1080p 60 fps | `dxva2-copy` | 372 MB | 43,2 % | ~26 de 60/s (pior que d3d11va-copy) |
| I | **1080p 30 fps** | placa (d3d11va-copy) | 322 MB | 27,3 % | **~18 de 30/s** |
| J | **1080p 30 fps** | processador | **213 MB** | 48,0 % | **~26 de 30/s** |

## Conclusões
1. **Buffer 16 MB à frente + 4 MB para trás: aplicado no app.** O ganho é claro e não tem efeito colateral
   medido.
2. **Achado importante:** nesta máquina, a decodificação pela placa **economiza CPU, mas deixa a imagem
   menos fluida.**
   - Num vídeo 1080p a 30 quadros/s, que é o caso da maioria dos canais, a placa mostrou ~18 quadros por
     segundo e o processador ~26.
   - A causa provável é a cópia de cada quadro da placa de volta para a memória (`-copy`). O modo sem cópia
     não funciona com este driver.
   - O processador também usa **~110 MB a menos de memória.**
3. **Isso depende do computador.** Num PC mais novo ou numa TV, com decodificador dedicado, a placa
   costuma ser a melhor opção. Por isso o certo é uma **opção nas configurações**, e não trocar o padrão
   para todo mundo com base num PC antigo. **Feita em 12/11/2026:** Configurações → Decodificação de vídeo,
   com o padrão na placa de vídeo. **O usuário comparou num canal real e o "Processador" ficou mais fluido
   neste PC**, o que confirma a medição.
4. **Fluidez em 60 quadros/s:** esta máquina não sustenta 60 quadros/s em nenhum modo. Isso já tinha sido
   visto em 10/11.

## Limites
- Quadros perdidos = `frame-drop-count` + `decoder-frame-drop-count` do mpv, que inclui a abertura do vídeo.
  Os valores por segundo são aproximados.
- Os vídeos são públicos; o perfil dos canais da assinatura (fps e taxa de dados) pode ser diferente.
