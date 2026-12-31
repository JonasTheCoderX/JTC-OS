using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.Win32;

namespace JtcOs
{
    // Finds out whether a Windows update undid settings or brought built-in apps back.
    // At every sign-in the current state is remembered. If the Windows build is a different one at the next sign-in,
    // the differences are kept as "pending" and shown on the Home page. Nothing is changed without the user.
    class UpdateCheck
    {
        readonly Store store; readonly string key;
        public UpdateCheck(Store s, bool sandbox) { store = s; key = sandbox ? Store.SandboxKey + @"\State" : @"Software\JTC OS\Settings"; }

        public static string WindowsBuild()
        {
            using (var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion")) return k.GetValue("CurrentBuild") + "." + k.GetValue("UBR");
        }
        string[] List(string name) { using (var k = Registry.CurrentUser.OpenSubKey(key)) return (k == null ? null : k.GetValue(name) as string[]) ?? new string[0]; }

        public void Remember(string build, IEnumerable<string> apps)
        {
            using (var k = Registry.CurrentUser.CreateSubKey(key))
            {
                k.SetValue("Build", build);
                k.SetValue("Changed", Catalog.All.Where(s => s.IsOn(store) != s.DefaultOn).Select(s => s.Id).ToArray(), RegistryValueKind.MultiString);
                if (apps != null) k.SetValue("Apps", apps.ToArray(), RegistryValueKind.MultiString);
            }
        }
        // After a change in the app: only the settings, and only while nothing is waiting for an answer
        public void RememberSettings()
        {
            using (var k = Registry.CurrentUser.OpenSubKey(key)) if (k == null || k.GetValue("Build") == null) return;
            if (!Pending) using (var k = Registry.CurrentUser.OpenSubKey(key)) { var b = (string)k.GetValue("Build"); k.Close(); Remember(b, null); }
        }

        // Returns true if there is something to show
        public bool Run(string build, ICollection<string> apps)
        {
            string last; using (var k = Registry.CurrentUser.OpenSubKey(key)) last = k == null ? null : k.GetValue("Build") as string;
            if (last != null && last != build)
            {
                // still waiting for an answer from the update before: keep those entries
                var undone = List("Changed").Where(id => Catalog.All.Any(s => s.Id == id && s.IsOn(store) == s.DefaultOn)).Union(List("Undone")).ToArray();
                var before = List("Apps"); var back = apps.Where(a => !before.Contains(a)).Union(List("Returned")).ToArray();
                using (var k = Registry.CurrentUser.CreateSubKey(key)) { k.SetValue("Undone", undone, RegistryValueKind.MultiString); k.SetValue("Returned", back, RegistryValueKind.MultiString); }
            }
            Remember(build, apps);
            return Pending;
        }
        public Setting[] Undone { get { var u = List("Undone"); return Catalog.All.Where(s => u.Contains(s.Id) && s.Patched == null && s.IsOn(store) == s.DefaultOn).ToArray(); } }
        public string[] Returned { get { return List("Returned").Where(Catalog.Apps.ContainsKey).ToArray(); } }
        public bool Pending { get { return Undone.Length + Returned.Length > 0; } }
        public void Done() { using (var k = Registry.CurrentUser.CreateSubKey(key)) { k.DeleteValue("Undone", false); k.DeleteValue("Returned", false); } }

        public static List<string> Test(Store store)
        {
            var bad = new List<string>(); var c = new UpdateCheck(store, true); Action<bool, string> ok = (v, t) => { if (!v) bad.Add(t); };
            var ext = Catalog.All.First(s => s.Id == "file-ext"); var tips = Catalog.All.First(s => s.Id == "tips"); var copilot = new[] { "Microsoft.Copilot" }; var none = new string[0];
            ext.Set(store, true); tips.Set(store, false);
            ok(!c.Run("1.1", none), "first run must stay quiet");
            ext.Set(store, false); ok(!c.Run("1.1", none), "a change without a Windows update must stay quiet");
            ext.Set(store, true); c.Run("1.1", none);
            ok(!c.Run("1.2", none), "update without changes must stay quiet");
            tips.Set(store, true); ok(c.Run("1.3", copilot), "undone setting and returned app not noticed");
            ok(c.Undone.Length == 1 && c.Undone[0] == tips, "wrong setting reported"); ok(c.Returned.SequenceEqual(copilot), "wrong app reported");
            ok(c.Run("1.3", copilot), "report must stay until answered"); ok(c.Run("1.4", copilot) && c.Undone.Length == 1, "report lost after another update");
            c.Done(); ok(!c.Run("1.4", copilot), "keep must be remembered"); ok(!c.Run("1.5", copilot), "kept app reported again");
            return bad;
        }
    }
}
