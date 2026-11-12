# Compila o app Windows (release) do jeito seguro e confere os ícones.
#   powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\build_app.ps1
# Por quê (12/11/2026): depois de compilar uma ferramenta de diagnóstico (tool/*.dart) na mesma pasta,
# o Flutter manteve a fonte de ícones antiga e um ícone novo (engrenagem) apareceu em branco.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'apps\flutter_app'
$flutter = if (Get-Command flutter -ErrorAction SilentlyContinue) { 'flutter' } else { 'C:\dev\flutter\bin\flutter.bat' }

# A fonte de ícones é recriada a cada compilação; apagar a antiga força o Flutter a gerá-la de novo.
foreach ($f in @('build\flutter_assets\fonts\MaterialIcons-Regular.otf',
                 'build\windows\x64\runner\Release\data\flutter_assets\fonts\MaterialIcons-Regular.otf')) {
  $p = Join-Path $app $f
  if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p }
}

Push-Location $app
try {
  & $flutter build windows --release -t lib/main.dart
  if ($LASTEXITCODE -ne 0) { Write-Host 'Falha na compilação.' -ForegroundColor Red; exit 1 }
} finally { Pop-Location }

& python -I (Join-Path $PSScriptRoot 'check_icons.py')
if ($LASTEXITCODE -ne 0) { Write-Host 'Ícones faltando: veja acima.' -ForegroundColor Red; exit 1 }
Write-Host "`nAPP PRONTO: $app\build\windows\x64\runner\Release\iptv_app.exe" -ForegroundColor Green
