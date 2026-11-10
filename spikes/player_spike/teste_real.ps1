# TESTE COM A SUA ASSINATURA — execute VOCÊ MESMO no PowerShell:
#   powershell -ExecutionPolicy Bypass -File C:\dev\iptv\spikes\player_spike\teste_real.ps1
#
# O que este script faz (tudo fica só no seu computador):
#   1. Pergunta o modo: Xtream (servidor/usuário/senha) ou link M3U. Nada disso é gravado em arquivo
#      (exceto as URLs dos 3-4 canais escolhidos, em local_streams.txt, que o player precisa ler).
#   2. Xtream: faz login, baixa categorias/canais e conta filmes/séries, medindo tempos.
#      M3U: baixa a lista para .\private\lista.m3u (pasta ignorada pelo Git) e mede a leitura com o núcleo.
#   4. Escolhe 3 canais ao vivo de grupos diferentes (+ o 1º deles em HLS .m3u8) e grava em local_streams.txt.
#   5. Roda o teste automático do player (abre uma janela por ~3 minutos — pode deixar).
#   6. Gera um RESUMO sem senhas: .\private\RESUMO_PARA_CLAUDE.txt
#
# Nenhum dado é enviado a ninguém além do seu próprio servidor IPTV.

$ErrorActionPreference = 'Stop'
$dir = $PSScriptRoot
$priv = Join-Path $dir 'private'
New-Item -ItemType Directory -Force $priv | Out-Null
$lista = Join-Path $priv 'lista.m3u'

$UA = 'IPTVPlayerTest/0.1'
$escolhidos = New-Object System.Collections.Generic.List[object]
$extraSegredos = New-Object System.Collections.Generic.List[string]
$infoXtream = New-Object System.Collections.Generic.List[string]
$bench = '(não se aplica)'
$tamMb = 0

function Explica-Erro($e) {
  $msg = $e.Exception.Message
  if ($msg -match '\(52[0-9]\)') { return "$msg`n  -> Erro 52x do Cloudflare: o SERVIDOR DO PROVEDOR não respondeu. Tente mais tarde ou confirme com o provedor se ele está no ar." }
  if ($msg -match '\(40[13]\)') { return "$msg`n  -> Acesso negado: confira usuário/senha ou se a assinatura está ativa." }
  if ($msg -match '\(404\)') { return "$msg`n  -> Endereço não encontrado: confira o endereço do servidor (e a porta, se houver)." }
  return $msg
}

Write-Host "`n=== Teste com a sua assinatura ===" -ForegroundColor Cyan
Write-Host 'IMPORTANTE: feche outros apps de IPTV (TV, celular) durante o teste —' -ForegroundColor Yellow
Write-Host 'muitas assinaturas permitem só 1 conexão ao mesmo tempo.' -ForegroundColor Yellow
$modo = Read-Host "`nComo conectar?  1 = servidor/usuário/senha (Xtream, recomendado)   2 = link M3U"
$sw = [Diagnostics.Stopwatch]::StartNew()

