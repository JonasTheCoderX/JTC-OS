// JTC Updater: keeps PCs that were set up with the autounattend file up to date.
//
// Runs as a service (SYSTEM) at every boot:
//   0. waits until Windows has finished its own updates and the lock screen is up
//   1. shows a maximized log window and blocks keyboard and mouse; LoginBlock.dll keeps the
//      sign-in options away until this service is done
//   2. downloads updates.ps1 from the server and checks its signature
//   3. runs the updates that are newer than this PC's version, then lets the user sign in
// Without internet the sign-in comes after a few seconds; the file is then fetched in the background
// and used at the next boot. If the updater crashes or hangs, the sign-in screen comes back by itself.
// Nothing about the PC is sent to the server. Compiled on the PC by Install-Updater.ps1 (C# 5).
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Net;
using System.Net.NetworkInformation;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.ServiceProcess;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

static class Config
{
    public const string Url = "https://assets.jonasthecoderx.com/winsetup/";
    public const string PublicKey = "<RSAKeyValue><Modulus>p8BDjZPnzWdAXVjk/avoEeN78MJ4yFtb6mQ/p/BC0TTK1HLBOTlU7UCRdcZGkBhZ0aisVsiHvIq1Tq9S5dHQQVube/i7xoeaQAwnU/6C6l4A4ratUxw4srAhQjZui0vazpQ1gtglatcdCw5DO2UZiKZNwVYCt+rvXHRELkAff/SV5ftRwwqZPqC/TAmip+cqEw4cLY/3ANLoxJGjMkkJncwvl/iiQz60d3tIrYTjJur5HzgFLVkI1Jtl+nUm6P2/zp9Plx/mqifhL/IRw/MtRTUEuPmq5PSJkdpVqUXTHo2O4H1zYyn/5u8nGQWhkIb88tv/sofrHGuO18LxtjdTHbuzyY9GHYEge+UdF8uxOhBwi7QkiomofD5RWQjq871hqXkvTU0QFK8Ga49hP5T29IuMPI/nVwo+l1DQVd65Bqz5o9t2jAZnGba3m+Gky8EA9kDY138FtZtuXDvrdBO/3F0jxO593hhHkAPFPdyIR0i9BJTVGi8gOLSC3AdxiWKx</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>";
    public const string RegKey = @"SOFTWARE\JTCUpdater";
    public const int MaxRunMinutes = 30;      // an update run is stopped after this time
    public const int MaxWindowsUpdateMinutes = 90;   // longest wait for Windows' own updates at boot
    public const int MaxFailedBoots = 3;      // then the same file is not tried again
    public static readonly string Dir = AppDomain.CurrentDomain.BaseDirectory;
    public static readonly string Pending = Path.Combine(Dir, "updates.ps1");
    public static readonly string LogFile = Path.Combine(Dir, "updater.log");
}

static class Program
{
    static int Main(string[] args)
    {
        if (args.Length == 3 && args[0] == "/ui")
        {
            Application.EnableVisualStyles();
            Native.SetProcessDPIAware();
            Application.Run(new LogWindow(int.Parse(args[1]), long.Parse(args[2])));
            return 0;
        }
        ServiceBase.Run(new UpdaterService());
        return 0;
    }
}

// ---------------------------------------------------------------- service
class UpdaterService : ServiceBase
{
    readonly Dictionary<string, Process> windows = new Dictionary<string, Process>();
    readonly ManualResetEvent stopping = new ManualResetEvent(false);
    Process script;
    long logStart;   // the window only shows lines from this boot

    public UpdaterService() { ServiceName = "JTCUpdater"; CanStop = true; CanShutdown = true; }

    protected override void OnStart(string[] args)
    {
        var t = new Thread(delegate()
        {
            try { Work(); }
            catch (Exception e) { Log("Updater error: " + e.Message); }
            Release();
            if (!stopping.WaitOne(0)) Stop();
        });
        t.IsBackground = true;
        t.Start();
    }

    protected override void OnStop() { stopping.Set(); KillScript(); Release(); }
    protected override void OnShutdown() { OnStop(); }

