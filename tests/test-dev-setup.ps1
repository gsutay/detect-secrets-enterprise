<#
.SYNOPSIS
  End-to-end test of the Windows developer setup: install, hook behavior, shared settings,
  skip-origins, scan-repo, reinstall and uninstall.

.DESCRIPTION
  Runs in a sandbox: LOCALAPPDATA points at a temporary folder, GIT_CONFIG_GLOBAL at a temporary
  file, and the installer runs with -NoPathChange, so your own git configuration, user PATH and
  install are never touched. Needs Git for Windows, Python 3.10+ and network access to PyPI.

.PARAMETER PackageDir
  Folder with install.ps1; defaults to dev-setup\. CI passes an unpacked release package.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tests\test-dev-setup.ps1
#>
[CmdletBinding()]
param([string]$PackageDir)

Set-StrictMode -Version Latest
# Continue, not Stop: Windows PowerShell 5.1 turns redirected stderr from native commands (git,
# the child installers) into terminating errors under Stop. Failures are checked explicitly.
$ErrorActionPreference = 'Continue'

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $PackageDir) { $PackageDir = Join-Path $repoRoot 'dev-setup' }
$src = (Resolve-Path -LiteralPath $PackageDir).Path

$sandbox = Join-Path ([IO.Path]::GetTempPath()) ("ds-setup-test-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Path $sandbox | Out-Null
$saved = @{ LOCALAPPDATA = $env:LOCALAPPDATA; GIT_CONFIG_GLOBAL = $env:GIT_CONFIG_GLOBAL; GIT_CONFIG_NOSYSTEM = $env:GIT_CONFIG_NOSYSTEM }
$env:LOCALAPPDATA = Join-Path $sandbox 'appdata'
$env:GIT_CONFIG_GLOBAL = Join-Path $sandbox 'gitconfig'
$env:GIT_CONFIG_NOSYSTEM = '1'
New-Item -ItemType Directory -Path $env:LOCALAPPDATA | Out-Null
New-Item -ItemType File -Path $env:GIT_CONFIG_GLOBAL | Out-Null
$installDir = Join-Path $env:LOCALAPPDATA 'detect-secrets-setup'
$hooksDirGit = (Join-Path $installDir 'hooks') -replace '\\', '/'

$script:passed = 0
function Test-Check([string]$What, [bool]$Ok) {
  if ($Ok) { $script:passed++; Write-Host "ok   $What" }
  else { throw "FAIL $What" }
}
function Get-GlobalHooksPath {
  $value = & git config --global --get core.hooksPath
  if ($LASTEXITCODE -ne 0) { return '' }
  return "$value".Trim()
}
function Invoke-Ps([string]$Script, [string[]]$Arguments) {
  $output = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $src $Script) @Arguments 2>&1 | Out-String
  return @{ Code = $LASTEXITCODE; Output = $output }
}
function New-Repo([string]$Dir) {
  & git init -q $Dir
  Set-Content -LiteralPath (Join-Path $Dir 'README.md') -Value 'hello' -Encoding ascii
  & git -C $Dir add README.md
}
function Invoke-Commit([string]$Dir, [string]$Message) {
  & git -C $Dir commit -q -m $Message *> $null
  return $LASTEXITCODE
}

# Fake credentials, built at run time so this file doesn't itself trip secret scanners.
$fakeKey = 'AKIA' + 'IOSFODNN7' + 'EXAMPLE'
$fakeUrl = 'https://ci-bot:' + 'n0t-a-real-t0ken' + '@registry.example.com/left-pad/-/left-pad-1.3.0.tgz'
$integrity = 'sha512-XI5MPzVNApjAyhQzphX8BkmKsKUxD4LdyK24iZeQEGHHnuEnaG+XuN6HZMG0hGzAwG9KkWQ5wHbUo2zyc+lA4yQ=='  # pragma: allowlist secret
function Write-Lock([string]$Dir, [string]$Url) {
  $text = "{`n  `"packages`": {`n    `"node_modules/left-pad`": {`n      `"resolved`": `"$Url`",`n      `"integrity`": `"$integrity`"`n    }`n  }`n}`n"
  [IO.File]::WriteAllText((Join-Path $Dir 'package-lock.json'), $text)
}

