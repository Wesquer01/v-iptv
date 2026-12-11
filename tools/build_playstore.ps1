# Gera o pacote da Play Store (.aab) do V iptv, assinado com a SUA chave, e confere que não há dados pessoais.
#
# Antes (uma vez): tools\criar_chave_android.ps1
# Uso: powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\build_playstore.ps1
# Resultado: C:\dev\iptv\dist\V-iptv-<versão>-playstore.aab  (é esse arquivo que vai para o Play Console)
#
# Por que o cache do Gradle fica em C:\dev\gradle-home: o .aab guarda o caminho de onde vieram os recursos das
# bibliotecas. Com o cache padrão (C:\Users\<seu nome>\.gradle) o nome do usuário do Windows ia junto para a loja.

$ErrorActionPreference = 'Stop'
$raiz = Split-Path -Parent $PSScriptRoot
$app = Join-Path $raiz 'apps\flutter_app'
$flutter = 'C:\dev\flutter\bin\flutter.bat'
$env:GRADLE_USER_HOME = 'C:\dev\gradle-home'

$props = if ($env:V_IPTV_KEY_PROPERTIES) { $env:V_IPTV_KEY_PROPERTIES } else { 'C:\dev\iptv-chave-android\key.properties' }
if (-not (Test-Path -LiteralPath $props)) {
  Write-Host "Chave não encontrada ($props). Rode antes: tools\criar_chave_android.ps1" -ForegroundColor Red
  exit 1
}

$versao = (Select-String -Path (Join-Path $app 'pubspec.yaml') -Pattern '^version:\s*(\S+)').Matches[0].Groups[1].Value
Write-Host "Gerando o pacote da Play Store, versão $versao (pode demorar)..." -ForegroundColor Cyan

# 1. Compilar.
Push-Location $app
try {
  & $flutter build appbundle --release
  if ($LASTEXITCODE -ne 0) { throw 'A compilação falhou (veja as mensagens acima).' }
} finally { Pop-Location }
$aab = Join-Path $app 'build\app\outputs\bundle\release\app-release.aab'

# 2. Conferência: nada pessoal nem da assinatura dentro do pacote (olha dentro de cada arquivo do .aab).
Add-Type -AssemblyName System.IO.Compression.FileSystem
# Padrões da assinatura real: ficam em private\padroes_secretos.txt (um por linha; fora do git, só neste PC).
$arqPadroes = Join-Path $raiz 'private\padroes_secretos.txt'
$padroesLocais = @()
if (Test-Path -LiteralPath $arqPadroes) {
  $padroesLocais = @(Get-Content -LiteralPath $arqPadroes -Encoding UTF8 |
    Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') } | ForEach-Object { $_.Trim() })
} else {
  Write-Host "Aviso: $arqPadroes nao existe; conferindo so nome de usuario e pastas pessoais." -ForegroundColor Yellow
}
$proibidos = @($padroesLocais) + @($env:USERNAME, 'C:\Users\', 'C:/Users/')
$achou = @()
$zip = [IO.Compression.ZipFile]::OpenRead($aab)
try {
  foreach ($e in $zip.Entries) {
    if ($e.Length -eq 0) { continue }
    $ms = New-Object IO.MemoryStream
    $st = $e.Open(); $st.CopyTo($ms); $st.Dispose()
    $bytes = $ms.ToArray()
    $txt = [Text.Encoding]::GetEncoding(28591).GetString($bytes)
    $txt16 = [Text.Encoding]::Unicode.GetString($bytes)
    foreach ($p in $proibidos) {
      if ($p -and ($txt.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                   $txt16.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0)) { $achou += "$($e.FullName): $p" }
    }
  }
} finally { $zip.Dispose() }
if ($achou) {
  Write-Host 'PARADO: dados pessoais encontrados no pacote (NÃO envie este arquivo):' -ForegroundColor Red
  $achou | Select-Object -Unique | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
  Remove-Item -LiteralPath $aab
  exit 1
}

# 3. Copiar para dist com nome claro.
$dist = Join-Path $raiz 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null
$saida = Join-Path $dist ("V-iptv-{0}-playstore.aab" -f ($versao -replace '\+', '-build'))
Copy-Item -LiteralPath $aab -Destination $saida -Force
$mb = (Get-Item -LiteralPath $saida).Length / 1MB
Write-Host ("`nPACOTE DA PLAY STORE PRONTO: {0}  ({1:N1} MB)" -f $saida, $mb) -ForegroundColor Green
Write-Host 'Lembrete: a cada nova versão enviada, aumente o número depois do "+" em apps\flutter_app\pubspec.yaml.'
