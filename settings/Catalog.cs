using System;
using System.Collections.Generic;
using System.Linq;
using Microsoft.Win32;

namespace JtcOs
{
    // One registry value. Tweaked/Default: the two states of a switch; null = value does not exist.
    class Reg
    {
        public string Hive, Path, Name; public object Tweaked, Default; public bool WholeKey;
        public Reg(string hive, string path, string name, object tweaked, object def) { Hive = hive; Path = path; Name = name; Tweaked = tweaked; Default = def; }
        // Windows only lets administrators write machine settings and policies
        public bool NeedsAdmin { get { return Hive == "HKLM" || Path.StartsWith(@"Software\Policies", StringComparison.OrdinalIgnoreCase); } }
    }

    enum After { Nothing, Explorer, SignOut, Restart }

    class Setting
    {
        public string Id, Page, Icon, Title, Text; public object Arg; public After After; public Reg[] Values;
        public bool Inverted;   // the switch names a Windows feature: On = Windows default, Off = tweaked
        public Func<bool> Locked;   // Windows protects this feature: while true it stays on, whatever the registry says
        public string Confirm;      // asked before the switch is turned off
        public string Caution, CautionUrl;   // yellow note under the switch (the toggle stays usable); CautionUrl adds a link line
        public bool NeedsAdmin { get { return Values.Any(v => v.NeedsAdmin); } }
        public bool IsStored(Store s) { return Values.All(v => s.Matches(v)); }
        // Windows removed only some of the values: the switch is back on, but what the other values block is still off
        public bool IsPartly(Store s) { return Locked != null && !IsLocked(s) && !IsStored(s) && Values.Any(v => s.Matches(v)); }
        public bool IsLocked(Store s) { return Locked != null && !s.Sandbox && Locked(); }
        public bool IsOn(Store s) { return (IsStored(s) && !IsLocked(s)) != Inverted; }
        public void Set(Store s, bool on) { foreach (var v in Values) s.Write(v, on != Inverted); }
        public bool DefaultOn { get { return Inverted; } }
    }

    // Registry access. In the sandbox everything goes to a test key, so nothing real changes.
    class Store
    {
        public const string SandboxKey = @"Software\JTCOS-SettingsTest";
        readonly string sid; readonly bool sandbox;
        public bool Sandbox { get { return sandbox; } }
        public Store(string userSid, bool useSandbox) { sid = userSid; sandbox = useSandbox; }

        RegistryKey Root(Reg v, out string path)
        {
            path = v.Path;
            if (sandbox) { path = SandboxKey + "\\" + v.Hive + "\\" + v.Path; return Registry.CurrentUser; }
            if (v.Hive == "HKLM") return Registry.LocalMachine;
            if (sid == null) return Registry.CurrentUser;
            path = sid + "\\" + v.Path;      // elevated helper: always the user who opened the window
            return Registry.Users;
        }
        public bool Matches(Reg v)
        {
            string path; var root = Root(v, out path);
            using (var k = root.OpenSubKey(path))
            {
                if (v.WholeKey) return k != null;
                var cur = k == null ? null : k.GetValue(v.Name);
                if (v.Tweaked is string[]) return cur is string[] && ((string[])cur).SequenceEqual((string[])v.Tweaked, StringComparer.OrdinalIgnoreCase);
                return cur != null && v.Tweaked != null && string.Equals(cur.ToString(), v.Tweaked.ToString(), StringComparison.OrdinalIgnoreCase);
            }
        }
        public void Write(Reg v, bool tweaked)
        {
            string path; var root = Root(v, out path);
            var value = tweaked ? v.Tweaked : v.Default;
            if (v.WholeKey && !tweaked) { root.DeleteSubKeyTree(path, false); return; }
            if (value == null) { using (var k = root.OpenSubKey(path, true)) if (k != null) k.DeleteValue(v.Name, false); return; }
            using (var k = root.CreateSubKey(path)) k.SetValue(v.Name, value, value is int ? RegistryValueKind.DWord : value is string[] ? RegistryValueKind.MultiString : RegistryValueKind.String);
        }
    }

