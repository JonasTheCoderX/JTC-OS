// "JTC OS Settings" in the right-click menu of the desktop on Windows 11 (the classic menu uses the registry entry from Install.ps1).
// Loaded by Windows through the app package "JTCOS.Menu", see AppxManifest.xml. Build.ps1 compiles it.
#define WIN32_LEAN_AND_MEAN
#include <initguid.h>
#include <windows.h>
#include <servprov.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <knownfolders.h>
#include <shlwapi.h>
#include <shellapi.h>
#include <new>

// {2D0F4C1E-7B7A-4B0B-9C55-3E1A6F0C8D21}
static const GUID kClsid = {0x2d0f4c1e, 0x7b7a, 0x4b0b, {0x9c, 0x55, 0x3e, 0x1a, 0x6f, 0x0c, 0x8d, 0x21}};
static long g_refs; static HMODULE g_dll;

static void ExePath(wchar_t (&p)[MAX_PATH]) { GetModuleFileNameW(g_dll, p, MAX_PATH); PathRemoveFileSpecW(p); PathAppendW(p, L"JTCOSSettings.exe"); }

// Folder windows have the same kind of background: only the desktop itself gets the entry. Explorer tells through the "site" which folder it is
static bool IsDesktop(IUnknown *site) {
  IServiceProvider *sp = nullptr; IFolderView *view = nullptr; IShellItem *folder = nullptr; PWSTR a = nullptr, b = nullptr; bool same = true;   // unknown: show it
  if (site && SUCCEEDED(site->QueryInterface(IID_PPV_ARGS(&sp)))) {
    if (SUCCEEDED(sp->QueryService(SID_SFolderView, IID_PPV_ARGS(&view)))) {
      if (SUCCEEDED(view->GetFolder(IID_PPV_ARGS(&folder)))) {
        same = SUCCEEDED(folder->GetDisplayName(SIGDN_FILESYSPATH, &a)) && SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &b)) && !lstrcmpiW(a, b);
        CoTaskMemFree(a); CoTaskMemFree(b); folder->Release();
      }
      view->Release();
    }
    sp->Release();
  }
  return same;
}

struct Command : IExplorerCommand, IObjectWithSite {
  long refs = 1; IUnknown *site = nullptr;
  Command() { InterlockedIncrement(&g_refs); } virtual ~Command() { if (site) site->Release(); InterlockedDecrement(&g_refs); }
  STDMETHODIMP QueryInterface(REFIID r, void **o) override { if (r == IID_IUnknown || r == __uuidof(IExplorerCommand)) *o = static_cast<IExplorerCommand *>(this); else if (r == __uuidof(IObjectWithSite)) *o = static_cast<IObjectWithSite *>(this); else { *o = nullptr; return E_NOINTERFACE; } AddRef(); return S_OK; }
  STDMETHODIMP SetSite(IUnknown *s) override { if (s) s->AddRef(); if (site) site->Release(); site = s; return S_OK; }
  STDMETHODIMP GetSite(REFIID r, void **o) override { *o = nullptr; return site ? site->QueryInterface(r, o) : E_FAIL; }
  STDMETHODIMP_(ULONG) AddRef() override { return InterlockedIncrement(&refs); }
  STDMETHODIMP_(ULONG) Release() override { long n = InterlockedDecrement(&refs); if (!n) delete this; return n; }
  STDMETHODIMP GetTitle(IShellItemArray *, LPWSTR *s) override { return SHStrDupW(PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_GERMAN ? L"JTC OS-Einstellungen" : L"JTC OS Settings", s); }
  STDMETHODIMP GetIcon(IShellItemArray *, LPWSTR *s) override { wchar_t p[MAX_PATH]; ExePath(p); return SHStrDupW(p, s); }
  STDMETHODIMP GetToolTip(IShellItemArray *, LPWSTR *s) override { *s = nullptr; return E_NOTIMPL; }
  STDMETHODIMP GetCanonicalName(GUID *g) override { *g = kClsid; return S_OK; }
  STDMETHODIMP GetState(IShellItemArray *, BOOL, EXPCMDSTATE *s) override { *s = IsDesktop(site) ? ECS_ENABLED : ECS_HIDDEN; return S_OK; }
  STDMETHODIMP Invoke(IShellItemArray *, IBindCtx *) override { wchar_t p[MAX_PATH]; ExePath(p); return (INT_PTR)ShellExecuteW(nullptr, L"open", p, nullptr, nullptr, SW_SHOWNORMAL) > 32 ? S_OK : E_FAIL; }
  STDMETHODIMP GetFlags(EXPCMDFLAGS *f) override { *f = ECF_DEFAULT; return S_OK; }
  STDMETHODIMP EnumSubCommands(IEnumExplorerCommand **e) override { *e = nullptr; return E_NOTIMPL; }
};
struct Factory : IClassFactory {
  STDMETHODIMP QueryInterface(REFIID r, void **o) override { if (r == IID_IUnknown || r == IID_IClassFactory) { *o = this; return S_OK; } *o = nullptr; return E_NOINTERFACE; }
  STDMETHODIMP_(ULONG) AddRef() override { return 2; }
  STDMETHODIMP_(ULONG) Release() override { return 1; }
  STDMETHODIMP CreateInstance(IUnknown *outer, REFIID r, void **o) override { *o = nullptr; if (outer) return CLASS_E_NOAGGREGATION; auto c = new (std::nothrow) Command; if (!c) return E_OUTOFMEMORY; HRESULT h = c->QueryInterface(r, o); c->Release(); return h; }
  STDMETHODIMP LockServer(BOOL l) override { if (l) InterlockedIncrement(&g_refs); else InterlockedDecrement(&g_refs); return S_OK; }
};
static Factory g_factory;
STDAPI DllGetClassObject(REFCLSID c, REFIID r, void **o) { *o = nullptr; return c == kClsid ? g_factory.QueryInterface(r, o) : CLASS_E_CLASSNOTAVAILABLE; }
STDAPI DllCanUnloadNow() { return g_refs ? S_FALSE : S_OK; }
BOOL WINAPI DllMain(HINSTANCE h, DWORD why, LPVOID) { if (why == DLL_PROCESS_ATTACH) { g_dll = h; DisableThreadLibraryCalls(h); } return TRUE; }
