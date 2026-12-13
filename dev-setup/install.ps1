<#
.SYNOPSIS
  Installs detect-secrets for one user on Windows, and a global git pre-commit hook that scans
  staged files before every commit.

.DESCRIPTION
  What it changes:
    - Installs the tool in its own Python virtual environment in
      %LOCALAPPDATA%\detect-secrets-setup.
    - Adds %LOCALAPPDATA%\detect-secrets-setup\bin (detect-secrets and detect-secrets-hook
      commands) to your user PATH, unless -NoPathChange.
    - Sets the global git setting core.hooksPath (unless -NoHook). Any global hooks directory
      set before is remembered, still runs, and is restored by uninstall.ps1.

  Needs Git for Windows and Python 3.10 or later from python.org (the "py" launcher).

.PARAMETER DryRun
  Print what would change; change nothing.

.PARAMETER NoHook
  Install the tool only; leave git configuration alone.

.PARAMETER NoPathChange
  Leave your user PATH alone. The commands are then in %LOCALAPPDATA%\detect-secrets-setup\bin.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\install.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [switch]$DryRun,
  [switch]$NoHook,
  [switch]$NoPathChange
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Fail([string]$Message) {
  Write-Host "Error: $Message" -ForegroundColor Red
  exit 1
}

if ([Environment]::OSVersion.Platform -ne 'Win32NT') {
  Fail 'this installer is for Windows. On Linux or macOS use install.sh.'
}

$here = $PSScriptRoot
$lockFile = Join-Path $here 'requirements.lock'
$dispatchFile = Join-Path $here 'hooks\dispatch.sh'
$supportFiles = @('scan.py', 'scan-settings.txt', 'skip-origins.txt')
foreach ($f in @($lockFile, $dispatchFile) + ($supportFiles | ForEach-Object { Join-Path $here $_ })) {
  if (-not (Test-Path -LiteralPath $f -PathType Leaf)) {
    Fail "missing $f. Run this script from the unpacked setup package."
  }
}

$pinLine = Get-Content -LiteralPath $lockFile | Where-Object { $_ -match '^detect-secrets==(\S+)' } | Select-Object -First 1
if (-not $pinLine) { Fail "no detect-secrets pin in $lockFile." }
$toolVersion = ([regex]::Match($pinLine, '^detect-secrets==([^\s\\]+)')).Groups[1].Value
$packageVersion = 'dev'
foreach ($candidate in @((Join-Path $here 'VERSION'), (Join-Path (Split-Path -Parent $here) 'VERSION'))) {
  if (Test-Path -LiteralPath $candidate -PathType Leaf) {
    $packageVersion = (Get-Content -LiteralPath $candidate -Raw).Trim()
    break
  }
}

$installDir = Join-Path $env:LOCALAPPDATA 'detect-secrets-setup'
$venv = Join-Path $installDir 'venv'
$backup = Join-Path $installDir 'venv.previous'
$binDir = Join-Path $installDir 'bin'
$hooksDir = Join-Path $installDir 'hooks'
$hooksDirGit = $hooksDir -replace '\\', '/'

# Hooks git can run. Each gets a copy of dispatch.sh so the repository's own hooks keep running.
$hookNames = @(
  'applypatch-msg', 'pre-applypatch', 'post-applypatch', 'pre-commit', 'pre-merge-commit',
  'prepare-commit-msg', 'commit-msg', 'post-commit', 'pre-rebase', 'post-checkout', 'post-merge',
  'pre-push', 'pre-receive', 'update', 'proc-receive', 'post-receive', 'post-update',
  'reference-transaction', 'push-to-checkout', 'pre-auto-gc', 'post-rewrite',
  'sendemail-validate', 'post-index-change'
)

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
  Fail 'git is not installed. Install Git for Windows: https://git-scm.com/download/win'
}

# Returns the full path of a Python 3.10+ interpreter with the venv module, or $null.
function Find-Python {
  $check = 'import sys, venv, ensurepip; sys.exit(sys.version_info < (3, 10))'
  $candidates = @()
  if (Get-Command py -ErrorAction SilentlyContinue) { $candidates += , @('py', '-3') }
  $python = Get-Command python -ErrorAction SilentlyContinue
  # The python.exe under WindowsApps only opens the Microsoft Store; skip it.
  if ($python -and $python.Source -notlike '*\WindowsApps\*') { $candidates += , @($python.Source) }
  foreach ($c in $candidates) {
    $exe = $c[0]
    $pre = @($c | Select-Object -Skip 1)
    try {
      & $exe @pre -c $check 2>$null
      if ($LASTEXITCODE -eq 0) {
        return (& $exe @pre -c 'import sys; print(sys.executable)').Trim()
      }
    } catch { }
  }
  return $null
}
$pythonExe = Find-Python
if (-not $pythonExe) {
  Fail 'Python 3.10 or later is required. Install it from https://www.python.org/downloads/windows/ (keep "py launcher" selected), then run this again.'
}
$pythonVersion = (& $pythonExe -c 'import platform; print(platform.python_version())').Trim()

$currentHooksPath = $null
try { $currentHooksPath = (& git config --global --get core.hooksPath) 2>$null } catch { }
if ($currentHooksPath) { $currentHooksPath = "$currentHooksPath".Trim() }
$hookAlreadySet = $currentHooksPath -and (($currentHooksPath -replace '\\', '/') -ieq $hooksDirGit)

