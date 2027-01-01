using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Principal;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Shell;
using System.Xml;
using Microsoft.Win32;

[assembly: AssemblyTitle("JTC OS Settings")]
[assembly: AssemblyProduct("JTC OS")]
[assembly: AssemblyVersion("1.4.2.0")]

namespace JtcOs
{
    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            // Opened through a link: only ever a page name, never options
            if (args.Length > 0 && args[0].StartsWith("jtcos-settings:", StringComparison.OrdinalIgnoreCase)) args = new[] { Regex.Replace(args[0].ToLowerInvariant(), "^jtcos-settings:/*|[^a-z]+$", "") };
            // Elevated helper: --apply <sid> id=1;id=0   (only known setting ids are accepted)
            if (args.Length == 3 && args[0] == "--apply") return ApplyElevated(args[1], args[2]);
            // Elevated helper: --remove-app <package family>   (only apps that are set up for all accounts)
            if (args.Length == 2 && args[0] == "--remove-app") return Ui.RemoveForEveryone(args[1]);
            bool sandbox = args.Contains("--sandbox");
            if (sandbox && args.Contains("--standard-user")) Ui.IsAdmin = false;   // only to look at the page
            int li = Array.IndexOf(args, "--lang"); string lang = li >= 0 && li + 1 < args.Length ? args[li + 1] : null;
            Lang.Use(lang);
            if (args.Contains("--selftest")) return SelfTest(args.Last());
            if (args.Contains("--check")) return CheckAfterUpdate(sandbox);
            System.Threading.SynchronizationContext.SetSynchronizationContext(new System.Windows.Threading.DispatcherSynchronizationContext());
            var page = args.FirstOrDefault(a => !a.StartsWith("--") && a != lang) ?? "home";
            new Application().Run(new Ui(sandbox, page).Win);
            return 0;
        }

        static int ApplyElevated(string sid, string changes)
        {
            try
            {
                if (!Regex.IsMatch(sid, @"^S-1-(5-21|12-1)-[\d-]+$")) return 2;
                using (var k = Registry.Users.OpenSubKey(sid)) if (k == null) return 2;
                var store = new Store(sid, false);
                foreach (var c in changes.Split(';'))
                {
                    var p = c.Split('=');
                    var set = Catalog.All.First(s => s.Id == p[0]); bool on = p[1] == "1";
                    if (on != set.DefaultOn && set.IsLocked(store)) return 1;
                    set.Set(store, on);
                    TellUpdater(set);
                }
                return 0;
            }
            catch (Exception) { return 1; }
        }

        // JTC Updater puts system settings back after a Windows update (updater\Recheck.ps1). It has to know what was changed here on purpose.
        static void TellUpdater(Setting set)
        {
            using (var b = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\JTCUpdater\Baseline", true))
            {
                if (b == null) return;
                foreach (var v in set.Values.Where(v => v.Hive == "HKLM" && !v.WholeKey))
                {
                    string id = "HKLM\\" + v.Path + "|" + v.Name; if (b.GetValue(id) == null) continue;
                    using (var k = Registry.LocalMachine.OpenSubKey(v.Path))
                    {
                        var now = k == null ? null : k.GetValue(v.Name, null, RegistryValueOptions.DoNotExpandEnvironmentNames);
                        b.SetValue(id, now == null ? "-" : k.GetValueKind(v.Name) + ":" + now);
                    }
                }
            }
        }

        // Runs at every sign-in, quietly unless a Windows update changed something
        static int CheckAfterUpdate(bool sandbox)
        {
            if (!sandbox) { Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.BelowNormal; System.Threading.Thread.Sleep(45000); }
            var check = new UpdateCheck(new Store(null, sandbox), sandbox); int code;
            var apps = Ui.InstalledApps(out code); if (code != 0) return 1;
            if (!check.Run(UpdateCheck.WindowsBuild(), apps.Select(a => a[0]).ToList())) return 0;
            using (var icon = new System.Windows.Forms.NotifyIcon())
            {
                icon.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Assembly.GetExecutingAssembly().Location); icon.Visible = true;
                Action open = delegate { Process.Start(Assembly.GetExecutingAssembly().Location, "home"); System.Windows.Forms.Application.Exit(); };
                icon.BalloonTipClicked += delegate { open(); }; icon.Click += delegate { open(); };
                var t = new System.Windows.Forms.Timer { Interval = 60000 }; t.Tick += delegate { System.Windows.Forms.Application.Exit(); }; t.Start();
                icon.ShowBalloonTip(20000, Lang.T("Windows Update changed something"), Lang.T("Some of your settings or apps are different now. Click to check them."), System.Windows.Forms.ToolTipIcon.None);
                System.Windows.Forms.Application.Run(); icon.Visible = false;
            }
            return 0;
        }

        // Switches every setting on and off inside the sandbox key and checks what is read back
        static int SelfTest(string log)
        {
            var store = new Store(null, true); var sb = new StringBuilder(); int bad = 0;
            foreach (var dup in Catalog.All.GroupBy(s => s.Id).Where(g => g.Count() > 1)) { bad++; sb.AppendLine("DUPLICATE " + dup.Key); }
            foreach (var s in Catalog.All)
            {
                bool ok = s.IsOn(store) == s.DefaultOn;
                foreach (var on in new[] { !s.DefaultOn, s.DefaultOn, true, false, s.DefaultOn }) { s.Set(store, on); ok &= s.IsOn(store) == on; }
                if (!ok) bad++;
                sb.AppendLine((ok ? "ok    " : "FAIL  ") + s.Id + (s.NeedsAdmin ? "  (admin)" : ""));
            }
            foreach (var t in Lang.Missing(Catalog.All.SelectMany(s => new[] { s.Title, s.Text, s.Caution }), "de")) { bad++; sb.AppendLine("NOT TRANSLATED " + t); }
            foreach (var t in UpdateCheck.Test(store)) { bad++; sb.AppendLine("UPDATE CHECK " + t); }
            foreach (var l in Ui.TestApps()) { if (l.StartsWith("FAIL")) bad++; sb.AppendLine(l); }
            Registry.CurrentUser.DeleteSubKeyTree(Store.SandboxKey, false);
            sb.AppendLine(Catalog.All.Count + " settings, " + bad + " failed");
            File.WriteAllText(log, sb.ToString());
            return bad;
        }
    }

    class Ui
    {
        static string T(string en) { return Lang.T(en); }
        static string T(string en, params object[] a) { return Lang.T(en, a); }
        static string Head(Setting s) { return T(s.Title, s.Arg); }
        public readonly Window Win;
        readonly bool sandbox; readonly Store store; readonly UpdateCheck check;
        readonly Dictionary<string, string[]> pages = new Dictionary<string, string[]> {
            {"home", new[]{"\uE80F","Home"}}, {"system", new[]{"\uE770","System"}}, {"personal", new[]{"\uE771","Personalization"}}, {"apps", new[]{"\uE71D","Built-in apps"}},
            {"gaming", new[]{"\uE7FC","Gaming"}}, {"privacy", new[]{"\uE72E","Privacy and suggestions"}}, {"update", new[]{"\uE895","Windows Update"}} };
        ListBox nav; TextBox search; StackPanel body; TextBlock title; string current;

        T Get<T>(string n) where T : class { return Win.FindName(n) as T; }
        static TextBlock Glyph(Window w, string g) { return new TextBlock { Text = g, Style = (Style)w.FindResource("Icon") }; }

        public Ui(bool useSandbox, string page)
        {
            sandbox = useSandbox; store = new Store(null, sandbox); check = new UpdateCheck(store, sandbox);
            using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("MainWindow.xaml")) Win = (Window)XamlReader.Load(s);
            nav = Get<ListBox>("Nav"); search = Get<TextBox>("Search"); body = Get<StackPanel>("Page"); title = Get<TextBlock>("PageTitle");
            Win.Title = T("JTC OS Settings"); Get<TextBlock>("Caption").Text = Win.Title; Get<TextBlock>("SearchHint").Text = T("Find a setting"); Get<Button>("InfoClose").Content = T("Dismiss");
            AutomationProperties.SetName(search, T("Find a setting")); Win.Resources["TextOn"] = T("On"); Win.Resources["TextOff"] = T("Off");
            Get<TextBlock>("UserName").Text = Environment.UserName; Get<TextBlock>("PcName").Text = Environment.MachineName;
            Get<TextBlock>("Initial").Text = Environment.UserName.Substring(0, 1).ToUpper();
            foreach (var p in pages)
            {
                var row = new StackPanel { Orientation = Orientation.Horizontal };
                var g = Glyph(Win, p.Value[0]); g.FontSize = 16; g.Margin = new Thickness(0, 0, 14, 0);
                row.Children.Add(g); row.Children.Add(new TextBlock { Text = T(p.Value[1]), VerticalAlignment = VerticalAlignment.Center });
                var item = new ListBoxItem { Content = row, Tag = p.Key }; AutomationProperties.SetName(item, T(p.Value[1]));
                nav.Items.Add(item);
            }
            nav.SelectionChanged += delegate { var i = nav.SelectedItem as ListBoxItem; if (i != null) { search.Text = ""; Show((string)i.Tag); } };
            search.TextChanged += delegate
            {
                Get<TextBlock>("SearchHint").Visibility = search.Text == "" ? Visibility.Visible : Visibility.Collapsed;
                if (search.Text.Trim() != "") Find(search.Text.Trim()); else if (current == null) Go("home");
            };
            Win.ManipulationBoundaryFeedback += delegate(object o, System.Windows.Input.ManipulationBoundaryFeedbackEventArgs e) { e.Handled = true; };   // touch: the window doesn't move along at the end of a page
            Get<Button>("InfoClose").Click += delegate { Get<Border>("Info").Visibility = Visibility.Collapsed; };
            WindowChrome.SetWindowChrome(Win, new WindowChrome { CaptionHeight = 40, GlassFrameThickness = new Thickness(-1), UseAeroCaptionButtons = true, ResizeBorderThickness = new Thickness(6) });
            // Small screens: never larger than the space above the taskbar
            var area = SystemParameters.WorkArea; Win.MinWidth = Math.Min(Win.MinWidth, area.Width); Win.MinHeight = Math.Min(Win.MinHeight, area.Height);
            Win.Width = Math.Min(Win.Width, area.Width - 24); Win.Height = Math.Min(Win.Height, area.Height - 24);
            Theme(); Win.SourceInitialized += delegate { Theme(); };
            SystemEvents.UserPreferenceChanged += delegate { Win.Dispatcher.BeginInvoke((Action)Theme); };
            Win.StateChanged += delegate { Get<Grid>("Root").Margin = new Thickness(Win.WindowState == WindowState.Maximized ? 8 : 0); };
            Go(pages.ContainsKey(page) ? page : "home");
        }

        void Go(string page) { nav.SelectedItem = null; nav.SelectedItem = nav.Items.Cast<ListBoxItem>().First(i => (string)i.Tag == page); }

        // ---- Look: follows the Windows theme, accent colour and Mica ----
        void Brush(string key, string dark, string light, bool isDark) { Win.Resources[key] = new SolidColorBrush((Color)ColorConverter.ConvertFromString(isDark ? dark : light)); }
        void Theme()
        {
            const string themes = @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize";
            bool d = Equals(Registry.GetValue(themes, "AppsUseLightTheme", 1), 0);
            Brush("Text", "#FFFFFF", "#E4000000", d); Brush("Text2", "#C5FFFFFF", "#9E000000", d);
            Brush("Card", "#0DFFFFFF", "#B3FFFFFF", d); Brush("CardHover", "#15FFFFFF", "#80F9F9F9", d); Brush("CardStroke", "#19000000", "#0F000000", d);
            Brush("Control", "#0FFFFFFF", "#B3FFFFFF", d); Brush("ControlHover", "#1AFFFFFF", "#80E9E9E9", d); Brush("ControlStroke", "#18FFFFFF", "#20000000", d);
            Brush("NavHover", "#0FFFFFFF", "#09000000", d); Brush("NavSelected", "#14FFFFFF", "#0D000000", d);
            Brush("ToggleOff", "#19000000", "#06000000", d); Brush("ToggleStroke", "#C5FFFFFF", "#9E000000", d); Brush("Scroll", "#8BFFFFFF", "#72000000", d);
            Brush("OnAccent", "#000000", "#FFFFFF", d); Brush("Caution", "#433519", "#FFF4CE", d); Brush("CautionIcon", "#FCE100", "#9D5D00", d);
            // Same shades Windows uses: a lighter accent on dark, a darker one on light
            var pal = Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Explorer\Accent", "AccentPalette", null) as byte[];
            int o = d ? 4 : 16;
            Win.Resources["Accent"] = new SolidColorBrush(pal != null && pal.Length >= 20 ? Color.FromRgb(pal[o], pal[o + 1], pal[o + 2]) : d ? Color.FromRgb(0x60, 0xCD, 0xFF) : Color.FromRgb(0, 0x5F, 0xB8));

            var h = new WindowInteropHelper(Win).Handle; bool mica = false;
            if (h != IntPtr.Zero)
            {
                int on = d ? 1 : 0, type = 2, none = -2;   // none: no accent colour on the title bar, like Windows Settings
                DwmSetWindowAttribute(h, 20, ref on, 4);
                mica = !SystemParameters.HighContrast && DwmSetWindowAttribute(h, 38, ref type, 4) == 0;
                if (mica) DwmSetWindowAttribute(h, 35, ref none, 4);
                HwndSource.FromHwnd(h).CompositionTarget.BackgroundColor = mica ? Colors.Transparent : d ? Color.FromRgb(32, 32, 32) : Color.FromRgb(243, 243, 243);
            }
            Win.Resources["WindowBg"] = mica ? Brushes.Transparent : new SolidColorBrush(d ? Color.FromRgb(32, 32, 32) : Color.FromRgb(243, 243, 243));
        }

        // ---- Pages ----
        void Show(string page)
        {
            current = page; body.Children.Clear(); Get<ScrollViewer>("Scroller").ScrollToTop(); title.Text = T(pages[page][1]);
            foreach (var s in Catalog.All.Where(x => x.Page == page)) body.Children.Add(Card(s));
            if (page == "home") Home();
            if (page == "apps") Apps();
            if (page == "system") Links("Power", "\uE7E8", "ms-settings:powersleep", "Startup apps", "\uE7B5", "ms-settings:startupapps", "Storage", "\uEDA2", "ms-settings:storagesense", "Default apps", "\uE71D", "ms-settings:defaultapps", "Language and region", "\uE774", "ms-settings:regionlanguage");
            if (page == "personal") Links("Colors and themes", "\uE790", "ms-settings:colors", "Taskbar", "\uE90E", "ms-settings:taskbar");
            if (page == "update") Links("Check for updates or pause them", "\uE895", "ms-settings:windowsupdate");
            if (page == "gaming") Links("Graphics settings", "\uE7F4", "ms-settings:display-advancedgraphics");
        }

        void Find(string q)
        {
            nav.SelectedItem = null; current = null; body.Children.Clear(); title.Text = T("Search results");
            var hits = Catalog.All.Where(s => (Head(s) + " " + T(s.Text)).IndexOf(q, StringComparison.CurrentCultureIgnoreCase) >= 0).ToList();
            foreach (var s in hits) body.Children.Add(Card(s));
            if (hits.Count == 0) Note(T("No settings match \u201C{0}\u201D", q));
        }

        void Heading(string t) { body.Children.Add(new TextBlock { Text = T(t), FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 22, 0, 8) }); }
        TextBlock Note(string t) { var n = new TextBlock { Text = T(t), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 4, 0, 12) }; n.SetResourceReference(TextBlock.ForegroundProperty, "Text2"); body.Children.Add(n); return n; }

        DockPanel Row(string icon, string head, string text, UIElement right)
        {
            var row = new DockPanel { MinHeight = 36 };
            if (right != null) { DockPanel.SetDock(right, Dock.Right); right.SetValue(FrameworkElement.VerticalAlignmentProperty, VerticalAlignment.Center); right.SetValue(FrameworkElement.MarginProperty, new Thickness(16, 0, 0, 0)); row.Children.Add(right); }
            var g = Glyph(Win, icon); g.Width = 20; g.Margin = new Thickness(0, 0, 18, 0); row.Children.Add(g);
            var t = new StackPanel { VerticalAlignment = VerticalAlignment.Center };
            t.Children.Add(new TextBlock { Text = T(head), TextWrapping = TextWrapping.Wrap });
            if (!string.IsNullOrEmpty(text)) { var s = new TextBlock { Text = T(text), FontSize = 12, TextWrapping = TextWrapping.Wrap }; s.SetResourceReference(TextBlock.ForegroundProperty, "Text2"); t.Children.Add(s); }
            row.Children.Add(t); return row;
        }
        Border Wrap(UIElement c)
        {
            var b = new Border { Child = c, CornerRadius = new CornerRadius(4), BorderThickness = new Thickness(1), Padding = new Thickness(16, 14, 16, 14), Margin = new Thickness(0, 0, 0, 4) };
            b.SetResourceReference(Border.BackgroundProperty, "Card"); b.SetResourceReference(Border.BorderBrushProperty, "CardStroke"); return b;
        }
        Button LinkCard(string icon, string head, string text, bool external, Action click)
        {
            var arrow = Glyph(Win, external ? "\uE8A7" : "\uE76C"); arrow.FontSize = 12;
            var b = new Button { Content = Row(icon, head, text, arrow), Style = (Style)Win.FindResource("CardButton"), Padding = new Thickness(16, 14, 16, 14), Margin = new Thickness(0, 0, 0, 4) };
            AutomationProperties.SetName(b, T(head)); b.Click += delegate { click(); }; return b;
        }
        void Links(params string[] l)
        {
            Heading("Related settings");
            for (int i = 0; i < l.Length; i += 3) { var uri = l[i + 2]; body.Children.Add(LinkCard(l[i + 1], l[i], null, true, delegate { Process.Start(uri); })); }
        }

        // Yellow warning under a switch that does not work at the moment
        Border Warning(string text, string url)
        {
            var row = new DockPanel(); var g = Glyph(Win, "\uE7BA"); g.FontSize = 16; g.Margin = new Thickness(0, 0, 12, 0); g.SetResourceReference(TextBlock.ForegroundProperty, "CautionIcon"); row.Children.Add(g);
            row.Children.Add(new TextBlock { Text = T(text), TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center });
            var stack = new StackPanel(); stack.Children.Add(row);
            if (url != null)
            {
                var link = new System.Windows.Documents.Hyperlink(new System.Windows.Documents.Run(url)) { NavigateUri = new Uri(url) };
                link.SetResourceReference(System.Windows.Documents.Hyperlink.ForegroundProperty, "Accent");
                link.RequestNavigate += delegate(object sender, System.Windows.Navigation.RequestNavigateEventArgs e) { try { Process.Start(e.Uri.ToString()); } catch (Exception) { } e.Handled = true; };
                var lt = new TextBlock { Margin = new Thickness(32, 8, 0, 0), TextWrapping = TextWrapping.Wrap }; lt.Inlines.Add(link);
                stack.Children.Add(lt);
            }
            var b = new Border { Child = stack, CornerRadius = new CornerRadius(4), Padding = new Thickness(12, 10, 12, 10), Margin = new Thickness(0, 12, 0, 0) };
            b.SetResourceReference(Border.BackgroundProperty, "Caution"); return b;
        }
        Border Card(Setting s)
        {
            var t = new CheckBox { Style = (Style)Win.FindResource("Toggle"), IsChecked = s.IsOn(store) };
            AutomationProperties.SetName(t, Head(s)); AutomationProperties.SetAutomationId(t, s.Id);
            Func<bool, Task> set = async want => { t.IsEnabled = false; await Change(new[] { s }, x => want); t.IsChecked = s.IsOn(store); t.IsEnabled = true; };
            t.Click += async delegate
            {
                bool want = t.IsChecked == true;
                if (want || s.Confirm == null || s.IsLocked(store)) { await set(want); return; }
                t.IsChecked = true; Info(s.Confirm, "Turn off", async delegate { await set(false); });
            };
            var row = Row(s.Icon, Head(s), s.Text, t); if (s.Caution == null) return Wrap(row);
            AutomationProperties.SetHelpText(t, T(s.Caution));
            var p = new StackPanel(); p.Children.Add(row); p.Children.Add(Warning(s.Caution, s.CautionUrl)); return Wrap(p);
        }

        // ---- Applying changes ----
        async Task<bool> Change(Setting[] list, Func<Setting, bool> on)
        {
            string error = null;
            if (list.Any(s => on(s) != s.DefaultOn && s.IsLocked(store)))
            {
                Info("Windows protects Defender from being turned off. Turn off Tamper Protection in Windows Security first, then try again here.", "Open Windows Security", delegate { Process.Start("windowsdefender://threatsettings"); });
                return false;
            }
            if (list.Any(s => s.NeedsAdmin) && !sandbox)
            {
                var sid = WindowsIdentity.GetCurrent().User.Value;
                var arg = "--apply " + sid + " " + string.Join(";", list.Select(s => s.Id + "=" + (on(s) ? 1 : 0)));
                error = await Task.Run(() =>
                {
                    try
                    {
                        using (var p = Process.Start(new ProcessStartInfo(Assembly.GetExecutingAssembly().Location, arg) { Verb = "runas", UseShellExecute = true }))
                        { p.WaitForExit(); return p.ExitCode == 0 ? null : "Windows didn\u2019t allow this change."; }
                    }
                    catch (Win32Exception e) { return e.NativeErrorCode == 1223 ? "" : e.Message; }   // 1223: prompt was cancelled
                });
            }
            else try { foreach (var s in list) s.Set(store, on(s)); } catch (Exception) { error = "Windows didn\u2019t allow this change."; }
            if (error == null && list.Any(s => s.IsOn(store) != on(s))) error = "Windows didn\u2019t keep this change.";
            if (error != null) { if (error != "") Info(error, null, null); return false; }
            check.RememberSettings();
            if (!sandbox) Refresh(list);
            After need = list.Max(s => s.After);
            if (need == After.Explorer) Info("Restart File Explorer to see this change. Open folders will close.", "Restart Explorer", RestartExplorer);
            else if (need == After.SignOut) Info("Sign out and back in to finish this change.", null, null);
            else if (list.Any(s => s.Locked != null && s.IsOn(store))) Info("Restart your PC to turn Defender on. Then turn Tamper Protection back on in Windows Security.", null, null);
            else if (need == After.Restart) Info("Restart your PC to finish this change.", null, null);
            else Get<Border>("Info").Visibility = Visibility.Collapsed;
            return true;
        }
        void Info(string text, string action, Action click)
        {
            var b = Get<Button>("InfoAction"); var fresh = new Button { Content = T(action), Margin = b.Margin, Visibility = action == null ? Visibility.Collapsed : Visibility.Visible };
            var panel = (DockPanel)b.Parent; int i = panel.Children.IndexOf(b); panel.Children.RemoveAt(i); DockPanel.SetDock(fresh, Dock.Right); panel.Children.Insert(i, fresh);
            Win.UnregisterName("InfoAction"); Win.RegisterName("InfoAction", fresh);
            fresh.Click += delegate { Get<Border>("Info").Visibility = Visibility.Collapsed; if (click != null) click(); };
            Get<TextBlock>("InfoText").Text = T(text); Get<Border>("Info").Visibility = Visibility.Visible;
        }
        void Refresh(Setting[] list)
        {
            var mouse = list.FirstOrDefault(s => s.Id == "mouse-accel");
            if (mouse != null) SystemParametersInfo(4, 0, mouse.IsOn(store) ? new[] { 6, 10, 1 } : new[] { 0, 0, 0 }, 2);
            IntPtr r; SendMessageTimeout((IntPtr)0xFFFF, 0x1A, IntPtr.Zero, "TraySettings", 2, 200, out r);
            SHChangeNotify(0x08000000, 0, IntPtr.Zero, IntPtr.Zero);
        }
        void RestartExplorer()
        {
            if (sandbox) return;
            int me = Process.GetCurrentProcess().SessionId;
            foreach (var p in Process.GetProcessesByName("explorer").Where(p => p.SessionId == me)) try { p.Kill(); p.WaitForExit(3000); } catch (Exception) { }
            // Windows normally starts it again by itself
            Task.Delay(2500).ContinueWith(t => { if (!Process.GetProcessesByName("explorer").Any(p => p.SessionId == me)) Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows), "explorer.exe")); });
        }

        // ---- Home ----
        void Home()
        {
            var cv = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows NT\CurrentVersion");
            var name = (string)cv.GetValue("ProductName"); if (Environment.OSVersion.Version.Build >= 22000) name = name.Replace("Windows 10", "Windows 11");
            var cpu = Registry.GetValue(@"HKEY_LOCAL_MACHINE\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString", "") as string;
            long kb; GetPhysicallyInstalledSystemMemory(out kb);
            var g = new StackPanel();
            g.Children.Add(new TextBlock { Text = "JTC OS " + cv.GetValue("DisplayVersion"), FontSize = 24, FontWeight = FontWeights.SemiBold, FontFamily = new FontFamily("Segoe UI Variable Display, Segoe UI") });
            var d = new TextBlock { TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 6, 0, 0), LineHeight = 21,
                Text = T("Based on {0}  \u00B7  Build {1}", name + " " + cv.GetValue("DisplayVersion"), cv.GetValue("CurrentBuild") + "." + cv.GetValue("UBR")) + "\n" + (cpu ?? "").Trim() + "\n" + (kb / 1048576) + " GB RAM" };
            d.SetResourceReference(TextBlock.ForegroundProperty, "Text2"); g.Children.Add(d);
            var w = Wrap(g); w.Padding = new Thickness(20, 18, 20, 20); w.Margin = new Thickness(0, 0, 0, 12); body.Children.Add(w);
            if (check.Pending) AfterUpdateCard();
            var text = new Dictionary<string, string> { {"system","Startup, sign-in and status messages"}, {"personal","Taskbar, clock and File Explorer"}, {"apps","Uninstall apps that came with Windows or your PC"},
                {"gaming","Game Mode, graphics and mouse"}, {"privacy","Ads, tips, web results and diagnostic data"}, {"update","When and how updates arrive"} };
            foreach (var p in pages.Where(x => x.Key != "home")) { var key = p.Key; body.Children.Add(LinkCard(p.Value[0], p.Value[1], text[key], false, delegate { Go(key); })); }
            Heading("Reset");
            var reset = new Button { Content = T("Reset") }; bool sure = false;
            reset.Click += async delegate
            {
                if (!sure) { sure = true; reset.Content = T("Yes, reset"); return; }
                reset.IsEnabled = false;
                await ResetAll(); reset.Content = T("Reset"); sure = false; reset.IsEnabled = true;
            };
            body.Children.Add(Wrap(Row("\uE777", "Go back to Windows defaults", "Resets every switch in JTC OS Settings. Uninstalled apps stay uninstalled.", reset)));
        }
        void AfterUpdateCard()
        {
            var undone = check.Undone; var back = check.Returned;
            var p = new StackPanel(); p.Children.Add(new TextBlock { Text = T("Windows Update changed something"), FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 6) });
            foreach (var l in undone.Select(s => T(s.DefaultOn ? "{0} is on again" : "{0} is off again", Head(s))).Concat(back.Select(a => T("{0} was installed again", Catalog.Apps[a]))))
            { var t = new TextBlock { Text = "\u2022  " + l, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 2) }; t.SetResourceReference(TextBlock.ForegroundProperty, "Text2"); p.Children.Add(t); }
            var restore = new Button { Content = T("Restore") }; var keep = new Button { Content = T("Keep"), Margin = new Thickness(8, 0, 0, 0) };
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 12, 0, 0) }; row.Children.Add(restore); row.Children.Add(keep); p.Children.Add(row);
            var card = Wrap(p); card.Margin = new Thickness(0, 0, 0, 12); body.Children.Add(card);
            keep.Click += delegate { check.Done(); body.Children.Remove(card); };
            restore.Click += async delegate
            {
                restore.IsEnabled = keep.IsEnabled = false;
                bool ok = undone.Length == 0 || await Change(undone, s => !s.DefaultOn);
                if (ok && back.Length > 0) ok = await Task.Run(() => { int c; return InstalledApps(out c).Where(a => back.Contains(a[0])).ToList().All(a => Uninstall(a[1])) && c == 0; });
                if (ok) { check.Done(); check.RememberSettings(); body.Children.Remove(card); }
                else { restore.IsEnabled = keep.IsEnabled = true; if (undone.All(s => s.IsOn(store) != s.DefaultOn)) Info("Some apps could not be uninstalled.", null, null); }
            };
        }
        async Task ResetAll()
        {
            // IsStored: also clears a value that has no effect at the moment
            var list = Catalog.All.Where(s => s.IsOn(store) != s.DefaultOn || s.Locked != null && s.IsStored(store) || s.IsPartly(store)).ToArray();
            if (list.Length > 0) await Change(list, s => s.DefaultOn);
            int left = Catalog.All.Count(s => s.IsOn(store) != s.DefaultOn || s.IsPartly(store));
            if (left == 0) Info("Everything is back to Windows defaults. Restart your PC to finish.", null, null);
            else Info(T("{0} settings could not be reset.", left), null, null);
        }

        // ---- Built-in apps ----
        static string PowerShell(string cmd, out int code)
        {
            var enc = Convert.ToBase64String(Encoding.Unicode.GetBytes("[Console]::OutputEncoding=New-Object Text.UTF8Encoding $false;$ProgressPreference='SilentlyContinue';$ErrorActionPreference='Stop';" + cmd));
            var i = new ProcessStartInfo(Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe"), "-NoProfile -NonInteractive -EncodedCommand " + enc) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8 };
            using (var p = Process.Start(i)) { var o = p.StandardOutput.ReadToEnd(); p.WaitForExit(); code = p.ExitCode; return o; }
        }
        // Installed built-in apps from the catalog: package name, full package name
        public static List<string[]> InstalledApps(out int code)
        {
            return PowerShell("Get-AppxPackage | Where-Object { -not $_.NonRemovable } | ForEach-Object { $_.Name + '|' + $_.PackageFullName }", out code)
                .Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).Select(l => l.Split('|')).Where(a => a.Length == 2 && Catalog.Apps.ContainsKey(a[0])).OrderBy(a => Catalog.Apps[a[0]]).ToList();
        }
        // Everything on the Apps page: all apps that are set up for all accounts ("provisioned"), also those this account does not have,
        // plus what this account has of the catalog and of known hardware makers.
        class App
        {
            public string Name, Family, Full, Title; public bool Registered, Provisioned, Protected;
            public int Group;   // 0 apps, 1 PC maker and drivers, 2 components without an icon or that other apps need
        }
        const string Provisioned = @"SOFTWARE\Microsoft\Windows\CurrentVersion\Appx\AppxAllUserStore\Applications";
        // Administrator, also while the program itself runs without those rights (the group is in the token as "deny only" then)
        public static bool IsAdmin = WindowsIdentity.GetCurrent().Claims.Any(c => c.Value == "S-1-5-32-544");
        static Dictionary<string, string[]> ProvisionedApps()   // family -> full name, path of its manifest. Asking Windows itself needs an administrator
        {
            var all = new Dictionary<string, string[]>(StringComparer.OrdinalIgnoreCase);
            using (var k = Registry.LocalMachine.OpenSubKey(Provisioned))
                if (k != null) foreach (var full in k.GetSubKeyNames())
                {
                    var p = full.Split('_'); if (p.Length < 5 || p[0] == "JTCOS.Menu") continue;   // our own entry in the right-click menu (menu\Menu.ps1) is no app
                    using (var a = k.OpenSubKey(full)) all[p[0] + "_" + p[p.Length - 1]] = new[] { full, a.GetValue("Path") as string };
                }
            return all;
        }
        static List<App> AllApps(out int code)
        {
            var prov = ProvisionedApps(); var list = new List<App>();
            var lines = PowerShell(@"$start=@{}; Get-StartApps | ForEach-Object { $f,$rest=$_.AppID -split '!'; if ($rest -and -not $start[$f]) { $start[$f]=$_.Name } }
Get-AppxPackage | Where-Object { -not $_.IsFramework -and -not $_.IsResourcePackage } | ForEach-Object { $_.Name + '|' + $_.PackageFamilyName + '|' + $_.PackageFullName + '|' + [int]$_.NonRemovable + '|' + $start[$_.PackageFamilyName] }", out code);
            foreach (var l in lines.Split(new[] { '\r', '\n' }, StringSplitOptions.RemoveEmptyEntries).Select(l => l.Split(new[] { '|' }, 5)).Where(l => l.Length == 5))
            {
                var a = new App { Name = l[0], Family = l[1], Full = l[2], Protected = l[3] == "1", Title = l[4], Registered = true, Provisioned = prov.ContainsKey(l[1]) };
                bool maker = a.Title != "" && !FromMicrosoft(a) && (a.Provisioned || Regex.IsMatch(a.Name, Catalog.HardwareMakers));
                if (!a.Provisioned && !maker && (a.Protected || !Catalog.Apps.ContainsKey(a.Name))) continue;
                a.Group = maker ? 1 : Regex.IsMatch(a.Name, Catalog.Components) || a.Title == "" && !Catalog.Apps.ContainsKey(a.Name) ? 2 : 0;
                list.Add(a);
            }
            if (code != 0) return list;
            foreach (var p in prov.Where(p => !list.Any(a => a.Family.Equals(p.Key, StringComparison.OrdinalIgnoreCase))))
            {
                var a = new App { Name = p.Key.Split('_')[0], Family = p.Key, Full = p.Value[0], Title = "", Provisioned = true };
                a.Group = Regex.IsMatch(a.Name, Catalog.Components) ? 2 : FromMicrosoft(a) ? 0 : 1;
                list.Add(a);
            }
            foreach (var a in list.Where(a => a.Title == "")) a.Title = NameOf(a, prov);
            return list.OrderBy(a => a.Title, StringComparer.CurrentCultureIgnoreCase).ToList();
        }
        // Lists what the Apps page shows and checks that no app set up for all accounts is missing. Changes nothing
        public static List<string> TestApps()
        {
            int code; var list = AllApps(out code); var log = new List<string> { "administrator: " + IsAdmin }; if (code != 0) log.Add("FAIL  app list, code " + code);
            foreach (var p in ProvisionedApps().Keys.Where(p => list.Count(a => a.Family.Equals(p, StringComparison.OrdinalIgnoreCase)) != 1)) log.Add("FAIL  not listed once: " + p);
            foreach (var f in new[] { "x", "Microsoft.Paint", "Microsoft.Paint_8wekyb3d8bbwe'; exit 0 #", "Not.There_8wekyb3d8bbwe" }) if (RemoveForEveryone(f) != 2) log.Add("FAIL  accepted: " + f);
            foreach (var a in list.OrderBy(a => a.Group)) log.Add("app " + a.Group + " " + (a.Registered ? "you " : "    ") + (a.Provisioned ? "all " : "    ") + (a.Protected ? "fixed " : "      ") + a.Title + "  (" + a.Name + ")");
            return log;
        }
        static bool FromMicrosoft(App a) { return a.Family.EndsWith("_8wekyb3d8bbwe") || a.Family.EndsWith("_cw5n1h2txyewy"); }
        static string NameOf(App a, Dictionary<string, string[]> prov)   // for apps without a Start entry
        {
            string name; if (Catalog.Apps.TryGetValue(a.Name, out name) || Catalog.OtherApps.TryGetValue(a.Name, out name)) return T(name);
            try
            {
                var x = new XmlDocument { XmlResolver = null }; x.Load(prov[a.Family][1]);
                var n = x.SelectSingleNode("/*[local-name()='Package']/*[local-name()='Properties']/*[local-name()='DisplayName']");
                if (n != null && n.InnerText.Trim() != "" && !n.InnerText.StartsWith("ms-resource:")) return n.InnerText.Trim();
            }
            catch (Exception) { }
            return Regex.Replace(Regex.Replace(a.Name, @"^(Microsoft|MicrosoftWindows|MicrosoftCorporationII)\.(Windows\.)?", ""), "(?<=[a-z])(?=[A-Z])", " ");
        }
        // Runs elevated: new accounts don't get the app any more, and it is uninstalled for all accounts
        public static int RemoveForEveryone(string family)
        {
            if (!Regex.IsMatch(family, @"^[A-Za-z0-9.\-]+_[a-z0-9]{13}$") || !ProvisionedApps().ContainsKey(family)) return 2;
            try
            {
                int code; PowerShell("$n,$id='" + family + @"' -split '_'
function Left { Get-AppxProvisionedPackage -Online | Where-Object { $_.DisplayName -eq $n -and $_.PackageName -like ""*_$id"" } }
foreach ($p in @(Left)) { try { $null=Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName -AllUsers } catch { $null=Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName } }
foreach ($p in @(Get-AppxPackage -AllUsers -Name $n | Where-Object PublisherId -eq $id)) { try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers } catch { } }
if (@(Left)) { exit 1 }
if (Get-AppxPackage -AllUsers -Name $n | Where-Object PublisherId -eq $id | ForEach-Object PackageUserInformation | Where-Object { ""$($_.InstallState)"" -eq 'Installed' }) { exit 1 }", out code);
                return code;
            }
            catch (Exception) { return 1; }
        }
        // 0 done, 1 failed, 2 the question for administrator rights was answered with No
        int Uninstall(App a)
        {
            if (sandbox) return 1;
            if (!a.Provisioned || !IsAdmin) return Uninstall(a.Full) ? 0 : 1;
            try
            {
                using (var p = Process.Start(new ProcessStartInfo(Assembly.GetExecutingAssembly().Location, "--remove-app " + a.Family) { Verb = "runas", UseShellExecute = true }))
                { p.WaitForExit(); return p.ExitCode == 0 ? 0 : 1; }
            }
            catch (Win32Exception e) { return e.NativeErrorCode == 1223 ? 2 : 1; }
        }
        bool Uninstall(string full)
        {
            if (sandbox || !Regex.IsMatch(full, @"^[\w.\-~]+$")) return false;
            int c; PowerShell("Remove-AppxPackage -Package '" + full + "'", out c); return c == 0;
        }
        async void Apps()
        {
            Note(IsAdmin ? "These are all the apps Windows sets up for every account. Uninstalling removes an app for everyone on this PC, and new accounts won\u2019t get it either. You can get most apps back from Microsoft Store."
                         : "These are all the apps Windows sets up for every account. Uninstalling removes an app for your account only. To remove it for everyone, sign in as an administrator. You can get most apps back from Microsoft Store.");
            var wait = Note("Looking for apps\u2026"); int code = 0;
            var list = await Task.Run(() => AllApps(out code));
            if (current != "apps" || !body.Children.Contains(wait)) return;
            body.Children.Remove(wait);
            if (code != 0) Note("Windows didn\u2019t return the list of apps. Open this page again to retry.");
            else if (!list.Any(a => a.Group == 0)) Note("None of the usual built-in apps are installed.");
            foreach (var a in list.Where(a => a.Group == 0)) body.Children.Add(AppCard(a));
            if (list.Any(a => a.Group == 1))
            {
                Heading("From your PC maker and drivers");
                Note("The drivers themselves stay. Without its app you may not be able to change some settings, for example for sound, graphics or the touchpad.");
                foreach (var a in list.Where(a => a.Group == 1)) body.Children.Add(AppCard(a));
            }
            if (list.Any(a => a.Group == 2))
            {
                Heading("Components");
                Note("Windows and other apps may need these, for example to open photos and videos, to install apps or to sign in to games. Only uninstall them if you know what they do.");
                foreach (var a in list.Where(a => a.Group == 2)) body.Children.Add(AppCard(a));
            }
            Heading("Related settings");
            body.Children.Add(LinkCard("\uE719", "Get apps from Microsoft Store", null, true, delegate { Process.Start("ms-windows-store://home"); }));
            body.Children.Add(LinkCard("\uE71D", "All installed apps", null, true, delegate { Process.Start("ms-settings:appsfeatures"); }));
        }
        Border AppCard(App a)
        {
            string text = a.Protected ? "Windows doesn\u2019t allow uninstalling this" : a.Name == "Microsoft.WindowsStore" ? "Without it you can\u2019t get apps back"
                : !a.Registered ? (IsAdmin ? "Not installed for you, but new accounts get it" : "Not installed for you. Only an administrator can remove it for new accounts.")
                : !a.Provisioned && IsAdmin ? "Is only uninstalled for your account" : null;
            var b = new Button { Content = T("Uninstall"), IsEnabled = !a.Protected && (a.Registered || IsAdmin) }; AutomationProperties.SetName(b, T("Uninstall {0}", a.Title)); bool sure = false; Border card = null;
            b.Click += async delegate
            {
                if (!sure) { sure = true; b.Content = T("Confirm uninstall"); return; }
                b.IsEnabled = false; b.Content = T("Uninstalling\u2026");
                int r = await Task.Run(() => Uninstall(a)); int i = body.Children.IndexOf(card);
                if (r != 0) { b.IsEnabled = true; sure = false; b.Content = T("Uninstall"); if (r == 1) Info(T("{0} could not be uninstalled.", a.Title), null, null); }
                else if (i >= 0)
                {
                    body.Children.RemoveAt(i);
                    if (a.Provisioned && !IsAdmin) { a.Registered = false; body.Children.Insert(i, AppCard(a)); }   // still there for new accounts
                }
            };
            card = Wrap(Row("\uECAA", a.Title, text, b)); return card;
        }

        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int size);
        [DllImport("kernel32.dll")] static extern bool GetPhysicallyInstalledSystemMemory(out long kb);
        [DllImport("user32.dll")] static extern bool SystemParametersInfo(int a, int p, int[] v, int f);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessageTimeout(IntPtr h, int m, IntPtr w, string l, int f, int t, out IntPtr r);
        [DllImport("shell32.dll")] static extern void SHChangeNotify(int e, int f, IntPtr a, IntPtr b);
    }
}
