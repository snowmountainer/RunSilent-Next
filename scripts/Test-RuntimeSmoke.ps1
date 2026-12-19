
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


    # Verify continueOnError behavior.
    $failureScript = Join-Path $testRoot 'FailureTest.ps1'
    $successScript = Join-Path $testRoot 'SecondTest.ps1'

    @'
exit 42
'@ | Set-Content -LiteralPath $failureScript -Encoding utf8

    @'
param([string]$MarkerPath)
Set-Content -LiteralPath $MarkerPath -Value "second-command-executed"
'@ | Set-Content -LiteralPath $successScript -Encoding utf8

    foreach ($continueOnError in @($false, $true)) {
        $scenario = $continueOnError.ToString().ToLowerInvariant()
        $scenarioConfig = Join-Path $testRoot "RunSilent-$scenario.json"
        $scenarioMarker = Join-Path $testRoot "second-$scenario.marker"

        $scenarioConfiguration = @{
            version = 1
            settings = @{
                continueOnError = $continueOnError
                timeoutSeconds = 60
                logging = @{
                    level = 'Debug'
                    directory = "Logs-$scenario"
                    retentionDays = 0
                }
            }
            commands = @(
                @{
                    name = 'Intentional Failure'
                    file = 'powershell.exe'
                    arguments = "-NoProfile -NonInteractive -File `"$failureScript`""
                    workingDirectory = '.'
                },
                @{
                    name = 'Second Command'
                    file = 'powershell.exe'
                    arguments = "-NoProfile -NonInteractive -File `"$successScript`" -MarkerPath `"$scenarioMarker`""
                    workingDirectory = '.'
                }
            )
        }

        $scenarioConfiguration |
            ConvertTo-Json -Depth 8 |
            Set-Content -LiteralPath $scenarioConfig -Encoding utf8

        $scenarioProcess = Start-Process `
            -FilePath $executablePath `
            -ArgumentList ('"{0}"' -f $scenarioConfig) `
            -Wait `
            -PassThru `
            -NoNewWindow

        if ($scenarioProcess.ExitCode -ne 42) {
            throw "continueOnError=$scenario : expected exit code 42, received $($scenarioProcess.ExitCode)"
        }

        $markerExists = Test-Path -LiteralPath $scenarioMarker -PathType Leaf

        if ($continueOnError -and -not $markerExists) {
            throw 'continueOnError=true: second command was not executed.'
        }

        if (-not $continueOnError -and $markerExists) {
            throw 'continueOnError=false: second command should not have executed.'
        }

        Write-Host "continueOnError=$scenario passed. ExitCode=42" -ForegroundColor Green
    }


    # Verify timeout handling and stop-on-error behavior.
    $timeoutConfig = Join-Path $testRoot 'RunSilent-timeout.json'
    $timeoutMarker = Join-Path $testRoot 'timeout-second-command.marker'

    $timeoutConfiguration = @{
        version = 1
        settings = @{
            continueOnError = $false
            timeoutSeconds = 60
            logging = @{
                level = 'Debug'
                directory = 'Logs-timeout'
                retentionDays = 0
            }
        }
        commands = @(
            @{
                name = 'Intentional Timeout'
                file = 'powershell.exe'
                arguments = '-NoProfile -NonInteractive -Command "Start-Sleep -Seconds 15"'
                workingDirectory = '.'
                timeoutSeconds = 2
            },
            @{
                name = 'Command After Timeout'
                file = 'powershell.exe'
                arguments = "-NoProfile -NonInteractive -Command `"Set-Content -LiteralPath '$timeoutMarker' -Value 'executed'`""
                workingDirectory = '.'
            }
        )
    }

    $timeoutConfiguration |
        ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $timeoutConfig -Encoding utf8

    $timeoutProcess = Start-Process `
        -FilePath $executablePath `
        -ArgumentList ('"{0}"' -f $timeoutConfig) `
        -Wait `
        -PassThru `
        -NoNewWindow

    if ($timeoutProcess.ExitCode -ne 5) {
        throw "Timeout test: expected exit code 5, received $($timeoutProcess.ExitCode)"
    }

    if (Test-Path -LiteralPath $timeoutMarker) {
        throw 'Timeout test: second command should not have executed.'
    }

    $timeoutLogDirectory = Join-Path $testRoot 'Logs-timeout'
    $timeoutLogFiles = @(Get-ChildItem -LiteralPath $timeoutLogDirectory -Filter 'RunSilent_*.log' -File)

    if ($timeoutLogFiles.Count -ne 1) {
        throw "Timeout test: expected exactly one log file, found $($timeoutLogFiles.Count)"
    }

    $timeoutLogContent = [System.IO.File]::ReadAllText($timeoutLogFiles[0].FullName)

    if ($timeoutLogContent -notmatch 'timed out after 2 seconds') {
        throw 'Timeout test: expected timeout entry was not found in the log.'
    }

    Write-Host 'Timeout handling passed. ExitCode=5' -ForegroundColor Green
    Write-Host 'Command after timeout was not executed.' -ForegroundColor Green
    Write-Host 'Timeout CMTrace entry verified.' -ForegroundColor Green


    # Verify executable start failure and stop-on-error behavior.
    $startFailureConfig = Join-Path $testRoot 'RunSilent-startfailure.json'
    $startFailureMarker = Join-Path $testRoot 'startfailure-second-command.marker'
    $missingExecutable = Join-Path $testRoot 'does-not-exist.exe'

    $startFailureConfiguration = @{
        version = 1
        settings = @{
            continueOnError = $false
            timeoutSeconds = 60
            logging = @{
                level = 'Debug'
                directory = 'Logs-startfailure'
                retentionDays = 0
            }
        }
        commands = @(
            @{
                name = 'Missing Executable'
                file = $missingExecutable
                workingDirectory = '.'
            },
            @{
                name = 'Command After Start Failure'
                file = 'powershell.exe'
                arguments = "-NoProfile -NonInteractive -Command `"Set-Content -LiteralPath '$startFailureMarker' -Value 'executed'`""
                workingDirectory = '.'
            }
        )
    }

    $startFailureConfiguration |
        ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $startFailureConfig -Encoding utf8

    $startFailureProcess = Start-Process `
        -FilePath $executablePath `
        -ArgumentList ('"{0}"' -f $startFailureConfig) `
        -Wait `
        -PassThru `
        -NoNewWindow

    if ($startFailureProcess.ExitCode -ne 4) {
        throw "Start failure test: expected exit code 4, received $($startFailureProcess.ExitCode)"
    }

    if (Test-Path -LiteralPath $startFailureMarker) {
        throw 'Start failure test: second command should not have executed.'
    }

    $startFailureLogDirectory = Join-Path $testRoot 'Logs-startfailure'
    $startFailureLogFiles = @(Get-ChildItem -LiteralPath $startFailureLogDirectory -Filter 'RunSilent_*.log' -File)

    if ($startFailureLogFiles.Count -ne 1) {
        throw "Start failure test: expected exactly one log file, found $($startFailureLogFiles.Count)"
    }

    $startFailureLogContent = [System.IO.File]::ReadAllText($startFailureLogFiles[0].FullName)

    if ($startFailureLogContent -notmatch 'failed to start or execute: Missing Executable') {
        throw 'Start failure test: expected error entry was not found in the log.'
    }

    Write-Host 'Executable start failure passed. ExitCode=4' -ForegroundColor Green
    Write-Host 'Command after start failure was not executed.' -ForegroundColor Green
    Write-Host 'Start failure CMTrace entry verified.' -ForegroundColor Green


    # Verify fallback from an unusable configured log directory to ProgramData.
    $fallbackConfig = Join-Path $testRoot 'RunSilent-fallback.json'
    $blockedLogPath = Join-Path $testRoot 'BlockedLogDirectory'

    # Create a file where RunSilent expects a directory.
    Set-Content -LiteralPath $blockedLogPath -Value 'This is intentionally not a directory.'

    $fallbackConfiguration = @{
        version = 1
        settings = @{
            continueOnError = $false
            timeoutSeconds = 60
            logging = @{
                level = 'Debug'
                directory = $blockedLogPath
                retentionDays = 0
            }
        }
        commands = @(
            @{
                name = 'Logging Fallback Test'
                file = 'powershell.exe'
                arguments = '-NoProfile -NonInteractive -Command "Write-Output ''Logging fallback test executed.''"'
                workingDirectory = '.'
            }
        )
    }

    $fallbackConfiguration |
        ConvertTo-Json -Depth 8 |
        Set-Content -LiteralPath $fallbackConfig -Encoding utf8

    $fallbackProcess = Start-Process `
        -FilePath $executablePath `
        -ArgumentList ('"{0}"' -f $fallbackConfig) `
        -Wait `
        -PassThru `
        -NoNewWindow

    if ($fallbackProcess.ExitCode -ne 0) {
        throw "Logging fallback test: expected exit code 0, received $($fallbackProcess.ExitCode)"
    }

    $commonData = [Environment]::GetFolderPath(
        [Environment+SpecialFolder]::CommonApplicationData
    )

    $expectedFallbackDirectory = Join-Path $commonData 'RunSilent\Logs'

    $fallbackLogFiles = @(
        Get-ChildItem -LiteralPath $expectedFallbackDirectory `
            -Filter "RunSilent_*_$($fallbackProcess.Id).log" `
            -File
    )

    if ($fallbackLogFiles.Count -ne 1) {
        throw "Logging fallback test: expected one log in '$expectedFallbackDirectory', found $($fallbackLogFiles.Count)"
    }

    $fallbackLogContent = [System.IO.File]::ReadAllText($fallbackLogFiles[0].FullName)

    if ($fallbackLogContent -notmatch 'Logging fallback test executed\.') {
        throw 'Logging fallback test: child process output was not found in the fallback log.'
    }

    Write-Host 'Configured log directory failure handled.' -ForegroundColor Green
    Write-Host "ProgramData fallback verified: $($fallbackLogFiles[0].FullName)" -ForegroundColor Green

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