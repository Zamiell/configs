# Bring the VS Code window for a given WSL file path to the foreground.
# Windows blocks SetForegroundWindow from background processes, so send a
# synthetic Alt key press first to satisfy the foreground-lock rules.
param([string]$PathB64)
$path = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($PathB64))
$parts = $path.Split('/')

Add-Type @'
using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class Win {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  // Top-level VS Code windows, in Z-order (topmost first).
  public static List<KeyValuePair<IntPtr,string>> CodeWindows(HashSet<uint> codePids) {
    var r = new List<KeyValuePair<IntPtr,string>>();
    EnumWindows((h, l) => {
      if (!IsWindowVisible(h)) return true;
      uint pid; GetWindowThreadProcessId(h, out pid);
      if (!codePids.Contains(pid)) return true;
      var c = new StringBuilder(256); GetClassName(h, c, 256);
      if (c.ToString() != "Chrome_WidgetWin_1") return true;
      var t = new StringBuilder(1024); GetWindowText(h, t, 1024);
      if (t.Length > 0) r.Add(new KeyValuePair<IntPtr,string>(h, t.ToString()));
      return true;
    }, IntPtr.Zero);
    return r;
  }
}
'@

$pids = [Collections.Generic.HashSet[uint32]]::new()
Get-Process Code -ErrorAction SilentlyContinue | ForEach-Object { [void]$pids.Add([uint32]$_.Id) }
$wins = [Win]::CodeWindows($pids)
if (-not $wins) { Write-Error "No VS Code window found"; exit 1 }

# Titles vary with the window.title setting, but start with the folder or
# workspace name. Prefer a window whose name is a directory in the file path.
$target = $wins | Where-Object {
  $name = ($_.Value -replace ' \(Workspace\).*$', '' -replace ' \[WSL:.*$', '' -replace '^.* - ', '').Trim()
  $name -and $parts -contains $name
} | Select-Object -First 1
if (-not $target) { $target = $wins | Select-Object -First 1 }

$h = $target.Key
if ([Win]::IsIconic($h)) { [void][Win]::ShowWindow($h, 9) }
[Win]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
[Win]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
if (-not [Win]::SetForegroundWindow($h)) { Write-Error "SetForegroundWindow failed"; exit 1 }
