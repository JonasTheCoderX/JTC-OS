// JTC OS setup page: full-screen options before Windows Setup starts. Runs in Windows PE (native code, no .NET there).
//   (no arguments)                       show the page, write the answer file, start Windows Setup
//   --preview <png> <w> <h> <page 0-5> [language]   draw a page into a picture
//   --check <out.txt>                    draw everything in every language and list texts that do not fit
//   --answer <in.xml> <out.xml> id=value...   write an answer file with these choices (for tests)
#define NOMINMAX
#include <algorithm>
#include <windows.h>
#include <windowsx.h>
#include <objidl.h>
using std::min; using std::max;
#include <gdiplus.h>
#include <string>
#include <vector>
#include <cstdio>
#include <winioctl.h>
using namespace Gdiplus;
typedef std::wstring W;

struct T { const wchar_t* en; };   // the English text; the other languages are in texts.txt
struct Choice { const char* id; T name, info; };
struct Group { const char* id; T name, info; std::vector<Choice> c; int sel; };

static int lang = 0;   // language of this page: row in Texts
static int page = 0;   // 0 language, 1 options, 2 disk, 3 erase this drive?, 4 installing, 5 a question from Windows Setup
// Languages of Windows on the ISO. The first one is built in, the others are in \langpacks.
struct Lng { const wchar_t *tag, *name; };
static const Lng allLangs[] = {
  { L"en-US", L"English (United States)" }, { L"en-GB", L"English (United Kingdom)" }, { L"de-DE", L"Deutsch" }, { L"ar-SA", L"\u0627\u0644\u0639\u0631\u0628\u064a\u0629" },
  { L"bg-BG", L"\u0411\u044a\u043b\u0433\u0430\u0440\u0441\u043a\u0438" }, { L"cs-CZ", L"\u010ce\u0161tina" }, { L"da-DK", L"Dansk" }, { L"et-EE", L"Eesti" },
  { L"el-GR", L"\u0395\u03bb\u03bb\u03b7\u03bd\u03b9\u03ba\u03ac" }, { L"es-ES", L"Espa\u00f1ol (Espa\u00f1a)" }, { L"es-MX", L"Espa\u00f1ol (M\u00e9xico)" }, { L"fr-FR", L"Fran\u00e7ais (France)" },
  { L"fr-CA", L"Fran\u00e7ais (Canada)" }, { L"he-IL", L"\u05e2\u05d1\u05e8\u05d9\u05ea" }, { L"hr-HR", L"Hrvatski" }, { L"it-IT", L"Italiano" },
  { L"ja-JP", L"\u65e5\u672c\u8a9e" }, { L"ko-KR", L"\ud55c\uad6d\uc5b4" }, { L"lv-LV", L"Latvie\u0161u" }, { L"lt-LT", L"Lietuvi\u0173" },
  { L"hu-HU", L"Magyar" }, { L"nl-NL", L"Nederlands" }, { L"nb-NO", L"Norsk bokm\u00e5l" }, { L"pl-PL", L"Polski" },
  { L"pt-BR", L"Portugu\u00eas (Brasil)" }, { L"pt-PT", L"Portugu\u00eas (Portugal)" }, { L"ro-RO", L"Rom\u00e2n\u0103" }, { L"ru-RU", L"\u0420\u0443\u0441\u0441\u043a\u0438\u0439" },
  { L"sk-SK", L"Sloven\u010dina" }, { L"sl-SI", L"Sloven\u0161\u010dina" }, { L"sr-Latn-RS", L"Srpski" }, { L"fi-FI", L"Suomi" },
  { L"sv-SE", L"Svenska" }, { L"th-TH", L"\u0e44\u0e17\u0e22" }, { L"tr-TR", L"T\u00fcrk\u00e7e" }, { L"uk-UA", L"\u0423\u043a\u0440\u0430\u0457\u043d\u0441\u044c\u043a\u0430" },
  { L"zh-CN", L"\u4e2d\u6587 (\u7b80\u4f53)" }, { L"zh-TW", L"\u4e2d\u6587 (\u7e41\u9ad4)" } };
static const wchar_t* BaseTag = allLangs[0].tag;
static std::vector<Lng> langs(std::begin(allLangs), std::end(allLangs));
static int langSel = 0; static const int Cols = 4;
#include "texts.h"
static const wchar_t* L(const T& t) { for (int i = 0; lang && i < TextCount; i++) if (!wcscmp(Texts[0][i], t.en)) return Texts[lang][i]; return t.en; }
static bool Is(const wchar_t* tag) { return !wcscmp(langs[langSel].tag, tag); }
static bool Rtl() { return Is(L"ar-SA") || Is(L"he-IL"); }

static std::vector<Group> groups = {
  { "browser", { L"Browser" }, { L"Included, no download needed" }, {
      { "chrome", { L"Chrome" }, {} }, { "firefox", { L"Firefox" }, {} }, { "brave", { L"Brave" }, {} },
      { "vivaldi", { L"Vivaldi" }, {} }, { "opera", { L"Opera" }, {} }, { "edge", { L"Edge" }, {} } }, 0 },
  { "pc", { L"This PC" }, { L"What it's used for" }, {
      { "everyday", { L"Everyday" }, { L"Windows' normal power and mouse settings" } },
      { "gaming", { L"Gaming" }, { L"Game Mode, full power, no mouse acceleration" } },
      { "lowend", { L"Low-end gaming" }, { L"Also saves memory and disk space" } } }, 1 },
  { "debloat", { L"Debloat" }, { L"What gets removed" }, {
      // Keep in step with $Apps, $LightApps, $MaximumApps and $Capabilities in autounattend.xml (only what is really in Windows 11 25H2)
      { "light", { L"Light" }, { L"Copilot, Recall, Teams, Widgets, News, Weather, Clipchamp, Microsoft 365, Solitaire, To Do, Sticky Notes, Power Automate, Dev Home, Feedback Hub, Get Help, Quick Assist, face sign-in, old Windows tools" } },
      { "recommended", { L"Recommended" }, { L"Everything in Light, plus:\nXbox app, Game Bar, OneDrive, Outlook, Phone Link" } },
      { "maximum", { L"Maximum" }, { L"Everything in Recommended, plus:\nPaint, Camera, Clock, Media Player" } } }, 1 },
  { "account", { L"Account" }, { L"How you sign in" }, {
      { "local", { L"Local account" }, { L"Stays on this PC, no internet needed" } },
      { "microsoft", { L"Microsoft account" }, { L"For Store and OneDrive sync, needs internet" } } }, 0 },
  { "updates", { L"Windows updates" }, { L"Security updates" }, {
      { "auto", { L"Automatic" }, { L"Windows installs them by itself" } },
      { "ask", { L"Ask first" }, { L"Windows tells you and waits for you" } } }, 0 },
};
static const T tTitle = { L"Set up JTC OS" };
static const T tSub = { L"Pick what you like. Most of it can be changed later in JTC OS Settings." };
static const T tNext = { L"Continue" };
static const T tHint = { L"Next: choose the disk. Nothing is deleted yet." };
static const T tStart = { L"Starting Windows Setup \u2026" };
static const T tBack = { L"Back" };
static const T tBlocked = { L"JTC OS can't be installed from inside Windows this way.\n\nRestart this PC and start it from the USB stick. Nothing has been changed." };
static const T tDisk = { L"Where should JTC OS be installed?" };
static const T tDiskSub = { L"Back up your files first." };
static const T tErase = { L"Erase this drive and install" };
static const T tKeep = { L"Install here, old files are kept in Windows.old" };
static const T tMore = { L"More options" };
static const T tNoDisk = { L"No suitable drive was found. Under More options you can load a driver or create partitions." };
static const T tSure = { L"Erase this drive?" };
static const T tSureSub = { L"Everything on it will be deleted and can't be restored." };
static const T tYes = { L"Erase and install" };
static const T tInst = { L"Installing JTC OS" };
static const T tInstSub = { L"Your PC will restart several times. Keep it turned on." };
static const T tLang = { L"Choose your language" };
static const T tLangSub = { L"Windows and JTC OS are installed in this language." };
static const T tLangHint = { L"Region and keyboard come after the installation." };