if ($modo -eq '2') {
  # ---------------- MODO M3U ----------------
  $url = Read-Host 'Cole o link M3U e aperte Enter'
  if (-not $url.StartsWith('http')) { Write-Host 'Link inválido.' -ForegroundColor Red; exit 1 }
  $extraSegredos.Add(([Uri]$url).Host)
  if (([Uri]$url).Query) { $extraSegredos.Add(([Uri]$url).Query.TrimStart('?')) }
  Write-Host 'Baixando a lista (pode demorar alguns minutos)...'
  try {
    Invoke-WebRequest -Uri $url -OutFile $lista -UseBasicParsing -UserAgent $UA -TimeoutSec 600
  } catch { Write-Host "Falha ao baixar: $(Explica-Erro $_)" -ForegroundColor Red; exit 1 }
  $sw.Stop()
  $url = $null
  $tamMb = [math]::Round((Get-Item $lista).Length / 1MB, 1)
  Write-Host "Lista baixada: $tamMb MB em $([math]::Round($sw.Elapsed.TotalSeconds)) s"
  Write-Host 'Medindo a leitura da lista com o núcleo...'
  $bench = & (Join-Path $dir '..\core_spike\bench_data\bench.exe') fluxo $lista | Out-String
} else {
  # ---------------- MODO XTREAM ----------------
  $srv = (Read-Host 'Endereço do servidor (ex.: http://exemplo.com ou http://exemplo.com:8080)').Trim().TrimEnd('/')
  if (-not $srv.StartsWith('http')) { $srv = "http://$srv" }
  $usr = (Read-Host 'Usuário').Trim()
  $sec = Read-Host 'Senha (não aparece enquanto digita)' -AsSecureString
  $senha = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
  $extraSegredos.Add(([Uri]$srv).Host); $extraSegredos.Add($usr); $extraSegredos.Add($senha)
  $api = "$srv/player_api.php?username=$([uri]::EscapeDataString($usr))&password=$([uri]::EscapeDataString($senha))"

  function Get-Api([string]$extra, [string]$rotulo) {
    $t = [Diagnostics.Stopwatch]::StartNew()
    $r = Invoke-WebRequest -Uri ($api + $extra) -UseBasicParsing -UserAgent $UA -TimeoutSec 300
    $t.Stop()
    $kb = [math]::Round($r.RawContentLength / 1KB)
    $script:infoXtream.Add("  ${rotulo}: $($t.ElapsedMilliseconds) ms, $kb KB")
    return $r.Content
  }

  Write-Host 'Fazendo login...'
  try { $login = Get-Api '' 'login' | ConvertFrom-Json } catch { Write-Host "Falha no login: $(Explica-Erro $_)" -ForegroundColor Red; exit 1 }
  if ("$($login.user_info.auth)" -ne '1') { Write-Host 'Login recusado: confira usuário e senha.' -ForegroundColor Red; exit 1 }
  $exp = if ($login.user_info.exp_date) { [DateTimeOffset]::FromUnixTimeSeconds([long]$login.user_info.exp_date).LocalDateTime.ToString('dd/MM/yyyy') } else { 'sem data' }
  $infoXtream.Insert(0, "  conta: status=$($login.user_info.status) expira=$exp conexões_ativas=$($login.user_info.active_cons) máx=$($login.user_info.max_connections)")
  $infoXtream.Insert(1, "  servidor: fuso=$($login.server_info.timezone) https_port=$($login.server_info.https_port) formatos=$($login.user_info.allowed_output_formats -join ',')")
  Write-Host "Login OK. Status: $($login.user_info.status), expira em $exp, conexões: $($login.user_info.active_cons)/$($login.user_info.max_connections)" -ForegroundColor Green

  Write-Host 'Baixando categorias e canais ao vivo...'
  try {
    $cats = Get-Api '&action=get_live_categories' 'categorias ao vivo' | ConvertFrom-Json
    $liveJson = Get-Api '&action=get_live_streams' 'canais ao vivo'
  } catch { Write-Host "Falha: $(Explica-Erro $_)" -ForegroundColor Red; exit 1 }
  $live = $liveJson | ConvertFrom-Json
  $infoXtream.Add("  totais: categorias ao vivo=$(@($cats).Count) canais ao vivo=$(@($live).Count)")
  Write-Host 'Contando filmes e séries (só para o planejamento; pode demorar)...'
  foreach ($a in @(@('get_vod_streams', 'filmes', '"stream_id"'), @('get_series', 'séries', '"series_id"'))) {
    try {
      $txt = Get-Api "&action=$($a[0])" $a[1]
      $infoXtream.Add("  total de $($a[1]): $(([regex]::Matches($txt, $a[2])).Count)")
      $txt = $null
    } catch { $infoXtream.Add("  $($a[1]): falhou ($($_.Exception.Message))") }
  }
  $sw.Stop()
  $nomeCat = @{}; foreach ($c in @($cats)) { $nomeCat["$($c.category_id)"] = $c.category_name }
  $usadas = @{}
  foreach ($s in @($live)) {
    $cid = "$($s.category_id)"
    if ($usadas.ContainsKey($cid)) { continue }
    $usadas[$cid] = $true
    $escolhidos.Add([pscustomobject]@{ nome = ("$($s.name)" -replace '\|', '/').Trim(); grupo = $nomeCat[$cid]; url = "$srv/live/$usr/$senha/$($s.stream_id).ts" })
    if ($escolhidos.Count -ge 3) { break }
  }
  $live = $null; $liveJson = $null
}

if ($modo -eq '2') {
Write-Host 'Escolhendo canais ao vivo para o teste...'
$grupos = @{}
$extinf = $null
foreach ($linha in [IO.File]::ReadLines($lista)) {
  $l = $linha.Trim()
  if ($l.StartsWith('#EXTINF', 'OrdinalIgnoreCase')) { $extinf = $l; continue }
  if ($l -eq '' -or $l.StartsWith('#')) { continue }
  if ($extinf -and $l -match '/live/' -and $l -notmatch '/(movie|series)/') {
    $g = if ($extinf -match 'group-title="([^"]*)"') { $Matches[1] } else { '?' }
    $nome = ($extinf -split ',', 2)[-1] -replace '\|', '/'
    if (-not $grupos.ContainsKey($g)) {
      $grupos[$g] = $true
      $escolhidos.Add([pscustomobject]@{ nome = $nome.Trim(); grupo = $g; url = $l })
    }
  }
  $extinf = $null
  if ($escolhidos.Count -ge 3) { break }
}
}
if ($escolhidos.Count -lt 2) { Write-Host 'Não encontrei canais ao vivo suficientes na lista.' -ForegroundColor Red; exit 1 }

