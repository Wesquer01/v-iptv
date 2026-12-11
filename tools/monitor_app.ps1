# TESTE LONGO (estabilidade): mede memória e CPU do app a cada minuto e resume no final.
# Só OBSERVA o processo do app ("iptv_app" na pasta de desenvolvimento, "V iptv" no pacote) — não usa nem lê senhas, nem acessa a rede.
#
# Uso (no PowerShell):
#   powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\monitor_app.ps1 -Horas 3
# Para parar antes: Ctrl+C (o resumo pode ser refeito depois com -SoResumo).
#   powershell -ExecutionPolicy Bypass -File C:\dev\iptv\tools\monitor_app.ps1 -SoResumo
param(
  [double]$Horas = 3,
  [int]$IntervaloSeg = 60,
  [switch]$SoResumo
)
$ErrorActionPreference = 'Stop'
$saidaDir = Join-Path (Split-Path $PSScriptRoot -Parent) 'private'   # pasta ignorada pelo Git
New-Item -ItemType Directory -Force $saidaDir | Out-Null
$csv = Join-Path $saidaDir 'soak_ultimo.csv'
$eventos = Join-Path $env:LOCALAPPDATA 'PlayerIPTV\logs\playback.log'
$cult = [Globalization.CultureInfo]::InvariantCulture
$nomesProcesso = @('iptv_app', 'V iptv')

function Resumo {
  if (-not (Test-Path $csv)) { Write-Host 'Nenhuma medição encontrada.'; return }
  $d = Import-Csv $csv | ForEach-Object {
    [pscustomobject]@{ min = [double]::Parse($_.minuto, $cult); ws = [double]::Parse($_.ws_mb, $cult)
      priv = [double]::Parse($_.privada_mb, $cult); cpu = [double]::Parse($_.cpu_pct, $cult); vivo = $_.vivo } }
  $ok = @($d | Where-Object vivo -eq 'sim')
  if ($ok.Count -lt 2) { Write-Host 'Poucas medições para resumir.'; return }
  # Tendência da memória privada (MB por hora) por regressão linear simples.
  $n = $ok.Count; $mx = ($ok.min | Measure-Object -Average).Average; $my = ($ok.priv | Measure-Object -Average).Average
  $num = 0; $den = 0; foreach ($p in $ok) { $num += ($p.min - $mx) * ($p.priv - $my); $den += [math]::Pow($p.min - $mx, 2) }
  $incl = if ($den -gt 0) { $num / $den * 60 } else { 0 }
  # Ignora os 10 primeiros minutos (aquecimento: buffers e caches enchendo) para a tendência "estável".
  $est = @($ok | Where-Object { $_.min -ge 10 })
  $inclEst = 0
  if ($est.Count -ge 3) {
    $mx2 = ($est.min | Measure-Object -Average).Average; $my2 = ($est.priv | Measure-Object -Average).Average
    $n2 = 0; $d2 = 0; foreach ($p in $est) { $n2 += ($p.min - $mx2) * ($p.priv - $my2); $d2 += [math]::Pow($p.min - $mx2, 2) }
    if ($d2 -gt 0) { $inclEst = $n2 / $d2 * 60 }
  }
  $quedas = @($d | Where-Object vivo -eq 'nao').Count
  $r = New-Object System.Collections.Generic.List[string]
  $r.Add(("Duração medida: {0:N0} min ({1} amostras)" -f $ok[-1].min, $n))
  $r.Add(("Memória privada: início {0:N0} MB · fim {1:N0} MB · mín {2:N0} · máx {3:N0}" -f $ok[0].priv, $ok[-1].priv, ($ok.priv | Measure-Object -Minimum).Minimum, ($ok.priv | Measure-Object -Maximum).Maximum))
  $r.Add(("Memória em uso (working set): início {0:N0} MB · fim {1:N0} MB · máx {2:N0}" -f $ok[0].ws, $ok[-1].ws, ($ok.ws | Measure-Object -Maximum).Maximum))
  $r.Add(("Tendência da memória privada: {0:+0.0;-0.0} MB/hora (total) · {1:+0.0;-0.0} MB/hora (após 10 min)" -f $incl, $inclEst))
  $r.Add(("CPU média: {0:N1}% · máx {1:N1}% (% da máquina inteira)" -f ($ok.cpu | Measure-Object -Average).Average, ($ok.cpu | Measure-Object -Maximum).Maximum))
  $r.Add("Amostras com o app fechado/caído: $quedas")
  if (Test-Path $eventos) {
    $ini = (Import-Csv $csv)[0].hora
    $ev = Get-Content $eventos | Where-Object { $_.Split(';')[0] -ge $ini }
    $rec = @($ev | Where-Object { $_ -match ';reconnecting;1;' }).Count
    $tent = @($ev | Where-Object { $_ -match ';reconnecting;' }).Count
    $fal = @($ev | Where-Object { $_ -match ';failed;' }).Count
    $r.Add("Eventos do player no período: $rec queda(s) com reconexão ($tent tentativa(s) no total), $fal falha(s) definitiva(s)")
  } else { $r.Add('Registro de eventos do player não encontrado.') }
  $txt = $r -join "`r`n"
  Set-Content -Path (Join-Path $saidaDir 'soak_resumo.txt') -Value $txt -Encoding UTF8
  Write-Host "`n===== RESUMO =====" -ForegroundColor Cyan; Write-Host $txt
  Write-Host "`n(Arquivos em $saidaDir — sem senhas. Avise no chat: 'terminei o teste longo'.)" -ForegroundColor Green
}

