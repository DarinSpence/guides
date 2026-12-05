param([switch]$PullOnly)
$Vault = Join-Path $HOME 'myICOR'
$Dir   = Join-Path $HOME '.myicor-sync'
$Log   = Join-Path $Dir 'sync.log'
$Stop  = Join-Path $Dir 'STOPPED.txt'
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
if ((Test-Path $Log) -and ((Get-Item $Log).Length -gt 200KB)) {
  $keep = Get-Content $Log -Tail 200
  Set-Content -Path $Log -Value $keep
}
function Say($m) {
  Add-Content $Log ((Get-Date).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss') + 'Z ' + $m)
}
function Run {
  $out = & git -C $Vault @args 2>&1 | ForEach-Object { "$_" }
  $script:rc = $LASTEXITCODE
  $out
}
function Halt($why) {
  $why = ($why -replace '\s+', ' ')
  if ($why.Length -gt 300) { $why = $why.Substring(0, 300) + '...' }
  Say "STOPPED: $why"
  Set-Content $Stop "Sync stopped on $env:COMPUTERNAME. $why Delete this file after you fix it."
  exit 1
}

if (Test-Path $Stop) { Say 'still stopped: nothing done'; exit 1 }
$g = Join-Path $Vault '.git'
if (-not (Test-Path $g)) { Halt "No Git repo at $Vault." }
if ((Test-Path "$g\rebase-merge") -or (Test-Path "$g\rebase-apply") -or (Test-Path "$g\MERGE_HEAD")) {
  Halt 'A merge or rebase is half done.'
}

if (-not $PullOnly) {
  $null = Run add -A
  $null = Run diff --cached --quiet
  if ($script:rc -ne 0) {
    $stamp = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm') + 'Z'
    $o = Run commit -q -m "auto-sync $stamp $env:COMPUTERNAME"
    if ($script:rc -ne 0) { Halt "Commit failed: $o" }
    Say 'committed'
  }
}

$o = Run pull --rebase --autostash
if ($script:rc -ne 0) {
  $null = Run rebase --abort
  Halt "Pull failed (most likely a conflict): $o"
}
$bad = Run diff --name-only --diff-filter=U
if ($bad) { Halt "Conflicted files: $bad" }

if (-not $PullOnly) {
  $ahead = Run rev-list --count '@{u}..HEAD'
  if ($script:rc -eq 0 -and [int]"$ahead" -gt 0) {
    $o = Run push
    if ($script:rc -ne 0) {
      $o = Run pull --rebase --autostash
      if ($script:rc -ne 0) { $null = Run rebase --abort; Halt "Pull failed after a rejected push: $o" }
      $o = Run push
      if ($script:rc -ne 0) { Halt "Push failed: $o" }
    }
    Say 'pushed'
  }
}
Say 'ok'
