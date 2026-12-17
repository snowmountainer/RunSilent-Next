using System.Security.Principal;
using System.Text;

namespace RunSilent.Logging;

public sealed class CmTraceLogger : IDisposable
{
    private readonly StreamWriter _writer;
    private readonly object _sync = new();
    private readonly string _level;

    public string LogPath { get; }

    private CmTraceLogger(string path, string level)
    {
        LogPath = path;
        _level = level;
        _writer = new StreamWriter(new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.ReadWrite), new UTF8Encoding(false))
        {
            AutoFlush = true
        };
    }

    public static CmTraceLogger Create(string? configuredDirectory, string level, int retentionDays, string baseDirectory)
    {
        var candidates = new List<string>();
        if (!string.IsNullOrWhiteSpace(configuredDirectory))
            candidates.Add(Path.IsPathRooted(configuredDirectory) ? configuredDirectory : Path.GetFullPath(Path.Combine(baseDirectory, configuredDirectory)));

        var common = Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData);
        if (!string.IsNullOrWhiteSpace(common)) candidates.Add(Path.Combine(common, "RunSilent", "Logs"));
        var local = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (!string.IsNullOrWhiteSpace(local)) candidates.Add(Path.Combine(local, "RunSilent", "Logs"));
        candidates.Add(Path.Combine(Path.GetTempPath(), "RunSilent", "Logs"));

        Exception? lastError = null;
        foreach (var directory in candidates.Distinct(StringComparer.OrdinalIgnoreCase))
        {
            try
            {
                Directory.CreateDirectory(directory);
                var stamp = DateTime.Now.ToString("yyyyMMdd_HHmmss_fff");
                var path = Path.Combine(directory, $"RunSilent_{stamp}_{Environment.ProcessId}.log");
                var logger = new CmTraceLogger(path, level);
                Cleanup(directory, retentionDays);
                return logger;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or ArgumentException or NotSupportedException)
            {
                lastError = ex;
            }
        }
        throw new IOException("Unable to create a RunSilent log file in any configured or fallback location.", lastError);
    }

    public void Info(string message) => Write(message, 1);
    public void Warning(string message) => Write(message, 2);
    public void Error(string message) => Write(message, 3);
    public void Debug(string message) => Write(message, 1, debug: true);

    private void Write(string message, int type, bool debug = false)
    {
        if (debug && !_level.Equals("Debug", StringComparison.OrdinalIgnoreCase)) return;
        if (type == 1 && _level.Equals("Error", StringComparison.OrdinalIgnoreCase)) return;
        if (type == 1 && _level.Equals("Warning", StringComparison.OrdinalIgnoreCase)) return;
        var now = DateTimeOffset.Now;
        var date = now.ToString("MM-dd-yyyy");
        var time = now.ToString("HH:mm:ss.fff") + now.ToString("zzz");
        var context = WindowsIdentity.GetCurrent().Name.Replace("&", "&amp;");
        var safe = message.Replace("&", "&amp;").Replace("]LOG]!>", "]LOG]!&gt;").Replace("\r", " ").Replace("\n", " ");
        var line = $"<![LOG[{safe}]LOG]!><time=\"{time}\" date=\"{date}\" component=\"RunSilent\" context=\"{context}\" type=\"{type}\" thread=\"{Environment.CurrentManagedThreadId}\" file=\"RunSilent\">";
        lock (_sync) _writer.WriteLine(line);
    }

    private static void Cleanup(string directory, int retentionDays)
    {
        if (retentionDays <= 0) return;
        var cutoff = DateTime.Now.AddDays(-retentionDays);
        try
        {
            foreach (var file in Directory.EnumerateFiles(directory, "RunSilent_*.log", SearchOption.TopDirectoryOnly))
                if (File.GetLastWriteTime(file) < cutoff) File.Delete(file);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { }
    }

    public void Dispose() => _writer.Dispose();
}
