
$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$executablePath = Join-Path $repositoryRoot 'Build\RunSilent.exe'
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) "RunSilent-SmokeTest-$([guid]::NewGuid().ToString('N'))"

if (-not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
    throw "Executable not found: $executablePath"
}

New-Item -Path $testRoot -ItemType Directory -Force | Out-Null

try {
    $scriptPath = Join-Path $testRoot 'SmokeTest.ps1'
    $configPath = Join-Path $testRoot 'RunSilent.json'
    $markerPath = Join-Path $testRoot 'smoke.marker'

    @'
param(
    [Parameter(Mandatory = $true)]
    [string]$MarkerPath
)

Write-Output "RunSilent Next smoke test executed."
Set-Content -LiteralPath $MarkerPath -Value "passed" -NoNewline
'@ | Set-Content -LiteralPath $scriptPath -Encoding utf8

    $configuration = @{
        version = 1
        settings = @{
            continueOnError = $false
            timeoutSeconds = 60
            logging = @{
                level = 'Debug'
                directory = 'Logs'
                retentionDays = 0
            }
        }
        commands = @(
            @{
                name = 'Runtime Smoke Test'
                file = 'powershell.exe'
                arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$scriptPath`" -MarkerPath `"$markerPath`""
                workingDirectory = '.'
                timeoutSeconds = 30
            }
        )
    }

    $configuration |
        ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $configPath -Encoding utf8

    Write-Host 'Starting RunSilent runtime smoke test...' -ForegroundColor Cyan

    $process = Start-Process `
        -FilePath $executablePath `
        -ArgumentList ('"{0}"' -f $configPath) `
        -Wait `
        -PassThru `
        -NoNewWindow

    $exitCode = $process.ExitCode

    Write-Host "RunSilent process exit code: $exitCode"

    if ($exitCode -ne 0) {
        throw "RunSilent returned unexpected exit code: $exitCode"
    }

    # Verify that the child process created the marker file.
    $markerCreated = $false

    for ($attempt = 0; $attempt -lt 10; $attempt++) {
        if (Test-Path -LiteralPath $markerPath -PathType Leaf) {
            $markerCreated = $true
            break
        }

        Start-Sleep -Milliseconds 100
    }

    if (-not $markerCreated) {
        throw 'Smoke test marker file was not created.'
    }

    $markerContent = [System.IO.File]::ReadAllText($markerPath)

    if ($markerContent -ne 'passed') {
        throw "Smoke test marker content is incorrect: $markerContent"
    }

    # Verify that exactly one CMTrace log file was created.
    $logDirectory = Join-Path $testRoot 'Logs'
    $logFiles = @(Get-ChildItem -LiteralPath $logDirectory -Filter 'RunSilent_*.log' -File)

    if ($logFiles.Count -ne 1) {
        throw "Expected exactly one log file, found: $($logFiles.Count)"
    }

    # Retry reading the log in case the logger still holds the file briefly.
    $logContent = $null

    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        try {
            $logContent = [System.IO.File]::ReadAllText($logFiles[0].FullName)
            break
        }
        catch [System.IO.IOException] {
            Start-Sleep -Milliseconds 100
        }
    }

    if ($null -eq $logContent) {
        throw 'Log file remained locked and could not be read.'
    }

    # Verify captured stdout.
    if ($logContent -notmatch 'STDOUT: RunSilent Next smoke test executed\.') {
        throw 'Expected stdout entry was not found in the log.'
    }

    # Verify successful child process exit code.
    if ($logContent -notmatch 'ExitCode=0') {
        throw 'Successful command exit code was not found in the log.'
    }

    Write-Host 'Runtime smoke test passed.' -ForegroundColor Green
    Write-Host "Executable exit code: $exitCode"
    Write-Host 'Marker file: created and verified'
    Write-Host 'CMTrace output: verified'
}
catch {
    Write-Host "Smoke test failed. Test files retained at: $testRoot" -ForegroundColor Red
    throw
}

Remove-Item -LiteralPath $testRoot -Recurse -Force