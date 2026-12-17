using System.Diagnostics;
using System.ComponentModel;
using RunSilent.Configuration;
using RunSilent.Logging;

namespace RunSilent.Execution;

public sealed record CommandResult(int ExitCode, bool TimedOut, bool Started);

public sealed class CommandRunner(CmTraceLogger logger, string configurationDirectory)
{
    public async Task<CommandResult> RunAsync(RunSilentCommand command, int defaultTimeoutSeconds, int index)
    {
        var displayName = string.IsNullOrWhiteSpace(command.Name) ? command.File : command.Name;
        var executable = ResolveExecutable(command.File);
        var workingDirectory = ResolveWorkingDirectory(command.WorkingDirectory);
        var startInfo = new ProcessStartInfo
        {
            FileName = executable,
            Arguments = command.Arguments ?? string.Empty,
            WorkingDirectory = workingDirectory,
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden,
            RedirectStandardOutput = true,
            RedirectStandardError = true
        };

        using var process = new Process { StartInfo = startInfo, EnableRaisingEvents = true };
        process.OutputDataReceived += (_, e) => { if (e.Data is not null) logger.Info($"[{displayName}] STDOUT: {e.Data}"); };
        process.ErrorDataReceived += (_, e) => { if (e.Data is not null) logger.Warning($"[{displayName}] STDERR: {e.Data}"); };

        logger.Info($"Command {index} starting: {displayName}; File={executable}; WorkingDirectory={workingDirectory}");
        if (!string.IsNullOrEmpty(command.Arguments)) logger.Debug($"Command {index} arguments: {command.Arguments}");
        var stopwatch = Stopwatch.StartNew();
        try
        {
            if (!process.Start())
            {
                logger.Error($"Command {index} could not be started: {displayName}");
                return new CommandResult(4, false, false);
            }
            process.BeginOutputReadLine();
            process.BeginErrorReadLine();
            var timeout = TimeSpan.FromSeconds(command.TimeoutSeconds ?? defaultTimeoutSeconds);
            using var cts = new CancellationTokenSource(timeout);
            try
            {
                await process.WaitForExitAsync(cts.Token).ConfigureAwait(false);
                process.WaitForExit(); // Ensure asynchronous output events have drained.
            }
            catch (OperationCanceledException)
            {
                logger.Error($"Command {index} timed out after {timeout.TotalSeconds:0} seconds: {displayName}");
                try { process.Kill(entireProcessTree: true); } catch (InvalidOperationException) { }
                catch (System.ComponentModel.Win32Exception ex) { logger.Warning($"Unable to terminate process tree: {ex.Message}"); }
                await process.WaitForExitAsync().ConfigureAwait(false);
                process.WaitForExit();
                return new CommandResult(5, true, true);
            }

            stopwatch.Stop();
            logger.Info($"Command {index} completed: {displayName}; ExitCode={process.ExitCode}; Duration={stopwatch.Elapsed}");
            return new CommandResult(process.ExitCode, false, true);
        }
        catch (Exception ex) when (ex is Win32Exception or InvalidOperationException or IOException or UnauthorizedAccessException)
        {
            logger.Error($"Command {index} failed to start or execute: {displayName}; {ex.GetType().Name}: {ex.Message}");
            return new CommandResult(4, false, false);
        }
    }

    private string ResolveExecutable(string file)
    {
        if (Path.IsPathRooted(file)) return Path.GetFullPath(file);
        if (file.Contains(Path.DirectorySeparatorChar) || file.Contains(Path.AltDirectorySeparatorChar))
            return Path.GetFullPath(Path.Combine(configurationDirectory, file));
        return file; // Resolve bare executable names through PATH / Windows executable search.
    }

    private string ResolveWorkingDirectory(string? workingDirectory)
    {
        if (string.IsNullOrWhiteSpace(workingDirectory) || workingDirectory == ".") return configurationDirectory;
        return Path.GetFullPath(Path.IsPathRooted(workingDirectory)
            ? workingDirectory
            : Path.Combine(configurationDirectory, workingDirectory));
    }
}