    void Work()
    {
        // Never during Windows setup / OOBE
        using (var k = Registry.LocalMachine.OpenSubKey(@"SYSTEM\Setup"))
            if (k != null && (ToInt(k.GetValue("SystemSetupInProgress")) != 0 || ToInt(k.GetValue("OOBEInProgress")) != 0)) return;

        TrimLog();
        logStart = File.Exists(Config.LogFile) ? new FileInfo(Config.LogFile).Length : 0;
        bool boot = Native.GetTickCount64() < 5 * 60 * 1000;   // started by hand later on: only download
        int have = ToInt(GetReg("Version"));
        if (boot && !WaitForWindowsUpdate()) return;   // PC is restarting, or Windows needs very long: sign-in is allowed again
        if (boot)
        {
            // Did Windows bring removed apps back or reset something? Shown in the window, before sign-in
            string recheck = Path.Combine(Config.Dir, "Recheck.ps1");
            if (File.Exists(recheck))
            {
                Log("Checking JTC OS..."); ShowWindows();
                Native.SetThreadExecutionState(0x80000001);
                int code = RunScript(recheck, 10);
                Native.SetThreadExecutionState(0x80000000);
                if (stopping.WaitOne(0)) return;
                if (code != 0) Log("The check did not work (code " + code + "), it will be tried again at the next boot");
            }
            Log("Looking for updates..."); ShowWindows();
        }

        UpdateFile latest = Download(boot ? 20 : 5);
        UpdateFile file = latest ?? UpdateFile.Load(Config.Pending);   // no internet: maybe there is one from last time
        if (boot && file != null && file.Version > have && !GivenUp(file)) { if (Apply(file, have)) return; Release(); Remember(); return; }
        if (boot && latest != null) Log("Nothing new, this PC has version " + have);
        Release();
        if (boot) Remember();

        // No internet yet (e.g. Wi-Fi connects after sign-in): keep trying, for the next boot
        for (int i = 0; i < 48 && latest == null; i++)
        {
            if (stopping.WaitOne(TimeSpan.FromMinutes(5))) return;
            latest = Download(0);
        }
    }

    // In the background after sign-in is possible: which apps and features did people install themselves?
    void Remember()
    {
        string recheck = Path.Combine(Config.Dir, "Recheck.ps1");
        if (!File.Exists(recheck) || stopping.WaitOne(60000)) return;   // not while the desktop is starting
        RunScript(recheck, 10, " -Remember");
    }

    // true: the PC is restarting, or the updater was stopped
    bool Apply(UpdateFile file, int have)
    {
        Log("Installing updates: version " + have + " -> " + file.Version);
        Native.SetThreadExecutionState(0x80000001);   // no sleep while updating
        WaitUntilSettled();

        // Counted before the run, so a crash or a power cut counts as a failed boot too
        int tries = file.Hash == GetReg("FailedFile") as string ? ToInt(GetReg("FailedBoots")) : 0;
        SetReg("FailedBoots", tries + 1, RegistryValueKind.DWord);
        SetReg("FailedFile", file.Hash, RegistryValueKind.String);

        int code = RunScript(Config.Pending, Config.MaxRunMinutes);
        if (stopping.WaitOne(0)) return true;
        if (code == 0 || code == 3010)
        {
            DeleteReg("FailedFile"); DeleteReg("FailedBoots");
            Log("All updates installed, this PC now has version " + ToInt(GetReg("Version")));
        }
        else Log("An update did not work (code " + code + "). You can use the PC normally" +
                 (GivenUp(file) ? ", it will be tried again when a new version is out" : ", it will be tried again at the next boot"));
        if (code == 3010)
        {
            Log("Restarting to finish the updates...");
            Thread.Sleep(4000);
            Process.Start(new ProcessStartInfo("shutdown.exe", "/r /t 0 /f") { UseShellExecute = false, CreateNoWindow = true });
            stopping.WaitOne(60000);
            return true;
        }
        stopping.WaitOne(code == 0 ? 3000 : 8000);   // time to read the last line
        return stopping.WaitOne(0);
    }