// ---------------------------------------------------------------- files
static bool ReadAll(const W& p, std::string& out) {
  HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ, 0, OPEN_EXISTING, 0, 0); if (h == INVALID_HANDLE_VALUE) return false;
  DWORD n = GetFileSize(h, 0), r = 0; out.resize(n); bool ok = !n || (ReadFile(h, &out[0], n, &r, 0) && r == n); CloseHandle(h); return ok;
}
static bool WriteAll(const W& p, const std::string& s) {
  HANDLE h = CreateFileW(p.c_str(), GENERIC_WRITE, 0, 0, CREATE_ALWAYS, 0, 0); if (h == INVALID_HANDLE_VALUE) return false;
  DWORD w = 0; bool ok = WriteFile(h, s.data(), (DWORD)s.size(), &w, 0) && w == s.size(); CloseHandle(h); return ok;
}
static bool Exists(const W& p) { return GetFileAttributesW(p.c_str()) != INVALID_FILE_ATTRIBUTES; }
static bool Swap(std::string& s, const char* a, const char* b) { size_t i = s.find(a); if (i == std::string::npos) return false; s.replace(i, strlen(a), b); return true; }
static std::string Sel(const char* g) { for (auto& x : groups) if (!strcmp(x.id, g)) return x.c[x.sel].id; return ""; }

static std::string Narrow(const W& w) { std::string s; for (wchar_t c : w) s += (char)c; return s; }   // language tags and drive letters only
// sources\\languages.txt: which image in install.wim has which language, one "2 fr-FR" per line. Every image contains only its own language.
static std::vector<std::pair<std::string, std::string>> images;   // language, number
static void ReadImages(const W& media) {
  std::string t; if (!ReadAll(media + L"sources\\languages.txt", t)) return;
  for (size_t i = 0; i < t.size();) { size_t e = t.find('\n', i); if (e == std::string::npos) e = t.size(); std::string l = t.substr(i, e - i); i = e + 1;
    while (!l.empty() && (l.back() == '\r' || l.back() == ' ')) l.pop_back(); size_t k = l.find(' '); if (k != std::string::npos && k) images.push_back({ l.substr(k + 1), l.substr(0, k) }); }
}
static std::string ImageOf(const std::string& l) { for (auto& i : images) if (i.first == l) return i.second; return images.empty() && l == Narrow(BaseTag) ? "1" : ""; }
static bool AddLanguage(std::string& x) {
  std::string l = Narrow(langs[langSel].tag), n = ImageOf(l), at = " processorArchitecture=\"amd64\" publicKeyToken=\"31bf3856ad364e35\" language=\"neutral\" versionScope=\"nonSxS\">"; if (n.empty()) return false;
  std::string loc = "<InputLocale>" + l + "</InputLocale><SystemLocale>" + l + "</SystemLocale><UserLocale>" + l + "</UserLocale><UILanguage>" + l + "</UILanguage></component>";
  std::string pe = "<settings pass=\"windowsPE\"><component name=\"Microsoft-Windows-International-Core-WinPE\"" + at + "<SetupUILanguage><UILanguage>" + l + "</UILanguage></SetupUILanguage>" + loc;
  std::string sp = "<settings pass=\"specialize\"><component name=\"Microsoft-Windows-International-Core\"" + at + loc;
  std::string im = "<ImageInstall><OSImage><InstallFrom><MetaData wcm:action=\"add\"><Key>/IMAGE/INDEX</Key><Value>" + n + "</Value></MetaData></InstallFrom></OSImage></ImageInstall>\r\n      <UserData>";
  return Swap(x, "<settings pass=\"windowsPE\">", pe.c_str()) && Swap(x, "<settings pass=\"specialize\">", sp.c_str()) && Swap(x, "<UserData>", im.c_str());
}
// The choices travel as options.json inside the answer file; Specialize.ps1 reads them in the new Windows.
static bool MakeAnswer(const W& in, const W& out) {
  std::string x; if (!ReadAll(in, x)) return false;
  std::string j = "{";
  for (auto& g : groups) { if (j.size() > 1) j += ","; j += std::string("\"") + g.id + "\":\"" + g.c[g.sel].id + "\""; }
  j += ",\"language\":\"" + Narrow(langs[langSel].tag) + "\"}";
  if (!AddLanguage(x)) return false;
  if (!Swap(x, "</Extensions>", ("  <File path=\"C:\\Windows\\Setup\\Files\\options.json\"><![CDATA[" + j + "]]></File>\r\n  </Extensions>").c_str())) return false;
  if (Sel("account") == "microsoft") {   // Windows' normal account pages
    if (!Swap(x, "<HideOnlineAccountScreens>true<", "<HideOnlineAccountScreens>false<") || !Swap(x, "<HideWirelessSetupInOOBE>true<", "<HideWirelessSetupInOOBE>false<")) return false;
  }
  return WriteAll(out, x);
}
// Windows Setup shows its own window in the first language of lang.ini, so the chosen one goes first (X: is the RAM disk of Windows PE)
static std::string LangIni(std::string l) {
  for (char& c : l) if (c >= 'A' && c <= 'Z') c += 32;
  bool en = l == "en-us"; std::string x = "\r\n[Available UI Languages]\r\n" + l + " = 3\r\n";
  if (!en) x += "en-us = 3\r\n";
  x += "\r\n[Fallback Languages]\r\n" + l + " = en-us\r\n"; if (!en) x += "en-us = en-us\r\n";
  return x;
}
static W FindMedia() {
  for (wchar_t d = L'C'; d <= L'Z'; d++) { if (d == L'X') continue; W r = W(1, d) + L":\\"; if (Exists(r + L"autounattend.xml") && Exists(r + L"Installers") && Exists(r + L"sources")) return r; }
  return L"";
}

static bool PartOf(wchar_t d, DWORD& disk, DWORD& part) {
  HANDLE h = CreateFileW((W(L"\\\\.\\") + d + L":").c_str(), 0, FILE_SHARE_READ | FILE_SHARE_WRITE, 0, OPEN_EXISTING, 0, 0); if (h == INVALID_HANDLE_VALUE) return false;
  STORAGE_DEVICE_NUMBER n = {}; DWORD c; bool ok = DeviceIoControl(h, IOCTL_STORAGE_GET_DEVICE_NUMBER, 0, 0, &n, sizeof n, &c, 0) && n.DeviceType == FILE_DEVICE_DISK && n.PartitionNumber != 0 && n.PartitionNumber != (DWORD)-1;
  CloseHandle(h); if (ok) { disk = n.DeviceNumber; part = n.PartitionNumber; } return ok;   // a DVD drive has its own number 0, that is not disk 0
}