    static class Catalog
    {
        const string Pol = @"SOFTWARE\Policies\Microsoft\";
        const string Cv = @"Software\Microsoft\Windows\CurrentVersion\";
        const string Adv = Cv + @"Explorer\Advanced";
        const string Cdm = Cv + "ContentDeliveryManager";
        const string Wu = Pol + @"Windows\WindowsUpdate";

        static Reg U(string p, string n, object t, object d) { return new Reg("HKCU", p, n, t, d); }
        static Reg M(string p, string n, object t, object d) { return new Reg("HKLM", p, n, t, d); }
        static Setting Tweak(string page, string id, string icon, string title, string text, After after, params Reg[] v)
        { return new Setting { Page = page, Id = id, Icon = icon, Title = title, Text = text, After = after, Values = v }; }
        static Setting Feature(string page, string id, string icon, string title, string text, After after, params Reg[] v)
        { var s = Tweak(page, id, icon, title, text, after, v); s.Inverted = true; return s; }

        // Tamper Protection only lets people themselves turn Defender off, in Windows Security. It is never worked around here.
        // Odd values mean on (1, 5), even ones off (0, 4). If it can't be read it counts as on.
        static bool TamperProtected()
        {
            try { using (var k = Registry.LocalMachine.OpenSubKey(@"SOFTWARE\Microsoft\Windows Defender\Features")) { var v = k == null ? null : k.GetValue("TamperProtection"); return !(v is int) || ((int)v & 1) == 1; } }
            catch (Exception) { return true; }
        }

