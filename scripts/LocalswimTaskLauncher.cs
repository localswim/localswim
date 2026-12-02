using System;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Text;

// Starts Start-Localswim.ps1 in PowerShell with no console window, waits for it, and returns its
// exit code, so the "localswim service" logon task shows nothing on screen and its Last Run Result
// is the script's own. Install-LocalswimLogonTask.ps1 compiles this into
// %LOCALAPPDATA%\localswim-v2\bin as a Windows application, the pattern the board watcher's relay
// task uses at sign-in.
//
// Arguments: the log file, the full path of pwsh.exe, the full path of Start-Localswim.ps1, then
// any arguments for the script. Task Scheduler retries only a failure to start this launcher, so
// the launcher itself tries PowerShell 3 times, 20 seconds apart, logging each failure.
internal static class LocalswimTaskLauncher
{
    private const int Attempts = 3;
    private static readonly TimeSpan Pause = TimeSpan.FromSeconds(20);

    private static int Main(string[] args)
    {
        if (args.Length < 3)
        {
            return 2;
        }
        string log = args[0];
        string pwsh = args[1];
        string script = args[2];
        var command = new StringBuilder("-NoProfile -NonInteractive -File ");
        command.Append(Quote(script));
        for (int i = 3; i < args.Length; i++)
        {
            command.Append(' ').Append(Quote(args[i]));
        }
        string scriptFolder = Path.GetDirectoryName(Path.GetFullPath(script)) ?? ".";
        var start = new ProcessStartInfo
        {
            FileName = pwsh,
            Arguments = command.ToString(),
            WorkingDirectory = Path.GetDirectoryName(scriptFolder) ?? scriptFolder,
            UseShellExecute = false,
            CreateNoWindow = true,
            WindowStyle = ProcessWindowStyle.Hidden
        };
        for (int attempt = 1; ; attempt++)
        {
            try
            {
                using (var process = Process.Start(start))
                {
                    process.WaitForExit();
                    return process.ExitCode;
                }
            }
            catch (Exception error)
            {
                string next = attempt < Attempts ? "; trying again in 20 seconds." : "; giving up.";
                Log(log, "Error: The logon task could not start PowerShell (" + pwsh + "), attempt " +
                    attempt + " of " + Attempts + ": " + error.GetType().Name + ": " + error.Message + next);
                if (attempt >= Attempts)
                {
                    return 1;
                }
                System.Threading.Thread.Sleep(Pause);
            }
        }
    }

    // Matches Start-Localswim.ps1's log lines: the laptop's local time as h:mmam.
    private static void Log(string log, string message)
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(log)) ?? ".");
            DateTime now = DateTime.Now;
            string stamp = now.ToString("yyyy-MM-dd ", CultureInfo.InvariantCulture) +
                now.ToString("h:mmtt", CultureInfo.InvariantCulture).ToLowerInvariant();
            File.AppendAllText(log, stamp + " " + message + Environment.NewLine);
        }
        catch
        {
        }
    }

    // The installer refuses empty values, quotes and trailing backslashes, so wrapping a value
    // that contains whitespace in quotes is enough.
    private static string Quote(string value)
    {
        foreach (char c in value)
        {
            if (char.IsWhiteSpace(c))
            {
                return "\"" + value + "\"";
            }
        }
        return value;
    }
}
