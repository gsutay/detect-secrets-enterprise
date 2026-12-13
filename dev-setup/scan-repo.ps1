<#
.SYNOPSIS
  Scans every file git tracks in one repository clone for secrets and prints a report of type,
  file and line for each finding, with the same shared settings as the pre-commit hook. Never
  prints secret values. Changes nothing in the repository.

.PARAMETER Path
  The repository clone to scan.

.PARAMETER NoVerify
  Don't check found credentials against the services that issued them. By default detect-secrets
  checks whether some credential types (for example Slack or Stripe keys) are live by calling the
  issuing service.

.PARAMETER Json
  Print the report as JSON.

.PARAMETER SaveBaseline
  Keep the scan result (a baseline file: hashes, types, files and lines; no secret values).
  Must be outside the repository.

.NOTES
  Exit status: 0 no findings, 1 findings, 2 usage or setup error.
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true, Position = 0)][string]$Path,
  [switch]$NoVerify,
  [switch]$Json,
  [string]$SaveBaseline
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$installDir = Join-Path $env:LOCALAPPDATA 'detect-secrets-setup'
$python = Join-Path $installDir 'venv\Scripts\python.exe'
$engine = Join-Path $installDir 'scan.py'
if (-not (Test-Path -LiteralPath $python) -or -not (Test-Path -LiteralPath $engine)) {
  Write-Host "Error: detect-secrets isn't installed. Run .\install.ps1 first." -ForegroundColor Red
  exit 2
}

$engineArgs = @('repo', $Path)
if ($NoVerify) { $engineArgs += '--no-verify' }
if ($Json) { $engineArgs += '--json' }
if ($SaveBaseline) { $engineArgs += @('--save-baseline', $SaveBaseline) }
& $python -I $engine @engineArgs
exit $LASTEXITCODE
