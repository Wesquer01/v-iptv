# Cria a CHAVE DE ENVIO do V iptv para a Play Store (rode UMA vez só).
#
# O que faz:
#   - cria C:\dev\iptv-chave-android\upload-keystore.jks (a chave) e key.properties (onde o build a encontra);
#   - pede um nome (aparece no certificado) e uma senha, digitada só por você;
#   - nunca apaga nem substitui uma chave que já exista.
# A pasta fica FORA do projeto, então nunca vai para o git.
#
# Uso (PowerShell):  powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\criar_chave_android.ps1

$ErrorActionPreference = 'Stop'
$pasta = 'C:\dev\iptv-chave-android'
$chave = Join-Path $pasta 'upload-keystore.jks'
$props = Join-Path $pasta 'key.properties'

if ((Test-Path $chave) -or (Test-Path $props)) {
    Write-Host "Ja existe uma chave em $pasta. Nada foi alterado." -ForegroundColor Yellow
    Write-Host 'Se quiser mesmo criar outra, mova a pasta antiga para outro lugar antes (NAO apague: pode ser a unica copia).'
    exit 1
}

$keytool = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\keytool.exe' } else { 'keytool' }
if ($env:JAVA_HOME -and -not (Test-Path $keytool)) { throw "keytool nao encontrado em $keytool" }

Write-Host ''
Write-Host '=== Chave de envio do V iptv para a Play Store ===' -ForegroundColor Cyan
$nome = Read-Host 'Seu nome ou nome da empresa (aparece no certificado)'
if ([string]::IsNullOrWhiteSpace($nome)) { throw 'Nome vazio.' }
$nome = $nome -replace '[,=+<>#;\\"]', ' '

function Ler-Senha($texto) {
    $s = Read-Host $texto -AsSecureString
    $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
    try { return [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b) }
    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
}

Write-Host ''
Write-Host 'Crie uma senha forte (no minimo 12 caracteres). Anote num gerenciador de senhas.'
$senha = Ler-Senha 'Senha da chave'
if ($senha.Length -lt 12) { throw 'A senha precisa ter pelo menos 12 caracteres.' }
$conf = Ler-Senha 'Digite a senha de novo'
if ($senha -ne $conf) { throw 'As senhas nao conferem. Nada foi criado.' }

New-Item -ItemType Directory -Force $pasta | Out-Null
$env:V_IPTV_PW = $senha
try {
    & $keytool -genkeypair -keystore $chave -storetype PKCS12 -keyalg RSA -keysize 2048 -validity 10000 `
        -alias upload -dname "CN=$nome, C=BR" -storepass:env V_IPTV_PW -keypass:env V_IPTV_PW
    if ($LASTEXITCODE -ne 0) { throw 'keytool falhou.' }
} finally {
    Remove-Item Env:\V_IPTV_PW -ErrorAction SilentlyContinue
}

# key.properties: o build do Android le daqui (barras normais; "\" precisa ser dobrada neste formato).
$senhaProp = $senha -replace '\', '\'
$caminho = $chave -replace '\', '/'
@(
    "storeFile=$caminho",
    "storePassword=$senhaProp",
    "keyAlias=upload",
    "keyPassword=$senhaProp"
) | Set-Content -Path $props -Encoding ASCII
$senha = $null; $conf = $null; $senhaProp = $null

Write-Host ''
Write-Host 'Chave criada com sucesso!' -ForegroundColor Green
Write-Host "  $chave"
Write-Host ''
Write-Host 'IMPORTANTE - faca agora:' -ForegroundColor Yellow
Write-Host "  1. Copie a pasta $pasta para um pen drive E para uma nuvem sua (Google Drive, OneDrive)."
Write-Host '  2. Guarde a senha num gerenciador de senhas.'
Write-Host '  3. Nunca envie esses arquivos para ninguem (nem para mim).'
Write-Host 'Sem a chave e a senha voce nao consegue mandar atualizacoes do app para a Play Store'
Write-Host '(da para pedir ao Google para trocar a chave, mas demora alguns dias).'
