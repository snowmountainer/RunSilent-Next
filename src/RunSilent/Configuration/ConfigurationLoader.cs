using System.Text.Json;

namespace RunSilent.Configuration;

public static class ConfigurationLoader
{
    private static readonly JsonSerializerOptions Options = new()
    {
        PropertyNameCaseInsensitive = true,
        ReadCommentHandling = JsonCommentHandling.Disallow,
        AllowTrailingCommas = false
    };

    public static RunSilentConfiguration Load(string path)
    {
        using var stream = File.OpenRead(path);
        var configuration = JsonSerializer.Deserialize<RunSilentConfiguration>(stream, Options)
            ?? throw new InvalidDataException("The configuration is empty or does not contain a JSON object.");

        if (configuration.Version != 1)
            throw new InvalidDataException($"Unsupported configuration version: {configuration.Version}.");
        if (configuration.Settings is null)
            throw new InvalidDataException("settings is required.");
        if (configuration.Settings.Logging is null)
            throw new InvalidDataException("settings.logging is required.");
        if (configuration.Settings.TimeoutSeconds < 1)
            throw new InvalidDataException("settings.timeoutSeconds must be greater than zero.");
        if (configuration.Settings.Logging.RetentionDays < 0)
            throw new InvalidDataException("settings.logging.retentionDays cannot be negative.");
        if (!new[] { "Info", "Warning", "Error", "Debug" }.Contains(configuration.Settings.Logging.Level, StringComparer.OrdinalIgnoreCase))
            throw new InvalidDataException("settings.logging.level must be Debug, Info, Warning or Error.");
        if (configuration.Commands is null || configuration.Commands.Count == 0)
            throw new InvalidDataException("The commands array must contain at least one command.");

        for (var i = 0; i < configuration.Commands.Count; i++)
        {
            var command = configuration.Commands[i];
            if (string.IsNullOrWhiteSpace(command.File))
                throw new InvalidDataException($"commands[{i}].file is required.");
            if (command.TimeoutSeconds is <= 0)
                throw new InvalidDataException($"commands[{i}].timeoutSeconds must be greater than zero.");
        }

        return configuration;
    }
}