// ---------------------------------------------------------------- disks
// What the disk page offers: a whole drive (erased) or a partition that already has Windows (kept in Windows.old). Everything else is on Windows' own page.
struct Target { DWORD disk, part; bool erase; W name, info; };
static std::vector<Target> targets; static int target = -1, percent = 0;
static const unsigned long long MinSize = 55ull * 1000 * 1000 * 1000;
static bool Uefi() { FIRMWARE_TYPE t; return GetFirmwareType(&t) && t == FirmwareTypeUefi; }
static W GbText(unsigned long long b) { wchar_t t[32]; if (b >= 995000000000ull) swprintf(t, 32, L"%.1f TB", b / 1e12); else swprintf(t, 32, L"%.0f GB", b / 1e9); return t; }
static void FindTargets(wchar_t mediaDrive) {
  targets.clear(); target = -1; DWORD skip = (DWORD)-1, sp; if (mediaDrive) PartOf(mediaDrive, skip, sp); int empty = -1, drives = 0; bool uefi = Uefi();
  for (DWORD n = 0; n < 32; n++) {
    HANDLE h = CreateFileW((L"\\\\.\\PhysicalDrive" + std::to_wstring(n)).c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, 0, OPEN_EXISTING, 0, 0); if (h == INVALID_HANDLE_VALUE) continue;
    std::vector<char> q(4096), l(65536); DWORD c = 0; STORAGE_PROPERTY_QUERY pq = { StorageDeviceProperty, PropertyStandardQuery }; GET_LENGTH_INFORMATION len = {};
    bool ok = DeviceIoControl(h, IOCTL_STORAGE_QUERY_PROPERTY, &pq, sizeof pq, q.data(), (DWORD)q.size(), &c, 0) && DeviceIoControl(h, IOCTL_DISK_GET_LENGTH_INFO, 0, 0, &len, sizeof len, &c, 0);
    bool lay = ok && DeviceIoControl(h, IOCTL_DISK_GET_DRIVE_LAYOUT_EX, 0, 0, l.data(), (DWORD)l.size(), &c, 0); CloseHandle(h);
    auto* d = (STORAGE_DEVICE_DESCRIPTOR*)q.data(); auto* y = (DRIVE_LAYOUT_INFORMATION_EX*)l.data(); if (!ok || n == skip || d->RemovableMedia || d->BusType == BusTypeUsb || d->BusType == BusType1394 || (unsigned long long)len.Length.QuadPart < MinSize) continue;
    W name; if (d->ProductIdOffset) for (const char* t = q.data() + d->ProductIdOffset; *t; t++) name += (wchar_t)(unsigned char)*t; while (!name.empty() && name.back() == L' ') name.pop_back(); while (!name.empty() && name[0] == L' ') name.erase(0, 1); if (name.empty()) name = L"Disk " + std::to_wstring(n);
    // volumes on this drive
    W inside; std::vector<Target> parts; int used = 0; bool esp = false;
    if (lay) for (DWORD i = 0; i < y->PartitionCount; i++) { auto& e = y->PartitionEntry[i]; if (!e.PartitionNumber || !e.PartitionLength.QuadPart) continue; used++;
      static const GUID efi = { 0xc12a7328, 0xf81f, 0x11d2, { 0xba, 0x4b, 0x00, 0xa0, 0xc9, 0x3e, 0xc9, 0x3b } }; if (y->PartitionStyle == PARTITION_STYLE_GPT && !memcmp(&e.Gpt.PartitionType, &efi, sizeof efi)) esp = true; }
    for (wchar_t v = L'C'; v <= L'Z'; v++) { DWORD vd, vp; if (v == L'X' || !PartOf(v, vd, vp) || vd != n) continue; W root = W(1, v) + L":\\"; wchar_t lb[64] = L"", fs[32] = L""; ULARGE_INTEGER fr = {}, all = {};
      GetVolumeInformationW(root.c_str(), lb, 64, 0, 0, 0, fs, 32); GetDiskFreeSpaceExW(root.c_str(), 0, &all, &fr); if (!all.QuadPart) { continue; }
      W one = *lb ? W(lb) : Exists(root + L"Windows\\System32") ? W(L"Windows") : W(L"Partition ") + std::to_wstring(vp); one += L" (" + GbText(all.QuadPart) + L")\u200e"; if (all.QuadPart > 2000000000ull) inside += (inside.empty() ? L"" : L", ") + one;
      if (Exists(root + L"Windows\\System32") && !wcscmp(fs, L"NTFS") && all.QuadPart >= MinSize && fr.QuadPart > 25000000000ull) parts.push_back({ n, vp, false, one, L"" }); }
    drives++; targets.push_back({ n, 0, true, name + L"  \u00b7  " + GbText(len.Length.QuadPart), inside }); if (!used) empty = (int)targets.size() - 1;
    if (lay && (uefi ? y->PartitionStyle == PARTITION_STYLE_GPT && esp : y->PartitionStyle == PARTITION_STYLE_MBR)) for (auto& t : parts) targets.push_back(t);   // the other kind cannot start Windows on this PC
  }
  if (drives == 1 && empty >= 0) target = empty;   // nothing to lose there
}
static bool AddTarget(std::string& x, DWORD disk, DWORD part, bool erase) {
  std::string d = std::to_string(disk), dc; bool uefi = Uefi(); if (erase) part = uefi ? 3 : 2;
  auto mk = [](int o, const char* t, const char* size) { return "<CreatePartition wcm:action=\"add\"><Order>" + std::to_string(o) + "</Order><Type>" + t + "</Type>" + (*size ? std::string("<Size>") + size + "</Size>" : "<Extend>true</Extend>") + "</CreatePartition>"; };
  auto md = [](int o, const char* rest) { return "<ModifyPartition wcm:action=\"add\"><Order>" + std::to_string(o) + "</Order><PartitionID>" + std::to_string(o) + "</PartitionID>" + rest + "</ModifyPartition>"; };
  if (erase) dc = "<DiskConfiguration><Disk wcm:action=\"add\"><DiskID>" + d + "</DiskID><WillWipeDisk>true</WillWipeDisk><CreatePartitions>" + (uefi ? mk(1, "EFI", "260") + mk(2, "MSR", "16") + mk(3, "Primary", "") : mk(1, "Primary", "350") + mk(2, "Primary", ""))
    + "</CreatePartitions><ModifyPartitions>" + (uefi ? md(1, "<Format>FAT32</Format><Label>System</Label>") + md(2, "") + md(3, "<Format>NTFS</Format>") : md(1, "<Format>NTFS</Format><Label>System</Label><Active>true</Active>") + md(2, "<Format>NTFS</Format>")) + "</ModifyPartitions></Disk><WillShowUI>OnError</WillShowUI></DiskConfiguration>";
  std::string to = "</InstallFrom><InstallTo><DiskID>" + d + "</DiskID><PartitionID>" + std::to_string(part) + "</PartitionID></InstallTo><WillShowUI>OnError</WillShowUI></OSImage>";   // without <Format>: Setup moves an old Windows to Windows.old
  return Swap(x, "</InstallFrom></OSImage>", to.c_str()) && Swap(x, "<ImageInstall>", (dc + "<ImageInstall>").c_str());
}

// A question or error from the hidden Windows Setup, shown on our own page
struct Question { HWND box; W title, text; std::vector<std::pair<HWND, W>> buttons; };
static Question ask;

// ---------------------------------------------------------------- drawing
struct Hit { RectF r; int g, c; };   // g = -1: language c, -2: continue, -3: back, -4: target c, -5: Windows' own disk page, -6: button c of a question
static std::vector<Hit> hits;
static int focus = 0, hotG = -9, hotC = -9;
static PrivateFontCollection* fonts = 0; static Image* back = 0; static bool starting = false;

