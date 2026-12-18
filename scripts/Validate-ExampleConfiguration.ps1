$ErrorActionPreference = 'Stop'

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $repositoryRoot 'Examples\RunSilent.json'
$configDirectory = Split-Path -Parent $configPath

Write-Host 'Validating RunSilent example configuration...' -ForegroundColor Cyan

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw "Configuration file not found: $configPath"
}

try {
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -ErrorAction Stop
}
catch {
    throw "Invalid JSON: $($_.Exception.Message)"
}

if ($null -eq $config -or $config.version -ne 1) {
    throw 'Unsupported or missing configuration version. Expected version 1.'
}

if ($null -eq $config.settings) {
    throw 'The settings object is required.'
}

if ($config.settings.timeoutSeconds -lt 1) {
    throw 'settings.timeoutSeconds must be greater than zero.'
}

if ($null -eq $config.settings.logging) {
    throw 'settings.logging is required.'
}

$validLevels = @('Debug', 'Info', 'Warning', 'Error')

if ($config.settings.logging.level -notin $validLevels) {
    throw 'Invalid logging level. Expected Debug, Info, Warning or Error.'
}

if ($config.settings.logging.retentionDays -lt 0) {
    throw 'settings.logging.retentionDays cannot be negative.'
}

$commands = @($config.commands)

if ($commands.Count -lt 1) {
    throw 'The commands array must contain at least one command.'
}

for ($i = 0; $i -lt $commands.Count; $i++) {
    $command = $commands[$i]

    if ([string]::IsNullOrWhiteSpace($command.file)) {
        throw "commands[$i].file is required."
    }

    if ($null -ne $command.timeoutSeconds -and $command.timeoutSeconds -le 0) {
        throw "commands[$i].timeoutSeconds must be greater than zero."
    }

    if (-not [string]::IsNullOrWhiteSpace($command.workingDirectory)) {
        $workingDirectory = [string]$command.workingDirectory

        if (-not [System.IO.Path]::IsPathRooted($workingDirectory)) {
            $workingDirectory = Join-Path $configDirectory $workingDirectory
        }

        if (-not (Test-Path -LiteralPath $workingDirectory -PathType Container)) {
            throw "Working directory for commands[$i] does not exist: $workingDirectory"
        }
    }

    $arguments = [string]$command.arguments

    if ($arguments -match '(?i)(?:^|\s)-File\s+(?:"([^"]+)"|''([^'']+)''|(\S+))') {
        $scriptPath = $Matches[1]

        if ([string]::IsNullOrWhiteSpace($scriptPath)) {
            $scriptPath = $Matches[2]
        }

        if ([string]::IsNullOrWhiteSpace($scriptPath)) {
            $scriptPath = $Matches[3]
        }

        if (-not [System.IO.Path]::IsPathRooted($scriptPath)) {
            $scriptPath = Join-Path $configDirectory $scriptPath
        }

        if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
            throw "Referenced script for commands[$i] does not exist: $scriptPath"
        }
    }
}

Write-Host "Configuration valid: $configPath" -ForegroundColor Green
Write-Host "Validated commands: $($commands.Count)" -ForegroundColor Green
