# Publicar o V iptv na Play Store — passo a passo

Regras do Google mudam com frequência: confira cada item no próprio Play Console na hora de fazer.
Itens marcados com 👤 só você pode fazer (conta, pagamento, documentos, senha).

## Parte 1 — No PC (uma vez)

1. 👤 **Criar a chave de envio**:
   `powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\criar_chave_android.ps1`
   - Cria `C:\dev\iptv-chave-android\` (fora do projeto; nunca vai para o git).
   - **Faça backup** da pasta (pen drive + nuvem sua) e guarde a senha num gerenciador de senhas.
   - Essa é a "chave de envio" (upload key). O Google guarda a chave final do app (Play App Signing); se a chave de
     envio se perder, dá para pedir a troca ao Google, mas leva alguns dias.
2. **Gerar o pacote da loja** (`.aab`):
   `powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\build_playstore.ps1`
   → `C:\dev\iptv\dist\V-iptv-<versão>-playstore.aab`.
   - Use sempre esse script (e não o `flutter build appbundle` direto): ele usa o cache do Gradle em
     `C:\dev\gradle-home` e confere o pacote, porque com o cache padrão o nome do seu usuário do Windows ia junto
     dentro do `.aab`. Se achar qualquer dado pessoal, ele para e apaga o pacote.
   - Sem a chave, para com uma mensagem explicando (de propósito).
   - A cada nova versão enviada, aumente o número depois do `+` em `pubspec.yaml` (`version: 0.1.0+1` → `0.1.1+2`).

## Parte 2 — Conta de desenvolvedor

3. 👤 Criar a conta em https://play.google.com/console (taxa única de US$ 25, cartão).
   - Conta **pessoal** ou de **organização** (organização exige CNPJ e número D-U-N-S). Para começar, pessoal basta.
   - O Google pede verificação de identidade (documento) e de um telefone/e-mail de contato. O e-mail de contato
     aparece publicamente na loja.
4. 👤 Atenção às **contas pessoais novas**: antes de publicar para todo mundo, o Google exige um **teste fechado
   com pelo menos 12 testadores** que aceitaram o convite e ficaram **14 dias seguidos** inscritos. (Amigos e
   família com conta Google servem.)

## Parte 3 — Criar o app no Console

5. "Criar app": nome **V iptv**, idioma padrão Português (Brasil), tipo **App**, **Gratuito**.
   (Gratuito não pode virar pago depois; dá para vender assinatura dentro do app no futuro.)
6. Enviar o `.aab` numa trilha de **teste interno** primeiro (até 100 pessoas, liberação rápida) para conferir
   que instala pela loja. Depois, **teste fechado** (os 12 testadores por 14 dias) e então **produção**.
7. O nome do pacote fica **fixo para sempre** no primeiro envio: `dev.iptvplayer.iptv_app`.

## Parte 4 — Formulários obrigatórios ("Conteúdo do app")

8. **Política de privacidade**: precisa de um endereço público (link). Texto pronto em
   `docs/loja/politica-de-privacidade.md` — preencha o e-mail de contato e publique, por exemplo, no Google Sites
   (grátis) ou no GitHub Pages.
9. **Acesso ao app**: o revisor do Google precisa conseguir usar o app. Como ele não vem com conteúdo, informe
   instruções + uma lista de teste com transmissões **livres e legais** (nunca a sua assinatura paga).
10. **Anúncios**: "Não, o app não tem anúncios".
11. **Classificação de conteúdo**: questionário (app de reprodução de mídia; o conteúdo vem do usuário).
12. **Público-alvo**: 18+ (ou 13+); **não** marcar como direcionado a crianças.
13. **Segurança dos dados**: o app não envia dados para o desenvolvedor nem para terceiros escolhidos por ele; os
    dados de acesso ficam criptografados no aparelho e o usuário pode apagá-los. Responder de acordo (revisar com
    calma as definições do Google de "coleta" e "compartilhamento").
14. **Apps de notícias / governo / saúde / financeiros**: não se aplica.

## Parte 5 — Página da loja

15. Textos: `docs/loja/textos-da-loja.md`.
16. Ícone 512×512 e gráfico de recursos 1024×500: `branding/play_store/`.
17. 👤 Pelo menos **2 capturas de tela do celular** (tire no próprio Poco M5s), sem usuário/senha/servidor e sem
    logos de canais pagos, filmes ou séries com direitos autorais.

## Risco conhecido: política do Google para apps de IPTV

O Google remove apps que facilitam acesso não autorizado a conteúdo protegido. Para um **player** ser aceito:
- não vir com nenhuma lista, canal ou servidor embutido (o V iptv já é assim);
- deixar claro na descrição que não fornece conteúdo;
- não mostrar conteúdo protegido nas imagens nem usar nomes/logos de canais ou serviços conhecidos;
- não citar "canais grátis", "filmes liberados" etc.
Mesmo assim, a análise pode pedir ajustes ou recusar; nesse caso, ler o motivo com calma e responder/corrigir.
