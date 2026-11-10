# Teste de viabilidade: leitor M3U em Dart puro (Windows) e compilado para JavaScript

- Data: 10/11/2026
- Código: `spikes/core_spike` (protótipo; o leitor `lib/m3u.dart` é candidato a ir para o `iptv_core`)
- Versões: Dart 3.13.7 (Flutter 3.47.9) · Node.js 24.22.0
- Máquina: a mesma do teste do player (2 núcleos, 3,5 GB RAM) — resultados variam ±40% entre execuções nela

## O que foi construído
- `lib/m3u.dart`: leitor M3U em fluxo, Dart puro (sem `dart:io`/Flutter). Lê cabeçalho (`url-tvg`/`x-tvg-url`),
  `#EXTINF` com atributos (`tvg-id`, `tvg-name`, `tvg-logo`, `group-title`, outros preservados), `#EXTGRP`,
  BOM, CRLF, maiúsc./minúsc., UTF-8 inválido; detecta ao vivo/filme/série pela URL; conta problemas sem quebrar.
- `lib/synthetic.dart`: gerador de listas falsas (example.invalid), determinístico.
- `test/m3u_test.dart`: **9 testes, todos passando** (inclui vírgula dentro de aspas, item sem URL,
  URL sem item, leitura em fluxo cortando UTF-8 ao meio = mesmo resultado da leitura em memória).
- `bin/bench.dart`: medição no Windows (compilado nativo AOT). `web/main.dart` + `web/node_bench.js`: medição em JS.

## Resultados — Windows (executável nativo)
| Lista | Arquivo | Tempo (fluxo) | Memória pico (fluxo) | Memória pico (tudo guardado em lista) |
|---|---|---|---|---|
| 100.000 itens | 25 MB | 2,4–3,3 s | 15–22 MB | 57 MB |
| 200.000 itens | 51 MB | 4,9–9,0 s | 16–21 MB | 69 MB |

Primeiro item disponível em 2–6 ms (a interface pode começar a mostrar enquanto o resto carrega).
Otimização aplicada durante o teste: comparar códigos de caractere em vez de criar textos de 1 letra →
100k de 3,2 s para 2,4 s; 200k de 8,6 s para 4,9 s (mesma lista, mesma máquina).

## Resultados — JavaScript (dart2js -O2, rodando no Node.js / motor V8, o mesmo do Chromium)
- Tamanho do núcleo compilado: **114 KB**.
- Chamada a partir de JavaScript comum funcionou (`iptvParseM3u(texto)` → JSON).
| Lista | Tempo de leitura | Igual ao Windows? |
|---|---|---|
| 100.000 itens | 10,7 s | ✅ mesmos itens, grupos, tipos e soma de verificação (428643121) |
| 200.000 itens | 18,7–19,0 s | ✅ idem (887272231) |

JavaScript foi **~3x mais lento** que o nativo nesta máquina.

## Problema real encontrado (e corrigido)
O primeiro teste em JS deu resultados diferentes do Windows (79 grupos em vez de 240). Causa: o gerador de
números usava multiplicações acima de 2^53. No Windows o Dart usa inteiros de 64 bits; em JavaScript todo
número é double e perde precisão acima de 2^53. Corrigido o gerador; o leitor M3U em si estava correto.
→ **Nova regra do núcleo: nenhuma aritmética inteira acima de 2^53** (IDs grandes, hashes, operações de bits).
Os testes automáticos do núcleo deverão rodar também compilados para JS para pegar isso cedo.

## Conclusões
1. **O núcleo em Dart puro pode ser reaproveitado no webOS** (compila, roda e dá resultado idêntico).
   Isso valida a decisão de arquitetura; a alternativa de reescrever em TypeScript fica como plano B.
2. Leitura em fluxo mantém a memória constante (~15–22 MB) mesmo com 200 mil itens → adequado para TV.
3. No webOS a leitura de listas M3U gigantes será lenta (estimativa: bem mais que os 10–19 s do Node, pois a CPU
   de TV é mais fraca — **não medido ainda**). Mitigação planejada: rodar em Web Worker com barra de progresso,
   gravar em lotes, e para contas Xtream usar a API JSON por categoria em vez da M3U completa.
4. O próximo gargalo provável é a **gravação no banco** (não medida aqui) — medir na Fase 2 com SQLite.

## Não testado / pendências
- [ ] Navegador real (Chromium/Edge) e a TV LG — a ferramenta de navegador desta sessão só lê a configuração
      da pasta inicial; `web/bench.html` + `node web/serve.js` (porta 8766) ficaram prontos para rodar manualmente.
- [ ] Listas reais (formatos "estranhos" que os geradores sintéticos não cobrem).
- [ ] Gravação em SQLite e busca (FTS5).
