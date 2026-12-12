# V iptv — LG webOS (protótipo)

App web para TV LG (webOS 5+). Primeiro teste em TV real da Fase 6. Ele valida dois riscos do planejamento:
- **R2:** quais formatos o player da TV toca;
- **R4:** se a API Xtream responde direto da TV.

O que ele faz:
- adiciona a assinatura Xtream (também aceita colar o link M3U completo, que é separado em endereço, usuário e senha);
- lista as categorias e os canais ao vivo;
- toca cada canal tentando, em ordem: HLS no player nativo → MPEG-TS com **mpegts.js** → HLS com **hls.js** → MPEG-TS nativo. O modo que funcionou fica guardado por canal. As bibliotecas ficam em `lib/` (Apache-2.0);
- mostra "abriu em X s" para medir a abertura de cada canal;
- **Filmes** (desde a 0.2.0): categorias, capa e nota, tela de detalhes (sinopse, ano, gênero, elenco), **continuar de onde parou** e "assistido";
- **Séries**: temporadas e episódios, "Continuar: T1 E3" / "Próximo: T1 E4", episódios assistidos, e o **próximo episódio começa sozinho** (10 s de contagem);
- **Buscar**: uma aba que procura canais, filmes e séries em **todas as categorias** de uma vez, sem entrar em nenhuma. Ignora acentos e maiúsculas, e dá para filtrar: Tudo / Ao vivo / Filmes / Séries. Na primeira vez o app monta um índice (3 categorias por vez, com os resultados aparecendo enquanto monta). O índice fica guardado na TV (IndexedDB) e é refeito depois de 24 h;
- **Favoritos** (desde a 0.3.0): **segure OK** sobre um canal, filme ou série (o Magic Remote não tem botões coloridos), ou aperte o **botão amarelo** (qualquer botão colorido serve). Também funciona dentro da série, no canal que está passando e no botão "☆ Favoritar" do filme. A aba Favoritos tem filtro por tipo;
- **Histórico**: os últimos 60 canais, filmes e séries abertos, com o horário. Nas séries mostra o último episódio (ex.: "T1 E2"). Para apagar, use "Limpar histórico";
- favoritos e histórico ficam guardados na TV, separados por assinatura, e não guardam usuário nem senha;
- tem um **Modo demonstração** com transmissões públicas de teste, vídeos curtos de filme e série, e listas grandes (3.000 canais, 2.000 filmes).

Ainda **não** faz:
- EPG (guia de programação);
- uso do núcleo Dart compilado para JS (`packages/iptv_core`): esta versão é JavaScript puro, mínima, só para o teste.

**Senha:** fica no `localStorage` da TV (risco R3: o webOS não tem cofre nativo).

## Controle remoto

| Tecla | Na lista | Player ao vivo | Player de filme/episódio |
| --- | --- | --- | --- |
| ▲ ▼ | move; ▲ no topo vai para as abas | troca de canal | mostra a barra |
| ◀ ▶ | troca de coluna; nas abas, troca de aba | — | volta/avança (10 s, 30 s, 60 s se segurar) |
| CH+ / CH− | página | troca de canal | — |
| Segurar OK / botão amarelo | favorita ou desfavorita | favorita o canal | — |
| OK | abre | mostra o nome do canal | pausa/continua; na contagem, abre o próximo episódio |
| ⏯ ⏩ ⏪ ⏹ | — | — | pausa, avança, volta, sai |
| Voltar | volta; na tela principal, apertar 2× sai | volta para a lista | volta (o ponto onde parou fica salvo) |

Na aba **Buscar**, desça até o campo e aperte OK para abrir o teclado da TV. Depois de digitar, OK ou ▼ leva aos resultados.

O Magic Remote (ponteiro) também funciona: clique e roda do mouse.

## Gerar o pacote

```powershell
npm install -g @webos-tools/cli
powershell -ExecutionPolicy Bypass -File tools\package_webos.ps1
```

O pacote sai em `dist\dev.iptvplayer.viptv_<versão>_all.ipk`.

## Instalar na TV (primeira vez)

1. **Na TV:** abra a LG Content Store, instale o app **Developer Mode** e entre com a conta de desenvolvedor LG (gratuita, criada em webostv.developer.lge.com).
2. No app Developer Mode:
   - ligue **Dev Mode Status** (a TV reinicia);
   - ligue **Key Server**;
   - anote o **IP** e a **Passphrase** que aparecem.
3. **No PC** (na mesma rede da TV), cadastre a TV:
   ```powershell
   ares-setup-device --add tv --info "{'host':'IP_DA_TV','port':'9922','username':'prisoner'}"
   ares-novacom --device tv --getkey
   ```
   O segundo comando pede a passphrase: digite a que está na tela da TV.
4. Instale e abra o app:
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\package_webos.ps1 -Install
   ```
   Ou, à mão:
   ```powershell
   ares-install --device tv dist\dev.iptvplayer.viptv_0.3.0_all.ipk
   ares-launch --device tv dev.iptvplayer.viptv
   ```

O Developer Mode vale por **50 horas**. Para renovar, abra o app Developer Mode na TV e aperte **Extend**. Se expirar, os apps instalados assim somem e é só instalar de novo.

Ver erros do app enquanto ele roda na TV (abre o DevTools no navegador do PC):

```powershell
ares-inspect --device tv --app dev.iptvplayer.viptv --open
```

## O que anotar no teste (vai para `docs/testes/`)

- O login Xtream funcionou na TV? Se não funcionou, qual mensagem apareceu? Isso responde ao R4.
- Quantos canais abriram e em quantos segundos (o "abriu em X s" na barra de baixo)?
- Algum canal só abriu depois de "Tentando outro formato…" (TS em vez de HLS)?
- Algum canal ficou sem som? Pode ser áudio AC3/E-AC3, o que responde ao R2.
- A lista grande (modo demonstração) rolou sem travar?
- Filmes e episódios abriram (MP4/MKV)? Algum ficou sem som ou sem imagem?
- Ao voltar e abrir de novo, apareceu "Continuar de X"?
- Quanto tempo a busca levou para montar o índice da primeira vez?
