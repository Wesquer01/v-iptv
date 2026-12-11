# Decisão 0004 — Busca global (lupa) em TV ao vivo, Filmes e Séries

- Data: 11/12/2026 · Status: aceita
- Pedido do usuário: achar "One Piece" digitando o nome, sem saber em qual categoria está.

## Contexto
- TV ao vivo: a lista completa de canais já está no aparelho (cópia local, decisão 0003). Basta buscar nela.
- Filmes e séries: o app só baixa a categoria aberta (decisão 0002), porque o catálogo inteiro de uma vez custou
  35 MB / 118 s (44.474 filmes) no teste real. A busca precisa de todos os nomes.
- A TV LG (webOS 6) tem pouca memória: um JSON de 35 MB de uma vez não é aceitável.

## Decisão
- Toda a lógica fica no núcleo (`packages/iptv_core/lib/src/search/`), em Dart puro, testada no Windows e em
  JavaScript: o mesmo código serve para Windows, Android e a TV LG.
- **Comparação**: `searchKey` deixa o texto em minúsculas, sem acento e sem pontuação. Um item aparece se o nome
  tiver **todas** as palavras digitadas, em qualquer ordem. Ordem dos resultados: nome igual → começa com o
  digitado → palavras inteiras → o resto; empate: nome mais curto e depois alfabético. Até 200 resultados.
- **Índice de filmes/séries** (`SearchIndexer`):
  - Na primeira busca, pede as categorias **uma a uma, 3 ao mesmo tempo**, guardando só o essencial de cada item
    (`SearchEntry`: id, nome, capa, nota, categoria, extensão do arquivo). O mesmo filme em várias categorias
    entra uma vez.
  - Os resultados aparecem **enquanto monta**, com "procurando em X de Y categorias".
  - Pronto, é **salvo no aparelho** (`SearchIndexStore`; SQLite no Windows/Android, IndexedDB na TV). As
    próximas buscas são instantâneas.
  - Depois de **24 h**, ao abrir de novo, usa o salvo na hora e refaz em segundo plano, trocando só ao terminar.
  - Categoria que falhar: usa as outras e marca o índice como incompleto (refaz na próxima vez). Se tudo falhar
    (ex.: sem internet), mantém o índice antigo e mostra o aviso.
  - Sair da tela de busca interrompe a montagem (não fica baixando à toa).
- **Privacidade**: o índice não guarda usuário, senha nem URL de reprodução (teste automático confere).

## Consequências
- A primeira busca em filmes demora mais ou menos o mesmo que baixar tudo (o servidor é o gargalo), mas os
  resultados vão aparecendo e a memória fica baixa (uma categoria por vez). Estimativa do índice salvo: ~5 MB
  para 44 mil filmes.
- Itens novos no servidor aparecem na busca em até 24 h (ou ao abrir a categoria normalmente).
- Listas M3U (sem Xtream): ficam para depois; a busca pode usar a lista já carregada, sem índice.
