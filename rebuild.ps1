param([switch]$IfNeeded)
$ErrorActionPreference = 'Stop'

$app = if ($env:T3_APP) { $env:T3_APP } else {
    Join-Path $env:LOCALAPPDATA 'Programs\t3code\T3 Code (Beta).exe'
}
$archive = Join-Path (Split-Path -Parent $app) 'resources\server.asar'
$root = Join-Path $HOME '.t3\frontends'
$target = Join-Path $root 't3-fleet'
$stamp = Join-Path $root '.fleet-installed'
$settings = Join-Path $HOME '.t3\userdata\desktop-settings.json'
$buildScript = Join-Path $PSScriptRoot 'build.cjs'

function Invoke-T3Node([string]$Arguments) {
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $app
    $start.Arguments = $Arguments
    $start.WorkingDirectory = $PSScriptRoot
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    [void]$process.Start()
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $outText = $stdout.GetAwaiter().GetResult()
    $errText = $stderr.GetAwaiter().GetResult()
    if ($errText) { [Console]::Error.WriteLine($errText.TrimEnd()) }
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Output = $outText.TrimEnd() }
}

if ($IfNeeded) {
    if (-not (Test-Path -LiteralPath $settings)) { exit 0 }
    try { $selected = (Get-Content -Raw -LiteralPath $settings | ConvertFrom-Json).customFrontend.directory }
    catch { exit 0 }
    if ($selected -ne $target) { exit 0 }
}

if (-not (Test-Path -LiteralPath $app -PathType Leaf) -or
    -not (Test-Path -LiteralPath $archive -PathType Leaf)) {
    throw "Fleet requires T3 Code for Windows at '$app'. Set T3_APP to the full path of T3 Code (Beta).exe."
}
$signature = Get-AuthenticodeSignature -FilePath $app
if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'T3 Tools Inc') {
    throw "T3 Code's Windows signature could not be verified: $($signature.StatusMessage)"
}

$electron = Join-Path $PSScriptRoot 'build.cjs'
$testFiles = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'test') -Filter '*.test.mjs' | ForEach-Object FullName)
if ($testFiles.Count -eq 0) { throw 'No Fleet test files were found.' }
$previousElectronMode = $env:ELECTRON_RUN_AS_NODE
try {
    $env:ELECTRON_RUN_AS_NODE = '1'
    Write-Output 'Running Fleet checks with the signed T3 Code runtime...'
    $testArgs = '--test ' + (($testFiles | ForEach-Object { '"' + $_ + '"' }) -join ' ')
    $test = Invoke-T3Node $testArgs
    if ($test.Output) { Write-Output $test.Output }
    if ($test.ExitCode -ne 0) { throw "Fleet checks failed with exit code $($test.ExitCode)." }
    New-Item -ItemType Directory -Force -Path $root | Out-Null
    $build = Invoke-T3Node ('"' + $electron + '" "' + $archive + '"')
    if ($build.Output) { Write-Output $build.Output }
    if ($build.ExitCode -ne 0) { throw "Fleet build failed with exit code $($build.ExitCode)." }
    $versionResult = Invoke-T3Node ('-e "console.log(require(process.argv[1] + ''/package.json'').version)" "' + $archive + '"')
    if ($versionResult.ExitCode -ne 0 -or -not $versionResult.Output) { throw 'Could not read the T3 Code version.' }
    $version = $versionResult.Output.Trim()
    $archiveInfo = Get-Item -LiteralPath $archive
    $identity = "$version/$($archiveInfo.Length):$($archiveInfo.LastWriteTimeUtc.Ticks)"
    $identity | Set-Content -NoNewline -Encoding ascii -LiteralPath ($stamp + '.tmp')
    Move-Item -Force -LiteralPath ($stamp + '.tmp') -Destination $stamp
} finally {
    if ($null -eq $previousElectronMode) { Remove-Item Env:ELECTRON_RUN_AS_NODE -ErrorAction SilentlyContinue }
    else { $env:ELECTRON_RUN_AS_NODE = $previousElectronMode }
}

if (-not $IfNeeded) {
    Write-Output ''
    Write-Output 'Fleet is built. In T3 Code, choose View > Use Custom Frontend...'
    Write-Output "Press Ctrl+Shift+G and select: $target"
    Write-Output 'Review the source, then choose Trust and Use.'
}
