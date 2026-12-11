# Como continuar o projeto em outro computador (ex.: o PC de casa)

O projeto fica num repositório **privado** no GitHub. Os dois computadores enviam e recebem as mudanças de lá.
As conversas com o Claude ficam em cada computador; o que liga uma à outra são os documentos do projeto
(`docs/PROGRESSO.md`, `docs/PLANEJAMENTO.md`, `docs/decisoes/`).

## 1. Instalar (uma vez)

Baixe sempre dos sites oficiais:

| Programa | Site | Para quê |
| --- | --- | --- |
| Claude (app para computador) | claude.ai/download | Conversar com o Claude no projeto (entre com a mesma conta) |
| Git para Windows | git-scm.com | Baixar/enviar o projeto do GitHub |
| Node.js (versão LTS) | nodejs.org | Ferramenta da LG e testes do núcleo em JavaScript |
| Flutter | docs.flutter.dev (Windows) | Linguagem Dart do núcleo. Extrair em `C:\dev\flutter` (mesmo lugar do PC da loja) |

Não precisa em casa (só se for compilar Android/Windows lá): Android SDK, Java, Visual Studio.

## 2. Baixar o projeto (uma vez)

No PowerShell:

```
cd C:\dev
git clone https://github.com/<seu-usuário>/v-iptv.git iptv
```

Na primeira vez o Git abre uma janela para você entrar na conta do GitHub.
Use a mesma pasta `C:\dev\iptv` — os scripts do projeto esperam esse lugar.

## 3. Abrir no Claude

No app do Claude, aba **Code**, abra a pasta `C:\dev\iptv` e escreva, por exemplo:

> Leia o docs/PROGRESSO.md e o docs/COMO-CONTINUAR-EM-CASA.md e continue de onde paramos: teste na TV LG.

O Claude em casa não tem a "memória" da conversa da loja, só os documentos. Por isso eles são mantidos em dia.

## 4. No dia a dia (os dois computadores)

- **Ao começar** a trabalhar num computador: peça ao Claude para "baixar as atualizações do GitHub" (`git pull`).
- **Ao terminar**: peça o commit e para "enviar para o GitHub" (`git push`).
- Evite mexer nos dois ao mesmo tempo sem enviar/baixar entre um e outro.

## O que NUNCA vai para o GitHub

Já bloqueado pelo `.gitignore` e conferido antes de cada envio:
- a pasta `private/`, `local_streams.txt` e qualquer lista de canais real;
- usuário, senha e endereço da sua assinatura;
- a chave da Play Store (`C:\dev\iptv-chave-android`, fica fora do projeto) e qualquer `.jks`/`key.properties`;
- `dist/` (os APKs e o .zip gerados) e as pastas `build/`.

A chave da Play Store, quando for criada, **não vai pelo GitHub**: o backup dela é no pen drive/nuvem, como
explicado no `tools/criar_chave_android.ps1`.