    int RunScript(string file, int minutes, string arguments = "")
    {
        var psi = new ProcessStartInfo(
            Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"),
            "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + file + "\"" + arguments);
        psi.UseShellExecute = false; psi.CreateNoWindow = true;
        psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
        psi.WorkingDirectory = Config.Dir;
        script = Process.Start(psi);
        script.OutputDataReceived += delegate(object s, DataReceivedEventArgs e) { if (!string.IsNullOrEmpty(e.Data)) Log("  " + e.Data); };
        script.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e) { if (!string.IsNullOrEmpty(e.Data)) Log("  " + e.Data); };
        script.BeginOutputReadLine(); script.BeginErrorReadLine();
        if (!script.WaitForExit(minutes * 60 * 1000))
        {
            Log("Stopped: took longer than " + minutes + " minutes");
            KillScript();
            return -1;
        }
        // No endless WaitForExit(): a program left running by an update may keep the output open
        Thread.Sleep(500);
        return script.ExitCode;
    }

    void KillScript()
    {
        try
        {
            if (script == null || script.HasExited) return;
            Process.Start(new ProcessStartInfo("taskkill.exe", "/T /F /PID " + script.Id) { UseShellExecute = false, CreateNoWindow = true }).WaitForExit(10000);
        }
        catch { }
    }

    static bool GivenUp(UpdateFile f)
    {
        return f.Hash == GetReg("FailedFile") as string && ToInt(GetReg("FailedBoots")) >= Config.MaxFailedBoots;
    }

    // ---- download
    UpdateFile Download(int waitSeconds)
    {
        string channel = (GetReg("Channel") as string) ?? "live";
        DateTime begin = DateTime.UtcNow, end = begin.AddSeconds(waitSeconds);
        string error;
        do
        {
            try
            {
                ServicePointManager.SecurityProtocol = (SecurityProtocolType)3072;   // TLS 1.2
                var req = (HttpWebRequest)WebRequest.Create(Config.Url + channel + "/updates.ps1?t=" + DateTime.UtcNow.Ticks);
                req.Timeout = 8000; req.ReadWriteTimeout = 8000; req.UserAgent = "JTCUpdater";
                byte[] data;
                using (var res = req.GetResponse())
                using (var s = res.GetResponseStream())
                using (var m = new MemoryStream())
                {
                    var buf = new byte[65536]; int n;
                    while ((n = s.Read(buf, 0, buf.Length)) > 0)
                    {
                        m.Write(buf, 0, n);
                        if (m.Length > 20 * 1024 * 1024) throw new Exception("file too large");
                    }
                    data = m.ToArray();
                }
                UpdateFile f = UpdateFile.Parse(data, channel);
                if (f == null) { Log("The update file on the server has no valid signature, ignored"); return null; }
                File.WriteAllBytes(Config.Pending, data);
                SetReg("LastCheck", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"), RegistryValueKind.String);
                return f;
            }
            catch (Exception e)
            {
                error = e.Message;
                var web = e as WebException;
                if (web != null && web.Response != null) break;   // the server answered with an error: waiting won't help
            }
            if (stopping.WaitOne(1000)) return null;
            if (!NetworkInterface.GetIsNetworkAvailable() && (DateTime.UtcNow - begin).TotalSeconds > 10) break;   // offline: don't keep people waiting
        } while (DateTime.UtcNow < end);
        if (waitSeconds > 0) Log("Update server not reachable: " + error);
        return null;
    }

    // ---- sign-in state
    static bool SomeoneSignedIn()
    {
        uint session = Native.WTSGetActiveConsoleSessionId();
        IntPtr p; int len;
        if (session != 0xFFFFFFFF && Native.WTSQuerySessionInformation(IntPtr.Zero, session, 5, out p, out len))
        {
            string user = Marshal.PtrToStringUni(p);
            Native.WTSFreeMemory(p);
            if (!string.IsNullOrEmpty(user)) return true;
        }
        return Process.GetProcessesByName("explorer").Length > 0;
    }

    // After a restart Windows may still be installing its own updates ("Working on updates, don't turn off
    // your PC"). LogonUI.exe draws that screen too, so nothing may be hidden or changed before it is over.
    static bool WindowsIsUpdating()
    {
        const string cbs = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing";
        using (var hklm = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
        {
            // Windows' installer starts by itself (2) as long as an update still has work to do at boot, otherwise only on demand (3)
            using (var k = hklm.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\TrustedInstaller")) if (k != null && ToInt(k.GetValue("Start")) == 2) return true;
            using (var k = hklm.OpenSubKey(cbs + @"\RebootInProgress")) if (k != null) return true;
            using (var k = hklm.OpenSubKey(cbs + @"\SessionsPending")) return k != null && ToInt(k.GetValue("Exclusive")) != 0;
        }
    }

    // The update screen ("Working on updates", "Please wait for the TrustedInstaller") is drawn by LogonUI too, so a running
    // LogonUI says nothing. Windows loads LoginBlock.dll only when it really asks for a sign-in: that is the signal.
    static bool SignInScreenIsUp()
    {
        using (var hklm = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
        using (var k = hklm.OpenSubKey(Config.RegKey + @"\SignIn")) return k != null;
    }

    // True: Windows is finished and the lock screen has been up for 3 seconds. False: do nothing at this boot.
    bool WaitForWindowsUpdate()
    {
        bool waited = false; int ready = 0, idle = 0;
        for (int s = 0; s < Config.MaxWindowsUpdateMinutes * 60; s++)
        {
            if (SomeoneSignedIn()) return true;
            ready = SignInScreenIsUp() ? ready + 1 : 0;
            if (ready > 3)
            {
                if (waited) Log("Windows is done");
                // LoginBlock only works in the first 40 minutes, and nobody should be able to sign in halfway through an update
                if (Native.GetTickCount64() < 35 * 60 * 1000) return true;
                Log("Windows took very long, the updates come at the next boot"); return false;
            }
            bool installer = Process.GetProcessesByName("TiWorker").Length + Process.GetProcessesByName("TrustedInstaller").Length > 0;
            bool updating = WindowsIsUpdating();
            if (!waited && ready == 0 && updating) { waited = true; Log("Windows is still installing its own updates, waiting..."); }
            // No signal although Windows is not installing anything: no lock screen at all, or LoginBlock is not loaded
            idle = installer || (updating && s < 600) ? 0 : idle + 1;   // a marker that was left behind must not block forever
            if (ready == 0 && idle > (Process.GetProcessesByName("LogonUI").Length > 0 ? 240 : 120)) return true;
            if (stopping.WaitOne(1000)) return false;
        }
        Log("Windows is still not done, no updates at this boot");
        return false;
    }

    // Some PCs are set up to sign in by themselves. Wait until that is over, because the
    // updates open the registry files of users who are NOT signed in.
    void WaitUntilSettled()
    {
        int quiet = 0, needed = 4;
        using (var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon"))
            if (k != null && k.GetValue("AutoAdminLogon") as string == "1") needed = 12;   // set to sign in by itself, LoginBlock can't stop that
        for (int i = 0; i < 60 && !stopping.WaitOne(1000); i++)
        {
            if (SomeoneSignedIn()) { if (Process.GetProcessesByName("explorer").Length > 0) { Thread.Sleep(3000); return; } continue; }
            quiet = Process.GetProcessesByName("LogonUI").Length > 0 ? quiet + 1 : 0;
            if (quiet >= needed) return;
        }
    }

    // ---- log windows (one on the sign-in screen, one on the user's desktop for accounts that sign in by themselves)
    static readonly string[] desktops = { @"winsta0\winlogon", @"winsta0\default" };
    System.Threading.Timer guard;

    void ShowWindows()
    {
        lock (windows)
        {
            for (int i = 0; i < 80 && !OpenMissing(); i++) if (stopping.WaitOne(125)) return;
            if (guard == null) guard = new System.Threading.Timer(delegate { lock (windows) if (guard != null) OpenMissing(); }, null, 2000, 2000);
        }
    }

    bool OpenMissing()   // also replaces a window that has crashed
    {
        string exe = Process.GetCurrentProcess().MainModule.FileName;
        string cmd = "\"" + exe + "\" /ui " + Process.GetCurrentProcess().Id + " " + logStart;
        bool all = true;
        foreach (string d in desktops)
        {
            Process p;
            try { if (!windows.TryGetValue(d, out p) || p.HasExited) windows[d] = Native.StartOnDesktop(cmd, d); }
            catch { all = false; }
        }
        return all;
    }

    void CloseWindows()
    {
        lock (windows)
        {
            if (guard != null) { guard.Dispose(); guard = null; }
            if (windows.Count == 0) return;
            foreach (var w in windows.Values) { try { if (!w.HasExited) { w.Kill(); w.WaitForExit(2000); } } catch { } }
            windows.Clear();
            Native.RestartSignInScreen();
        }
    }

    // Allows signing in again until the next boot (a volatile key is gone after a restart)
    void Release()
    {
        try { using (var k = OpenKey()) k.CreateSubKey("Released", RegistryKeyPermissionCheck.Default, RegistryOptions.Volatile).Dispose(); }
        catch (Exception e) { Log("Release: " + e.Message); }
        CloseWindows();
    }

    // ---- small helpers
    static readonly object logLock = new object();
    public static void Log(string line)
    {
        lock (logLock)
        {
            try { File.AppendAllText(Config.LogFile, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + line + "\r\n", new UTF8Encoding(false)); } catch { }
        }
    }
    static void TrimLog()
    {
        try { if (new FileInfo(Config.LogFile).Length > 2 * 1024 * 1024) { File.Delete(Config.LogFile + ".old"); File.Move(Config.LogFile, Config.LogFile + ".old"); } } catch { }
    }
    static int ToInt(object o) { try { return Convert.ToInt32(o); } catch { return 0; } }
    static RegistryKey OpenKey()
    {
        using (var b = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64)) return b.CreateSubKey(Config.RegKey);
    }
    static object GetReg(string name) { using (var k = OpenKey()) return k.GetValue(name); }
    static void SetReg(string name, object value, RegistryValueKind kind) { using (var k = OpenKey()) k.SetValue(name, value, kind); }
    static void DeleteReg(string name) { using (var k = OpenKey()) k.DeleteValue(name, false); }
}

// updates.ps1 as published:
//   line 1:  # SIGNATURE <base64>            signs every byte after line 1
//   line 2:  # VERSION <number> CHANNEL <name>
//   rest:    the script
class UpdateFile
{
    public int Version;
    public string Hash;

    public static UpdateFile Load(string path)
    {
        try
        {
            string channel;
            using (var b = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
            using (var k = b.OpenSubKey(Config.RegKey)) channel = (k == null ? null : k.GetValue("Channel") as string) ?? "live";
            return File.Exists(path) ? Parse(File.ReadAllBytes(path), channel) : null;
        }
        catch { return null; }
    }

    public static UpdateFile Parse(byte[] data, string channel)
    {
        int nl = Array.IndexOf(data, (byte)'\n');
        if (nl < 0) return null;
        Match sig = Regex.Match(Encoding.ASCII.GetString(data, 0, nl), @"^# SIGNATURE ([A-Za-z0-9+/=]+)\r?$");
        if (!sig.Success) return null;
        byte[] body = new byte[data.Length - nl - 1];
        Buffer.BlockCopy(data, nl + 1, body, 0, body.Length);
        using (var rsa = new RSACryptoServiceProvider())
        {
            rsa.PersistKeyInCsp = false;
            rsa.FromXmlString(Config.PublicKey);
            byte[] s;
            try { s = Convert.FromBase64String(sig.Groups[1].Value); } catch { return null; }
            if (!rsa.VerifyData(body, "SHA256", s)) return null;
        }
        Match ver = Regex.Match(Encoding.ASCII.GetString(body, 0, Math.Min(200, body.Length)), @"^# VERSION (\d+) CHANNEL (\w+)\r?\n");
        if (!ver.Success || ver.Groups[2].Value != channel) return null;
        using (var sha = SHA256.Create())
            return new UpdateFile { Version = int.Parse(ver.Groups[1].Value), Hash = BitConverter.ToString(sha.ComputeHash(data)).Replace("-", "") };
    }
}

// ---------------------------------------------------------------- log window
class LogWindow : Form
{
    readonly Process service;
    readonly DateTime started = DateTime.UtcNow;
    readonly List<string> lines = new List<string>();
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
    long position;
    string rest = "";
    int tick;
    bool installing;

    public LogWindow(int servicePid, long logStart)
    {
        try { service = Process.GetProcessById(servicePid); } catch { }
        position = logStart;
        Text = "JTC Updater";
        FormBorderStyle = FormBorderStyle.Sizable;
        ControlBox = false;                                  // normal frame, no buttons at the top right
        Rectangle screen = Screen.PrimaryScreen.Bounds;
        Size = new Size(screen.Width * 6 / 10, screen.Height * 6 / 10);
        StartPosition = FormStartPosition.CenterScreen;      // opens normal, maximizes itself a moment later
        ShowInTaskbar = false;
        TopMost = true;
        BackColor = Color.FromArgb(12, 14, 20);
        DoubleBuffered = true;
        ResizeRedraw = true;
        MaximizedBounds = screen;                            // over the taskbar too, on PCs that sign in by themselves
        timer.Interval = 50;
        timer.Tick += delegate { OnTick(); };
        timer.Start();
    }

    protected override void OnShown(EventArgs e) { base.OnShown(e); Cursor.Hide(); OnTick(); }

    void OnTick()
    {
        // The window never outlives the service: whatever goes wrong, the PC stays usable
        if (service == null || service.HasExited || (DateTime.UtcNow - started).TotalMinutes > Config.MaxRunMinutes + 5) { Native.BlockInput(false); Native.RestartSignInScreen(); Environment.Exit(0); }
        if (WindowState != FormWindowState.Maximized && (DateTime.UtcNow - started).TotalMilliseconds > 900) WindowState = FormWindowState.Maximized;
        Native.HideSignInScreen();
        Native.SetWindowPos(Handle, new IntPtr(-1), 0, 0, 0, 0, 0x0053);   // topmost, keep size/position, no activate, show
        Native.SetForegroundWindow(Handle);
        Native.BlockInput(true);                                           // again and again: Ctrl+Alt+Del lifts it
        ReadLog();
        tick++;
        Invalidate();
    }

    void ReadLog()
    {
        try
        {
            using (var f = new FileStream(Config.LogFile, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                if (f.Length <= position) return;
                f.Position = position;
                var buf = new byte[f.Length - position];
                int n = f.Read(buf, 0, buf.Length);
                position += n;
                string[] parts = (rest + Encoding.UTF8.GetString(buf, 0, n)).Split('\n');
                rest = parts[parts.Length - 1];
                for (int i = 0; i < parts.Length - 1; i++)
                {
                    string l = parts[i].TrimEnd('\r');
                    if (l.Length > 11 && l[4] == '-') l = l.Substring(11);     // time without the date
                    if (l.Length > 0) lines.Add(l);
                    if (l.Contains("Installing updates:")) installing = true;
                }
                if (lines.Count > 500) lines.RemoveRange(0, lines.Count - 500);
            }
        }
        catch { }
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        Graphics g = e.Graphics;
        g.TextRenderingHint = System.Drawing.Text.TextRenderingHint.ClearTypeGridFit;
        Rectangle s = ClientRectangle;
        if (s.Height < 100) return;
        float u = Screen.PrimaryScreen.Bounds.Height / 1080f;
        int pad = (int)(40 * u);
        using (var title = new Font("Segoe UI Light", 44 * u, GraphicsUnit.Pixel))
        using (var sub = new Font("Segoe UI", 22 * u, GraphicsUnit.Pixel))
        using (var mono = new Font("Consolas", 19 * u, GraphicsUnit.Pixel))
        using (var dim = new SolidBrush(Color.FromArgb(150, 160, 180)))
        using (var box = new SolidBrush(Color.FromArgb(20, 23, 32)))
        using (var accent = new SolidBrush(Color.FromArgb(76, 148, 255)))
        {
            g.DrawString(installing ? "Installing updates" : "Checking for updates", title, Brushes.White, s.X + pad - 6 * u, s.Y + pad - 10 * u);
            g.DrawString("Please don't turn off the PC. You can sign in as soon as this is done.", sub, dim, s.X + pad, s.Y + pad + 58 * u);

            var bar = new RectangleF(s.X + pad, s.Y + pad + 108 * u, s.Width - 2 * pad, 4 * u);
            g.FillRectangle(box, bar);
            float w = bar.Width * 0.2f, x = bar.X - w + (bar.Width + w) * ((tick % 80) / 80f);
            float left = Math.Max(bar.X, x), right = Math.Min(bar.Right, x + w);
            if (right > left) g.FillRectangle(accent, left, bar.Y, right - left, bar.Height);

            var area = new RectangleF(s.X + pad, bar.Bottom + 22 * u, s.Width - 2 * pad, s.Bottom - pad - bar.Bottom - 22 * u);
            g.FillRectangle(box, area);
            float lh = 27 * u;
            int fit = Math.Max(1, (int)((area.Height - 32 * u) / lh));
            using (var fmt = new StringFormat(StringFormatFlags.NoWrap))
            {
                fmt.Trimming = StringTrimming.EllipsisCharacter;
                int first = Math.Max(0, lines.Count - fit);
                for (int i = first; i < lines.Count; i++)
                    g.DrawString(lines[i], mono, i == lines.Count - 1 ? Brushes.White : dim,
                        new RectangleF(area.X + 20 * u, area.Y + 16 * u + (i - first) * lh, area.Width - 40 * u, lh), fmt);
            }
        }
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing) e.Cancel = true;
        base.OnFormClosing(e);
    }
}

// ---------------------------------------------------------------- Windows API
static class Native
{
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct STARTUPINFO
    {
        public int cb; public string lpReserved, lpDesktop, lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2; public IntPtr lpReserved2, hStdInput, hStdOutput, hStdError;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public int pid, tid; }

    [DllImport("kernel32.dll")] public static extern ulong GetTickCount64();
    [DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);
    [DllImport("kernel32.dll")] public static extern uint WTSGetActiveConsoleSessionId();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    public static extern bool WTSQuerySessionInformation(IntPtr server, uint session, int info, out IntPtr buffer, out int bytes);
    [DllImport("wtsapi32.dll")] public static extern void WTSFreeMemory(IntPtr p);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool BlockInput(bool block);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool DuplicateTokenEx(IntPtr token, uint access, IntPtr attr, int level, int type, out IntPtr copy);
    [DllImport("advapi32.dll", SetLastError = true)]
    static extern bool SetTokenInformation(IntPtr token, int info, ref uint value, int size);
    [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcessAsUser(IntPtr token, string app, StringBuilder cmd, IntPtr pa, IntPtr ta, bool inherit,
        uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);

    delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc f, IntPtr p);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindowAsync(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);

    // LogonUI.exe draws the lock and sign-in screen. Windows keeps it above every other window, so
    // covering it is not enough: its windows are hidden for as long as the log window is there.
    public static void HideSignInScreen()
    {
        var pids = new List<uint>();
        foreach (var p in Process.GetProcessesByName("LogonUI")) { pids.Add((uint)p.Id); p.Dispose(); }
        if (pids.Count == 0) return;
        EnumWindows(delegate(IntPtr h, IntPtr x)
        {
            uint pid; GetWindowThreadProcessId(h, out pid);
            if (pids.Contains(pid) && IsWindowVisible(h)) ShowWindowAsync(h, 0);
            return true;
        }, IntPtr.Zero);
    }

    // Winlogon starts a new, visible one right away
    public static void RestartSignInScreen()
    {
        foreach (var p in Process.GetProcessesByName("LogonUI")) { try { p.Kill(); } catch { } p.Dispose(); }
    }

    static void Check(bool ok, string what) { if (!ok) throw new Exception(what + " failed (" + Marshal.GetLastWin32Error() + ")"); }

    // Starts a program as SYSTEM in the session at the screen, on the given desktop
    public static Process StartOnDesktop(string command, string desktop)
    {
        uint session = WTSGetActiveConsoleSessionId();
        if (session == 0xFFFFFFFF || session == 0) throw new Exception("no console session yet");
        IntPtr token, copy = IntPtr.Zero;
        Check(OpenProcessToken(Process.GetCurrentProcess().Handle, 0xF01FF, out token), "OpenProcessToken");
        try
        {
            Check(DuplicateTokenEx(token, 0x02000000, IntPtr.Zero, 2, 1, out copy), "DuplicateTokenEx");
            Check(SetTokenInformation(copy, 12, ref session, 4), "SetTokenInformation");
            var si = new STARTUPINFO(); si.cb = Marshal.SizeOf(typeof(STARTUPINFO)); si.lpDesktop = desktop;
            PROCESS_INFORMATION pi;
            Check(CreateProcessAsUser(copy, null, new StringBuilder(command), IntPtr.Zero, IntPtr.Zero, false, 0, IntPtr.Zero, Config.Dir, ref si, out pi), "CreateProcessAsUser");
            CloseHandle(pi.hThread);
            Process p = Process.GetProcessById(pi.pid);
            IntPtr keep = p.Handle;          // keeps the process object valid
            CloseHandle(pi.hProcess);
            return p;
        }
        finally { CloseHandle(token); if (copy != IntPtr.Zero) CloseHandle(copy); }
    }
}
