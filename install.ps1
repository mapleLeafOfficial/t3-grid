param([switch]$Uninstall)
$ErrorActionPreference = 'Stop'

$repo = if ($env:FLEET_REPO) { $env:FLEET_REPO } else { 'https://github.com/mapleLeafOfficial/t3-grid.git' }
$version = if ($env:FLEET_VERSION) { $env:FLEET_VERSION } else { 'main' }
$source = if ($env:FLEET_DIR) { $env:FLEET_DIR } else { Join-Path $HOME '.t3\frontend-src\fleet' }
$target = Join-Path $HOME '.t3\frontends\t3-fleet'
$settings = Join-Path $HOME '.t3\userdata\desktop-settings.json'
$installerBuild = Join-Path $source 'rebuild.ps1'

function Get-SelectedFrontend {
    if (-not (Test-Path -LiteralPath $settings)) { return $null }
    try { return (Get-Content -Raw -LiteralPath $settings | ConvertFrom-Json).customFrontend.directory }
    catch { return $null }
}

if ($Uninstall) {
    if ((Get-SelectedFrontend) -eq $target) {
        throw 'Fleet is still T3 Code’s frontend. Choose View > Restore Bundled Frontend in T3 Code first, then run .\install.ps1 -Uninstall.'
    }
    $marker = Join-Path $target '.t3-fleet-build'
    if (Test-Path -LiteralPath $marker) {
        Remove-Item -LiteralPath $target -Recurse -Force
        Remove-Item -LiteralPath (Join-Path (Split-Path -Parent $target) '.fleet-installed') -Force -ErrorAction SilentlyContinue
        Write-Output 'Fleet’s built frontend was removed. Canvas data remains in T3 Code.'
    } else { Write-Output 'No Fleet build was found.' }
    if (Test-Path -LiteralPath $source) { Write-Output "Source checkout remains at $source." }
    exit 0
}

if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw 'Git is required to install Fleet.' }
if (Test-Path -LiteralPath (Join-Path $source '.git')) {
    $changes = git -C $source status --porcelain
    if ($LASTEXITCODE -ne 0) { throw "Could not inspect the Fleet checkout at '$source'." }
    if ($changes) { throw "The Fleet checkout at '$source' has local changes. Commit or stash them before updating." }
    git -C $source fetch --quiet origin $version
    if ($LASTEXITCODE -ne 0) { throw "Could not download Fleet '$version' from $repo." }
    git -C $source checkout --quiet --detach FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { throw 'Could not select the downloaded Fleet version.' }
} elseif (Test-Path -LiteralPath $source) {
    throw "'$source' exists but is not a Fleet Git checkout. Move it or set FLEET_DIR."
} else {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $source) | Out-Null
    git clone --quiet --branch $version --single-branch $repo $source
    if ($LASTEXITCODE -ne 0) {
        Remove-Item -LiteralPath $source -Recurse -Force -ErrorAction SilentlyContinue
        throw "Could not download Fleet '$version' from $repo."
    }
}

if (-not (Test-Path -LiteralPath $installerBuild)) { throw "The checkout is missing '$installerBuild'." }
& $installerBuild
if ($LASTEXITCODE -ne 0) { throw "Fleet build failed with exit code $LASTEXITCODE." }
Write-Output 'To update later, run this installer again.'
Write-Output 'To uninstall, restore the bundled frontend in T3 Code, then run .\install.ps1 -Uninstall.'
