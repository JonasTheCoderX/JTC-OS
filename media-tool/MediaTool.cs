// JTC OS Media Creation Tool: the window. The work is done by Engine.ps1, which is packed into this program together with everything else (Build.ps1).
using System; using System.Collections.Generic; using System.ComponentModel; using System.Diagnostics; using System.Globalization; using System.IO; using System.IO.Compression; using System.Linq; using System.Management;
using System.Runtime.InteropServices; using System.Security.AccessControl; using System.Security.Principal; using System.Text; using System.Threading; using System.Windows; using System.Windows.Controls; using System.Windows.Interop; using System.Windows.Markup; using System.Windows.Media; using System.Windows.Media.Imaging; using System.Windows.Threading;

[assembly: System.Reflection.AssemblyTitle("JTC OS Media Creation Tool")]
[assembly: System.Reflection.AssemblyProduct("JTC OS")]
[assembly: System.Reflection.AssemblyVersion("1.0.0.0")]

class Stick { public int Number; public long Size; public string Name, Parts; public override string ToString() { return Name + "  -  " + App.Gb(Size) + (Parts == "" ? "" : "  (" + Parts + ")"); } }
class LangItem { public string Tag, Name; public long Size; public override string ToString() { return Name; } }

static class App {
  static bool de = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
  static string L(string en, string ge) { return de ? ge : en; }
  public static string Gb(long b) { return (b / 1e9).ToString(b < 10e9 ? "0.0" : "0") + " GB"; }
  static Window win; static Process engine; static bool running, cancelled; static int step; static string fail, work, isoFile; static List<string> warns = new List<string>(); static DateTime began; static DispatcherTimer clock, scan; static bool scanning;
  static int mode;   // 0 USB stick, 1 this PC, 2 ISO file
  static bool ready; static Dictionary<string, string> picked = new Dictionary<string, string>();
  static readonly int[] Weight = { 1, 40, 8, 10, 14, 6, 9, 12 };   // rough share of the time, for the bar
  static T F<T>(string n) where T : class { return win.FindName(n) as T; }
  static Stream Res(string n) { return typeof(App).Assembly.GetManifestResourceStream(n); }