static void Round(GraphicsPath& p, RectF r, float d) {
  p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.GetRight() - d, r.Y, d, d, 270, 90);
  p.AddArc(r.GetRight() - d, r.GetBottom() - d, d, d, 0, 90); p.AddArc(r.X, r.GetBottom() - d, d, d, 90, 90); p.CloseFigure();
}
// Fonts that Windows PE has for the languages Segoe UI cannot write
static const wchar_t* FaceOf(const wchar_t* tag) {
  static const struct { const wchar_t *tag, *face; } f[] = { { L"ja-JP", L"Meiryo UI" }, { L"ko-KR", L"Malgun Gothic" }, { L"zh-CN", L"Microsoft YaHei UI" }, { L"zh-TW", L"Microsoft JhengHei UI" }, { L"th-TH", L"Leelawadee UI" }, { L"th-TH", L"Leelawadee" } };
  for (auto& x : f) if (!wcscmp(x.tag, tag) && FontFamily(x.face).IsAvailable()) return x.face;
  return 0;
}
static const wchar_t* pageFace = 0;   // font of the chosen language, 0 = Segoe UI
static int dir = 0;                   // 0 left to right, 1 right to left, 2 right-to-left text on a left-to-right page
static float mirror = 0;              // > 0: the page is mirrored at this width
static std::string* report = 0;       // --check
static RectF F(RectF r) { if (mirror > 0) r.X = mirror - r.X - r.Width; return r; }
static void Text(Graphics& g, const wchar_t* t, float px, Color c, RectF r, StringAlignment h = StringAlignmentNear, StringAlignment v = StringAlignmentNear, const wchar_t* face = L"Segoe UI") {
  static const FontFamily plain(L"Segoe UI", fonts); bool strong = wcscmp(face, L"Segoe UI") != 0; int style = FontStyleRegular;
  if (pageFace) { face = pageFace; if (strong) style = FontStyleBold; }
  FontFamily ff(face); FontFamily fb(L"Segoe UI"); const FontFamily* fam = !strong && !pageFace && plain.IsAvailable() ? &plain : ff.IsAvailable() ? &ff : &fb;
  StringFormat s; if (dir) s.SetFormatFlags(StringFormatFlagsDirectionRightToLeft); if (dir == 2 && h == StringAlignmentNear) h = StringAlignmentFar;
  s.SetAlignment(h); s.SetLineAlignment(v); s.SetTrimming(StringTrimmingEllipsisWord);
  // A text that is too long for its place gets a bit smaller
  float k = 1; for (; k > .7f; k -= .04f) { Font f(fam, px * k, style, UnitPixel); RectF b; g.MeasureString(t, -1, &f, RectF(0, 0, r.Width, 10000), &s, &b); if (b.Height <= r.Height + px * .12f) break; }
  if (report && k < .9f) { char n[64]; snprintf(n, sizeof n, "%s %d%% ", k <= .7f ? "TOO LONG" : "small", (int)(k * 100 + .5f)); *report += n; int l = WideCharToMultiByte(CP_UTF8, 0, t, -1, 0, 0, 0, 0); std::string u(l, 0); WideCharToMultiByte(CP_UTF8, 0, t, -1, &u[0], l, 0, 0); u.pop_back(); *report += u + "\r\n"; }
  Font f(fam, px * k, style, UnitPixel); SolidBrush b(c); g.DrawString(t, -1, &f, r, &s, &b);
}
static void Draw(Graphics& g, int w, int h) {
  hits.clear(); mirror = page && Rtl() ? (float)w : 0; dir = Rtl() ? (page ? 1 : 2) : 0; pageFace = FaceOf(langs[langSel].tag);
  g.SetSmoothingMode(SmoothingModeAntiAlias); g.SetTextRenderingHint(TextRenderingHintAntiAliasGridFit); g.SetInterpolationMode(InterpolationModeHighQualityBicubic); g.SetPixelOffsetMode(PixelOffsetModeHalf);
  if (back && back->GetLastStatus() == Ok) {
    float iw = (float)back->GetWidth(), ih = (float)back->GetHeight(), k = max(w / iw, h / ih); g.DrawImage(back, RectF((w - iw * k) / 2 - 2, (h - ih * k) / 2 - 2, iw * k + 4, ih * k + 4));   // a bit larger: no soft edge
  } else { LinearGradientBrush b(Point(0, 0), Point(w, h), Color(255, 14, 40, 54), Color(255, 40, 22, 66)); g.FillRectangle(&b, 0, 0, w, h); }
  if (starting) { Text(g, L(tStart), h * .032f, Color(255, 240, 240, 255), RectF(0, 0, (float)w, (float)h), StringAlignmentCenter, StringAlignmentCenter, L"Segoe UI Semilight"); return; }
  float s = min(w / 1180.f, h / 768.f); if (s > 2.2f) s = 2.2f;
  float pw = 1000 * s, ph = 640 * s, x0 = (w - pw) / 2, y0 = (h - ph) / 2 + 24 * s;
  { GraphicsPath p; Round(p, RectF(x0, y0, pw, ph), 28 * s); SolidBrush b(Color(205, 15, 13, 30)); g.FillPath(&b, &p); Pen e(Color(46, 255, 255, 255), max(1.f, s)); g.DrawPath(&e, &p); }
  float m = 32 * s;
  static const T* const head[] = { &tLang, &tTitle, &tDisk, &tSure, &tInst }; static const T* const under[] = { &tLangSub, &tSub, &tDiskSub, &tSureSub, &tInstSub };
  Text(g, page == 5 ? ask.title.c_str() : L(*head[page]), 29 * s, Color(255, 255, 255, 255), F(RectF(x0 + m - 3 * s, y0 + 20 * s, pw - 2 * m, 42 * s)), StringAlignmentNear, StringAlignmentNear, L"Segoe UI Semibold");
  if (page < 5) Text(g, L(*under[page]), 14.5f * s, Color(255, 190, 188, 214), F(RectF(x0 + m - 1 * s, y0 + 61 * s, pw - 2 * m, 24 * s)));
  float lx0 = x0 + m, fy = y0 + ph - 78 * s;
  auto button = [&](RectF r, const wchar_t* t, bool main, bool hot, bool foc, bool off = false) {
    GraphicsPath p; Round(p, r, r.Height);
    if (main) { LinearGradientBrush b(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), hot ? Color(255, 70, 200, 220) : Color(255, 40, 160, 190), hot ? Color(255, 176, 110, 255) : Color(255, 142, 84, 246), LinearGradientModeHorizontal); g.FillPath(&b, &p); }
    else { SolidBrush b(hot ? Color(44, 255, 255, 255) : Color(22, 255, 255, 255)); g.FillPath(&b, &p); }
    if (foc) { Pen e(Color(230, 255, 255, 255), 2 * s); g.DrawPath(&e, &p); }
    Text(g, t, 16 * s, Color(off ? 90 : 255, 255, 255, 255), r, StringAlignmentCenter, StringAlignmentCenter, L"Segoe UI Semibold");
  };
  RectF next = F(RectF(x0 + pw - m - 190 * s, fy, 190 * s, 44 * s));
  RectF prev = F(RectF(x0 + pw - m - 332 * s, fy, 130 * s, 44 * s));
  if (page == 5) {
    Text(g, ask.text.c_str(), 17 * s, Color(255, 230, 228, 245), F(RectF(lx0, y0 + 92 * s, pw - 2 * m, fy - y0 - 120 * s)));
    float x = x0 + pw - m; for (int i = (int)ask.buttons.size() - 1; i >= 0; i--) { const wchar_t* t = ask.buttons[i].second.c_str(); float bw = max(150.f, 60 + 10.f * ask.buttons[i].second.size()) * s; x -= bw; RectF r = F(RectF(x, fy, bw, 44 * s)); button(r, t, false, hotG == -6 && hotC == i, focus == i); hits.push_back({ r, -6, i }); x -= 12 * s; }
    return;
  }
  if (page == 4) {
    wchar_t t[16]; swprintf(t, 16, L"%d%%", percent); float bw = pw - 2 * m, by = y0 + ph / 2 + 58 * s;
    Text(g, t, 92 * s, Color(255, 255, 255, 255), RectF(x0, y0 + ph / 2 - 92 * s, pw, 124 * s), StringAlignmentCenter, StringAlignmentCenter, L"Segoe UI Semilight");
    { GraphicsPath p; Round(p, RectF(lx0, by, bw, 8 * s), 8 * s); SolidBrush b(Color(30, 255, 255, 255)); g.FillPath(&b, &p); }
    float dw = bw * min(percent, 100) / 100; if (dw >= 8 * s) { GraphicsPath p; Round(p, F(RectF(lx0, by, dw, 8 * s)), 8 * s); LinearGradientBrush b(RectF(lx0 - 1, by, bw + 2, 8 * s), Color(255, 60, 214, 206), Color(255, 176, 100, 255), LinearGradientModeHorizontal); g.FillPath(&b, &p); }
    return;
  }
  if (page == 3) {
    RectF r = F(RectF(lx0, y0 + 112 * s, pw - 2 * m, 84 * s)); GraphicsPath p; Round(p, r, 16 * s); SolidBrush b(Color(26, 255, 255, 255)); g.FillPath(&b, &p); const Target& t = targets[target];
    Text(g, t.name.c_str(), 19 * s, Color(255, 255, 255, 255), RectF(r.X + 18 * s, r.Y + 14 * s, r.Width - 36 * s, 30 * s), StringAlignmentNear, StringAlignmentNear, L"Segoe UI Semibold");
    Text(g, t.info.c_str(), 14 * s, Color(255, 190, 188, 214), RectF(r.X + 18 * s, r.Y + 45 * s, r.Width - 36 * s, 30 * s));
    RectF yes = F(RectF(x0 + pw - m - 250 * s, fy, 250 * s, 44 * s)); prev = F(RectF(x0 + pw - m - 392 * s, fy, 130 * s, 44 * s));
    { GraphicsPath q; Round(q, yes, yes.Height); SolidBrush c(hotG == -2 ? Color(255, 222, 74, 92) : Color(255, 196, 57, 75)); g.FillPath(&c, &q); if (focus == 1) { Pen e(Color(230, 255, 255, 255), 2 * s); g.DrawPath(&e, &q); } }
    Text(g, L(tYes), 16 * s, Color(255, 255, 255, 255), yes, StringAlignmentCenter, StringAlignmentCenter, L"Segoe UI Semibold");
    button(prev, L(tBack), false, hotG == -3, focus == 0); hits.push_back({ prev, -3, 0 }); hits.push_back({ yes, -2, 0 }); return;
  }
  if (page == 2) {
    int n = (int)targets.size(); const int fit = 6; float top = y0 + 106 * s, rh = 72 * s; int first = n > fit ? min(max(0, focus - fit + 1), n - fit) : 0;
    if (!n) Text(g, L(tNoDisk), 16 * s, Color(255, 230, 228, 245), F(RectF(lx0, top, pw - 2 * m, 90 * s)));
    for (int i = first; i < n && i < first + fit; i++) { const Target& t = targets[i]; float in = t.erase ? 0 : 34 * s; bool on = i == target, hot = hotG == -4 && hotC == i; RectF r = F(RectF(lx0 + in, top + (i - first) * rh, pw - 2 * m - in, rh - 9 * s)); GraphicsPath p; Round(p, r, 16 * s);
      LinearGradientBrush fb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(56, 60, 214, 206), Color(84, 154, 92, 255), LinearGradientModeHorizontal), eb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(255, 60, 214, 206), Color(255, 176, 100, 255), LinearGradientModeHorizontal);
      if (on) { g.FillPath(&fb, &p); Pen e(&eb, 2 * s); g.DrawPath(&e, &p); } else { SolidBrush b(hot ? Color(40, 255, 255, 255) : Color(20, 255, 255, 255)); g.FillPath(&b, &p); Pen e(focus == i ? Color(150, 255, 255, 255) : Color(30, 255, 255, 255), max(1.f, s)); g.DrawPath(&e, &p); }
      W what = L(t.erase ? tErase : tKeep); if (!t.info.empty()) what += L"  \u00b7  " + t.info;
      Text(g, t.name.c_str(), 16 * s, Color(255, 255, 255, 255), RectF(r.X + 16 * s, r.Y + 9 * s, r.Width - 32 * s, 25 * s), StringAlignmentNear, StringAlignmentNear, L"Segoe UI Semibold");
      Text(g, what.c_str(), 13 * s, t.erase ? Color(255, 236, 168, 176) : Color(255, 164, 214, 210), RectF(r.X + 16 * s, r.Y + 33 * s, r.Width - 32 * s, 25 * s)); hits.push_back({ r, -4, i }); }
    RectF more = F(RectF(lx0, fy, 210 * s, 44 * s)); button(more, L(tMore), false, hotG == -5, focus == n); hits.push_back({ more, -5, 0 });
    button(prev, L(tBack), false, hotG == -3, false); hits.push_back({ prev, -3, 0 });
    if (target >= 0) { button(next, L(tNext), true, hotG == -2, focus == n + 1); hits.push_back({ next, -2, 0 }); } else button(next, L(tNext), false, false, focus == n + 1, true);
    return;
  }
  Text(g, L(page ? tHint : tLangHint), 13.f * s, Color(255, 160, 158, 188), F(RectF(lx0, fy, (page ? 590 : 720) * s, 44 * s)), StringAlignmentNear, StringAlignmentCenter);
  if (page == 0) {
    int n = (int)langs.size(), rows = (n + Cols - 1) / Cols; float gp = 9 * s, top = y0 + 104 * s, cw = (pw - 2 * m - gp * (Cols - 1)) / Cols, rh = std::min((fy - 18 * s - top) / rows, 60 * s);
    for (int i = 0; i < n; i++) {
      RectF r(lx0 + (i / rows) * (cw + gp), top + (i % rows) * rh, cw, rh - 7 * s); GraphicsPath p; Round(p, r, 14 * s); bool on = i == langSel, hot = hotG == -1 && hotC == i;
      LinearGradientBrush fb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(70, 60, 214, 206), Color(100, 154, 92, 255), LinearGradientModeHorizontal), eb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(255, 60, 214, 206), Color(255, 176, 100, 255), LinearGradientModeHorizontal);
      if (on) { g.FillPath(&fb, &p); Pen e(&eb, 2 * s); g.DrawPath(&e, &p); } else { SolidBrush b(hot ? Color(40, 255, 255, 255) : Color(20, 255, 255, 255)); g.FillPath(&b, &p); }
      { auto pf = pageFace; int pd = dir; pageFace = FaceOf(langs[i].tag); dir = 0;
        Text(g, langs[i].name, 14.5f * s, on ? Color(255, 255, 255, 255) : Color(255, 214, 212, 232), RectF(r.X + 14 * s, r.Y, r.Width - 20 * s, r.Height), StringAlignmentNear, StringAlignmentCenter); pageFace = pf; dir = pd; }
      hits.push_back({ r, -1, i });
    }
    button(next, L(tNext), true, hotG == -2, false); hits.push_back({ next, -2, 0 }); return;
  }
  static const float heights[] = { 56, 74, 124, 58, 58 };   // one per group
  float y = y0 + 102 * s, lx = lx0, tx = lx + 172 * s, tw = pw - 2 * m - 172 * s, gap = 10 * s;
  for (int gi = 0; gi < (int)groups.size(); gi++) {
    Group& G = groups[gi]; float tileH = heights[gi] * s, ty = heights[gi] < 70 ? 3 * s : 14 * s; int n = (int)G.c.size();
    Text(g, L(G.name), 16.5f * s, Color(255, 245, 245, 255), F(RectF(lx, y + ty, 168 * s, 25 * s)), StringAlignmentNear, StringAlignmentNear, L"Segoe UI Semibold");
    Text(g, L(G.info), 12.5f * s, Color(255, 160, 158, 188), F(RectF(lx, y + ty + 23 * s, 164 * s, 34 * s)));
    float cw = (tw - gap * (n - 1)) / n, x = tx; bool wide = !strcmp(G.id, "debloat");   // the first level has the longest list
    for (int c = 0; c < n; c++) {
      float cwc = wide ? (tw - gap * 2) * (c ? .275f : .45f) : cw; RectF r = F(RectF(x, y, cwc, tileH)); x += cwc + gap; GraphicsPath p; Round(p, r, 16 * s); bool on = G.sel == c, hot = hotG == gi && hotC == c;
      LinearGradientBrush gb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(255, 60, 214, 206), Color(255, 176, 100, 255), LinearGradientModeHorizontal);
      if (on) { LinearGradientBrush fb(RectF(r.X - 1, r.Y - 1, r.Width + 2, r.Height + 2), Color(56, 60, 214, 206), Color(84, 154, 92, 255), LinearGradientModeHorizontal); g.FillPath(&fb, &p); Pen e(&gb, 2 * s); g.DrawPath(&e, &p); }
      else { SolidBrush b(hot ? Color(40, 255, 255, 255) : Color(20, 255, 255, 255)); g.FillPath(&b, &p); Pen e(Color(30, 255, 255, 255), max(1.f, s)); g.DrawPath(&e, &p); }
      if (on && focus == gi) { GraphicsPath q; RectF o(r.X - 3.5f * s, r.Y - 3.5f * s, r.Width + 7 * s, r.Height + 7 * s); Round(q, o, 21 * s); Pen e(Color(150, 255, 255, 255), max(1.f, 1.2f * s)); g.DrawPath(&e, &q); }
      Color tc = on ? Color(255, 255, 255, 255) : Color(255, 214, 212, 232);
      if (!G.c[c].info.en) Text(g, L(G.c[c].name), 15.5f * s, tc, r, StringAlignmentCenter, StringAlignmentCenter, L"Segoe UI Semibold");
      else {
        Text(g, L(G.c[c].name), 15.5f * s, tc, RectF(r.X + (mirror > 0 ? 7 : 13) * s, r.Y + 9 * s, r.Width - 20 * s, 24 * s), StringAlignmentNear, StringAlignmentNear, L"Segoe UI Semibold");
        Text(g, L(G.c[c].info), 12.5f * s, on ? Color(255, 214, 210, 238) : Color(255, 164, 162, 190), RectF(r.X + (mirror > 0 ? 7 : 13) * s, r.Y + 31 * s, r.Width - 20 * s, tileH - 33 * s));
      }
      hits.push_back({ r, gi, c });
    }
    y += tileH + 14 * s;
  }
  if (langs.size() > 1) { button(prev, L(tBack), false, hotG == -3, false); hits.push_back({ prev, -3, 0 }); }
  button(next, L(tNext), true, hotG == -2, focus == (int)groups.size()); hits.push_back({ next, -2, 0 });
}

