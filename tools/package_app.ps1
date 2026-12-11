# Gera o pacote para compartilhar o app Windows: uma pasta pronta e um .zip.
#   powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\package_app.ps1
# Resultado: C:\dev\iptv\dist\V-iptv-<versão>-windows-x64.zip (pasta "dist" é ignorada pelo Git).
#
# O que faz:
#  1. Compila o app do jeito seguro (tools/build_app.ps1: recria a fonte de ícones e confere os ícones).
#  2. Copia SÓ os arquivos do programa (sem logs/medições que sobram de diagnósticos).
#  3. Inclui as 3 DLLs do Visual C++ (PCs que nunca instalaram o "Visual C++ Redistributable" precisam).
#  4. Confere que não há dados pessoais nem da assinatura dentro do pacote.
#  5. Compacta em .zip.
# Os dados de quem usa (assinaturas, senhas, favoritos) NUNCA vão no pacote: ficam no cofre do Windows e em
# %LOCALAPPDATA%\PlayerIPTV de cada computador.
param([switch]$SemCompilar)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$app = Join-Path $root 'apps\flutter_app'
$release = Join-Path $app 'build\windows\x64\runner\Release'

if (-not $SemCompilar) {
  & powershell -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'build_app.ps1')
  if ($LASTEXITCODE -ne 0) { exit 1 }
}

$versao = ((Select-String -Path (Join-Path $app 'pubspec.yaml') -Pattern '^version:\s*([^+\s]+)').Matches[0].Groups[1].Value)
$nome = "V-iptv-$versao-windows-x64"
$dist = Join-Path $root 'dist'
$pasta = Join-Path $dist $nome
$zip = "$pasta.zip"
if (Test-Path -LiteralPath $pasta) { Remove-Item -LiteralPath $pasta -Recurse -Force }
if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
New-Item -ItemType Directory -Force $pasta | Out-Null

# 2. Só o programa: exe, DLLs e a pasta data. Nada de *.log, *.csv, *.jsonl (sobras de diagnóstico).
Get-ChildItem -LiteralPath $release -File | Where-Object { $_.Extension -eq '.dll' } |
  ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $pasta }
# O executável vai com o nome do app. (Na pasta de desenvolvimento ele continua iptv_app.exe: o nome do
# arquivo não importa para o programa, que acha a pasta "data" ao lado dele.)
Copy-Item -LiteralPath (Join-Path $release 'iptv_app.exe') -Destination (Join-Path $pasta 'V iptv.exe')
Copy-Item -LiteralPath (Join-Path $release 'data') -Destination $pasta -Recurse

# 3. Visual C++ (cópia local, permitida pela Microsoft para distribuir junto com o programa).
# Pasta com número de versão (ex.: 14.44.35112) que tenha as DLLs; ignora atalhos como "v143".
$crtDir = Get-ChildItem 'C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\VC\Redist\MSVC' -Directory |
  Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' } |
  Sort-Object { [version]$_.Name } -Descending |
  ForEach-Object { Join-Path $_.FullName 'x64\Microsoft.VC143.CRT' } |
  Where-Object { Test-Path -LiteralPath (Join-Path $_ 'msvcp140.dll') } | Select-Object -First 1
if (-not $crtDir) { Write-Host 'DLLs do Visual C++ não encontradas (Visual Studio Build Tools).' -ForegroundColor Red; exit 1 }
foreach ($dll in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  Copy-Item -LiteralPath (Join-Path $crtDir $dll) -Destination $pasta
}

@"
V iptv $versao (Windows 10/11, 64 bits)

COMO USAR
1. Extraia esta pasta inteira (botão direito no .zip > Extrair tudo...).
   Não rode o programa de dentro do .zip.
2. Abra "V iptv.exe".
3. Na primeira vez o Windows pode avisar "O Windows protegeu o computador" (o programa ainda não tem
   assinatura digital). Clique em "Mais informações" > "Executar assim mesmo".
4. Adicione a sua assinatura IPTV (servidor, usuário e senha fornecidos pelo seu provedor).

IMPORTANTE
- Este app é só um player: não fornece canais, filmes nem séries.
- A senha fica guardada no cofre do Windows deste computador. Favoritos, histórico e configurações
  ficam em %LOCALAPPDATA%\PlayerIPTV. Nada disso vai junto se você copiar o programa para outro PC.
- Imagem engasgando? Configurações (engrenagem) > Decodificação de vídeo > experimente "Processador".
- Para mover o programa, mova a pasta inteira (o .exe sozinho não funciona).
"@ | Set-Content -LiteralPath (Join-Path $pasta 'LEIA-ME.txt') -Encoding UTF8

# 4. Conferência: nada pessoal nem da assinatura dentro do pacote.
# Padrões da assinatura real: ficam em private\padroes_secretos.txt (um por linha; fora do git, só neste PC).
$arqPadroes = Join-Path (Split-Path -Parent $PSScriptRoot) 'private\padroes_secretos.txt'
$padroesLocais = @()
if (Test-Path -LiteralPath $arqPadroes) {
  $padroesLocais = @(Get-Content -LiteralPath $arqPadroes -Encoding UTF8 |
    Where-Object { $_.Trim() -and -not $_.Trim().StartsWith('#') } | ForEach-Object { $_.Trim() })
} else {
  Write-Host "Aviso: $arqPadroes nao existe; conferindo so o nome de usuario do Windows." -ForegroundColor Yellow
}
$proibidos = @($padroesLocais) + @($env:USERNAME)
$achou = @()
foreach ($f in Get-ChildItem -LiteralPath $pasta -Recurse -File) {
  $bytes = [IO.File]::ReadAllBytes($f.FullName)
  $txt = [Text.Encoding]::GetEncoding(28591).GetString($bytes)      # latin1: 1 caractere por byte
  $txt16 = [Text.Encoding]::Unicode.GetString($bytes)               # textos UTF-16 do Windows
  foreach ($p in $proibidos) {
    if ($p -and ($txt.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                 $txt16.IndexOf($p, [StringComparison]::OrdinalIgnoreCase) -ge 0)) { $achou += "$($f.Name): $p" }
  }
}
if ($achou) {
  Write-Host 'PARADO: dados pessoais encontrados no pacote:' -ForegroundColor Red
  $achou | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
  exit 1
}

# 5. Compactar.
Compress-Archive -Path $pasta -DestinationPath $zip -CompressionLevel Optimal
$mb = (Get-Item -LiteralPath $zip).Length / 1MB
Write-Host ("`nPACOTE PRONTO: {0}  ({1:N0} MB)" -f $zip, $mb) -ForegroundColor Green
Write-Host "Pasta (para testar antes de enviar): $pasta"
