namespace RunSilent.Configuration;

public sealed class RunSilentConfiguration
{
    public int Version { get; init; } = 1;
    public RunSilentSettings Settings { get; init; } = new();
    public List<RunSilentCommand> Commands { get; init; } = [];
}

public sealed class RunSilentSettings
{
    public bool ContinueOnError { get; init; }
    public int TimeoutSeconds { get; init; } = 3600;
    public RunSilentLoggingSettings Logging { get; init; } = new();
}

public sealed class RunSilentLoggingSettings
{
    public string Level { get; init; } = "Info";
    public string? Directory { get; init; }
    public int RetentionDays { get; init; } = 30;
}

public sealed class RunSilentCommand
{
    public string? Name { get; init; }
    public string File { get; init; } = string.Empty;
    public string? Arguments { get; init; }
    public string? WorkingDirectory { get; init; }
    public int? TimeoutSeconds { get; init; }
}
