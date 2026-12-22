param(
    [switch]$RestoreBundled,
    [string]$FleetDirectory = (Join-Path $HOME '.t3\frontends\t3-fleet'),
    [string]$SettingsPath = (Join-Path $HOME '.t3\userdata\desktop-settings.json')
)
$ErrorActionPreference = 'Stop'

if (-not $RestoreBundled) {
    $FleetDirectory = (Resolve-Path -LiteralPath $FleetDirectory).Path
    $index = Join-Path $FleetDirectory 'index.html'
    $marker = Join-Path $FleetDirectory '.t3-fleet-build'
    if (-not (Test-Path -LiteralPath $index -PathType Leaf) -or
        -not (Test-Path -LiteralPath $marker -PathType Leaf)) {
        throw "Fleet is not built at '$FleetDirectory'. Run install.ps1 first."
    }
}

$settingsDirectory = Split-Path -Parent $SettingsPath
if (-not (Test-Path -LiteralPath $settingsDirectory -PathType Container)) {
    New-Item -ItemType Directory -Path $settingsDirectory -Force | Out-Null
}
$settings = @{}
if (Test-Path -LiteralPath $SettingsPath -PathType Leaf) {
    $current = Get-Content -Raw -LiteralPath $SettingsPath | ConvertFrom-Json
    if ($null -ne $current) {
        foreach ($property in $current.PSObject.Properties) {
            $settings[$property.Name] = $property.Value
        }
    }
}

if ($RestoreBundled) {
    $settings.Remove('customFrontend')
} else {
    $settings.customFrontend = @{ directory = $FleetDirectory }
}

$temporaryPath = "$SettingsPath.$PID.tmp"
$json = $settings | ConvertTo-Json -Depth 20
$utf8WithoutBom = New-Object System.Text.UTF8Encoding -ArgumentList $false
[System.IO.File]::WriteAllText($temporaryPath, $json, $utf8WithoutBom)
Move-Item -LiteralPath $temporaryPath -Destination $SettingsPath -Force

if ($RestoreBundled) {
    Write-Output 'T3 Code is set to use its bundled frontend.'
} else {
    Write-Output "T3 Code is set to use Fleet at $FleetDirectory."
}
Write-Output 'Save any drafts, then fully close and reopen T3 Code to apply the change.'
