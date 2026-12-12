# Gera o pacote .ipk do app LG webOS (apps/webos) em dist/.
# Requer: Node.js e a CLI da LG  ->  npm install -g @webos-tools/cli
# Uso:  powershell -ExecutionPolicy Bypass -File tools\package_webos.ps1 [-Install] [-Device tv]
param(
  [switch]$Install,
  [string]$Device = 'tv'
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'apps\webos'
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Force $dist | Out-Null

if (-not (Get-Command ares-package -ErrorAction SilentlyContinue)) {
  throw 'ares-package não encontrado. Instale com: npm install -g @webos-tools/cli'
}

$info = Get-Content (Join-Path $app 'appinfo.json') -Raw | ConvertFrom-Json
$ipk = Join-Path $dist ("{0}_{1}_all.ipk" -f $info.id, $info.version)

ares-package $app -o $dist
if (-not (Test-Path $ipk)) { throw "Pacote não gerado: $ipk" }
Write-Host "Pacote: $ipk"

if ($Install) {
  ares-install --device $Device $ipk
  ares-launch --device $Device $info.id
}
