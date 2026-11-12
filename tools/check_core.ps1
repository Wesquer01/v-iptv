# Verificação do núcleo (iptv_core). Rodar antes de considerar qualquer mudança no núcleo pronta.
#   powershell -ExecutionPolicy Bypass -File tools\check_core.ps1
# Passos:
#   1. Regra de portabilidade: lib/ não pode importar dart:io, dart:ffi, dart:isolate, dart:html nem Flutter.
#   2. Análise estática (dart analyze).
#   3. Testes no Windows (Dart VM).
#   4. Os MESMOS testes compilados para JavaScript e rodados no Node.js (simula o webOS).
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$core = Join-Path $root 'packages\iptv_core'
$dart = if (Get-Command dart -ErrorAction SilentlyContinue) { 'dart' } else { 'C:\dev\flutter\bin\dart.bat' }
$falhas = 0

Write-Host '1/4 Regra: núcleo sem dart:io / Flutter...' -ForegroundColor Cyan
$proibidos = Get-ChildItem (Join-Path $core 'lib') -Recurse -Filter *.dart |
  Select-String -Pattern "import\s+'(dart:io|dart:ffi|dart:isolate|dart:html|package:flutter)"
if ($proibidos) { $proibidos | ForEach-Object { Write-Host "  PROIBIDO: $($_.Path):$($_.LineNumber): $($_.Line.Trim())" -ForegroundColor Red }; $falhas++ }
else { Write-Host '  ok' -ForegroundColor Green }

Push-Location $core
try {
  Write-Host '2/4 Análise estática...' -ForegroundColor Cyan
  & $dart analyze --fatal-infos; if ($LASTEXITCODE -ne 0) { $falhas++ }

  Write-Host '3/4 Testes no Windows (VM)...' -ForegroundColor Cyan
  & $dart test -p vm --reporter compact; if ($LASTEXITCODE -ne 0) { $falhas++ }

  Write-Host '4/4 Testes em JavaScript (Node.js)...' -ForegroundColor Cyan
  & $dart test -p node --reporter compact; if ($LASTEXITCODE -ne 0) { $falhas++ }
} finally { Pop-Location }

if ($falhas -eq 0) { Write-Host "`nNÚCLEO OK" -ForegroundColor Green; exit 0 }
Write-Host "`n$falhas etapa(s) falharam" -ForegroundColor Red; exit 1