// ---------------------------------------------------------------- Windows Setup
static W media;
static DWORD Launch(W cmd, bool wait, int show = SW_SHOWNORMAL) {
  STARTUPINFOW si = { sizeof si }; si.dwFlags = STARTF_USESHOWWINDOW; si.wShowWindow = (WORD)show; PROCESS_INFORMATION pi; DWORD code = 1;
  std::vector<wchar_t> b(cmd.begin(), cmd.end()); b.push_back(0);
  if (!CreateProcessW(0, b.data(), 0, 0, FALSE, 0, 0, 0, &si, &pi)) return (DWORD)-1;
  if (wait) { WaitForSingleObject(pi.hProcess, INFINITE); GetExitCodeProcess(pi.hProcess, &code); } else code = 0;
  CloseHandle(pi.hThread); CloseHandle(pi.hProcess); return code;
}
static HANDLE setupProc = 0; static HDESK setupDesk = 0; static bool leaving = false; static DWORD changed = 0; static int seen = -1;
// setup.exe does the installation on a second, hidden desktop: key presses cannot reach its Cancel button. Reveal() brings it to the front.
static bool Hidden(const W& cmd) {
  setupDesk = CreateDesktopW(L"JTCOSWindowsSetup", 0, 0, 0, GENERIC_ALL, 0); if (!setupDesk) return false;
  wchar_t dn[] = L"JTCOSWindowsSetup"; STARTUPINFOW si = { sizeof si }; si.lpDesktop = dn; PROCESS_INFORMATION pi; std::vector<wchar_t> b(cmd.begin(), cmd.end()); b.push_back(0);
  if (!CreateProcessW(0, b.data(), 0, 0, FALSE, 0, 0, 0, &si, &pi)) return false; CloseHandle(pi.hThread); setupProc = pi.hProcess; changed = GetTickCount(); return true;
}
// Setup's progress window is a dialog that fills the screen; its questions and errors are smaller and have a button that can be pressed.
// Window messages only work inside one desktop, so this runs in a thread that belongs to Setup's.
static W TextOf(HWND w) { std::vector<wchar_t> b(4096); DWORD_PTR n = 0; if (!SendMessageTimeoutW(w, WM_GETTEXT, b.size(), (LPARAM)b.data(), SMTO_ABORTIFHUNG, 500, &n)) return L""; b.back() = 0; W o; for (wchar_t* c = b.data(); *c; c++) if (*c == L'\r') { o += L'\n'; if (c[1] == L'\n') c++; } else o += *c; size_t a = o.find_first_not_of(L" \n\t"), e = o.find_last_not_of(L" \n\t"); return a == W::npos ? W() : o.substr(a, e - a + 1); }
struct Seen { Question q; bool press = false, plain = true; RECT box; };
static BOOL CALLBACK Part(HWND w, LPARAM l) {
  Seen& s = *(Seen*)l; wchar_t c[64]; if (!IsWindowVisible(w) || !GetClassNameW(w, c, 64)) return TRUE; RECT r; GetWindowRect(w, &r);
  if (!_wcsicmp(c, L"Button")) { bool foot = r.top > (s.box.top + s.box.bottom) / 2; if (IsWindowEnabled(w)) s.press = true; if (foot && IsWindowEnabled(w)) { W t; for (wchar_t x : TextOf(w)) if (x != L'&') t += x; if (!t.empty()) s.q.buttons.push_back({ w, t }); else s.plain = false; } }
  else if (!_wcsicmp(c, L"Static") || !_wcsnicmp(c, L"RICHEDIT", 8)) { W t = TextOf(w); if (!t.empty() && t != s.q.title) s.q.text += (s.q.text.empty() ? L"" : L"\n\n") + t; }
  else s.plain = false;   // lists, links ...: a real page, not a question
  return TRUE;
}
static BOOL CALLBACK Box(HWND w, LPARAM l) {
  Seen& s = *(Seen*)l; wchar_t c[32]; if (!IsWindowVisible(w) || !GetWindowRect(w, &s.box) || s.box.right - s.box.left >= GetSystemMetrics(SM_CXSCREEN) || !GetClassNameW(w, c, 32) || wcscmp(c, L"#32770")) return TRUE;
  s.q = Question(); s.q.box = w; s.q.title = TextOf(w); s.press = false; s.plain = true; EnumChildWindows(w, Part, l); return !s.press;
}
static DWORD WINAPI Look(LPVOID p) { SetThreadDesktop(setupDesk); EnumDesktopWindows(setupDesk, Box, (LPARAM)p); return 0; }
static DWORD WINAPI Press(LPVOID p) { HWND b = (HWND)p; SetThreadDesktop(setupDesk); PostMessageW(GetParent(b), WM_COMMAND, MAKEWPARAM(GetDlgCtrlID(b), BN_CLICKED), (LPARAM)b); return 0; }
static void InThread(LPTHREAD_START_ROUTINE f, void* p) { HANDLE t = CreateThread(0, 0, f, p, 0, 0); if (t) { WaitForSingleObject(t, INFINITE); CloseHandle(t); } }
static int asking = 0;
static void Log(const Seen& n, int need) {   // X:\\JTCOS\\setup-log.txt: what Setup showed and when
  static W last; W l = L"need=" + std::to_wstring(need) + L" page=" + std::to_wstring(page) + (n.press ? L" [" + n.q.title + L"] plain=" + std::to_wstring(n.plain) + L" size=" + std::to_wstring(n.box.right - n.box.left) : W(L" nothing to press")); if (n.press) { for (auto& b : n.q.buttons) l += L" <" + b.second + L">"; l += L" " + n.q.text.substr(0, 300); }
  if (l == last) return; last = l; l = std::to_wstring(GetTickCount() / 1000) + L"s " + std::to_wstring(percent) + L"% " + l + L"\r\n"; std::string u(l.size() * 3 + 1, 0); int k = WideCharToMultiByte(CP_UTF8, 0, l.c_str(), (int)l.size(), &u[0], (int)u.size(), 0, 0);
  HANDLE h = CreateFileW(L"X:\\JTCOS\\setup-log.txt", FILE_APPEND_DATA, FILE_SHARE_READ, 0, OPEN_ALWAYS, 0, 0); if (h != INVALID_HANDLE_VALUE) { DWORD w; WriteFile(h, u.data(), k, &w, 0); CloseHandle(h); }
}
// 0 all is well, 1 Setup asks something that our page can show, 2 only its own window helps
static int NeedsPerson() {
  DWORD v = 0, n = sizeof v; bool have = !RegGetValueW(HKEY_LOCAL_MACHINE, L"SYSTEM\\Setup\\MoSetup\\Volatile", L"SetupProgress", RRF_RT_REG_DWORD, 0, &v, &n); int p = have ? (int)min(v, (DWORD)100) : 0;
  if (p != seen) { seen = p; changed = GetTickCount(); asking = 0; if (p > percent) percent = p; }
  Seen now; InThread(Look, &now); if (page == 5 && (!now.press || now.q.box != ask.box)) { page = 4; asking = 0; changed = GetTickCount(); }   // answered
  asking = now.press ? asking + 1 : 0; bool shows = now.plain && !now.q.text.empty() && !now.q.buttons.empty() && now.q.buttons.size() < 4; int need = 0;   // called once a second
  if (page == 5) need = 1;
  else if (now.press && shows && asking >= 3) { ask = now.q; need = 1; }
  else if (now.press && !shows && asking >= 60) need = 2;   // a whole page of Setup: it answers those by itself while it starts, on a slow PC that takes a while
  else if (GetTickCount() - changed > (percent ? 600000u : 180000u)) need = 2;
  Log(now, need); return need;
}
static void SetupLanguage(const std::string& l) { Launch(W(L"X:\\Windows\\System32\\wpeutil.exe SetMuiLanguage ") + W(l.begin(), l.end()), true, SW_HIDE); WriteAll(L"X:\\sources\\lang.ini", LangIni(l)); }   // Setup's own texts
static bool InstallTo() {   // the chosen drive or partition
  const W out = L"X:\\JTCOS\\autounattend.xml", in = media + (Sel("pc") == "lowend" ? L"autounattend-lowend.xml" : L"autounattend.xml"); std::string x; const Target& t = targets[target];
  if (!MakeAnswer(in, out) || !ReadAll(out, x) || !AddTarget(x, t.disk, t.part, t.erase) || !WriteAll(out, x)) return false;
  SetupLanguage(Narrow(langs[langSel].tag)); return Hidden(L"X:\\setup.exe /unattend:" + out);
}
static int StartSetup(bool chosen) {
  W cmd = L"X:\\setup.exe";
  if (chosen && !media.empty()) {
    CreateDirectoryW(L"X:\\JTCOS", 0); W out = L"X:\\JTCOS\\autounattend.xml", in = media + (Sel("pc") == "lowend" ? L"autounattend-lowend.xml" : L"autounattend.xml");
    if (MakeAnswer(in, out)) { cmd += L" /unattend:" + out; SetupLanguage(Narrow(langs[langSel].tag)); }
  }
  return (int)Launch(cmd, true);
}

