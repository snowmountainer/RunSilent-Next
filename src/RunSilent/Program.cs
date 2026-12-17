using System.Text.Json;
using RunSilent.Configuration;
using RunSilent.Execution;
using RunSilent.Logging;

namespace RunSilent;

internal static class Program
{
    private const int MissingConfiguration = 2;
    private const int InvalidConfiguration = 3;
    private const int LoggingFailure = 6;

    [STAThread]
    private static async Task<int> Main(string[] args)
    {
        var baseDirectory = AppContext.BaseDirectory;
        if (args.Length > 1 || (args.Length == 1 && args[0] is "-?" or "--help" or "/?"))
            return args.Length == 1 ? 0 : InvalidConfiguration;

        var configPath = args.Length == 0 ? Path.Combine(baseDirectory, "RunSilent.json") : Path.GetFullPath(args[0]);
        if (!File.Exists(configPath))
        {
            using var missingLogger = TryCreateLogger(null, "Info", 30, baseDirectory);
            missingLogger?.Error($"Configuration file not found: {configPath}");
            return missingLogger is null ? LoggingFailure : MissingConfiguration;
        }

        RunSilentConfiguration configuration;
        try
        {
            configuration = ConfigurationLoader.Load(configPath);
        }
        catch (Exception ex) when (ex is JsonException or InvalidDataException or IOException or UnauthorizedAccessException)
        {
            using var invalidLogger = TryCreateLogger(null, "Info", 30, baseDirectory);
            invalidLogger?.Error($"Configuration invalid: {ex.Message}");
            return invalidLogger is null ? LoggingFailure : InvalidConfiguration;
        }

        using var logger = TryCreateLogger(
            configuration.Settings.Logging.Directory,
            configuration.Settings.Logging.Level,
            configuration.Settings.Logging.RetentionDays,
            Path.GetDirectoryName(Path.GetFullPath(configPath))!);
        if (logger is null) return LoggingFailure;

        logger.Info($"RunSilent Next starting. Version={typeof(Program).Assembly.GetName().Version}; PID={Environment.ProcessId}; User={Environment.UserName}");
        logger.Info($"Configuration path: {configPath}");
        logger.Info($"Log file: {logger.LogPath}");
        logger.Info($"Configuration loaded. Commands={configuration.Commands.Count}; ContinueOnError={configuration.Settings.ContinueOnError}; Sequential=true");

        var runner = new CommandRunner(logger, Path.GetDirectoryName(Path.GetFullPath(configPath))!);
        var firstFailure = 0;
        for (var i = 0; i < configuration.Commands.Count; i++)
        {
            var result = await runner.RunAsync(configuration.Commands[i], configuration.Settings.TimeoutSeconds, i + 1).ConfigureAwait(false);
            if (result.ExitCode == 0) continue;
            if (firstFailure == 0) firstFailure = result.ExitCode;
            if (!configuration.Settings.ContinueOnError)
            {
                logger.Error($"Stopping after command {i + 1} because continueOnError=false.");
                break;
            }
            logger.Warning($"Continuing after command {i + 1} failure because continueOnError=true.");
        }

        logger.Info($"RunSilent Next finished. Result={(firstFailure == 0 ? "Success" : "Failure")}; ExitCode={firstFailure}");
        return firstFailure;
    }

    private static CmTraceLogger? TryCreateLogger(string? directory, string level, int retentionDays, string baseDirectory)
    {
        try { return CmTraceLogger.Create(directory, level, retentionDays, baseDirectory); }
        catch { return null; }
    }
}
