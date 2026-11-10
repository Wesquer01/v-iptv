# Decisão 0002 — Catálogo de filmes e séries carregado sob demanda, por categoria

- Data: 10/11/2026 · Status: aceita

## Contexto
No teste com assinatura real (`docs/testes/2026-11-10-assinatura-real.md`), baixar todos os filmes de uma vez
(`get_vod_streams` sem categoria) levou 118 s e 35 MB (44.474 itens); séries, 29 s e 8,5 MB.
Na TV (pouca memória, CPU fraca) isso seria ainda pior.

## Decisão
- Ao entrar em Filmes/Séries: baixar só as **categorias** (rápido) e, ao abrir uma categoria, só os itens dela
  (`get_vod_streams&category_id=X`, `get_series&category_id=X`).
- Guardar o que foi baixado no banco local com data de atualização; mostrar o cache na hora e atualizar em
  segundo plano.
- Busca global de filmes/séries: usar um índice local montado em segundo plano (com progresso), nunca bloqueando a interface.
- Detalhes (`get_vod_info`, `get_series_info`) só quando o usuário abre o item.

## Consequências
- Abertura de Filmes/Séries em segundos em vez de minutos.
- A busca global só fica completa depois da primeira indexação em segundo plano; a interface deve deixar isso claro.
