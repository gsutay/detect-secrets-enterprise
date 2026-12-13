<#
.SYNOPSIS
  Removes what install.ps1 added on Windows, and restores the global git hooks setting that was
  in place before.

.PARAMETER DryRun
  Print what would change; change nothing.
#>
[CmdletBinding()]
param([switch]$DryRun)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$installDir = Join-Path $env:LOCALAPPDATA 'detect-secrets-setup'
$binDir = Join-Path $installDir 'bin'
$hooksDirGit = (Join-Path $installDir 'hooks') -replace '\\', '/'

$current = $null
try { $current = (& git config --global --get core.hooksPath) 2>$null } catch { }
if ($current) { $current = "$current".Trim() }
$ours = $current -and (($current -replace '\\', '/') -ieq $hooksDirGit)
$previousFile = Join-Path $installDir 'previous-hooks-path'
$previous = $null
if (Test-Path -LiteralPath $previousFile) { $previous = (Get-Content -LiteralPath $previousFile -Raw).Trim() }

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = @()
if ($userPath) { $parts = @($userPath -split ';' | Where-Object { $_ }) }
$inPath = $parts -contains $binDir

$actions = @()
if ($ours) {
  if ($previous) { $actions += "restore global core.hooksPath to $previous" }
  else { $actions += 'unset global core.hooksPath' }
} elseif ($current) {
  $actions += "leave global core.hooksPath ($current) alone: it isn't this install's"
}
if ($inPath) { $actions += "remove $binDir from your user PATH" }
if (Test-Path -LiteralPath $installDir) { $actions += "delete $installDir" }

if ($actions.Count -eq 0) {
  Write-Host "Nothing to remove: the detect-secrets developer setup isn't installed."
  exit 0
}
Write-Host 'Uninstall will:'
$actions | ForEach-Object { Write-Host "  - $_" }
if ($DryRun) {
  Write-Host 'Dry run: nothing changed.'
  exit 0
}

if ($ours) {
  if ($previous) { & git config --global core.hooksPath $previous }
  else { & git config --global --unset core.hooksPath }
}
if ($inPath) {
  [Environment]::SetEnvironmentVariable('Path', (($parts | Where-Object { $_ -ne $binDir }) -join ';'), 'User')
}
if (Test-Path -LiteralPath $installDir) { Remove-Item -LiteralPath $installDir -Recurse -Force }
Write-Host 'Done.'
