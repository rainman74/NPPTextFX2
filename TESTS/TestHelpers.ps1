# Win32 helpers for the NppTextFX2 GUI integration tests.
# These tests drive a real (isolated) Notepad++ process through the Win32 API.

Add-Type @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class W32 {
  public const uint WM_NULL = 0x0000;
  public const uint WM_SETTEXT = 0x000C;
  public const uint WM_CLOSE = 0x0010;
  public const uint WM_COMMAND = 0x0111;
  public const uint BM_GETCHECK = 0x00F0;
  public const uint BM_SETCHECK = 0x00F1;

  public const uint SCI_GETLENGTH = 2006;
  public const uint SCI_GETTEXTLENGTH = 2183;
  public const uint SCI_SETTEXT = 2181;
  public const uint SCI_GETTEXT = 2182;
  public const uint SCI_SETSEL = 2160;
  public const uint SCI_GETSELTEXT = 2161;
  public const uint SCI_GETCURRENTPOS = 2008;
  public const uint SCI_GETANCHOR = 2009;
  public const uint SCI_GETSELECTIONSTART = 2143;
  public const uint SCI_GETSELECTIONEND = 2145;
  public const uint SCI_GETCODEPAGE = 2137;
  public const uint SCI_GETLINECOUNT = 2154;
  public const uint SCI_GETLINEENDPOSITION = 2136;
  public const uint SCI_POSITIONFROMLINE = 2167;
  public const uint SCI_GETSELECTIONMODE = 2423;
  public const uint SCI_GETUSETABS = 2125;
  public const uint SCI_SETUSETABS = 2124;
  public const uint SCI_GETTABWIDTH = 2121;
  public const uint SCI_SETTABWIDTH = 2036;
  public const uint SCI_GETOVERTYPE = 2187;

  public delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);

  [DllImport("user32.dll")] public static extern IntPtr GetMenu(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetSubMenu(IntPtr hMenu, int nPos);
  [DllImport("user32.dll")] public static extern int GetMenuItemCount(IntPtr hMenu);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetMenuStringW(IntPtr hMenu, uint uIDItem, StringBuilder lpString, int cchMax, uint uFlag);
  [DllImport("user32.dll")] public static extern uint GetMenuItemID(IntPtr hMenu, int nPos);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern bool SetWindowTextW(IntPtr hWnd, string s);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowTextW(IntPtr hWnd, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassNameW(IntPtr hWnd, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
  [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hDlg, int nIDDlgItem);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr hWndParent, EnumProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc lpEnumFunc, IntPtr lParam);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
  [DllImport("user32.dll", SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out IntPtr lpdwResult);
  [DllImport("user32.dll")] public static extern IntPtr GetParent(IntPtr hWnd);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT rect);

  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr OpenProcess(uint access, bool inherit, int processId);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern IntPtr VirtualAllocEx(IntPtr hProcess, IntPtr address, UIntPtr size, uint allocationType, uint protect);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool VirtualFreeEx(IntPtr hProcess, IntPtr address, UIntPtr size, uint freeType);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool WriteProcessMemory(IntPtr hProcess, IntPtr baseAddress, byte[] buffer, UIntPtr size, out UIntPtr written);
  [DllImport("kernel32.dll", SetLastError=true)] public static extern bool ReadProcessMemory(IntPtr hProcess, IntPtr baseAddress, byte[] buffer, UIntPtr size, out UIntPtr read);
  [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr handle);

  // Custom messages (>= WM_USER) are not marshalled by Windows, so pointers passed
  // with them must point into the target process. These helpers allocate a remote
  // buffer, exchange the data and free it again.
  public static string SciGetTextRemote(IntPtr hProcess, IntPtr hSci) {
    int len = (int)SendMessage(hSci, SCI_GETLENGTH, IntPtr.Zero, IntPtr.Zero);
    if (len <= 0) return "";
    int bufSize = len + 1;
    IntPtr remote = VirtualAllocEx(hProcess, IntPtr.Zero, (UIntPtr)bufSize, 0x3000, 4);
    if (remote == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {
      SendMessage(hSci, SCI_GETTEXT, (IntPtr)bufSize, remote);
      byte[] bytes = new byte[len];
      UIntPtr n;
      if (!ReadProcessMemory(hProcess, remote, bytes, (UIntPtr)len, out n))
        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
      return Encoding.UTF8.GetString(bytes);
    } finally { VirtualFreeEx(hProcess, remote, UIntPtr.Zero, 0x8000); }
  }
  public static string QueryPluginConfigDir(IntPtr hProcess, IntPtr hNpp) {
    long len = SendMessage(hNpp, 2070, IntPtr.Zero, IntPtr.Zero).ToInt64(); // NPPM_GETPLUGINSCONFIGDIR
    if (len <= 0) return "";
    int chars = (int)len + 1;
    IntPtr remote = VirtualAllocEx(hProcess, IntPtr.Zero, (UIntPtr)(chars * 2), 0x3000, 4);
    if (remote == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {
      SendMessage(hNpp, 2070, (IntPtr)chars, remote);
      byte[] bytes = new byte[chars * 2];
      UIntPtr n;
      if (!ReadProcessMemory(hProcess, remote, bytes, (UIntPtr)bytes.Length, out n))
        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
      string s = Encoding.Unicode.GetString(bytes);
      int z = s.IndexOf('\0');
      return z >= 0 ? s.Substring(0, z) : s;
    } finally { VirtualFreeEx(hProcess, remote, UIntPtr.Zero, 0x8000); }
  }
  public static void SciSetTextRemote(IntPtr hProcess, IntPtr hSci, string s) {
    byte[] b = Encoding.UTF8.GetBytes(s);
    int size = b.Length + 1;
    IntPtr remote = VirtualAllocEx(hProcess, IntPtr.Zero, (UIntPtr)size, 0x3000, 4);
    if (remote == IntPtr.Zero) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    try {
      byte[] withNul = new byte[size];
      Buffer.BlockCopy(b, 0, withNul, 0, b.Length);
      UIntPtr n;
      if (!WriteProcessMemory(hProcess, remote, withNul, (UIntPtr)size, out n))
        throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
      SendMessage(hSci, SCI_SETTEXT, IntPtr.Zero, remote);
    } finally { VirtualFreeEx(hProcess, remote, UIntPtr.Zero, 0x8000); }
  }

  public static List<IntPtr> Children(IntPtr parent) {
    var l = new List<IntPtr>();
    EnumChildWindows(parent, (h, p) => { l.Add(h); return true; }, IntPtr.Zero);
    return l;
  }
  public static List<IntPtr> TopWindows(int processId) {
    var l = new List<IntPtr>();
    EnumWindows((h, p) => {
      uint wp;
      GetWindowThreadProcessId(h, out wp);
      if (wp == (uint)processId) l.Add(h);
      return true;
    }, IntPtr.Zero);
    return l;
  }
  public static string Text(IntPtr h) {
    var sb = new StringBuilder(1024);
    GetWindowTextW(h, sb, sb.Capacity);
    return sb.ToString();
  }
  public static string Class(IntPtr h) {
    var sb = new StringBuilder(256);
    GetClassNameW(h, sb, sb.Capacity);
    return sb.ToString();
  }
  public static string Norm(string s) {
    var sb = new StringBuilder();
    foreach (char c in s) if (c != '&') sb.Append(c);
    return sb.ToString().Trim();
  }
  public static uint FindMenuCommand(IntPtr hMenu, string wanted) {
    int n = GetMenuItemCount(hMenu);
    for (int i = 0; i < n; i++) {
      var sb = new StringBuilder(512);
      GetMenuStringW(hMenu, (uint)i, sb, sb.Capacity, 0x400);
      string s = Norm(sb.ToString());
      IntPtr sub = GetSubMenu(hMenu, i);
      if (sub != IntPtr.Zero) {
        uint r = FindMenuCommand(sub, wanted);
        if (r != 0) return r;
      } else if (string.Equals(s, wanted, StringComparison.OrdinalIgnoreCase)) {
        return GetMenuItemID(hMenu, i);
      }
    }
    return 0;
  }
  public static string DumpMenu(IntPtr hMenu, int depth) {
    var o = new StringBuilder();
    int n = GetMenuItemCount(hMenu);
    for (int i = 0; i < n; i++) {
      var sb = new StringBuilder(512);
      GetMenuStringW(hMenu, (uint)i, sb, sb.Capacity, 0x400);
      IntPtr sub = GetSubMenu(hMenu, i);
      o.Append(new string(' ', depth*2)).Append(sb.ToString()).Append(" id=").Append(GetMenuItemID(hMenu, i)).Append('\n');
      if (sub != IntPtr.Zero) o.Append(DumpMenu(sub, depth+1));
    }
    return o.ToString();
  }
  public static void SciSetSel(IntPtr h, int anchor, int current) {
    SendMessage(h, SCI_SETSEL, (IntPtr)anchor, (IntPtr)current);
  }
  public static long SciMsg(IntPtr h, uint msg) {
    return SendMessage(h, msg, IntPtr.Zero, IntPtr.Zero).ToInt64();
  }
  public static bool IsResponsive(IntPtr hWnd, uint timeoutMs) {
    IntPtr result;
    return SendMessageTimeout(hWnd, WM_NULL, IntPtr.Zero, IntPtr.Zero, 0x0002, timeoutMs, out result) != IntPtr.Zero;
  }
}
"@

function Get-PluginMenuCommand($npp, [string]$name) {
  $cmd = [W32]::FindMenuCommand([W32]::GetMenu($npp), $name)
  if (-not $cmd) { throw "Menu command not found: $name" }
  return [uint32]$cmd
}

function Get-SciEditor($npp) {
  $scis = [W32]::Children($npp) | Where-Object { [W32]::Class($_) -eq 'Scintilla' -and [W32]::IsWindowVisible($_) }
  if (-not $scis) { $scis = [W32]::Children($npp) | Where-Object { [W32]::Class($_) -eq 'Scintilla' } }
  if (-not $scis) { throw "No Scintilla window found" }
  return ($scis | Select-Object -First 1)
}

function Find-DialogWindow($procId, [string]$title, [int]$timeoutMs = 3000) {
  $deadline = (Get-Date).AddMilliseconds($timeoutMs)
  do {
    foreach ($w in [W32]::TopWindows($procId)) {
      if ([W32]::IsWindowVisible($w) -and [W32]::Class($w) -eq '#32770' -and [W32]::Text($w) -eq $title) { return $w }
    }
    Start-Sleep -Milliseconds 50
  } while ((Get-Date) -lt $deadline)
  return [IntPtr]::Zero
}

function Dismiss-TextFXMessageBoxes($procId) {
  foreach ($w in [W32]::TopWindows($procId)) {
    if ([W32]::IsWindowVisible($w) -and [W32]::Class($w) -eq '#32770') {
      $title = [W32]::Text($w)
      if ($title -like 'TextFX*') {
        [W32]::PostMessage($w, 0x0111, [IntPtr]1, [IntPtr]0) | Out-Null
      }
    }
  }
}

function Invoke-PluginCommand($npp, $procId, [string]$menuName, [switch]$ModalMessageBox, [switch]$Asynchronous) {
  $cmd = Get-PluginMenuCommand $npp $menuName
  if ($ModalMessageBox -or $Asynchronous) {
    # Commands that may open a modal message box must not be awaited with
    # SendMessage: this thread would be blocked until somebody closes the box.
    [W32]::PostMessage($npp, 0x0111, [IntPtr]$cmd, [IntPtr]0) | Out-Null
    Start-Sleep -Milliseconds 350
    if ($ModalMessageBox) {
      $deadline = (Get-Date).AddMilliseconds(2000)
      do {
        $box = [W32]::TopWindows($procId) | Where-Object { [W32]::IsWindowVisible($_) -and [W32]::Class($_) -eq '#32770' -and ([W32]::Text($_) -like 'TextFX*') }
        if ($box) {
          foreach ($b in $box) { [W32]::PostMessage($b, 0x0111, [IntPtr]1, [IntPtr]0) | Out-Null }
          break
        }
        Start-Sleep -Milliseconds 50
      } while ((Get-Date) -lt $deadline)
      Start-Sleep -Milliseconds 150
    } else {
      Dismiss-TextFXMessageBoxes $procId
      Start-Sleep -Milliseconds 100
    }
  } else {
    [W32]::SendMessage($npp, 0x0111, [IntPtr]$cmd, [IntPtr]0) | Out-Null
    Start-Sleep -Milliseconds 100
    Dismiss-TextFXMessageBoxes $procId
  }
}

function Wait-Until([scriptblock]$Condition, [int]$TimeoutMs = 2500, [int]$PollMs = 50) {
  $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
  do {
    if (& $Condition) { return $true }
    Start-Sleep -Milliseconds $PollMs
  } while ((Get-Date) -lt $deadline)
  return $false
}
