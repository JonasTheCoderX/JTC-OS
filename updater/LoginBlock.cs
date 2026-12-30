// Removes all sign-in options while the JTC Updater works after a boot: as a credential provider
// filter it hides every other provider, as a credential provider it offers nothing itself. Both are
// needed, because Windows brings the password field back when no provider is left. The result is
// the sign-in background without any fields.
// Loaded by LogonUI.exe (lock / sign-in screen). It must never lock anyone out, so it only blocks when
//   - the PC booted less than 40 minutes ago, and
//   - the updater has not finished yet in this boot (volatile registry key "Released"), and
//   - the updater service is really running (or Windows is still starting its services).
// A watcher ends LogonUI as soon as one of these is no longer true; Windows then starts a new
// sign-in screen with all options. Not loaded in safe mode. Every error means: don't block.
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Threading;
using Microsoft.Win32;

[ComImport, Guid("a5da53f9-d475-4080-a120-910c4a739880"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICredentialProviderFilter
{
    [PreserveSig] int Filter(int scenario, uint flags, IntPtr providers, IntPtr allow, uint count);
    [PreserveSig] int UpdateRemoteCredential(IntPtr input, IntPtr output);
}

[ComImport, Guid("d27c3481-5a1c-45b2-8aaa-c20ebbe8229e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface ICredentialProvider
{
    [PreserveSig] int SetUsageScenario(int scenario, uint flags);
    [PreserveSig] int SetSerialization(IntPtr serialization);
    [PreserveSig] int Advise(IntPtr events, IntPtr context);
    [PreserveSig] int UnAdvise();
    [PreserveSig] int GetFieldDescriptorCount(out uint count);
    [PreserveSig] int GetFieldDescriptorAt(uint index, out IntPtr descriptor);
    [PreserveSig] int GetCredentialCount(out uint count, out uint defaultIndex, out int autoLogon);
    [PreserveSig] int GetCredentialAt(uint index, out IntPtr credential);
}

[ComVisible(true), Guid("7E0C9A5B-3C1D-4B52-9C0E-5D1F6A2B8E47"), ClassInterface(ClassInterfaceType.None)]
public class LoginBlock : ICredentialProviderFilter, ICredentialProvider
{
    const int NotImplemented = unchecked((int)0x80004001);
    static int watching;
    static bool seen;   // the service was running: if it is gone after that, it is done or has crashed

    public int Filter(int scenario, uint flags, IntPtr providers, IntPtr allow, uint count)
    {
        try
        {
            if (scenario != 1 && scenario != 2) return 0;   // 1 sign-in, 2 unlock
            Mark("SignIn");   // the updater waits for this: Windows asks for a sign-in only when its own updates are finished
            if (!Blocked()) return 0;
            // The watcher comes first: without it nothing would bring the sign-in back
            if (Interlocked.Exchange(ref watching, 1) == 0)
            {
                var t = new Thread(Watch); t.IsBackground = true; t.Start();
            }
            // Only if this provider is in the list too, otherwise Windows would ignore the filter anyway
            byte[] own = typeof(LoginBlock).GUID.ToByteArray(), id = new byte[16];
            for (int i = 0; i < count; i++)
            {
                Marshal.Copy(new IntPtr(providers.ToInt64() + i * 16), id, 0, 16);
                bool same = true;
                for (int b = 0; b < 16; b++) same &= id[b] == own[b];
                Marshal.WriteInt32(allow, i * 4, same ? 1 : 0);
            }
        }
        catch { }
        return 0;
    }

    public int UpdateRemoteCredential(IntPtr input, IntPtr output) { return NotImplemented; }

    // The provider: takes part only while blocked, and has nothing to show
    public int SetUsageScenario(int scenario, uint flags) { return (scenario == 1 || scenario == 2) && Blocked() ? 0 : NotImplemented; }
    public int SetSerialization(IntPtr serialization) { return NotImplemented; }
    public int Advise(IntPtr events, IntPtr context) { return 0; }
    public int UnAdvise() { return 0; }
    public int GetFieldDescriptorCount(out uint count) { count = 0; return 0; }
    public int GetFieldDescriptorAt(uint index, out IntPtr descriptor) { descriptor = IntPtr.Zero; return unchecked((int)0x80070057); }
    public int GetCredentialCount(out uint count, out uint defaultIndex, out int autoLogon) { count = 0; defaultIndex = 0xFFFFFFFF; autoLogon = 0; return 0; }
    public int GetCredentialAt(uint index, out IntPtr credential) { credential = IntPtr.Zero; return unchecked((int)0x80070057); }

    static void Watch()
    {
        try { while (Blocked()) Thread.Sleep(300); } catch { }
        Mark("Released");   // the next LogonUI must know it too, also when the updater has crashed
        if (Process.GetCurrentProcess().ProcessName.Equals("LogonUI", StringComparison.OrdinalIgnoreCase)) Process.GetCurrentProcess().Kill();
    }

    // Volatile keys: gone after a restart
    static void Mark(string name)
    {
        try
        {
            using (var b = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
            using (var k = b.OpenSubKey(@"SOFTWARE\JTCUpdater", true))
                if (k != null) k.CreateSubKey(name, RegistryKeyPermissionCheck.Default, RegistryOptions.Volatile).Dispose();
        }
        catch { }
    }

    static bool Blocked()
    {
        try
        {
            ulong up = GetTickCount64();
            if (up > 40 * 60 * 1000) return false;
            using (var b = RegistryKey.OpenBaseKey(RegistryHive.LocalMachine, RegistryView.Registry64))
            {
                using (var k = b.OpenSubKey(@"SOFTWARE\JTCUpdater\Released")) if (k != null) return false;
                using (var k = b.OpenSubKey(@"SYSTEM\Setup"))
                    if (Convert.ToInt32(k.GetValue("SystemSetupInProgress", 0)) != 0 || Convert.ToInt32(k.GetValue("OOBEInProgress", 0)) != 0) return false;
                using (var k = b.OpenSubKey(@"SYSTEM\CurrentControlSet\Services\JTCUpdater"))
                    if (k == null || Convert.ToInt32(k.GetValue("Start", 4)) != 2) return false;
            }
            bool starting = up < 60 * 1000;
            try
            {
                using (var s = new ServiceController("JTCUpdater"))
                {
                    ServiceControllerStatus now = s.Status;
                    if (now == ServiceControllerStatus.Running || now == ServiceControllerStatus.StartPending) return seen = true;
                    return now == ServiceControllerStatus.Stopped && starting && !seen;
                }
            }
            catch { return starting && !seen; }
        }
        catch { return false; }
    }

    [DllImport("kernel32.dll")] static extern ulong GetTickCount64();
}