static void Pick(int i) { langSel = i; lang = 0; for (auto& r : TextRows) if (!wcscmp(r.tag, langs[i].tag)) lang = r.row; }
static void Move(int d) { int n = (int)groups.size() + 1; focus = (focus + d + n) % n; }
static LRESULT CALLBACK Proc(HWND h, UINT m, WPARAM w, LPARAM l) {
  auto hit = [&](int x, int y) -> Hit* { for (auto& t : hits) if (t.r.Contains((float)x, (float)y)) return &t; return 0; };
  auto show = [&](int p) { page = p; focus = p == 2 ? max(0, target) : 0; hotG = hotC = -9; InvalidateRect(h, 0, 0); };
  auto windows = [&] { starting = true; InvalidateRect(h, 0, 0); UpdateWindow(h); DestroyWindow(h); };   // Windows' own disk page
  auto go = [&] {
    if (page == 0) { show(1); return; }
    if (page == 1) { FindTargets(media[0]); show(2); return; }
    if (page == 2 && (target < 0 || targets[target].erase)) { if (target >= 0) show(3); return; }
    if (page == 4) return;
    show(4); UpdateWindow(h); if (InstallTo()) SetTimer(h, 1, 1000, 0); else windows(); };
  auto answer = [&](int i) { if (i < 0 || i >= (int)ask.buttons.size()) return; InThread(Press, ask.buttons[i].first); asking = 0; };
  auto back1 = [&] { if (page == 1 ? langs.size() > 1 : page == 2 || page == 3) show(page - 1); };
  switch (m) {
  case WM_ERASEBKGND: return 1;
  case WM_PAINT: {
    PAINTSTRUCT ps; HDC dc = BeginPaint(h, &ps); RECT r; GetClientRect(h, &r);
    Bitmap bmp(max(1L, r.right), max(1L, r.bottom), PixelFormat32bppPARGB); { Graphics g(&bmp); Draw(g, r.right, r.bottom); }
    Graphics o(dc); o.DrawImage(&bmp, 0, 0, r.right, r.bottom); EndPaint(h, &ps); return 0; }
  case WM_MOUSEMOVE: { Hit* t = hit(GET_X_LPARAM(l), GET_Y_LPARAM(l)); int a = t ? t->g : -9, b = t ? t->c : -9; if (a != hotG || b != hotC) { hotG = a; hotC = b; InvalidateRect(h, 0, 0); } return 0; }
  case WM_LBUTTONDOWN: { Hit* t = hit(GET_X_LPARAM(l), GET_Y_LPARAM(l)); if (!t) return 0;
    if (t->g == -1) Pick(t->c); else if (t->g == -2) { go(); return 0; } else if (t->g == -3) { back1(); return 0; } else if (t->g == -4) { target = focus = t->c; } else if (t->g == -5) { windows(); return 0; } else if (t->g == -6) { answer(t->c); return 0; } else { groups[t->g].sel = t->c; focus = t->g; } InvalidateRect(h, 0, 0); return 0; }
  case WM_KEYDOWN: case WM_SYSKEYDOWN:
    if (w == VK_F10 && GetKeyState(VK_SHIFT) < 0) { Launch(L"X:\\Windows\\System32\\cmd.exe", false); return 0; }   // like Windows Setup
    if (w == VK_ESCAPE) { back1(); return 0; }
    if (page == 4) return 0;
    if (page == 5) { int n = (int)ask.buttons.size(); if (w == VK_RETURN) answer(focus); else if (w == VK_TAB || w == VK_LEFT || w == VK_RIGHT) { focus = focus < 0 ? 0 : (focus + (w == VK_LEFT ? n - 1 : 1)) % n; InvalidateRect(h, 0, 0); } return 0; }
    if (page == 3) { if (w == VK_RETURN) { if (focus) go(); else back1(); } else if (w == VK_TAB || w == VK_LEFT || w == VK_RIGHT) { focus = !focus; InvalidateRect(h, 0, 0); } return 0; }
    if (page == 2) { int n = (int)targets.size() + 2, d = w == VK_DOWN || (w == VK_TAB && GetKeyState(VK_SHIFT) >= 0) ? 1 : w == VK_UP || w == VK_TAB ? -1 : 0;
      if (d) { focus = (focus + d + n) % n; if (focus < n - 2 && w != VK_TAB) target = focus; } else if (w == VK_SPACE && focus < n - 2) target = focus; else if (w == VK_RETURN) { if (focus == n - 2) windows(); else go(); return 0; } else return DefWindowProcW(h, m, w, l);
      InvalidateRect(h, 0, 0); return 0; }
    if (page == 0 && w != VK_RETURN) {
      int n = (int)langs.size(), rows = (n + Cols - 1) / Cols, d = w == VK_DOWN || w == VK_TAB ? 1 : w == VK_UP ? -1 : w == VK_RIGHT ? rows : w == VK_LEFT ? -rows : 0;
      if (!d) return DefWindowProcW(h, m, w, l);
      if (langSel + d >= 0 && langSel + d < n) Pick(langSel + d); InvalidateRect(h, 0, 0); return 0;
    }
    if (w == VK_DOWN || (w == VK_TAB && GetKeyState(VK_SHIFT) >= 0)) Move(1); else if (w == VK_UP || w == VK_TAB) Move(-1);
    else if ((w == VK_RIGHT || w == VK_LEFT) && focus < (int)groups.size()) { Group& g = groups[focus]; int n = (int)g.c.size(); g.sel = (g.sel + ((w == VK_RIGHT) != Rtl() ? 1 : n - 1)) % n; }
    else if (w == VK_RETURN) { go(); return 0; }
    else return DefWindowProcW(h, m, w, l);
    InvalidateRect(h, 0, 0); return 0;
  case WM_TIMER: { int old = percent, was = page, need = NeedsPerson(); bool end = WaitForSingleObject(setupProc, 0) == WAIT_OBJECT_0;
    if (need == 1 && page == 4) { page = 5; focus = -1; hotG = hotC = -9; }
    if (percent != old || page != was) InvalidateRect(h, 0, 0);
    if (need == 2 || end) { KillTimer(h, 1); if (!end) SwitchDesktop(setupDesk); leaving = true; DestroyWindow(h); } return 0; }
  case WM_CLOSE: return 0;   // the only way on is Continue
  case WM_DESTROY: PostQuitMessage(0); return 0;
  }
  return DefWindowProcW(h, m, w, l);
}

