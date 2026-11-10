# Decisão 0001 — O app resolve a playlist HLS "master" antes de chamar o player

- Data: 10/11/2026 · Status: aceita (validar com canais reais)

## Contexto
No teste de viabilidade (`docs/testes/2026-11-10-player-libmpv-windows.md`), entregar uma playlist HLS master
(a que lista várias qualidades) diretamente ao libmpv levou 50 s para mostrar imagem (5 variantes) ou falhou
(30 variantes): o FFmpeg baixa um pedaço de **todas** as variantes antes de começar. A mesma fonte, com apenas
uma variante, abriu em ~10 s.

## Decisão
O núcleo (`iptv_core`) terá um leitor de playlist HLS master. Antes de tocar:
1. Baixa a URL; se for master (`#EXT-X-STREAM-INF`), escolhe uma variante (regra inicial: a maior resolução
   que caiba na tela e na banda medida; configurável pelo usuário).
2. Entrega ao motor de reprodução somente a URL da variante (mais faixas de áudio/legenda alternativas, quando houver).

## Consequências
- Abertura muito mais rápida no libmpv (Windows/Android/iOS).
- A lógica fica no núcleo em Dart puro → reaproveitável no webOS.
- Perde-se a troca automática de qualidade (ABR) do player durante a reprodução; compensar no futuro com
  troca de variante pelo app se a rede piorar. No AVPlayer (iOS) e no webOS, que fazem ABR bem nativamente,
  a master pode ser entregue direto — decidir por plataforma.
