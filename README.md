# Player IPTV (nome provisório)

Reprodutor IPTV multiplataforma: o usuário adiciona a própria assinatura (Xtream ou lista M3U).
O app **não** fornece, vende nem hospeda conteúdo.

## Estrutura
| Pasta | O que é |
|---|---|
| `docs/` | Planejamento, decisões técnicas (`decisoes/`), resultados de testes (`testes/`), progresso |
| `packages/iptv_core/` | Núcleo em **Dart puro** (sem Flutter, sem `dart:io`): roda no Windows/Android/iOS e compila para JavaScript (LG webOS) |
| `apps/` | Aplicativos (Flutter; webOS na Fase 6) — a criar |
| `spikes/` | Protótipos descartáveis da Fase 1.5 (não fazem parte do app) |
| `tools/` | Scripts de verificação e medição |

## Comandos
Verificar o núcleo (análise + testes no Windows **e** em JavaScript + regra "sem dart:io"):

    powershell -ExecutionPolicy Bypass -File tools\check_core.ps1

## Regras importantes
- Nunca versionar senhas, listas reais ou resultados com canais reais (ver `.gitignore`).
- O núcleo não pode usar `dart:io`, Flutter ou aritmética inteira acima de 2^53 (ver `docs/PLANEJAMENTO.md`).