  [STAThread] static int Main(string[] a) {
    if (a.Length == 4 && a[3] == "en") { de = false; Thread.CurrentThread.CurrentUICulture = Thread.CurrentThread.CurrentCulture = new CultureInfo("en-US"); a = a.Take(3).ToArray(); }   // for the pictures in the README
    using (var m = new Mutex(false, @"Global\JTCOSMedia")) {
      bool mine; try { mine = m.WaitOne(0); } catch (AbandonedMutexException) { mine = true; } if (!mine) return 0;
      win = (Window)XamlReader.Load(Res("Window.xaml")); win.Height = Math.Min(win.Height, SystemParameters.WorkArea.Height - 20);
      var bg = new BitmapImage(); bg.BeginInit(); bg.StreamSource = Res("setup.jpg"); bg.CacheOption = BitmapCacheOption.OnLoad; bg.DecodePixelWidth = 1920; bg.EndInit(); F<Grid>("Root").Background = new ImageBrush(bg) { Stretch = Stretch.UniformToFill };
      win.SourceInitialized += delegate { int on = 1; DwmSetWindowAttribute(new WindowInteropHelper(win).Handle, 20, ref on, 4); };
      win.ManipulationBoundaryFeedback += delegate(object o, System.Windows.Input.ManipulationBoundaryFeedbackEventArgs e) { e.Handled = true; };   // touch: the window doesn't move along at the end of a list
      Texts(); Languages(); Wire();
      if (a.Length == 3 && a[0] == "--preview") return Preview(a[1], a[2]);
      Scan(); scan = new DispatcherTimer { Interval = TimeSpan.FromSeconds(2) }; scan.Tick += delegate { if (F<DockPanel>("PageStart").IsVisible) Scan(); }; scan.Start();
      new Application().Run(win); return 0;
    }
  }
  static void Texts() {
    F<TextBlock>("Title1").Text = L("Get JTC OS", "JTC OS holen");
    F<TextBlock>("Sub1").Text = L("JTC OS 25H2. Windows is downloaded from Microsoft and turned into JTC OS on this PC.", "JTC OS 25H2. Windows wird von Microsoft heruntergeladen und auf diesem PC zu JTC OS gemacht.");
    F<TextBlock>("LangLabel").Text = L("Language", "Sprache"); F<TextBlock>("StickLabel").Text = L("USB stick", "USB-Stick"); F<TextBlock>("BootLabel").Text = L("The PC you install it on", "PC, auf dem du es installierst");
    foreach (var t in new[] { L("PC with UEFI (GPT, recommended)", "PC mit UEFI (GPT, empfohlen)"), L("Old PC with legacy BIOS (MBR, also starts on UEFI)", "Alter PC mit Legacy-BIOS (MBR, startet auch mit UEFI)") }) F<ComboBox>("Boot").Items.Add(t); F<ComboBox>("Boot").SelectedIndex = 0;
    F<RadioButton>("ModeStick").Content = L("Create a USB stick", "USB-Stick erstellen"); F<RadioButton>("ModePc").Content = L("Install on this PC", "Auf diesem PC installieren"); F<RadioButton>("ModeIso").Content = L("Create an ISO file", "ISO-Datei erstellen");
    F<Button>("OptBack").Content = L("Back", "Zurück"); F<Button>("OptNext").Content = L("Continue", "Weiter"); F<Button>("NotNow").Content = L("Don't install", "Nicht installieren"); F<Button>("Restart").Content = L("Restart and install", "Neu starten und installieren");
    F<TextBlock>("FullTitle").Text = L("Installing JTC OS", "JTC OS wird installiert"); F<TextBlock>("FullText").Text = L("Your PC restarts now and continues by itself. Keep it turned on.", "Dein PC startet jetzt neu und macht von selbst weiter. Lass ihn eingeschaltet."); OptionsPage();
    F<Button>("Start").Content = L("Continue", "Weiter"); F<Button>("AskNo").Content = L("Back", "Zurück"); F<Button>("AskYes").Content = L("Erase and create", "Löschen und erstellen");
    F<TextBlock>("AskTitle").Text = L("Erase this USB stick?", "Diesen USB-Stick löschen?");
    F<TextBlock>("AskText").Text = L("Everything on it will be deleted and can't be restored. The stick is erased at the very end, once JTC OS is ready. Leave it plugged in until then.", "Alles darauf wird gelöscht und lässt sich nicht wiederherstellen. Gelöscht wird erst ganz am Ende, wenn JTC OS fertig ist. Lass den Stick bis dahin eingesteckt.");
    F<TextBlock>("WorkTitle").Text = L("Creating JTC OS", "JTC OS wird erstellt"); F<TextBlock>("WorkSub").Text = L("You can keep using your PC. It won't go to sleep until this is done.", "Du kannst den PC weiter benutzen. Er geht nicht in den Ruhezustand, bis alles fertig ist.");
    F<Button>("Cancel").Content = L("Cancel", "Abbrechen"); F<Button>("ShowLog").Content = L("Show log", "Protokoll anzeigen"); F<Button>("Again").Content = L("Start again", "Neu starten"); F<Button>("Close").Content = L("Close", "Schließen");
    foreach (var s in new[] { L("Check this PC", "PC prüfen"), L("Download Windows from Microsoft", "Windows von Microsoft herunterladen"), L("Download the browsers", "Browser herunterladen"), L("Unpack Windows", "Windows entpacken"),
      L("Remove unwanted apps, add JTC OS", "Unerwünschte Apps entfernen, JTC OS einbauen"), L("Set up the installer", "Installation einrichten"), L("Pack JTC OS", "JTC OS packen"), "" }) {
      var g = new DockPanel { Margin = new Thickness(0, 0, 0, 11), Opacity = 0.45 };
      var i = new TextBlock { FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"), FontSize = 15, Width = 30, VerticalAlignment = VerticalAlignment.Center, Text = "\uEA3A" }; var p = new TextBlock { Foreground = (Brush)win.Resources["Sub"] }; DockPanel.SetDock(p, Dock.Right);
      g.Children.Add(i); g.Children.Add(p); g.Children.Add(new TextBlock { Text = s }); F<StackPanel>("Steps").Children.Add(g);
    }
  }
  // The same options and texts as on the setup page of the stick (setup\\texts.txt)
  static readonly string[][] Groups = {
    new[] { "browser", "Browser", "Included, no download needed", "chrome|Chrome", "firefox|Firefox", "brave|Brave", "vivaldi|Vivaldi", "opera|Opera", "edge|Edge" },
    new[] { "pc", "This PC", "What it's used for", "everyday|Everyday|Windows' normal power and mouse settings", "*gaming|Gaming|Game Mode, full power, no mouse acceleration", "lowend|Low-end gaming|Also saves memory and disk space" },
    new[] { "debloat", "Debloat", "What gets removed", "light|Light|+Copilot, Recall, Teams", "*recommended|Recommended|+Everything in Light, plus:", "maximum|Maximum|+Everything in Recommended, plus:" },
    new[] { "account", "Account", "How you sign in", "local|Local account|Stays on this PC, no internet needed", "microsoft|Microsoft account|For Store and OneDrive sync, needs internet" },
    new[] { "updates", "Windows updates", "Security updates", "auto|Automatic|Windows installs them by itself", "ask|Ask first|Windows tells you and waits for you" } };
  static void OptionsPage() {
    var t = new Dictionary<string, List<string>>(); List<string> now = null; using (var r = new StreamReader(Res("texts.txt"), Encoding.UTF8)) for (string l; (l = r.ReadLine()) != null;) { if (l == "" || l[0] == '#') continue; if (l[0] == '[') t[l.Trim('[', ']')] = now = new List<string>(); else now.Add(l); }
    Func<string, string> tr = x => { int i = x[0] == '+' ? t["en"].FindIndex(y => y.StartsWith(x.Substring(1))) : t["en"].IndexOf(x); if (i < 0) { if (x.Length < 10) return x; throw new InvalidDataException(x); } return t[de ? "de-DE" : "en"][i].Replace("\\n", "\n"); };
    F<TextBlock>("OptTitle").Text = tr("Set up JTC OS"); F<TextBlock>("OptSub").Text = tr("Pick what you like. Most of it can be changed later in JTC OS Settings."); var sub = (Brush)win.Resources["Sub"];
    foreach (var g in Groups) {
      string id = g[0]; var d = new DockPanel { Margin = new Thickness(0, 0, 0, 5) }; var h = new StackPanel { Width = 122, Margin = new Thickness(0, 5, 10, 0) }; h.Children.Add(new TextBlock { Text = tr(g[1]), FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap }); h.Children.Add(new TextBlock { Text = id == "browser" ? L("Replaces Edge", "Ersetzt Edge") : tr(g[2]), Foreground = sub, FontSize = 12, TextWrapping = TextWrapping.Wrap }); d.Children.Add(h);
      var u = new Grid(); int k = 0;
      foreach (var o in g.Skip(3)) { var x = o.TrimStart('*').Split('|'); var c = new StackPanel(); c.Children.Add(new TextBlock { Text = x.Length > 2 ? tr(x[1]) : x[1], FontWeight = FontWeights.SemiBold, HorizontalAlignment = x.Length > 2 ? HorizontalAlignment.Left : HorizontalAlignment.Center }); if (x.Length > 2) c.Children.Add(new TextBlock { Text = tr(x[2]), Foreground = sub, FontSize = 12, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 2, 0, 0) });
        var b = new RadioButton { GroupName = "Opt" + id, Content = c, Margin = new Thickness(4), MinHeight = 40, FontSize = 13.5, HorizontalContentAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = x.Length > 2 ? VerticalAlignment.Top : VerticalAlignment.Center }; string v = x[0]; b.Checked += delegate { picked[id] = v; }; b.IsChecked = o[0] == '*' || (k == 0 && !g.Skip(3).Any(y => y[0] == '*')); u.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(id == "debloat" && k == 0 ? 1.7 : 1, GridUnitType.Star) }); Grid.SetColumn(b, k); u.Children.Add(b); k++; }
      d.Children.Add(u); F<StackPanel>("Options").Children.Add(d); }
  }
  static void Languages() {
    var c = F<ComboBox>("Lang"); string ui = CultureInfo.CurrentUICulture.Name; int same = -1, near = -1;
    using (var r = new StreamReader(Res("windows-25H2.txt"), Encoding.UTF8)) for (string l; (l = r.ReadLine()) != null;) { if (l.StartsWith("#") || l.Trim() == "") continue; var x = l.Split('|'); int n = c.Items.Add(new LangItem { Tag = x[0], Name = x[1], Size = long.Parse(x[2]) });
      if (x[0].Equals(ui, StringComparison.OrdinalIgnoreCase)) same = n; if (near < 0 && x[0].Split('-')[0] == ui.Split('-')[0]) near = n; }
    c.SelectedIndex = same >= 0 ? same : near >= 0 ? near : 0;
  }
  static void Show(string page) { foreach (var p in new[] { "PageStart", "PageOptions", "PageAsk", "PageWork", "PageEnd" }) F<DockPanel>(p).Visibility = p == page ? Visibility.Visible : Visibility.Collapsed; }

  // Only removable USB drives. Internal drives and external hard disks are never offered.
  static List<Stick> Find() {
    var o = new List<Stick>(); var removable = new Dictionary<int, string>();
    using (var q = new ManagementObjectSearcher("SELECT Index, MediaType, DeviceID FROM Win32_DiskDrive")) foreach (ManagementObject d in q.Get()) if (Convert.ToString(d["MediaType"]).StartsWith("Removable", StringComparison.OrdinalIgnoreCase)) {
      var v = new List<string>(); try { foreach (ManagementObject p in d.GetRelated("Win32_DiskPartition")) foreach (ManagementObject l in p.GetRelated("Win32_LogicalDisk")) v.Add((Convert.ToString(l["DeviceID"]) + " " + Convert.ToString(l["VolumeName"])).Trim()); } catch (ManagementException) { }
      removable[Convert.ToInt32(d["Index"])] = string.Join(", ", v); }
    using (var q = new ManagementObjectSearcher(@"root\Microsoft\Windows\Storage", "SELECT Number, Size, FriendlyName, IsBoot, IsSystem FROM MSFT_Disk WHERE BusType = 7")) foreach (ManagementObject d in q.Get()) {
      int n = Convert.ToInt32(d["Number"]); long s = Convert.ToInt64(d["Size"]); if (!removable.ContainsKey(n) || s <= 0 || Convert.ToBoolean(d["IsBoot"]) || Convert.ToBoolean(d["IsSystem"])) continue;
      o.Add(new Stick { Number = n, Size = s, Name = Convert.ToString(d["FriendlyName"]).Trim(), Parts = removable[n] }); }
    return o;
  }
  static void Scan() {
    if (scanning || F<ComboBox>("Stick").IsDropDownOpen) return; scanning = true;
    ThreadPool.QueueUserWorkItem(delegate { List<Stick> s; try { s = Find(); } catch (Exception) { s = new List<Stick>(); } win.Dispatcher.BeginInvoke((Action)delegate { scanning = false; Fill(s); }); });
  }
  static void Fill(List<Stick> s) {
    var c = F<ComboBox>("Stick"); var old = c.SelectedItem as Stick; if (!s.Select(x => x.Number + x.ToString()).SequenceEqual(c.Items.Cast<Stick>().Select(x => x.Number + x.ToString()))) {
      c.Items.Clear(); foreach (var x in s) c.Items.Add(x); for (int i = 0; i < s.Count; i++) if (old != null && s[i].Number == old.Number && s[i].Size == old.Size) c.SelectedIndex = i; if (c.SelectedIndex < 0 && s.Count == 1) c.SelectedIndex = 0; }
    Update();
  }
  static void Update() {
    mode = F<RadioButton>("ModePc").IsChecked == true ? 1 : F<RadioButton>("ModeIso").IsChecked == true ? 2 : 0; var c = F<ComboBox>("Stick"); var s = c.SelectedItem as Stick; c.IsEnabled = c.Items.Count > 0; bool small = s != null && s.Size < 14e9;
    F<StackPanel>("StickBox").Visibility = mode == 0 ? Visibility.Visible : Visibility.Collapsed; F<TextBlock>("ModeInfo").Visibility = mode == 0 ? Visibility.Collapsed : Visibility.Visible;
    F<TextBlock>("ModeInfo").Text = mode == 2 ? L("For virtual machines. For a real PC, a USB stick is the better choice.", "Für virtuelle Maschinen. Für einen echten PC ist ein USB-Stick die bessere Wahl.") : L("JTC OS replaces the Windows on this PC, without a USB stick. Your programs and settings will be gone. Your files on C: are moved to C:\\Windows.old, but back them up first.\n\nYou can keep using this PC while everything is prepared. Nothing is installed until you restart.", "JTC OS ersetzt das Windows auf diesem PC, ganz ohne USB-Stick. Deine Programme und Einstellungen sind danach weg. Deine Dateien auf C: werden nach C:\\Windows.old verschoben, sichere sie aber vorher.\n\nWährend alles vorbereitet wird, kannst du den PC weiter benutzen. Installiert wird erst, wenn du neu startest.");
    F<TextBlock>("StickInfo").Text = c.Items.Count == 0 ? L("Plug in a USB stick with 16 GB or more.", "Stecke einen USB-Stick mit mindestens 16 GB ein.") : small ? L("This stick is too small. It needs 16 GB.", "Dieser Stick ist zu klein. Er braucht 16 GB.") : L("Everything on the stick will be deleted.", "Alles auf dem Stick wird gelöscht.");
    var l = F<ComboBox>("Lang").SelectedItem as LangItem; var d = Drive(l.Size); long need = Needed(l.Size);
    F<TextBlock>("Need").Text = string.Format(L("Downloads about {0}. Needs {1} of free space while it works.", "Lädt etwa {0} herunter. Braucht {1} freien Speicher, solange es läuft."), Gb(l.Size + (mode == 1 ? 180000000L : 850000000L)), Gb(need));
    F<TextBlock>("Hint").Text = d == null ? L("There isn't enough free space on this PC.", "Auf diesem PC ist nicht genug Speicher frei.") : "";
    F<Button>("Start").IsEnabled = d != null && (mode != 0 || (s != null && !small));
  }
  static long Needed(long size) { return Math.Max(28000000000L + size, mode == 1 ? 37000000000L : 0); }
  static string Drive(long size) {   // the Windows drive if there is room, otherwise the internal drive with the most
    string sys = Path.GetPathRoot(Environment.SystemDirectory); var ok = DriveInfo.GetDrives().Where(d => { try { return d.DriveType == DriveType.Fixed && d.IsReady && d.DriveFormat == "NTFS" && d.AvailableFreeSpace > Needed(size); } catch (IOException) { return false; } }).ToList();
    var b = ok.FirstOrDefault(d => d.Name == sys) ?? ok.OrderByDescending(d => d.AvailableFreeSpace).FirstOrDefault(); return b == null ? null : b.Name;
  }
  static void Wire() {
    F<ComboBox>("Lang").SelectionChanged += delegate { Update(); }; F<ComboBox>("Stick").SelectionChanged += delegate { Update(); }; foreach (var m in new[] { "ModeStick", "ModePc", "ModeIso" }) F<RadioButton>(m).Click += delegate { Update(); };
    F<Button>("Start").Click += delegate {
      isoFile = null; if (mode == 1) { Show("PageOptions"); return; }
      if (mode == 2) { var d = new Microsoft.Win32.SaveFileDialog { FileName = "JTC OS 25H2.iso", Filter = "ISO|*.iso", DefaultExt = ".iso" }; if (d.ShowDialog(win) != true) return; isoFile = d.FileName; Begin(); return; }
      Ask(); };
    F<Button>("OptBack").Click += delegate { Show("PageStart"); }; F<Button>("OptNext").Click += delegate { Ask(); };
    F<Button>("NotNow").Click += delegate { Undo(); win.Close(); }; F<Button>("Restart").Click += delegate { Restart(); };
    F<Button>("AskNo").Click += delegate { Show(mode == 1 ? "PageOptions" : "PageStart"); }; F<Button>("AskYes").Click += delegate { Begin(); };
    F<Button>("Cancel").Click += delegate { if (Sure()) Stop(); }; F<Button>("Close").Click += delegate { win.Close(); }; F<Button>("Again").Click += delegate { Show("PageStart"); Scan(); };
    F<Button>("ShowLog").Click += delegate { try { string t = Path.Combine(Path.GetTempPath(), "JTC OS Media Creation Tool log.txt"); File.Copy(work + @"\log.txt", t, true); Process.Start("notepad.exe", "\"" + t + "\""); } catch (Exception) { } };
    win.Closing += delegate(object s, CancelEventArgs e) { if (ready) { Undo(); return; } if (!running) return; e.Cancel = true; if (Sure()) Stop(); };
    clock = new DispatcherTimer { Interval = TimeSpan.FromSeconds(1) }; clock.Tick += delegate { var t = DateTime.Now - began; F<TextBlock>("Time").Text = (int)t.TotalMinutes + ":" + t.Seconds.ToString("00"); };
  }
  static void Ask() {
    bool pc = mode == 1; var s = F<ComboBox>("Stick").SelectedItem as Stick; string c = Environment.GetEnvironmentVariable("SystemDrive"); var d = new DriveInfo(c);
    F<TextBlock>("AskTitle").Text = pc ? L("Replace Windows on this PC?", "Windows auf diesem PC ersetzen?") : L("Erase this USB stick?", "Diesen USB-Stick löschen?"); F<Button>("AskYes").Content = pc ? L("Prepare installation", "Installation vorbereiten") : L("Erase and create", "Löschen und erstellen");
    F<TextBlock>("AskText").Text = pc ? L("Programs and settings will be gone. Files on this drive are moved to C:\\Windows.old, but Windows deletes that folder after some days, and something can always go wrong. Back up everything important to another drive first.\n\nOther drives and partitions aren't touched. Everything is prepared first, then you're asked to restart.", "Programme und Einstellungen sind danach weg. Dateien auf diesem Laufwerk werden nach C:\\Windows.old verschoben, aber Windows löscht diesen Ordner nach einigen Tagen, und schiefgehen kann immer etwas. Sichere vorher alles Wichtige auf ein anderes Laufwerk.\n\nAndere Laufwerke und Partitionen bleiben unberührt. Zuerst wird alles vorbereitet, dann wirst du nach dem Neustart gefragt.")
      : L("Everything on it will be deleted and can't be restored. The stick is erased at the very end, once JTC OS is ready. Leave it plugged in until then.", "Alles darauf wird gelöscht und lässt sich nicht wiederherstellen. Gelöscht wird erst ganz am Ende, wenn JTC OS fertig ist. Lass den Stick bis dahin eingesteckt.");
    F<TextBlock>("AskStick").Text = pc ? Environment.MachineName + "  -  " + c + " " + Gb(d.TotalSize) : s.Name + "  -  " + Gb(s.Size); string parts = pc ? string.Format(L("{0} used", "{0} belegt"), Gb(d.TotalSize - d.TotalFreeSpace)) : s.Parts;
    F<TextBlock>("AskParts").Text = parts; F<TextBlock>("AskParts").Visibility = parts == "" ? Visibility.Collapsed : Visibility.Visible; Show("PageAsk"); F<Button>("AskNo").Focus();
  }
  static int Direct(string args) { var p = Ps(args); p.Arguments = p.Arguments.Replace(@"\app\Engine.ps1", @"\app\Direct.ps1"); using (var x = Process.Start(p)) { x.StandardOutput.ReadToEnd(); x.WaitForExit(); return x.ExitCode; } }
  static void Undo() { ready = false; win.Hide(); Direct("-Undo"); try { Directory.Delete(work, true); } catch (Exception) { } }
  static void Restart() {   // only now the next start becomes the installation
    F<Button>("Restart").IsEnabled = F<Button>("NotNow").IsEnabled = false;
    if (Direct("-Go") != 0) { Undo(); win.Show(); fail = L("The restart into the installation could not be prepared. Nothing was changed.", "Der Neustart in die Installation ließ sich nicht vorbereiten. Es wurde nichts verändert."); End(); return; }
    ready = false; F<Border>("Card").Visibility = Visibility.Collapsed; F<StackPanel>("Full").Visibility = Visibility.Visible; win.WindowState = WindowState.Normal; win.WindowStyle = WindowStyle.None; win.ResizeMode = ResizeMode.NoResize; win.WindowState = WindowState.Maximized; win.Topmost = true;
    var t = new DispatcherTimer { Interval = TimeSpan.FromSeconds(3) }; t.Tick += delegate { t.Stop(); win.Topmost = false; Process.Start(new ProcessStartInfo(Environment.SystemDirectory + @"\shutdown.exe", "/r /t 0") { UseShellExecute = false, CreateNoWindow = true }); }; t.Start();   // without force: programs with unsaved work can still ask
  }
  static bool Sure() { return !cancelled && MessageBox.Show(win, step == 8 && mode == 0 ? L("Stop now? The stick can't be used until you create it again.", "Jetzt abbrechen? Der Stick ist dann erst wieder brauchbar, wenn du ihn neu erstellst.") : L("Stop creating JTC OS? The Windows download is kept for next time.", "Erstellen von JTC OS abbrechen? Der Windows-Download bleibt fürs nächste Mal erhalten."), "JTC OS Media Creation Tool", MessageBoxButton.YesNo, MessageBoxImage.Question, MessageBoxResult.No) == MessageBoxResult.Yes; }

  // The folder runs with administrator rights, so other programs must not be able to change anything in it.
  static void Unpack() {
    var acl = new DirectorySecurity(); acl.SetAccessRuleProtection(true, false); acl.SetOwner(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null));
    foreach (var w in new[] { WellKnownSidType.BuiltinAdministratorsSid, WellKnownSidType.LocalSystemSid }) acl.AddAccessRule(new FileSystemAccessRule(new SecurityIdentifier(w, null), FileSystemRights.FullControl, InheritanceFlags.ContainerInherit | InheritanceFlags.ObjectInherit, PropagationFlags.None, AccessControlType.Allow));
    if (Directory.Exists(work)) { if ((File.GetAttributes(work) & FileAttributes.ReparsePoint) != 0) throw new IOException(work); Directory.SetAccessControl(work, acl); } else Directory.CreateDirectory(work, acl);
    string app = work + @"\app"; if (Directory.Exists(app)) Directory.Delete(app, true);
    using (var z = new ZipArchive(Res("payload.zip"))) z.ExtractToDirectory(app);
  }
  static void Begin() {
    var l = (LangItem)F<ComboBox>("Lang").SelectedItem; var s = F<ComboBox>("Stick").SelectedItem as Stick; string drive = Drive(l.Size); if (drive == null) { Show("PageStart"); Update(); return; }
    work = drive + "JTCOSMedia"; fail = null; cancelled = false; warns.Clear(); step = 0; Step(1);
    ((TextBlock)((DockPanel)F<StackPanel>("Steps").Children[7]).Children[2]).Text = mode == 1 ? L("Prepare the installation", "Installation vorbereiten") : isoFile != null ? L("Create the ISO file", "ISO-Datei erstellen") : L("Erase and write the USB stick", "USB-Stick löschen und beschreiben");
    ((TextBlock)((DockPanel)F<StackPanel>("Steps").Children[2]).Children[2]).Text = mode == 1 ? L("Download the browser", "Browser herunterladen") : L("Download the browsers", "Browser herunterladen");
    Show("PageWork"); F<Button>("Cancel").IsEnabled = true; began = DateTime.Now; F<TextBlock>("Time").Text = "0:00"; clock.Start(); running = true; SetThreadExecutionState(0x80000001);
    string args = "-Language " + l.Tag + (mode == 1 ? " -Direct -Choices \"" + string.Join(",", picked.Select(x => x.Key + "=" + x.Value)) + "\"" : isoFile != null ? " -Iso \"" + isoFile + "\"" : " -Disk " + s.Number + " -DiskSize " + s.Size + " -Style " + (F<ComboBox>("Boot").SelectedIndex == 1 ? "MBR" : "GPT"));
    ThreadPool.QueueUserWorkItem(delegate {
      try {
        Unpack(); Run(args); } catch (Exception e) { fail = e.Message; }
      win.Dispatcher.BeginInvoke((Action)End); });
  }
  static ProcessStartInfo Ps(string args) { return new ProcessStartInfo(Environment.SystemDirectory + @"\WindowsPowerShell\v1.0\powershell.exe", "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + work + @"\app\Engine.ps1"" -Work """ + work + "\" " + args) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8, WorkingDirectory = Environment.SystemDirectory }; }
  static void Run(string args) {
    bool done = false; using (engine = Process.Start(Ps(args))) { string l; while ((l = engine.StandardOutput.ReadLine()) != null) { if (l == "@done") done = true; else if (l.StartsWith("@")) { string x = l; win.Dispatcher.BeginInvoke((Action)delegate { Line(x); }); if (l.StartsWith("@fail ")) fail = l.Substring(6); } } engine.WaitForExit(); }
    engine = null; if (cancelled) { using (var p = Process.Start(Ps("-Cleanup"))) { p.StandardOutput.ReadToEnd(); p.WaitForExit(); } } else if (!done && fail == null) fail = L("The work stopped unexpectedly.", "Der Vorgang wurde unerwartet beendet.");
    if (done && mode == 1) ready = true; else if (done) { try { Directory.Delete(work, true); } catch (Exception) { } }
  }
  static void Stop() { cancelled = true; F<Button>("Cancel").IsEnabled = false; F<TextBlock>("WorkSub").Text = L("Stopping and cleaning up...", "Wird abgebrochen und aufgeräumt ..."); try { var p = engine; if (p != null) p.Kill(); } catch (Exception) { } }
  static void Line(string l) {
    int k = l.IndexOf(' '); if (k < 0) return; string c = l.Substring(0, k), v = l.Substring(k + 1); int n;
    if (c == "@step" && int.TryParse(v, out n)) Step(n); else if (c == "@pct" && int.TryParse(v, out n)) { Note(n + " %"); Bar(n); } else if (c == "@note") Note(v == "check" ? L("Checking...", "Wird geprüft ...") : v.Split('.', '-')[0]); else if (c == "@warn") warns.Add(char.ToUpper(v[0]) + v.Substring(1).Split('.', '-')[0]);
  }
  static void Note(string t) { ((TextBlock)((DockPanel)F<StackPanel>("Steps").Children[step - 1]).Children[1]).Text = t; }
  static void Step(int n) {
    step = n; var c = F<StackPanel>("Steps").Children; for (int i = 0; i < c.Count; i++) { var d = (DockPanel)c[i]; d.Opacity = i < n - 1 ? 0.8 : i == n - 1 ? 1 : 0.45; ((TextBlock)d.Children[0]).Text = i < n - 1 ? "\uE73E" : i == n - 1 ? "\uE76C" : "\uEA3A"; ((TextBlock)d.Children[2]).FontWeight = i == n - 1 ? FontWeights.SemiBold : FontWeights.Normal; if (i != n - 1) ((TextBlock)d.Children[1]).Text = ""; }
    Bar(0);
  }
  static void Bar(int pct) { double sum = Weight.Sum(), at = Weight.Take(step - 1).Sum() + Weight[step - 1] * pct / 100.0; F<Border>("Bar").Width = Math.Max(0, F<Grid>("BarBox").ActualWidth * at / sum); }
  static void End() {
    running = false; clock.Stop(); SetThreadExecutionState(0x80000000); F<TextBlock>("WorkSub").Text = L("You can keep using your PC. It won't go to sleep until this is done.", "Du kannst den PC weiter benutzen. Er geht nicht in den Ruhezustand, bis alles fertig ist.");
    if (cancelled) { Show("PageStart"); Scan(); return; }
    bool ok = fail == null; F<Button>("ShowLog").Visibility = F<Button>("Again").Visibility = ok ? Visibility.Collapsed : Visibility.Visible;
    F<TextBlock>("EndTitle").Text = ok ? L("JTC OS is ready", "JTC OS ist fertig") : L("That didn't work", "Das hat nicht geklappt");
    ready = ok && mode == 1; F<Button>("Close").Visibility = ready ? Visibility.Collapsed : Visibility.Visible; F<Button>("NotNow").Visibility = F<Button>("Restart").Visibility = ready ? Visibility.Visible : Visibility.Collapsed; if (ready) F<TextBlock>("EndTitle").Text = L("Ready to install", "Bereit zur Installation");
    string t = !ok ? fail : ready ? L("Save your work and close your programs. After the restart, JTC OS is installed by itself. It takes a while, and the PC restarts several times.\n\nYour files are moved to C:\\Windows.old. Did you back up everything important?", "Speichere deine Arbeit und schließe deine Programme. Nach dem Neustart wird JTC OS von selbst installiert. Das dauert eine Weile, und der PC startet mehrmals neu.\n\nDeine Dateien werden nach C:\\Windows.old verschoben. Hast du alles Wichtige gesichert?") : isoFile != null ? isoFile : L("1.  Back up your files from the PC you want to install JTC OS on.\n2.  Plug the stick into that PC and start it from the stick. On most PCs, F12, F11, F8 or Esc opens the boot menu right after turning it on.\n3.  Pick your options. You choose the disk yourself, and nothing is deleted before that.", "1.  Sichere deine Dateien von dem PC, auf dem du JTC OS installieren willst.\n2.  Stecke den Stick dort ein und starte den PC vom Stick. Bei den meisten PCs öffnet F12, F11, F8 oder Esc direkt nach dem Einschalten das Boot-Menü.\n3.  Wähle deine Optionen. Die Festplatte suchst du selbst aus, vorher wird nichts gelöscht.");
    if (ok && warns.Count > 0) t += "\n\n" + string.Format(L("These browsers couldn't be downloaded, so pick another one: {0}", "Diese Browser ließen sich nicht herunterladen, wähle einen anderen: {0}"), string.Join(", ", warns));
    F<TextBlock>("EndText").Text = t; Show("PageEnd"); if (win.WindowState == WindowState.Minimized) win.WindowState = WindowState.Normal; win.Activate();
  }
  static int Preview(string page, string png) {   // draws a page into a picture, for tests
    Fill(new List<Stick> { new Stick { Number = 9, Size = 31000000000L, Name = "SanDisk Ultra", Parts = "E: PHOTOS" } });
    if (page.StartsWith("pc")) { F<RadioButton>("ModePc").IsChecked = true; Update(); if (page == "pc-options") Show("PageOptions"); if (page == "pc-ask") Ask(); if (page == "pc-end") End(); }
    if (page == "ask") Ask(); if (page == "work") { ((TextBlock)((DockPanel)F<StackPanel>("Steps").Children[7]).Children[2]).Text = L("Erase and write the USB stick", "USB-Stick löschen und beschreiben"); Show("PageWork"); Step(2); Note("37 %"); F<TextBlock>("Time").Text = "4:12"; } if (page == "end") { isoFile = null; End(); }
    var r = (FrameworkElement)win.Content; win.Content = null; var h = new Border { Resources = win.Resources, Child = r, Width = 884, Height = 701 }; TextElement(h); h.Measure(new Size(884, 701)); h.Arrange(new Rect(0, 0, 884, 701)); h.UpdateLayout(); if (page == "work") { F<Border>("Bar").Width = F<Grid>("BarBox").ActualWidth * 0.16; h.UpdateLayout(); }
    var b = new RenderTargetBitmap(1768, 1402, 192, 192, PixelFormats.Pbgra32); b.Render(h); var e = new PngBitmapEncoder(); e.Frames.Add(BitmapFrame.Create(b)); using (var f = File.Create(png)) e.Save(f); return 0;
  }
  static void TextElement(DependencyObject o) { System.Windows.Documents.TextElement.SetForeground(o, Brushes.White); System.Windows.Documents.TextElement.SetFontFamily(o, win.FontFamily); System.Windows.Documents.TextElement.SetFontSize(o, 14); }
  [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
  [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint f);
}
