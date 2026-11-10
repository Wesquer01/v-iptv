# Teste com assinatura real (Xtream) — Windows / libmpv

- Data: 10/11/2026 · Executado pelo usuário com `spikes/player_spike/teste_real.ps1` (modo Xtream)
- Resumo mascarado em `spikes/player_spike/private/RESUMO_PARA_CLAUDE.txt` (pasta privada, fora do Git)
- Servidor, usuário e senha **não** são registrados neste documento.
- Máquina: a mesma dos outros testes (2 núcleos, 3,5 GB RAM, Intel HD antiga)

## Observação prévia
O link M3U (`get.php`) do provedor retornou **erro 522** (Cloudflare não alcançou o servidor de origem).
O login Xtream, em outro endereço, funcionou. → O app precisa tratar 52x com mensagem clara ("servidor do
provedor não respondeu") e oferecer o modo Xtream como principal.

## API Xtream
| Etapa | Tempo | Tamanho | Itens |
|---|---|---|---|
| Login (`player_api.php`) | 1,1 s | <1 KB | conta ativa, 2 conexões permitidas, fuso America/Sao_Paulo, formatos m3u8/ts/rtmp |
| Categorias ao vivo | 0,1 s | 4 KB | 50 |
| Canais ao vivo | 2,5 s | 650 KB | 2.094 |
| Filmes (`get_vod_streams`, tudo de uma vez) | **118 s** | **35 MB** | 44.474 |
| Séries (`get_series`) | 29 s | 8,5 MB | 9.297 |

→ TV ao vivo carrega rápido. **Filmes/séries completos são pesados demais para carregar de uma vez**
(ver decisão 0002). Nomes de categoria contêm emojis e bandeiras (🧸, 🇵🇹) → a interface precisa de fonte com emoji.

## Reprodução (canais ao vivo reais, 720p H.264)
| Canal | Formato | Abertura até 1º quadro | Quadros perdidos (20 s) | Áudio |
|---|---|---|---|---|
| Canal infantil 24h (23,976 fps) | TS | 3,4 s | 5 | AAC pt ✅ |
| Canal anime 24h (23,976 fps) | TS | 4,5 s | 2 | AAC pt ✅ |
| Canal de TV portuguesa (50 fps) | TS | 5,5 s | **514** | **❌ nenhuma faixa detectada** |
| Canal infantil 24h (mesmo do 1º) | **HLS** | **2,0 s** | 0 | AAC ✅ |

**Troca de canal** (TS ↔ TS, 6 trocas): 1079, 1162, 1019, 1193, 1991, 1040 ms → **média 1,25 s**.
(Com os streams públicos de teste no exterior a média era 7–8 s: o gargalo era a rede/servidor de teste.)

HLS no canal real: abriu mais rápido que TS (2,0 s vs 3,4 s) e o servidor entregou ~28 s de buffer.

## CPU e memória
- Tocando 720p: CPU **~28–45 %** da máquina; memória **~230–245 MB**.
- Após parar: 157 MB; ao fechar o teste, 90 MB.
- Canal 50 fps: esta máquina não sustenta 50/60 fps pela rota atual (cópia da GPU + Flutter) — mesmo achado do teste anterior.

## Problemas a investigar
1. **Canal sem áudio detectado (50 fps, TV portuguesa).** Hipóteses (não confirmadas): o áudio aparece no
   stream depois do tempo de análise do FFmpeg; ou o canal usa um formato/configuração de áudio diferente.
   Próximo passo: abrir o canal no modo interativo e verificar se há som; repetir com análise mais longa.
2. **50/60 fps com quadros perdidos** nesta máquina. Investigar na Fase 4 (modo de decodificação, rota de renderização).
3. Memória após parar o vídeo não volta ao nível inicial imediatamente → confirmar com teste longo.

## Conclusões
- libmpv + Flutter tocou canais reais da assinatura com abertura de 2–5 s e **troca em ~1,25 s** num PC fraco.
- **HLS foi melhor que TS** neste provedor → testar mais canais antes de definir o formato padrão.
- O plano de usar a API Xtream como caminho principal está validado; o catálogo de filmes exige carga sob demanda.
