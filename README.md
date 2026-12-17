# RunSilent Next

A portable, configuration-driven Windows process runner. RunSilent Next executes configured applications and scripts sequentially without displaying its own console window.

## Features

- Portable execution without installation
- No administrative privileges required for normal execution
- Self-contained, single-file Windows x64 executable
- JSON-based configuration
- Sequential execution of configured processes
- Support for executables, PowerShell scripts, VBScript through `cscript.exe`, and other Windows programs
- Configurable global and per-command timeouts
- Configurable continue-on-error behavior
- Standard output and standard error capture
- CMTrace-compatible logging
- Automatic log-directory selection and retention cleanup
- Propagation of process exit codes

## Platform and runtime

- Target framework: .NET 10
- Runtime identifier: `win-x64`
- Target platforms: Windows 11 and Windows Server 2019, 2022, and 2025
- Self-contained deployment: no separate .NET runtime installation required

The project targets these Windows platforms. Runtime validation has so far been performed on Windows 11; the complete platform matrix has not yet been independently tested.

## Usage

Place `RunSilent.exe` and `RunSilent.json` in the same directory.

```powershell
.\RunSilent.exe
```

By default, RunSilent loads `RunSilent.json` from the executable directory.

An alternative configuration file can be supplied as the single command-line argument:

```powershell
.\RunSilent.exe "C:\Deployment\Custom-RunSilent.json"
```

The configuration file determines the base directory for relative executable and working-directory paths.

## Configuration

Example:

```json
{
  "version": 1,
  "settings": {
    "continueOnError": false,
    "timeoutSeconds": 3600,
    "logging": {
      "level": "Info",
      "directory": null,
      "retentionDays": 30
    }
  },
  "commands": [
    {
      "name": "Example PowerShell Script",
      "file": "powershell.exe",
      "arguments": "-NoProfile -ExecutionPolicy Bypass -File \"Scripts\\Example.ps1\"",
      "workingDirectory": ".",
      "timeoutSeconds": 300
    }
  ]
}
```

### Root properties

| Property | Description |
|---|---|
| `version` | Configuration schema version. Currently `1`. |
| `settings` | Global execution and logging settings. |
| `commands` | Ordered list of commands to execute. At least one command is required. |

### Execution settings

| Property | Default | Description |
|---|---:|---|
| `continueOnError` | `false` | Continue with subsequent commands after a command fails. |
| `timeoutSeconds` | `3600` | Default timeout for each command, in seconds. |

A command-specific timeout overrides the global timeout.

When `continueOnError` is `false`, execution stops after the first failed command.

When `continueOnError` is `true`, subsequent commands are executed. The first non-zero exit code is retained as the overall RunSilent exit code.

### Logging settings

| Property | Default | Description |
|---|---|---|
| `level` | `Info` | Minimum log verbosity: `Debug`, `Info`, `Warning`, or `Error`. |
| `directory` | `null` | Optional log directory. Relative paths are resolved against the configuration directory. |
| `retentionDays` | `30` | Delete matching RunSilent log files older than this number of days. `0` disables cleanup. |

### Command properties

| Property | Required | Description |
|---|---|---|
| `name` | No | Descriptive command name used in log entries. |
| `file` | Yes | Executable or script host to start. |
| `arguments` | No | Command-line arguments as a single string. |
| `workingDirectory` | No | Working directory. Relative paths are resolved against the configuration directory. |
| `timeoutSeconds` | No | Command-specific timeout in seconds. |

Executable names without a directory component are resolved through the Windows executable search mechanism, including `PATH`.

Paths containing directory components are resolved relative to the configuration directory unless they are absolute paths.

Arguments are passed directly to the process. RunSilent does not automatically invoke `cmd.exe` or a command shell. Shell-specific syntax such as pipes, redirection, and environment-variable expansion therefore requires an explicitly configured shell executable.

## Logging

RunSilent creates a separate log file for each execution.

Log files use CMTrace-compatible format and include:

- Run start and completion
- Process ID and execution user
- Configuration and log file paths
- Command start and completion
- Standard output and standard error
- Command duration and exit code
- Start failures and timeout events

The logger tries the following locations in order:

1. Configured `logging.directory`, if provided
2. `%ProgramData%\RunSilent\Logs`
3. `%LOCALAPPDATA%\RunSilent\Logs`
4. `%TEMP%\RunSilent\Logs`

The first writable location is used.

Retention cleanup only targets files matching `RunSilent_*.log` in the selected log directory.

## Exit codes

| Code | Meaning |
|---:|---|
| `0` | All commands completed successfully. |
| `2` | Configuration file not found. |
| `3` | Invalid configuration or unsupported invocation. |
| `4` | Process could not be started or executed. |
| `5` | Command timed out. |
| `6` | Logging could not be initialized. |
| Other non-zero values | Exit code returned by the first failed child process. |

When multiple commands fail and `continueOnError` is enabled, the first failure code is returned.

## Build

Requirements:

- Windows
- .NET 10 SDK

Build the project from its root directory:

```powershell
.\Build.cmd
```

The self-contained executable is generated at:

```text
Build\RunSilent.exe
```

## Example

A runnable example configuration and PowerShell script are provided in:

```text
Examples\
├── RunSilent.json
└── Scripts\
    └── Example.ps1
```

Copy `RunSilent.exe`, `RunSilent.json`, and the `Scripts` directory into the same deployment directory to run the example.

## Project status

**Version:** 0.1.0-preview

The current implementation has passed initial runtime tests covering:

- Sequential command execution
- Standard output and standard error capture
- Continue-on-error behavior
- Child process exit-code propagation
- Command timeouts
- Argument passing, including paths containing spaces and special characters
- Portable execution from a separate directory
- Execution under a non-administrative domain user
- CMTrace-compatible log creation

Additional validation is still required for the complete logging fallback sequence, retention cleanup, and process-tree termination during timeouts.

This is a preview release and has not yet completed production-readiness validation.

## License

MIT License. See `LICENSE` for details.