Write-Host "detect-secrets $toolVersion (setup package $packageVersion)"
Write-Host "  Python:        $pythonExe ($pythonVersion)"
Write-Host "  Install into:  $installDir"
if ($NoPathChange) {
  Write-Host "  Commands in:   $binDir (your PATH is left alone: -NoPathChange)"
} else {
  Write-Host "  Commands in:   $binDir (added to your user PATH)"
}
if ($NoHook) {
  Write-Host '  Git hook:      not installed (-NoHook)'
} elseif ($hookAlreadySet) {
  Write-Host "  Git hook:      already set (core.hooksPath = $hooksDirGit)"
} elseif ($currentHooksPath) {
  Write-Host "  Git hook:      core.hooksPath $currentHooksPath -> $hooksDirGit (old hooks still run)"
} else {
  Write-Host "  Git hook:      set core.hooksPath = $hooksDirGit"
}

if ($DryRun) {
  Write-Host ''
  Write-Host 'Dry run: nothing changed. Run again without -DryRun to install.'
  exit 0
}

function Invoke-Checked([string]$What, [scriptblock]$Command) {
  & $Command
  if ($LASTEXITCODE -ne 0) { throw "$What failed (exit code $LASTEXITCODE)." }
}

# Keep the previous environment until the new one works, so a failed install changes nothing.
New-Item -ItemType Directory -Force -Path $installDir | Out-Null
if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
if (Test-Path -LiteralPath $venv) { Move-Item -LiteralPath $venv -Destination $backup }

try {
  Write-Host ''
  Write-Host 'Creating virtual environment...'
  Invoke-Checked 'Creating the virtual environment' { & $pythonExe -m venv $venv }
  $venvPython = Join-Path $venv 'Scripts\python.exe'

  Write-Host "Installing detect-secrets $toolVersion and its dependencies (hash-checked)..."
  Invoke-Checked 'Installing detect-secrets' {
    & $venvPython -m pip install --quiet --disable-pip-version-check --no-input `
      --require-hashes --only-binary=:all: -r $lockFile
  }

  # Always run the tool through the venv's python.exe (signed by the Python Software Foundation),
  # never pip's generated detect-secrets.exe launchers: Smart App Control and WDAC/AppLocker
  # policies block unsigned executables like those. -I keeps the current folder off sys.path.
  $installed = (& $venvPython -I -m detect_secrets --version).Trim()
  if ($installed -ne $toolVersion) {
    throw "installed version is $installed, expected $toolVersion."
  }

  # Validate the shared settings with the new environment before anything else changes.
  $settingsCheck = (& $venvPython -I (Join-Path $here 'scan.py') check-settings)
  if ($LASTEXITCODE -ne 0) {
    throw "the package's scan-settings.txt or skip-origins.txt is invalid (see above)."
  }
} catch {
  if (Test-Path -LiteralPath $venv) { Remove-Item -LiteralPath $venv -Recurse -Force }
  if (Test-Path -LiteralPath $backup) { Move-Item -LiteralPath $backup -Destination $venv }
  Fail "$($_.Exception.Message) The previous install, if any, was kept."
}
if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force }
foreach ($f in $supportFiles) {
  Copy-Item -LiteralPath (Join-Path $here $f) -Destination $installDir -Force
}
$utf8NoBom = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $installDir 'VERSION'), "$packageVersion`n", $utf8NoBom)

# Command shims, so the virtual environment's own python.exe never lands on PATH.
New-Item -ItemType Directory -Force -Path $binDir | Out-Null
$shims = @{ 'detect-secrets' = 'detect_secrets'; 'detect-secrets-hook' = 'detect_secrets.pre_commit_hook' }
foreach ($cmd in $shims.Keys) {
  $shim = "@`"%~dp0..\venv\Scripts\python.exe`" -I -m $($shims[$cmd]) %*`r`n"
  [IO.File]::WriteAllText((Join-Path $binDir "$cmd.cmd"), $shim, (New-Object Text.ASCIIEncoding))
}
$pathAdded = $false
if (-not $NoPathChange) {
  $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
  $parts = @()
  if ($userPath) { $parts = @($userPath -split ';' | Where-Object { $_ }) }
  if ($parts -notcontains $binDir) {
    [Environment]::SetEnvironmentVariable('Path', (($parts + $binDir) -join ';'), 'User')
    $pathAdded = $true
  }
}

if (-not $NoHook) {
  New-Item -ItemType Directory -Force -Path $hooksDir | Out-Null
  # Git for Windows runs hooks with its own sh; the script must have LF line endings.
  $dispatch = [IO.File]::ReadAllText($dispatchFile) -replace "`r`n", "`n"
  foreach ($name in $hookNames) {
    [IO.File]::WriteAllText((Join-Path $hooksDir $name), $dispatch, $utf8NoBom)
  }
  if ($currentHooksPath -and -not $hookAlreadySet) {
    [IO.File]::WriteAllText((Join-Path $installDir 'previous-hooks-path'), "$currentHooksPath`n", $utf8NoBom)
  }
  Invoke-Checked 'Setting core.hooksPath' { & git config --global core.hooksPath $hooksDirGit }
}

Write-Host ''
Write-Host "Installed: detect-secrets $installed. $settingsCheck"
if ($pathAdded) {
  Write-Host 'Open a new terminal to use the detect-secrets command (your PATH changed).'
}
if (-not $NoHook) {
  Write-Host 'Every git commit now scans the staged files. Repositories without .secrets.baseline'
  Write-Host "report every finding. Your repositories' own hooks still run."
}
Write-Host 'To check a whole repository: .\scan-repo.ps1 <path-to-clone>'
Write-Host 'To remove: .\uninstall.ps1'
