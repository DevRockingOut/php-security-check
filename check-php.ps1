<#
.SYNOPSIS
  Checks a PHP runtime against php.net's live release + support data.

.DESCRIPTION
  Detects the running PHP version (Docker Compose service, container, local PHP,
  or a version you pass in), then compares it with php.net:
    - latest patch release of that branch   (php.net/releases/?json&version=X.Y)
    - branch support state / EOL date        (php.net/releases/states.php?json)
  Also reports a few security-relevant php.ini settings (not with -Version).

  Exit codes: 0 = OK, 1 = outdated / EOL / warnings, 2 = could not check.

.EXAMPLE
  check-php.ps1                         # docker compose service "wordpress" in current folder
  check-php.ps1 -Service app            # another compose service
  check-php.ps1 -Container my_wp_1      # a specific container
  check-php.ps1 -Local                  # php.exe on PATH
  check-php.ps1 -Version 8.4.27         # e.g. a version read from a host's phpinfo()
#>
param(
  [string]$Service = 'wordpress',
  [string]$Container,
  [switch]$Local,
  [string]$Version
)

$ErrorActionPreference = 'Stop'
$exit = 0

function Invoke-Php([string]$code) {
  if ($Container) { return (docker exec $Container php -r $code) }
  if ($Local)     { return (php -r $code) }
  return (docker compose exec -T $Service php -r $code)
}

# --- 1. Running version -------------------------------------------------------
$source = if ($Version) { 'manual' } elseif ($Container) { "container '$Container'" } elseif ($Local) { 'local php' } else { "compose service '$Service'" }
if (-not $Version) {
  try { $Version = (Invoke-Php 'echo PHP_VERSION;' | Out-String).Trim() }
  catch { Write-Output "ERROR: could not run PHP via $source : $($_.Exception.Message)"; exit 2 }
  if (-not $Version) { Write-Output "ERROR: no PHP version returned from $source (is it running?)"; exit 2 }
}
if ($Version -notmatch '^(\d+)\.(\d+)\.(\d+)') { Write-Output "ERROR: unrecognised version '$Version'"; exit 2 }
$major = $Matches[1]; $branch = "$($Matches[1]).$($Matches[2])"
$running = [version]"$($Matches[1]).$($Matches[2]).$($Matches[3])"

# --- 2. php.net data ------------------------------------------------------------
try {
  $latest = Invoke-RestMethod "https://www.php.net/releases/?json&version=$branch" -TimeoutSec 20
  $states = Invoke-RestMethod "https://www.php.net/releases/states.php?json" -TimeoutSec 20
} catch { Write-Output "ERROR: could not reach php.net : $($_.Exception.Message)"; exit 2 }

$info = $states.$major.$branch
$eolDate = if ($info.security_support_end) { ([datetimeoffset]$info.security_support_end).UtcDateTime.Date } else { [datetime]::MinValue }
$newestBranch = $states.PSObject.Properties | ForEach-Object { $_.Value.PSObject.Properties } |
  Where-Object { $_.Value.state -eq 'stable' } | Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1

Write-Output "PHP running  : $Version  ($source)"
Write-Output "Branch       : $branch  state=$($info.state)  security support ends $($eolDate.ToString('yyyy-MM-dd'))"
Write-Output "Latest $branch  : $($latest.version)  (released $($latest.date))"
if ($newestBranch) { Write-Output "Newest branch: $($newestBranch.Name)" }

# --- 3. Verdict -------------------------------------------------------------------
if (-not $info -or $info.state -eq 'eol' -or $eolDate -lt (Get-Date)) {
  Write-Output "STATUS       : CRITICAL - branch $branch is END OF LIFE, no security fixes. Upgrade branch."; $exit = 1
} elseif ($running -lt [version]$latest.version) {
  Write-Output "STATUS       : OUTDATED - $Version is missing security fixes from $($latest.version). Update/pull a newer image."
  Write-Output "               (Note: Debian/Ubuntu distro packages may backport fixes without changing the version - check the package changelog.)"
  $exit = 1
} else {
  Write-Output "STATUS       : OK - latest patch of a supported branch."
}
if ($exit -eq 0 -and ($eolDate - (Get-Date)).TotalDays -lt 90) {
  Write-Output "WARNING      : branch $branch reaches EOL on $($eolDate.ToString('yyyy-MM-dd')) - plan an upgrade."; $exit = 1
}

# --- 4. Security-relevant ini (CLI view; official Docker images share conf.d with Apache) ---
if ($source -ne 'manual') {
  $code = 'foreach(["expose_php","display_errors","allow_url_include","session.upload_progress.enabled","zend.exception_ignore_args"] as $k) echo $k."=".ini_get($k).PHP_EOL;'
  try {
    $ini = @{}
    Invoke-Php $code | ForEach-Object { $p = $_ -split '=', 2; if ($p.Count -eq 2) { $ini[$p[0]] = $p[1].Trim() } }
    $want = [ordered]@{
      'expose_php'                      = @('', '0', 'Off');
      'display_errors'                  = @('', '0', 'Off', 'stderr');
      'allow_url_include'               = @('', '0', 'Off');
      'session.upload_progress.enabled' = @('', '0', 'Off');
      'zend.exception_ignore_args'      = @('1', 'On')
    }
    Write-Output "ini settings :"
    foreach ($k in $want.Keys) {
      $v = $ini[$k]; $ok = $want[$k] -contains $v
      Write-Output ("  {0,-34} {1,-6} {2}" -f $k, $(if ($v -eq '') { '(off)' } else { $v }), $(if ($ok) { 'ok' } else { 'REVIEW' }))
    }
  } catch { Write-Output "ini settings : could not read ($($_.Exception.Message))" }
}

exit $exit