        public static readonly List<Setting> All = Build();
        static List<Setting> Build()
        {
            var product = Environment.OSVersion.Version.Build >= 22000 ? "Windows 11" : "Windows 10";
            var classic = new Reg("HKCU", @"Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32", "", "", null) { WholeKey = true };
            var l = new List<Setting> {
                Tweak("personal", "taskbar-left", "\uE8E4", "Left-aligned taskbar", "Move Start and the app icons to the left corner", After.Nothing, U(Adv, "TaskbarAl", 0, 1)),
                Tweak("personal", "clock-seconds", "\uE823", "Seconds in the clock", "Show seconds in the taskbar clock", After.Nothing, U(Adv, "ShowSecondsInSystemClock", 1, 0)),
                Tweak("personal", "end-task", "\uE711", "End task from the taskbar", "Right-click a frozen app in the taskbar to close it", After.Nothing, U(Adv + @"\TaskbarDeveloperSettings", "TaskbarEndTask", 1, 0)),
                Tweak("personal", "file-ext", "\uE8A5", "File name extensions", "Show endings such as .exe and .txt in File Explorer", After.Explorer, U(Adv, "HideFileExt", 0, 1)),
                Tweak("personal", "hidden-files", "\uE7B3", "Hidden files", "Show hidden files and folders", After.Explorer, U(Adv, "Hidden", 1, 2)),
                Tweak("personal", "this-pc", "\uEC50", "Open File Explorer to This PC", "Start with your drives instead of Home", After.Nothing, U(Adv, "LaunchTo", 1, 2)),
                Feature("personal", "check-boxes", "\uE762", "Item check boxes", "Show a check box when you point at a file", After.Explorer, U(Adv, "AutoCheckSelect", 0, 1)),

                Feature("privacy", "start-tips", "\uE8FC", "Recommendations in Start", "Tips, app promotions and account notices in the Start menu", After.Nothing,
                    U(Adv, "Start_IrisRecommendations", 0, 1), U(Adv, "Start_AccountNotifications", 0, 1)),
                Feature("privacy", "auto-apps", "\uE896", "Automatic app suggestions", "Let Windows install suggested apps by itself", After.Nothing, U(Cdm, "SilentInstalledAppsEnabled", 0, 1)),
                Feature("privacy", "settings-tips", "\uE713", "Suggested content in Windows Settings", null, After.Nothing,
                    U(Cdm, "SubscribedContent-338393Enabled", 0, 1), U(Cdm, "SubscribedContent-353694Enabled", 0, 1), U(Cdm, "SubscribedContent-353696Enabled", 0, 1)),
                Feature("privacy", "tips", "\uEA80", "Tips and tricks notifications", null, After.Nothing, U(Cdm, "SubscribedContent-338389Enabled", 0, 1), U(Cdm, "SoftLandingEnabled", 0, 1)),
                Feature("privacy", "finish-setup", "\uE7BA", "Reminders to finish setting up your device", null, After.Nothing, U(Cv + "UserProfileEngagement", "ScoobeSystemSettingEnabled", 0, 1)),
                Feature("privacy", "explorer-ads", "\uEC50", "Promotions in File Explorer", "Offers such as OneDrive storage", After.Nothing, U(Adv, "ShowSyncProviderNotifications", 0, 1)),
                Feature("privacy", "web-search", "\uE774", "Web results in Search", "Show Bing results when you search from the taskbar", After.SignOut,
                    U(@"Software\Policies\Microsoft\Windows\Explorer", "DisableSearchBoxSuggestions", 1, null), U(Cv + "Search", "BingSearchEnabled", 0, null),
                    M(Pol + @"Windows\Windows Search", "DisableWebSearch", 1, null), M(Pol + @"Windows\Windows Search", "ConnectedSearchUseWeb", 0, null)),
                Feature("privacy", "ad-id", "\uE779", "Advertising ID", "Let apps show personalized ads", After.Nothing, U(Cv + "AdvertisingInfo", "Enabled", 0, 1), M(Pol + @"Windows\AdvertisingInfo", "DisabledByGroupPolicy", 1, null)),
                Feature("privacy", "recall", "\uE81C", "Recall snapshots", "Only on PCs that support Recall", After.SignOut, M(Pol + @"Windows\WindowsAI", "DisableAIDataAnalysis", 1, null), M(Pol + @"Windows\WindowsAI", "AllowRecallEnablement", 0, null)),
                Feature("privacy", "diag", "\uE9D9", "Optional diagnostic data", "Off sends only the data Windows requires", After.Restart, M(Pol + @"Windows\DataCollection", "AllowTelemetry", 0, null)),
                Feature("privacy", "activity", "\uE81C", "Activity history", null, After.SignOut,
                    M(Pol + @"Windows\System", "EnableActivityFeed", 0, null), M(Pol + @"Windows\System", "PublishUserActivities", 0, null), M(Pol + @"Windows\System", "UploadUserActivities", 0, null)),
                Feature("privacy", "feedback", "\uED15", "Feedback requests", "Let Windows ask for your feedback", After.Nothing, M(Pol + @"Windows\DataCollection", "DoNotShowFeedbackNotifications", 1, null)),

                Feature("gaming", "game-mode", "\uE7FC", "Game Mode", "Give games priority over background work", After.Nothing, U(@"Software\Microsoft\GameBar", "AutoGameModeEnabled", 0, 1)),
                Feature("gaming", "game-dvr", "\uE714", "Background recording", "Off can improve performance on slower PCs", After.SignOut,
                    U(Cv + "GameDVR", "AppCaptureEnabled", 0, 1), U(@"System\GameConfigStore", "GameDVR_Enabled", 0, 1), M(Pol + @"Windows\GameDVR", "AllowGameDVR", 0, null)),
                Tweak("gaming", "hags", "\uE950", "Hardware-accelerated GPU scheduling", "Needs a supported graphics card and driver", After.Restart, M(@"SYSTEM\CurrentControlSet\Control\GraphicsDrivers", "HwSchMode", 2, 1)),
                Feature("gaming", "mouse-accel", "\uE962", "Mouse acceleration", "Windows also calls this Enhance pointer precision", After.Nothing,
                    U(@"Control Panel\Mouse", "MouseSpeed", "0", "1"), U(@"Control Panel\Mouse", "MouseThreshold1", "0", "6"), U(@"Control Panel\Mouse", "MouseThreshold2", "0", "10")),
                Feature("gaming", "sticky-keys", "\uE765", "Sticky Keys shortcut", "Ask to turn on Sticky Keys when Shift is pressed five times", After.SignOut,
                    U(@"Control Panel\Accessibility\StickyKeys", "Flags", "506", "510"), U(@"Control Panel\Accessibility\Keyboard Response", "Flags", "122", "126"), U(@"Control Panel\Accessibility\ToggleKeys", "Flags", "58", "62")),

                Feature("update", "auto-updates", "\uE895", "Automatic updates", "While this is off, Windows installs nothing by itself. Check for updates yourself to get security fixes.", After.Nothing, M(Wu + @"\AU", "NoAutoUpdate", 1, 0)),
                Tweak("update", "ask-updates", "\uE896", "Ask before downloading updates", "Windows tells you about updates and waits for you. Install them regularly to stay protected.", After.Nothing,
                    M(Wu + @"\AU", "AUOptions", 2, null)),
                Tweak("update", "restart-notice", "\uE7E7", "Restart notifications", "Tell me when an update needs a restart", After.Nothing, M(@"SOFTWARE\Microsoft\WindowsUpdate\UX\Settings", "RestartNotificationsAllowed2", 1, 0)),
                Feature("update", "optional-updates", "\uE74C", "Optional updates and early features", null, After.Nothing, M(Wu, "SetAllowOptionalContent", 0, null)),
                Feature("update", "p2p", "\uE968", "Share updates with other PCs", "Upload downloaded updates to other PCs", After.Nothing, M(Pol + @"Windows\DeliveryOptimization", "DODownloadMode", 0, null)),

                Feature("system", "fast-startup", "\uE945", "Fast startup", "Turn off if you use two operating systems. While it is on, JTC Updater only runs after a restart.", After.Nothing, M(@"SYSTEM\CurrentControlSet\Control\Session Manager\Power", "HiberbootEnabled", 0, 1)),
                Tweak("system", "verbose", "\uE8BD", "Detailed status messages", "Show what Windows is doing at startup, sign-in and shutdown", After.Nothing, M(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "VerboseStatus", 1, null)),
                Feature("system", "arso", "\uE72E", "Sign in automatically after updates", "Finish setting up and lock the PC after an update restart", After.Nothing, M(@"SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System", "DisableAutomaticRestartSignOn", 1, null)),
            };
            // The switch turns off real-time protection only (works with Tamper Protection off). Windows blocks stopping the
            // engine/service (MsMpEng) from a running system, so the yellow note says so and links a tool that can.
            var defender = Feature("system", "defender", "\uEA18", "Microsoft Defender Antivirus", "Protects this PC from viruses", After.Restart,
                M(Pol + @"Windows Defender\Real-Time Protection", "DisableRealtimeMonitoring", 1, null));
            defender.Locked = TamperProtected;
            defender.Confirm = "Turn off virus protection? Anything harmful you open can then run without a warning.";
            defender.Caution = "This only turns off real-time scanning. Defender\u2019s background service (MsMpEng) keeps running and can\u2019t be fully stopped from here, because Windows protects it. To remove it completely, use a third-party tool at your own risk:";
            defender.CautionUrl = "https://github.com/pgkt04/defender-control";
            l.Add(defender);
            if (product == "Windows 11")
                l.Insert(7, Tweak("personal", "classic-menu", "\uE700", "Classic right-click menu", "Show all options straight away", After.Explorer, classic));
            return l;
        }

