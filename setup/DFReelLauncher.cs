using System;
using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using Microsoft.Win32.SafeHandles;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("DFReel")]
[assembly: System.Reflection.AssemblyProduct("DFReel")]

internal static class DFReelLauncher
{
    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr window);

    [DllImport("user32.dll")]
    private static extern bool ShowWindowAsync(IntPtr window, int command);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr window);

    [DllImport("kernel32.dll")]
    private static extern bool GetNamedPipeServerProcessId(SafePipeHandle pipe, out uint processId);

    private static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
    private static readonly UTF8Encoding Utf8 = new UTF8Encoding(false);

    [STAThread]
    private static int Main(string[] args)
    {
        try
        {
            bool newWindow = args.Length > 0 && args[0] == "--new-window";
            int fileIndex = newWindow ? 1 : 0;
            if (args.Length > fileIndex + 1)
                throw new ArgumentException("Specify a single file to open.");

            string file = args.Length > fileIndex ? Path.GetFullPath(args[fileIndex]) : null;
            string player = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "mpv.exe");
            if (!File.Exists(player))
                throw new FileNotFoundException("Run setup-player.ps1 first.", player);

            if (newWindow)
            {
                using (StartPlayer(player, file, true)) { }
                return 0;
            }

            using (var gate = new Mutex(false, MutexName(player)))
            {
                bool acquired;
                try { acquired = gate.WaitOne(12000); }
                catch (AbandonedMutexException) { acquired = true; }
                if (!acquired)
                    throw new TimeoutException("DFReel is still starting. Try opening the file again.");
                try
                {
                    if (ActivateExistingPlayer(player, file))
                        return 0;

                    // Hold the launch lock until the new window can receive a second Explorer open.
                    using (var process = StartPlayer(player, file, false))
                    {
                        var wait = Stopwatch.StartNew();
                        while (!process.HasExited && wait.ElapsedMilliseconds < 5000)
                        {
                            process.Refresh();
                            if (process.MainWindowHandle != IntPtr.Zero && SendCommand(process.Id, new[] { "get_property", "playlist-count" }))
                                break;
                            Thread.Sleep(50);
                        }
                    }
                }
                finally { gate.ReleaseMutex(); }
            }
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "DFReel", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static bool ActivateExistingPlayer(string player, string file)
    {
        using (var ownProcess = Process.GetCurrentProcess())
        {
            var candidates = Process.GetProcessesByName("mpv");
            try
            {
                foreach (var process in candidates)
                {
                    IntPtr window = FindPlayerWindow(process, player, ownProcess.SessionId);
                    if (window == IntPtr.Zero)
                        continue;
                    string[] command = file == null
                        ? new[] { "get_property", "playlist-count" }
                        : new[] { "script-message-to", "dfs_shell_open", "open", file };
                    if (!SendCommand(process.Id, command))
                        continue;
                    if (IsIconic(window))
                        ShowWindowAsync(window, 9); // SW_RESTORE
                    SetForegroundWindow(window);
                    return true;
                }
                return false;
            }
            finally
            {
                foreach (var process in candidates)
                    process.Dispose();
            }
        }
    }

    private static IntPtr FindPlayerWindow(Process process, string player, int session)
    {
        try
        {
            return process.SessionId == session
                && String.Equals(process.MainModule.FileName, player, StringComparison.OrdinalIgnoreCase)
                ? process.MainWindowHandle : IntPtr.Zero;
        }
        catch (InvalidOperationException) { return IntPtr.Zero; }
        catch (System.ComponentModel.Win32Exception) { return IntPtr.Zero; }
    }

    private static bool SendCommand(int processId, string[] command)
    {
        using (var pipe = new NamedPipeClientStream(".", "dfreel-open-" + processId,
            PipeDirection.InOut, PipeOptions.Asynchronous))
        {
            try
            {
                pipe.Connect(120);
                uint serverId;
                if (!GetNamedPipeServerProcessId(pipe.SafePipeHandle, out serverId) || serverId != processId)
                    return false;
                var request = Utf8.GetBytes(Json.Serialize(new { command = command, request_id = 1 }) + "\n");
                var write = pipe.WriteAsync(request, 0, request.Length);
                if (!write.Wait(1000))
                    return false;
                using (var reader = new StreamReader(pipe, Utf8, false, 1024, true))
                {
                    var timer = Stopwatch.StartNew();
                    while (timer.ElapsedMilliseconds < 1000)
                    {
                        var response = reader.ReadLineAsync();
                        if (!response.Wait(Math.Max(0, 1000 - (int)timer.ElapsedMilliseconds)) || response.Result == null)
                            return false;
                        var reply = Json.DeserializeObject(response.Result) as System.Collections.Generic.Dictionary<string, object>;
                        object requestId, error;
                        if (reply != null && reply.TryGetValue("request_id", out requestId) && Object.Equals(requestId, 1))
                            return reply.TryGetValue("error", out error) && Object.Equals(error, "success");
                    }
                    return false;
                }
            }
            catch (TimeoutException) { return false; }
            catch (IOException) { return false; }
            catch (AggregateException error)
            {
                if (error.InnerException is IOException || error.InnerException is ObjectDisposedException)
                    return false;
                throw;
            }
        }
    }

    private static Process StartPlayer(string player, string file, bool newWindow)
    {
        string arguments = newWindow ? "--script-opts=dfs_shell-accept_opens=no" : "";
        if (file != null)
            arguments += " -- \"" + file + "\"";
        return Process.Start(new ProcessStartInfo(player, arguments)
        {
            UseShellExecute = false,
            WorkingDirectory = Path.GetDirectoryName(player),
        });
    }

    private static string MutexName(string player)
    {
        using (var sha = SHA256.Create())
        {
            byte[] suffix = sha.ComputeHash(Utf8.GetBytes(player.ToUpperInvariant()));
            return @"Local\DFReel-" + BitConverter.ToString(suffix).Replace("-", "");
        }
    }
}