if ($SoResumo) { Resumo; exit 0 }

Write-Host '=== Teste longo do V iptv ===' -ForegroundColor Cyan
Write-Host '1) Abra o app, entre num canal AO VIVO e deixe tocando (pode pôr em tela cheia).'
Write-Host '2) Não use a assinatura em outro aparelho durante o teste.'
Write-Host "3) Este script mede por $Horas hora(s). Ctrl+C para parar antes.`n"
Write-Host 'Esperando o app abrir...'
$p = $null
while (-not $p) { $p = Get-Process -Name $nomesProcesso -ErrorAction SilentlyContinue | Select-Object -First 1; if (-not $p) { Start-Sleep 3 } }
Write-Host "App encontrado (processo $($p.Id)). Medindo a cada $IntervaloSeg s..." -ForegroundColor Green

'hora,minuto,ws_mb,privada_mb,cpu_pct,handles,threads,vivo' | Set-Content $csv -Encoding UTF8
$nucleos = [Environment]::ProcessorCount
$t0 = Get-Date; $fim = $t0.AddHours($Horas)
$cpuAnt = $p.TotalProcessorTime.TotalMilliseconds; $tAnt = Get-Date
try {
  while ((Get-Date) -lt $fim) {
    Start-Sleep -Seconds $IntervaloSeg
    $agora = Get-Date; $min = ($agora - $t0).TotalMinutes
    $vivo = $false
    try { $p.Refresh(); $vivo = -not $p.HasExited } catch { $vivo = $false }
    if (-not $vivo) {
      # app fechou/caiu: registra e tenta achar de novo (se o usuário reabrir)
      ('{0},{1},0,0,0,0,0,nao' -f $agora.ToString('s'), $min.ToString('0.0', $cult)) | Add-Content $csv
      Write-Host ("{0:HH:mm}  APP FECHADO/CAIU" -f $agora) -ForegroundColor Red
      $p = Get-Process -Name $nomesProcesso -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($p) { $cpuAnt = $p.TotalProcessorTime.TotalMilliseconds; $tAnt = Get-Date }
      while (-not $p -and (Get-Date) -lt $fim) { Start-Sleep 5; $p = Get-Process -Name $nomesProcesso -ErrorAction SilentlyContinue | Select-Object -First 1 }
      continue
    }
    $cpuMs = $p.TotalProcessorTime.TotalMilliseconds
    $cpu = ($cpuMs - $cpuAnt) / (($agora - $tAnt).TotalMilliseconds * $nucleos) * 100
    $cpuAnt = $cpuMs; $tAnt = $agora
    $ws = $p.WorkingSet64 / 1MB; $priv = $p.PrivateMemorySize64 / 1MB
    ('{0},{1},{2},{3},{4},{5},{6},sim' -f $agora.ToString('s'), $min.ToString('0.0', $cult), $ws.ToString('0', $cult),
      $priv.ToString('0', $cult), $cpu.ToString('0.0', $cult), $p.HandleCount, $p.Threads.Count) | Add-Content $csv
    Write-Host ("{0:HH:mm}  {1,5:N0} min  memória {2,5:N0} MB (privada {3,5:N0})  CPU {4,5:N1}%" -f $agora, $min, $ws, $priv, $cpu)
  }
} finally {
  Resumo
}
