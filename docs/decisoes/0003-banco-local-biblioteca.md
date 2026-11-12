# Decisão 0003 — Banco local da biblioteca pessoal (favoritos, histórico, continuar assistindo)

- Data: 11/11/2026 · Status: aceita

## Contexto
O planejamento previa SQLite via drift (seção 4) e um pacote `iptv_data` separado do núcleo (seção 7).
Esta etapa precisa guardar favoritos, histórico e a posição de filmes e episódios entre sessões.

## Decisão
1. **As regras ficam no núcleo** (`iptv_core/lib/src/library/`, Dart puro, testadas também em JavaScript):
   - quando um item conta como terminado: faltam menos de 90 s ou passou de 95 %;
   - de onde retomar: a posição salva menos 5 s; abaixo de 30 s começa do início;
   - o que entra em "continuar assistindo": filmes começados e só o último episódio de cada série;
   - a gravação periódica: na abertura, a cada 15 s e ao sair ou trocar de item. Erros de gravação nunca
     param o vídeo.
2. **O núcleo define a porta `LibraryStore`.** Há duas implementações:
   - `InMemoryLibraryStore`, para testes;
   - `LibraryDatabase` (pacote `iptv_data`), com SQLite via drift.
   O webOS terá a sua própria implementação depois, com IndexedDB ou drift web.
3. **drift com SQL escrito à mão, sem geração de código.** São só 2 tabelas, então o projeto fica sem
   `build_runner` (a análise já é lenta nesta máquina). O drift roda o SQLite em outra thread, e a tela nunca
   espera o banco. As migrações são uma lista de passos numerados; um passo já publicado nunca muda.
4. **WAL + `synchronous=NORMAL`.** Medido em 11/11/2026: sem isso, 1000 gravações levaram mais de 30 s
   (o teste estourou o tempo); com isso, 2,5 s, ou seja 2,5 ms por gravação. O custo: numa queda de energia,
   podem se perder só as gravações mais recentes.
5. **Privacidade:** o banco guarda só ids, nomes, capas, posições e a extensão do arquivo. **Nunca guarda a
   URL de reprodução**, porque as URLs Xtream contêm usuário e senha. A URL é montada na hora, a partir do id.
6. Tudo fica separado por assinatura (`source_id`). Remover uma assinatura apaga os dados dela.

## Consequências
- O mesmo conjunto de testes roda sobre a versão em memória e sobre o SQLite, e as duas se comportam igual.
- Ainda fora desta etapa: a cópia local das listas de canais para abrir o app na hora. Vai entrar como novas
  tabelas, num passo de migração v2.

## Complemento (12/11/2026): cópia local da lista de TV ao vivo (banco v2)
- **Na abertura,** o app mostra na hora a lista salva e busca a atual no servidor por trás. Quando ela chega,
  troca a da tela e é salva no lugar da antiga. Sem internet ou com o servidor fora, continua com a salva e
  mostra um aviso com a data dela. Sem lista salva e sem servidor, mostra o erro de antes.
- **Regra no núcleo:** `LiveCatalogLoader` e a porta `CatalogCacheStore`. Defeito na cópia local nunca
  impede abrir pela rede.
- **No banco (v2):** as tabelas `catalog_meta`, `live_categories` e `live_streams`, com uma linha por canal e
  na ordem do servidor (pronto para pesquisa e paginação no futuro). Tudo é gravado num lote só.
- **Medido:** 100.000 canais levam 2,9 s para gravar e 1,9 s para ler, num arquivo de 11 MB. Isso roda em
  outra thread, sem travar a tela.
- **Privacidade:** a situação da conta é gravada só com os campos normalizados (status, vencimento, conexões,
  formatos, fuso), sem a resposta bruta do login, que contém usuário e senha. Um teste procura essas palavras
  dentro do arquivo do banco.
- **Banco v1 → v2:** testado com um banco criado como a versão 1 deixava; os favoritos foram mantidos.
- **Ainda não:** listas de filmes e séries. Elas continuam sob demanda, com cache só em memória (decisão 0002).