// ---------------------------------------------------------------- "Install on this PC" (JTC OS Media Creation Tool)
// The tool starts Windows PE once from the PC's own drive. Only that boot.wim contains X:\JTCOS\direct.txt with a random code; the drive to install
// on has the same code in \JTCOS-install-here.txt, the files are in \JTCOSMedia of any drive. A normal USB stick never gets here.
static std::string Code(const W& p) { std::string t; if (!ReadAll(p, t)) return ""; while (!t.empty() && (unsigned char)t.back() <= 32) t.pop_back(); return t.size() >= 32 ? t : ""; }
static HWND Window(HINSTANCE inst) {
  WNDCLASSW c = {}; c.lpfnWndProc = Proc; c.hInstance = inst; c.hCursor = LoadCursor(0, IDC_ARROW); c.lpszClassName = L"JTCOSSetup"; RegisterClassW(&c);
  HWND h = CreateWindowExW(0, c.lpszClassName, L"JTC OS", WS_POPUP | WS_VISIBLE, 0, 0, GetSystemMetrics(SM_CXSCREEN), GetSystemMetrics(SM_CYSCREEN), 0, 0, inst, 0); SetForegroundWindow(h); return h;
}
static int InstallDirect(HINSTANCE inst, const std::string& code) {
  W files; int found = 0; DWORD disk = 0, part = 0;
  for (int i = 0; i < 60 && (files.empty() || !found); i++) { if (i) Sleep(500); files.clear(); found = 0;
    for (wchar_t d = L'C'; d <= L'Z'; d++) { if (d == L'X') continue; W r = W(1, d) + L":\\";
      if (Code(r + L"JTCOSMedia\\direct.txt") == code) files = r + L"JTCOSMedia\\";
      if (Code(r + L"JTCOS-install-here.txt") == code && Exists(r + L"Windows\\System32") && PartOf(d, disk, part)) found++; } }
  std::string x; const W out = L"X:\\JTCOS\\autounattend.xml"; bool ok = found == 1 && !files.empty() && ReadAll(files + L"direct.xml", x);
  if (ok) ok = AddTarget(x, disk, part, false) && WriteAll(out, x);
  if (!ok) { MessageBoxW(0, L"JTC OS can't be installed on this PC directly. Nothing was changed.\n\nThe PC restarts into your current Windows now.", L"JTC OS", MB_ICONWARNING); return 1; }   // the start from this file was for one time only
  std::string l; ReadAll(files + L"direct-language.txt", l); while (!l.empty() && (unsigned char)l.back() <= 32) l.pop_back(); for (int i = 0; i < (int)langs.size(); i++) if (Narrow(langs[i].tag) == l) { Pick(i); SetupLanguage(l); }
  page = 4; HWND h = Window(inst); UpdateWindow(h); W cmd = L"X:\\setup.exe /unattend:" + out;
  // Setup looks for \sources\install.* on every drive, so the folder gets a drive letter. (/installfrom would start the old Windows 10 Setup, which reports no progress.)
  for (wchar_t d = L'W'; d > L'C'; d--) if (GetDriveTypeW((W(1, d) + L":\\").c_str()) == DRIVE_NO_ROOT_DIR) { DefineDosDeviceW(0, (W(1, d) + L":").c_str(), (files + L"media").c_str()); break; }
  if (!Hidden(cmd)) { DestroyWindow(h); return (int)Launch(cmd, true); }
  SetTimer(h, 1, 1000, 0); MSG m; while (GetMessageW(&m, 0, 0, 0) > 0) { TranslateMessage(&m); DispatchMessageW(&m); }
  WaitForSingleObject(setupProc, INFINITE); return 0;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, LPWSTR, int) {
  int n; LPWSTR* a = CommandLineToArgvW(GetCommandLineW(), &n);
  if (n >= 4 && !wcscmp(a[1], L"--answer")) {
    for (int i = 4; i < n; i++) { std::string s; for (wchar_t* p = a[i]; *p; p++) s += (char)*p; size_t e = s.find('='); bool ok = false;
      for (auto& g : groups) if (e != std::string::npos && s.substr(0, e) == g.id) for (int c = 0; c < (int)g.c.size(); c++) if (s.substr(e + 1) == g.c[c].id) { g.sel = c; ok = true; }
      if (s.substr(0, e) == "language") for (int c = 0; c < (int)langs.size(); c++) if (s.substr(e + 1) == Narrow(langs[c].tag)) { langSel = c; ok = true; }
      if (s.substr(0, e) == "media") { media = a[i] + 6; ReadImages(media); ok = true; }
      if (!ok) return 2; }
    return MakeAnswer(a[2], a[3]) ? 0 : 1;
  }
  SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
  wchar_t self[MAX_PATH]; GetModuleFileNameW(0, self, MAX_PATH); W dir(self); dir.resize(dir.rfind(L'\\') + 1);
  GdiplusStartupInput gi; ULONG_PTR tok; GdiplusStartup(&tok, &gi, 0);
  fonts = new PrivateFontCollection; fonts->AddFontFile((dir + L"segoeui.ttf").c_str());   // Windows PE only has the bold and italic ones
  back = Image::FromFile((dir + L"setup.jpg").c_str());
  if (n >= 3 && a[1][0] == L'-') { targets = { { 0, 0, true, L"Samsung SSD 990 PRO 2TB  \u00b7  2.0 TB", L"Windows (1.6 TB)\u200e, Games (400 GB)\u200e" }, { 0, 3, false, L"Windows (1.6 TB)\u200e", L"" }, { 1, 0, true, L"WDC WD40EZAX-00C8UB0  \u00b7  4.0 TB", L"Photos (4.0 TB)\u200e" } }; target = 0; percent = 40; ask.title = L"Windows Setup"; ask.text = L"It looks like you started an upgrade and booted from installation media. If you want to continue with the upgrade, remove the media from your PC and click Yes. If you want to perform a clean installation instead, click No."; ask.buttons = { { 0, L"Yes" }, { 0, L"No" } }; }   // examples for pictures and --check
  if (n >= 5 && !wcscmp(a[1], L"--preview")) {
    int w = _wtoi(a[3]), h = _wtoi(a[4]); page = n > 5 ? _wtoi(a[5]) : 0; if (n > 6) for (int i = 0; i < (int)langs.size(); i++) if (!wcscmp(a[6], langs[i].tag)) Pick(i); Bitmap b(w, h, PixelFormat32bppARGB); { Graphics g(&b); Draw(g, w, h); }
    CLSID png; CLSIDFromString(L"{557CF406-1A04-11D3-9A73-0000F81EF32E}", &png); return b.Save(a[2], &png, 0) == Ok ? 0 : 1;
  }
  if (n >= 3 && !wcscmp(a[1], L"--check")) {
    std::string out; int bad = 0; report = new std::string; static const int size[][2] = { { 1024, 768 }, { 1280, 800 }, { 1920, 1080 } };
    auto known = [&](const T& t) { if (!t.en) return; for (auto x : Texts[0]) if (!wcscmp(x, t.en)) return; bad++; out += "not in texts.txt: "; for (const wchar_t* p = t.en; *p; p++) out += (char)*p; out += "\r\n"; };
    for (auto& G : groups) { known(G.name); known(G.info); if (strcmp(G.id, "browser")) for (auto& c : G.c) { known(c.name); known(c.info); } }
    for (auto t : { tTitle, tSub, tNext, tHint, tStart, tBack, tLang, tLangSub, tLangHint, tBlocked, tDisk, tDiskSub, tErase, tKeep, tMore, tNoDisk, tSure, tSureSub, tYes, tInst, tInstSub }) known(t);
    for (int i = 0; i < (int)langs.size(); i++) for (auto& z : size) for (int p = 0; p < 6; p++) { Pick(i); page = min(p, 4); starting = p == 5; report->clear(); Bitmap b(z[0], z[1], PixelFormat32bppARGB); { Graphics g(&b); Draw(g, z[0], z[1]); }
      if (!report->empty()) { if (report->find("TOO LONG") != std::string::npos) bad++; out += "[" + Narrow(langs[i].tag) + " " + std::to_string(z[0]) + "]\r\n" + *report; } }
    WriteAll(a[2], out + std::to_string(langs.size()) + " languages, " + std::to_string(bad) + " problems\r\n"); return bad ? 1 : 0;
  }
  // This program also replaces setup.exe on the stick and the ISO: started inside Windows, Setup would skip our scripts and leave a half-finished JTC OS
  if (GetSystemDirectoryW(self, MAX_PATH) && towupper(self[0]) != L'X') {
    wchar_t u[LOCALE_NAME_MAX_LENGTH] = L""; LCIDToLocaleName(MAKELCID(GetUserDefaultUILanguage(), SORT_DEFAULT), u, LOCALE_NAME_MAX_LENGTH, 0); int hit = -1;
    for (int k = 0; k < (int)langs.size() && hit < 0; k++) if (!_wcsicmp(u, langs[k].tag)) hit = k;
    for (int k = 0; k < (int)langs.size() && hit < 0; k++) if (!_wcsnicmp(u, langs[k].tag, 3)) hit = k;   // de-AT -> de-DE
    if (hit >= 0) Pick(hit);
    MessageBoxW(0, L(tBlocked), L"JTC OS", MB_ICONINFORMATION | MB_SETFOREGROUND | (Rtl() ? MB_RTLREADING | MB_RIGHT : 0)); return 1; }
  Launch(L"X:\\Windows\\System32\\wpeinit.exe", true, SW_HIDE);   // drives, network
  { std::string code = Code(L"X:\\JTCOS\\direct.txt"); if (!code.empty()) return InstallDirect(inst, code); }
  for (int i = 0; i < 40 && (media = FindMedia()).empty(); i++) Sleep(250);   // USB sticks need a moment
  ReadImages(media); { std::vector<Lng> have; for (auto& l : langs) if (!ImageOf(Narrow(l.tag)).empty()) have.push_back(l); langs = have; if (langs.size() == 1) { Pick(0); page = 1; } }   // a USB stick from the Media Creation Tool has one language
  bool chosen = false;
  if (!media.empty()) {   // without the JTC OS files there is nothing to choose: plain Windows Setup
    Window(inst);
    MSG m; while (GetMessageW(&m, 0, 0, 0) > 0) { TranslateMessage(&m); DispatchMessageW(&m); } chosen = true;
    if (leaving) { WaitForSingleObject(setupProc, INFINITE); return 0; }
  }
  return StartSetup(chosen);
}
