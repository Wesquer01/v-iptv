# Teste longo (estabilidade) — Windows, assinatura real — 11/11/2026

**Quem rodou:** o usuário (assinatura real; nenhuma credencial lida ou registrada).
**Como:** app Release (`iptv_app.exe`), 1 canal ao vivo tocando sem interação;
`tools/monitor_app.ps1` medindo a cada 60 s. Máquina: 2 núcleos lógicos, Intel HD Graphics.
**Duração medida:** 60 min (14:44 → 15:44), 60 amostras. O plano previa 2–3 h.

## Resultado em uma frase
O app **não caiu, não travou e se recuperou sozinho** de uma instabilidade do canal. A memória **sobe no
aquecimento e depois estabiliza em patamares**, sem subida contínua. Mas ficou **~23 MB mais alta depois
da reconexão**, e isso precisa ser confirmado.

## Números (de `private/soak_resumo.txt`)
| Medida | Valor |
|---|---|
| Memória privada | início 289 MB · fim 364 MB · máx 365 |
| Working set | início 283 MB · fim 327 MB · máx 340 |
| Tendência calculada | +38,9 MB/h (total) · +34,5 MB/h (após 10 min) |
| CPU média / máx | 22,3 % / 47,5 % **da máquina inteira** (≈ 0,45 de 1 núcleo, de 2) |
| Handles / threads | 421–432 / 18–22 (estáveis) |
| App fechado/caído | 0 amostras |
| Reconexões | 1 episódio, 3 tentativas, 0 falhas definitivas |

## Leitura da memória (por que a tendência de +35 MB/h engana)
A curva tem **degraus com platôs**, não uma rampa:

1. **Minutos 1–17 (aquecimento):** a memória privada sobe de 289 para ~335 MB. Isso é esperado: o buffer
   de rede (`bufferSize` 32 MB) enche, e os caches de vídeo e de imagens também.
2. **Minutos 18–39: platô em 338–341 MB.** Ficou praticamente parada por 21 minutos.
3. **Minuto 40 (reconexão):** cai para 305 MB, porque o mpv descarta o buffer antigo.
4. **Minutos 41–54:** volta a encher.
5. **Minutos 55–60: novo platô em 364–365 MB.**

A regressão linear mistura o aquecimento com o degrau da reconexão. Por isso dá +35 MB/h, embora em cada
platô a variação seja de cerca de 0 MB/h.

**Ponto em aberto:** o segundo platô ficou cerca de 23 MB acima do primeiro. Há duas explicações possíveis:
- a) depois de reabrir, o mpv/FFmpeg guarda estruturas a mais, um custo fixo que não volta a crescer;
- b) cada reconexão deixa memória presa, ou seja, um vazamento por reconexão.

Com um só episódio não dá para distinguir. Num canal que cai 20 vezes por dia, a hipótese (b) somaria
cerca de 460 MB. **Próximo passo:** um teste controlado que force muitas reconexões seguidas com um stream
público, sem a assinatura, e meça a memória depois de cada uma.

## Leitura do registro de eventos (`playback.log`)
- 14:44:06 → 14:44:13: abriu o canal em cerca de 6,6 s (resolvendo → abrindo → tocando).
- **38 minutos tocando sem nenhum evento.**
- 15:22:47 → 15:23:59: o canal passou a alternar "carregando/tocando" a cada 1–5 s. O controle reconectou
  3 vezes, com intervalos de 1, 2 e 4 s. O contador de tentativas não zerou entre elas porque o canal nunca
  ficou 30 s saudável, e esse é o comportamento projetado.
- Depois de 15:23:59 tocou normalmente até o fim, sem intervenção do usuário.
- O padrão (vários "carregando" curtos antes da queda) indica um problema na origem ou na rede. Não é
  falha do app; o app tratou o problema como devia. O pico de CPU de 47,5 % é dessa reabertura.

## CPU
22 % da máquina, com 2 núcleos, equivale a pouco menos de meio núcleo para um canal ao vivo. É aceitável,
mas sugere decodificação por software ou cópia de quadros. Isso fica para a Fase 4: verificar `hwdec`
(decodificação pela placa de vídeo) e medir de novo. Em TVs e celulares isso pesa mais.

## Conclusão
- ✅ Estável por 1 h: sem quedas do app, sem travamentos, handles e threads estáveis.
- ✅ Reconexão automática funcionou num caso real.
- ✅ Memória: sem crescimento contínuo. O degrau de cerca de 23 MB após a reconexão é o buffer enchendo de
  novo, não um vazamento (confirmado pelas 40 reconexões no complemento abaixo).
- ⚠️ CPU: meio núcleo. Avaliar decodificação por hardware na Fase 4.
- ℹ️ O teste foi de 1 h, não de 2–3 h.

## Complemento: 40 reconexões seguidas (11/11/2026, rodado por mim, sem a assinatura)
**Objetivo:** descobrir se o degrau de ~23 MB depois da reconexão é um vazamento por reconexão.

**Como:** usei `apps/flutter_app/tool/diag_reconnect_main.dart`, com o motor real (`MpvEngine` + janela de
vídeo) e um HLS público de 720p. O teste fez:
- 2 min de aquecimento;
- 40 reconexões, cada uma com `open()` de novo no mesmo motor, igual ao que o `PlaybackController` faz, e
  medição 20 s depois de cada uma;
- 2 min sem reconexões;
- `stop()`.

A memória privada foi lida do sistema operacional, a mesma medida usada no `monitor_app.ps1`.

| Momento | Memória privada |
|---|---|
| Antes de abrir o vídeo | 96 MB |
| Fim do aquecimento (buffer cheio) | 286 MB |
| Depois da reconexão 1 | 254 MB |
| Depois da reconexão 20 | 258 MB |
| Depois da reconexão 40 | 257 MB |
| 2 min depois, sem reconexões (buffer cheio de novo) | 291 MB |
| Depois de `stop()` | 140 MB |

**Conclusão: não há vazamento por reconexão.** Da 1ª para a 40ª reconexão a memória variou cerca de
+3 MB, que é ruído de medição. Se cada reconexão deixasse os 23 MB presos, a memória teria chegado perto de
1 GB. Ao parar, o app devolve cerca de 150 MB ao sistema, ou seja, os buffers são liberados.

O que explica o degrau do teste longo: a memória acompanha **quanto o buffer de vídeo está cheio**. Após
reabrir, o canal real voltou a encher o cache, e o novo patamar depende do trecho e da taxa de dados do
canal naquele momento. Não é acúmulo.

**Limite do teste:** o vídeo público é um HLS gravado, não o canal ao vivo da assinatura. O caminho no app
é o mesmo (`open()` no mesmo motor), mas o formato do canal real pode ser diferente.

**Para a Fase 4:** ajustar o tamanho do buffer, hoje 32 MB de vídeo à frente mais o buffer de retrocesso
padrão do mpv. É ele que define o patamar de cerca de 290–360 MB. Em TVs e celulares, um buffer menor
reduz bastante esse valor.
