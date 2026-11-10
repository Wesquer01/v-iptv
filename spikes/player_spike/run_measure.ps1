# Executa o protótipo e mede CPU/memória do processo de fora, a cada 2 segundos.
# Uso:  powershell -File run_measure.ps1 -Tag autotest2 -AppArgs '--autotest','--seconds=15'
param(
  [string]$Tag = 'run',
  [string[]]$AppArgs = @('--autotest'),
  [int]$MaxMinutes = 30
)
$dir = $PSScriptRoot
$exe = Join-Path $dir 'build\windows\x64\runner\Release\player_spike.exe'
$out = Join-Path $dir "results_$Tag.jsonl"
$log = Join-Path $dir "mpv_$Tag.log"
$csv = Join-Path $dir "cpu_$Tag.csv"
$allArgs = $AppArgs + @("--out=$out", "--mpvlog=$log")
$p = Start-Process $exe -ArgumentList $allArgs -PassThru -WorkingDirectory $dir
$cores = [Environment]::ProcessorCount
$samples = New-Object System.Collections.Generic.List[object]
$prev = $null; $t0 = Get-Date
while (-not $p.HasExited -and ((Get-Date) - $t0).TotalMinutes -lt $MaxMinutes) {
  Start-Sleep 2
  try {
    $p.Refresh(); $cpu = $p.TotalProcessorTime.TotalMilliseconds; $now = Get-Date
    if ($prev) {
      $pct = ($cpu - $prev.cpu) / (($now - $prev.t).TotalMilliseconds * $cores) * 100
      $samples.Add([pscustomobject]@{ s = [int](($now - $t0).TotalSeconds); cpu = [math]::Round($pct, 1); ws_mb = [math]::Round($p.WorkingSet64 / 1MB) })
    }
    $prev = @{ cpu = $cpu; t = $now }
  } catch {}
}
if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; "TEMPO ESGOTADO: processo encerrado" }
$samples | Export-Csv $csv -NoTypeInformation
"Saiu com codigo: $($p.ExitCode)  nucleos: $cores  amostras: $($samples.Count)"
