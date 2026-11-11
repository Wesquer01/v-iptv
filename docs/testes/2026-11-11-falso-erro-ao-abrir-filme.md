# Bug: "Não foi possível abrir o canal." com o filme tocando normalmente

- Data: 11/11/2026 · Relatado pelo usuário (assinatura real): acontecia em **todo** filme/episódio;
  sumia depois de clicar algumas vezes em "Tentar de novo". Canais ao vivo não apresentavam o problema.
- Ferramenta de diagnóstico: `apps/flutter_app/tool/diag_engine_main.dart` — usa o **motor real** (libmpv)
  com um vídeo **público** de teste (sem credenciais) e grava a ordem dos eventos em `diag_engine.log`.

## Causa (comprovada no diagnóstico)
O motor tratava `idle-active = yes` ("mpv ocioso") como falha de abertura. Mas o diagnóstico mostrou dois "yes"
que NÃO são falha:
1. **Aviso inicial:** ao começar a observar a propriedade, o media_kit entrega o valor atual ("yes") de forma
   assíncrona, ~600 ms depois. Em filmes, o vídeo é aberto imediatamente → esse aviso chegava **depois** do
   open() e virava "falha". Em canais ao vivo, o app primeiro baixa a playlist HLS (algumas centenas de ms),
   então o aviso chegava antes do open() e era ignorado — por isso só filmes/episódios tinham o problema.
2. **Troca de vídeo:** ao abrir outro vídeo com o motor já em uso, o mpv fica ocioso por um instante
   (yes → no em ~5 ms). Por isso "Tentar de novo" às vezes falhava de novo.

O diagnóstico revelou ainda dois problemas que não apareciam para o usuário:
3. **"Tocando" falso:** o media_kit marca playing=true logo no início, antes de carregar nada; e, ao trocar de
   vídeo, a posição do vídeo **anterior** continua avançando por ~100 ms. Resultado: o motor dizia "tocando"
   ~100 ms após abrir — escondia o "Abrindo…" cedo demais e **desligava o vigia de abertura lenta**.
4. Com conexão recusada, o mpv não volta ao ócio nem emite erro (continua tentando).

## Correção
- Falha de abertura = mpv **começa** o vídeo pedido (`idle-active = no` depois do open) e **depois** volta a
  ficar ocioso (`yes`).
- "Tocando" = playing **e** uma posição nova chegou depois que o mpv começou o vídeo novo (diferente da posição
  no momento da troca).
- Controle (proteção extra): se o vídeo começar a tocar depois de declarado "falhou", o erro some da tela.

## Resultado do diagnóstico depois da correção (2 execuções, mesmos resultados)
| Cenário | Antes | Depois |
|---|---|---|
| A — filme aberto imediatamente | **erro falso** em 0,6 s | tocando em 1,7–2,9 s, sem erro |
| B — abrir de novo (motor em uso) | **erro falso** | tocando em ~1,0–1,3 s, sem erro |
| C — conexão recusada | "tocando" falso | fica "Abrindo…" → vigia de 25 s do controle declara a falha |
| C2 — 404 | — | **erro real em 0,4 s** |
| D — vídeo bom depois de falha | — | tocando em ~1 s |
| Fim de arquivo (vídeo de 10 s) | — | "terminou" detectado |

## Confirmação
- 11/11/2026 — usuário testou filmes e episódios reais com a correção: **a mensagem não aparece mais**.

## Pendente
- Falha por conexão recusada leva 25 s para aparecer (limite do sinal do mpv); aceitável por ora.
