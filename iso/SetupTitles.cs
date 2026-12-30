// Changes titles in Windows Setup's language files (MediaSetupUIMgr.dll.mui): "Installing Windows 11" -> "Installing JTC OS".
// Only titles. Product key, license and requirement texts are about Windows 11 and stay as they are.
using System; using System.Collections.Generic; using System.ComponentModel; using System.IO; using System.Runtime.InteropServices; using System.Text; using System.Text.RegularExpressions;
public static class SetupTitles {
  // installing, setup (2x), restarting setup, couldn't install, has failed, install (2x), select location, can't be installed on this drive/partition
  static readonly int[] Ids = { 170, 100, 57344, 192, 210, 141, 765, 912, 930, 952, 953 };
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibraryEx(string f, IntPtr h, uint fl);
  [DllImport("kernel32")] static extern bool FreeLibrary(IntPtr h);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindResourceEx(IntPtr m, IntPtr t, IntPtr n, ushort l);
  [DllImport("kernel32")] static extern IntPtr LoadResource(IntPtr m, IntPtr r);
  [DllImport("kernel32")] static extern IntPtr LockResource(IntPtr r);
  [DllImport("kernel32")] static extern int SizeofResource(IntPtr m, IntPtr r);
  delegate bool LangProc(IntPtr m, IntPtr t, IntPtr n, ushort l, IntPtr p);
  [DllImport("kernel32", CharSet = CharSet.Unicode)] static extern bool EnumResourceLanguages(IntPtr m, IntPtr t, IntPtr n, LangProc f, IntPtr p);
  // Returns the number of changed texts. UpdateResource refuses these files, so the texts are replaced in place: the new name must not be longer.
  public static int Patch(string file, string name) {
    var blocks = new Dictionary<int, List<int>>(); foreach (int id in Ids) { int b = id / 16 + 1; if (!blocks.ContainsKey(b)) blocks[b] = new List<int>(); blocks[b].Add(id % 16); }
    if (name.Length > 10) throw new ArgumentException("name is too long");
    var raw = File.ReadAllBytes(file); int changed = 0;
    IntPtr m = LoadLibraryEx(file, IntPtr.Zero, 2); if (m == IntPtr.Zero) throw new Win32Exception();   // as data only
    try {
      foreach (var b in blocks) {
        var langs = new List<ushort>(); EnumResourceLanguages(m, (IntPtr)6, (IntPtr)b.Key, (a, t, n, l, p) => { langs.Add(l); return true; }, IntPtr.Zero);
        foreach (ushort l in langs) {
          IntPtr r = FindResourceEx(m, (IntPtr)6, (IntPtr)b.Key, l); var d = new byte[SizeofResource(m, r)]; IntPtr at = LockResource(LoadResource(m, r)); Marshal.Copy(at, d, 0, d.Length);
          long pos = at.ToInt64() - (m.ToInt64() & ~3L);   // loaded as a plain file: address = place in the file
          for (int k = 0; k < d.Length; k++) if (raw[pos + k] != d[k]) throw new Exception("text not found in the file");
          var o = new MemoryStream(); int i = 0; bool any = false;
          for (int s = 0; s < 16; s++) {
            int c = BitConverter.ToUInt16(d, i) * 2; string x = Encoding.Unicode.GetString(d, i + 2, c); i += 2 + c;
            if (b.Value.Contains(s)) { string y = Regex.Replace(x, "Windows[ \u00a0]?11", name); if (y != x) { x = y; any = true; changed++; } }
            var e = Encoding.Unicode.GetBytes(x); o.Write(BitConverter.GetBytes((ushort)(e.Length / 2)), 0, 2); o.Write(e, 0, e.Length);
          }
          if (any) { var n = new byte[d.Length]; o.ToArray().CopyTo(n, 0); n.CopyTo(raw, pos); }   // rest stays zero
        }
      }
    } finally { FreeLibrary(m); }
    if (changed > 0) File.WriteAllBytes(file, raw);
    return changed;
  }
}
