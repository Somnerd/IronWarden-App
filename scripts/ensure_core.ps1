# Resolves the pinned IronWarden Core engine checkout directory and prints its path to stdout.
# If IRONWARDEN_CORE_DIR is set and exists, uses it directly without network fetch.

$ErrorActionPreference = 'Stop'

if ($env:IRONWARDEN_CORE_DIR -and (Test-Path $env:IRONWARDEN_CORE_DIR)) {
    Write-Output (Resolve-Path $env:IRONWARDEN_CORE_DIR).Path
    exit 0
}

$appRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$versionFile = Join-Path $appRoot '.core-version'
if (-not (Test-Path $versionFile)) {
    throw "Missing .core-version at $versionFile"
}

$coreRepo = $null
$coreRef = $null
foreach ($line in Get-Content $versionFile) {
    $trimmed = $line.Trim()
    if (-not $trimmed -or $trimmed.StartsWith('#')) { continue }
    $parts = $trimmed.Split('=', 2)
    if ($parts.Length -ne 2) { continue }
    $k = $parts[0].Trim()
    $v = $parts[1].Trim()
    if ($k -eq 'CORE_REPO') { $coreRepo = $v }
    if ($k -eq 'CORE_REF') { $coreRef = $v }
}

if (-not $coreRepo -or -not $coreRef) {
    throw "CORE_REPO or CORE_REF missing in $versionFile"
}

$cacheParent = Join-Path $appRoot '.core-cache'
$cacheDir = Join-Path $cacheParent 'IronWarden'
New-Item -ItemType Directory -Force -Path $cacheParent | Out-Null

if (-not (Test-Path (Join-Path $cacheDir '.git'))) {
    git init $cacheDir | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "git init failed" }
    git -C $cacheDir remote add origin $coreRepo | Out-Host
}

$currentHead = ''
try {
    $currentHead = (git -C $cacheDir rev-parse HEAD 2>$null).Trim()
} catch {
    $currentHead = ''
}

if ($currentHead -ne $coreRef) {
    git -C $cacheDir remote set-url origin $coreRepo | Out-Host
    git -C $cacheDir fetch --depth 1 origin $coreRef | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "git fetch failed for $coreRef" }
    git -C $cacheDir checkout --force FETCH_HEAD | Out-Host
    if ($LASTEXITCODE -ne 0) { throw "git checkout failed for $coreRef" }
}

Write-Output (Resolve-Path $cacheDir).Path