        // Package names of hardware makers, for driver apps that are only installed for one account:
        // Intel, AMD, NVIDIA, Realtek, Dolby, DTS, Waves, Synaptics, Dell, HP, Lenovo, ASUS, Acer, MSI
        public const string HardwareMakers = @"^(AppUp\.|AdvancedMicroDevicesInc|NVIDIACorp\.|RealtekSemiconductorCorp\.|DolbyLaboratories\.|DTSInc\.|WavesAudio\.|SynapticsIncorporated\.|DellInc\.|AD2F1837\.|E046963F\.|B9ECED6F\.|AcerIncorporated\.|9426MICRO-STAR)";
        // Parts of Windows or of other programs: listed separately on the Apps page
        public const string Components = @"^(Microsoft\.(WindowsStore|StorePurchaseApp|DesktopAppInstaller|SecHealthUI|MicrosoftEdge\.Stable|ApplicationCompatibilityEnhancements|Services\.Store\.Engagement|Xbox\.TCUI|XboxIdentityProvider|XboxSpeechToTextOverlay|Winget\..*|VCLibs\..*|UI\.Xaml\..*|NET\..*|WindowsAppRuntime\..*|.*Extensions?)|MicrosoftCorporationII\.WinAppRuntime\..*|MicrosoftWindows\.CrossDevice)$";
        // Names of other apps without a Start entry. Not in the list below: the check after Windows updates only looks at that one
        public static readonly Dictionary<string, string> OtherApps = new Dictionary<string, string> {
            {"Microsoft.Windows.Photos","Photos"},{"Microsoft.WindowsCalculator","Calculator"},{"Microsoft.WindowsNotepad","Notepad"},{"Microsoft.ScreenSketch","Snipping Tool"},{"Microsoft.WindowsTerminal","Terminal"},
            {"Microsoft.BingSearch","Bing Search"},{"Microsoft.XboxGameOverlay","Game Bar plugin"},{"Microsoft.Edge.GameAssist","Game Assist"},{"MicrosoftWindows.Client.WebExperience","Widgets"},{"MicrosoftWindows.CrossDevice","Cross Device Experience Host"},
            {"Microsoft.WindowsStore","Microsoft Store"},{"Microsoft.StorePurchaseApp","Store purchases"},{"Microsoft.DesktopAppInstaller","App Installer (winget)"},{"Microsoft.SecHealthUI","Windows Security"},
            {"Microsoft.Xbox.TCUI","Xbox sign-in window"},{"Microsoft.XboxIdentityProvider","Xbox Identity Provider"},{"Microsoft.XboxSpeechToTextOverlay","Xbox speech to text"},
            {"Microsoft.AV1VideoExtension","AV1 Video Extension"},{"Microsoft.AVCEncoderVideoExtension","AVC Encoder Video Extension"},{"Microsoft.HEIFImageExtension","HEIF Image Extension"},{"Microsoft.HEVCVideoExtension","HEVC Video Extension"},
            {"Microsoft.MPEG2VideoExtension","MPEG-2 Video Extension"},{"Microsoft.RawImageExtension","Raw Image Extension"},{"Microsoft.VP9VideoExtensions","VP9 Video Extensions"},{"Microsoft.WebMediaExtensions","Web Media Extensions"},{"Microsoft.WebpImageExtension","WebP Image Extension"},
        };
        // Built-in apps offered on the Apps page (package name, display name)
        public static readonly Dictionary<string, string> Apps = new Dictionary<string, string> {
            {"Clipchamp.Clipchamp","Clipchamp"},{"Microsoft.549981C3F5F10","Cortana"},{"Microsoft.BingNews","News"},{"Microsoft.BingWeather","Weather"},
            {"Microsoft.Copilot","Copilot"},{"Microsoft.GetHelp","Get Help"},{"Microsoft.Getstarted","Tips"},{"Microsoft.MicrosoftOfficeHub","Microsoft 365"},
            {"Microsoft.MicrosoftSolitaireCollection","Solitaire Collection"},{"Microsoft.MicrosoftStickyNotes","Sticky Notes"},{"Microsoft.OutlookForWindows","Outlook"},
            {"Microsoft.People","People"},{"Microsoft.PowerAutomateDesktop","Power Automate"},{"Microsoft.SkypeApp","Skype"},{"Microsoft.Todos","Microsoft To Do"},
            {"Microsoft.Windows.DevHome","Dev Home"},{"Microsoft.WindowsCommunicationsApps","Mail and Calendar"},{"Microsoft.WindowsFeedbackHub","Feedback Hub"},
            {"Microsoft.WindowsMaps","Maps"},{"Microsoft.GamingApp","Xbox"},{"Microsoft.XboxGamingOverlay","Game Bar"},{"Microsoft.YourPhone","Phone Link"},
            {"Microsoft.ZuneMusic","Media Player"},{"Microsoft.ZuneVideo","Movies & TV"},{"MicrosoftCorporationII.MicrosoftFamily","Family"},
            {"MicrosoftCorporationII.QuickAssist","Quick Assist"},{"MSTeams","Microsoft Teams"},{"Microsoft.WindowsCamera","Camera"},
            {"Microsoft.WindowsAlarms","Clock"},{"Microsoft.WindowsSoundRecorder","Sound Recorder"},{"Microsoft.Paint","Paint"},
        };
    }
}