try {
  & git config --global user.name Test
  & git config --global user.email test@example.invalid
  & git config --global init.defaultBranch main
  & git config --global core.autocrlf false

  Write-Host '== dry run changes nothing'
  $r = Invoke-Ps 'install.ps1' @('-DryRun', '-NoPathChange')
  Test-Check 'dry run succeeds' ($r.Code -eq 0)
  Test-Check 'dry run leaves no install directory' (-not (Test-Path -LiteralPath $installDir))
  Test-Check 'dry run leaves core.hooksPath unset' ((Get-GlobalHooksPath) -eq '')

  Write-Host '== install'
  $r = Invoke-Ps 'install.ps1' @('-NoPathChange')
  Write-Host $r.Output
  Test-Check 'install succeeds' ($r.Code -eq 0)
  $pin = (Select-String -LiteralPath (Join-Path $src 'requirements.lock') -Pattern '^detect-secrets==([^\s\\]+)').Matches[0].Groups[1].Value
  $version = (& (Join-Path $installDir 'bin\detect-secrets.cmd') --version | Out-String).Trim()
  Test-Check "tool installed at the locked version ($pin)" ($version -eq $pin)
  Test-Check 'core.hooksPath points at the install' ((Get-GlobalHooksPath) -eq $hooksDirGit)

  Write-Host "== hook allows a clean commit and runs the repository's own hook"
  $repo = Join-Path $sandbox 'repo'
  New-Repo $repo
  $marker = (Join-Path $sandbox 'own-hook-ran') -replace '\\', '/'
  [IO.File]::WriteAllText((Join-Path $repo '.git\hooks\pre-commit'), "#!/bin/sh`ntouch '$marker'`n")
  Test-Check 'clean commit succeeds' ((Invoke-Commit $repo 'clean') -eq 0)
  Test-Check "repository's own pre-commit hook ran" (Test-Path -LiteralPath $marker)

  Write-Host "== lock file checksums don't block a commit"
  Write-Lock $repo 'https://registry.npmjs.org/left-pad/-/left-pad-1.3.0.tgz'
  & git -C $repo add package-lock.json
  Test-Check 'commit with only checksums succeeds' ((Invoke-Commit $repo 'lock') -eq 0)

  Write-Host '== a credential inside a lock file is caught'
  Write-Lock $repo $fakeUrl
  & git -C $repo add package-lock.json
  Test-Check 'commit with a credential in a lock file is stopped' ((Invoke-Commit $repo 'lock-secret') -ne 0)
  & git -C $repo reset -q --hard HEAD

  Write-Host '== hook stops a commit with a secret'
  [IO.File]::WriteAllText((Join-Path $repo 'config.ini'), "aws_access_key_id = $fakeKey`n")
  & git -C $repo add config.ini
  $out = & cmd /c "git -C `"$repo`" commit -q -m secret 2>&1"
  $code = $LASTEXITCODE
  $out = $out | Out-String
  Test-Check 'commit with a secret is stopped' ($code -ne 0)
  Test-Check 'output names the file' ($out -match 'config\.ini')
  Test-Check 'output never shows the secret value' (-not $out.Contains($fakeKey))

  Write-Host '== scan-repo reports findings without values'
  $r = Invoke-Ps 'scan-repo.ps1' @($repo, '-NoVerify')
  Test-Check 'scan-repo exits 1 on findings' ($r.Code -eq 1)
  Test-Check 'scan-repo report names the file' ($r.Output -match 'config\.ini')
  Test-Check 'scan-repo report never shows the secret value' (-not $r.Output.Contains($fakeKey))
  $r = Invoke-Ps 'scan-repo.ps1' @($repo, '-NoVerify', '-SaveBaseline', (Join-Path $repo 'out.json'))
  Test-Check 'scan-repo refuses to save a baseline inside the repository' ($r.Code -eq 2)
  $status = & git -C $repo status --porcelain --untracked-files=all | Out-String
  Test-Check 'scan-repo left the repository unchanged' ($status.Trim() -eq 'A  config.ini')

  Write-Host "== skip-origins: listed organizations aren't scanned"
  Add-Content -LiteralPath (Join-Path $installDir 'skip-origins.txt') -Value 'github.com/example-archive/*'
  $oos = Join-Path $sandbox 'oos'
  New-Repo $oos
  & git -C $oos remote add origin 'https://github.com/Example-Archive/legacy.git'
  [IO.File]::WriteAllText((Join-Path $oos 'config.ini'), "aws_access_key_id = $fakeKey`n")
  & git -C $oos add config.ini
  Test-Check "skipped repository commit isn't scanned" ((Invoke-Commit $oos 'skip') -eq 0)
  $r = Invoke-Ps 'scan-repo.ps1' @($oos, '-NoVerify')
  Test-Check 'scan-repo refuses skipped repositories' ($r.Code -eq 2)

  Write-Host '== uninstall restores git configuration'
  $r = Invoke-Ps 'uninstall.ps1' @()
  Test-Check 'uninstall succeeds' ($r.Code -eq 0)
  Test-Check 'install directory removed' (-not (Test-Path -LiteralPath $installDir))
  Test-Check 'core.hooksPath unset' ((Get-GlobalHooksPath) -eq '')

  Write-Host '== an existing global hooks folder keeps running and is restored'
  $prev = Join-Path $sandbox 'prev-hooks'
  New-Item -ItemType Directory -Path $prev | Out-Null
  $prevMarker = (Join-Path $sandbox 'prev-hook-ran') -replace '\\', '/'
  [IO.File]::WriteAllText((Join-Path $prev 'pre-commit'), "#!/bin/sh`ntouch '$prevMarker'`n")
  $prevGit = $prev -replace '\\', '/'
  & git config --global core.hooksPath $prevGit
  $r = Invoke-Ps 'install.ps1' @('-NoPathChange')
  Test-Check 'install over an existing hooks folder succeeds' ($r.Code -eq 0)
  $repo2 = Join-Path $sandbox 'repo2'
  New-Repo $repo2
  Test-Check 'clean commit succeeds' ((Invoke-Commit $repo2 'clean') -eq 0)
  Test-Check 'previous global pre-commit hook ran' (Test-Path -LiteralPath $prevMarker)
  $r = Invoke-Ps 'uninstall.ps1' @()
  Test-Check 'previous core.hooksPath restored' ((Get-GlobalHooksPath) -eq $prevGit)

  Write-Host ''
  Write-Host "All $script:passed checks passed."
} finally {
  foreach ($name in $saved.Keys) { Set-Item -Path "env:$name" -Value $saved[$name] -ErrorAction SilentlyContinue }
  foreach ($name in @($saved.Keys)) { if ($null -eq $saved[$name]) { Remove-Item -Path "env:$name" -ErrorAction SilentlyContinue } }
  Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
}