$linhas = @('# Gerado por teste_real.ps1 — ARQUIVO PRIVADO')
foreach ($c in $escolhidos) { $linhas += "$($c.nome) [TS]|$($c.url)" }
$hls = $escolhidos[0].url -replace '\.ts($|\?)', '.m3u8$1'
if ($hls -ne $escolhidos[0].url) { $linhas += "$($escolhidos[0].nome) [HLS]|$hls" }
else { $linhas += "$($escolhidos[0].nome) [HLS]|$($escolhidos[0].url).m3u8" }
Set-Content -Path (Join-Path $dir 'local_streams.txt') -Value $linhas -Encoding UTF8

# Os 6 streams públicos ocupam os índices 0..5; os privados começam no 6.
$nPriv = $linhas.Count - 1
$only = (6..(5 + $nPriv)) -join ','
Write-Host "Rodando o player com $nPriv canais (uma janela vai abrir; aguarde ~3 min)..."
& (Join-Path $dir 'run_measure.ps1') -Tag real -AppArgs '--autotest', '--seconds=20', "--only=$only", '--switch=6,7' | Out-Null

# ----- Resumo sem senhas -----
$res = Join-Path $dir 'results_real.jsonl'
$log = Join-Path $dir 'mpv_real.log'
$cpu = Join-Path $dir 'cpu_real.csv'
$resumo = New-Object System.Collections.Generic.List[string]
if ($modo -eq '2') {
  $resumo.Add("Modo M3U. Lista: $tamMb MB, download $([math]::Round($sw.Elapsed.TotalSeconds)) s")
  $resumo.Add('--- leitura da lista (núcleo):')
  $resumo.Add(($bench -replace [regex]::Escape($lista), 'lista.m3u').Trim())
} else {
  $resumo.Add("Modo Xtream. Tempo total da API: $([math]::Round($sw.Elapsed.TotalSeconds)) s")
  foreach ($i in $infoXtream) { $resumo.Add($i) }
}
$resumo.Add('--- canais testados (nome / grupo):')
foreach ($c in $escolhidos) { $resumo.Add("  $($c.nome) / $($c.grupo)") }
$resumo.Add('--- resultados do player:')
if (Test-Path $res) { Get-Content $res | ForEach-Object { $resumo.Add($_) } }
$resumo.Add('--- linhas do log do mpv (tempos, avisos e erros):')
if (Test-Path $log) {
  Get-Content $log | Where-Object { $_ -match 'Opening done|Opening failed|VO: \[|AO: \[|\[(error|warn|fatal)\]|Video --vid|Audio --aid|Subs --sid|hwdec|EOF code' } |
    Select-Object -First 400 | ForEach-Object { $resumo.Add($_) }
}
if (Test-Path $cpu) { $resumo.Add('--- CPU/memória (s,cpu%,MB):'); Get-Content $cpu | ForEach-Object { $resumo.Add($_) } }

# Segurança extra: mascara qualquer pedaço de caminho das URLs dos canais (usuário/senha)
$segredos = New-Object System.Collections.Generic.HashSet[string]
foreach ($s in $extraSegredos) { if ($s -and $s.Length -gt 2) { $segredos.Add($s) | Out-Null; $segredos.Add([uri]::EscapeDataString($s)) | Out-Null } }
foreach ($c in $escolhidos) {
  $u = [Uri]$c.url
  $segredos.Add($u.Host) | Out-Null
  foreach ($s in $u.AbsolutePath.Split('/')) { if ($s.Length -gt 2 -and $s -ne 'live') { $segredos.Add($s) | Out-Null } }
  if ($u.Query) { $segredos.Add($u.Query.TrimStart('?')) | Out-Null }
}
$texto = $resumo -join "`r`n"
foreach ($s in ($segredos | Sort-Object Length -Descending)) { $texto = $texto.Replace($s, '***') }
$saida = Join-Path $priv 'RESUMO_PARA_CLAUDE.txt'
Set-Content -Path $saida -Value $texto -Encoding UTF8
$senha = $null; $sec = $null; $api = $null

Write-Host "`nPRONTO. Resumo (sem senhas) em: $saida" -ForegroundColor Green
Write-Host 'Volte ao chat e escreva: "terminei o teste".'
