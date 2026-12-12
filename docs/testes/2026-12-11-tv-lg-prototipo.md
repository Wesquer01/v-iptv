# Teste na TV LG — protótipo webOS (11/12/2026)

## Aparelho
- LG **50UP7550PSF** (linha 2021). A TV informa **sdkVersion 6.6.0** e firmware 03.60.96. Placa LM21A, conectada por Wi-Fi.
- Instalação via Developer Mode: `ares-setup-device`, `ares-novacom --getkey`, `ares-install`. Tudo funcionou.

## Versão 0.1.0 (só o player nativo: HLS e, se falhasse, TS)
Resultado relatado pelo usuário com a assinatura real:
- **Login Xtream direto da TV funcionou.** O risco **R4** (CORS/rede) não apareceu com este provedor.
- **Canais em HLS (m3u8): geralmente abrem.**
- **Alguns canais não abrem.** Nesses, a barra de baixo mostrava **MPEG-TS**. Ou seja, o HLS falhou e o `.ts` no `<video>` nativo também falhou.
- Sem travamentos. Áudio normal nos canais que abriram, então sem sinal do problema de AC3 (R2) por enquanto.
- Lista e navegação fluidas.

**Conclusão:** o player nativo da TV não toca `.ts` progressivo. Também não toca o HLS de alguns canais.

## Versão 0.1.1 (sequência de modos)
Cada canal agora tenta, em ordem, até um funcionar:
1. HLS no player nativo;
2. **MPEG-TS com mpegts.js** 1.8.2 (MSE);
3. **HLS com hls.js** 1.7.5 (MSE);
4. MPEG-TS no player nativo.

Outras mudanças:
- Cada modo tem 12 s para abrir.
- O modo que funcionou fica guardado por canal e é tentado primeiro na próxima vez.
- Na falha final, a tela lista o motivo de cada modo (por exemplo, "formato não suportado" ou "manifestLoadError").
- As duas bibliotecas são Apache-2.0, verificadas como ES2017 (o Chromium da TV aceita). As licenças estão em `apps/webos/lib/`.
- Testado no navegador do PC (modo demonstração) e instalado na TV.

**Falta:** o usuário testar a 0.1.1 nos canais que antes falhavam e registrar abaixo qual modo os abriu.

### Resultado da 0.1.1 na TV
- **Os canais que falhavam na 0.1.0 passaram a abrir** (relato do usuário). A nova versão não piorou nada nos canais HLS.
- **Conclusão:** na webOS 6, os canais MPEG-TS funcionam pelo mpegts.js (MSE). O risco do `.ts` (R2) está resolvido com este provedor. A sequência de modos fica como padrão no app da TV.
- Ainda não medido: tempo médio de abertura por modo e consumo de memória numa sessão longa com o mpegts.js.

## v0.2.0 — filmes, séries e busca (instalada em 11/12/2026)

Testado no navegador (modo demonstração, 1920x1080): abas, filmes com 'Continuar de 0:43', séries com próximo episódio automático e 'Continuar/Próximo', busca sem acento ('aguas' acha 'Águas-vivas') com filtros e contadores, e o ao vivo continua funcionando.

Na TV: ✅ testado pelo usuário com a assinatura real. Filmes, séries e busca funcionaram.

## v0.3.0 — favoritos e histórico (instalada em 11/12/2026)

Testado no navegador (modo demonstração): favoritar segurando OK e com o botão amarelo (canal, filme pelo botão, série dentro da tela da série), estrela nas listas e no player, abas Favoritos e Histórico com filtros e contadores, e o histórico registrando canal, filme e série com 'T1 E2' e o horário.

Na TV: _aguardando teste do usuário._
