#requires -Version 5.1
<#
.SYNOPSIS
  GUI integration tests for the NppTextFX2 Notepad++ plugin.

.DESCRIPTION
  Starts isolated copies of Notepad++ (portable/local configuration), loads the
  plugin built from this repository and drives it through the Win32 API. The
  tests cover the memory-safety and Find/Replace fixes made for v3.0.0, plus a
  few regression checks for normal transformation commands.

  Every test creates its own Notepad++ process. The temporary Notepad++ copy is
  removed at the end unless -KeepTemp is given.

.PARAMETER NotepadPlusPlusDir
  Directory with an x64 notepad++.exe. Defaults to common install locations.

.PARAMETER NotepadPlusPlusX86Dir
  Optional directory with a 32-bit notepad++.exe. If supplied, the complete
  suite is also run against the x86 plugin.

.PARAMETER PluginX64 / PluginX86
  Paths to the plugin DLLs. Default: VC\NppTextFX64.dll / VC\NppTextFX.dll
#>
param(
  [string]$NotepadPlusPlusDir = '',
  [string]$NotepadPlusPlusX86Dir = '',
  [string]$PluginX64 = '',
  [string]$PluginX86 = '',
  [switch]$KeepTemp
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
. (Join-Path $PSScriptRoot 'TestHelpers.ps1')

if (-not $PluginX64) { $PluginX64 = Join-Path $repoRoot 'VC\NppTextFX64.dll' }
if (-not $PluginX86) { $PluginX86 = Join-Path $repoRoot 'VC\NppTextFX.dll' }

function Find-NotepadPlusPlus([string]$preferred) {
  $candidates = @()
  if ($preferred) { $candidates += $preferred }
  if ($env:NOTEPADPLUSPLUS_DIR) { $candidates += $env:NOTEPADPLUSPLUS_DIR }
  $candidates += @(
    (Join-Path $env:ProgramFiles 'Notepad++'),
    (Join-Path ${env:ProgramFiles(x86)} 'Notepad++'),
    'D:\Apps\Notepad++'
  )
  foreach ($c in $candidates) {
    if ($c -and (Test-Path (Join-Path $c 'notepad++.exe'))) { return (Resolve-Path $c).Path }
  }
  throw 'Notepad++ not found. Pass -NotepadPlusPlusDir.'
}

function New-IsolatedNotepadCopy([string]$sourceDir, [string]$destination, [string]$pluginDll) {
  if (Test-Path $destination) { Remove-Item -Recurse -Force $destination }
  Copy-Item -Recurse $sourceDir $destination
  # Portable/local configuration keeps all writes inside the test directory.
  $doLocal = Join-Path $destination 'doLocalConf.xml'
  if (-not (Test-Path $doLocal)) { Set-Content -Path $doLocal -Value '' -Encoding ascii }
  foreach ($f in 'config.xml', 'session.xml') {
    Remove-Item (Join-Path $destination $f) -Force -ErrorAction SilentlyContinue
  }
  $plugins = Join-Path $destination 'plugins'
  if (Test-Path $plugins) { Remove-Item -Recurse -Force $plugins }
  $pluginDir = Join-Path $plugins 'NppTextFX'
  New-Item -ItemType Directory -Force $pluginDir | Out-Null
  New-Item -ItemType Directory -Force (Join-Path $plugins 'config') | Out-Null
  Copy-Item $pluginDll (Join-Path $pluginDir 'NppTextFX.dll') -Force
}

$script:TestPassed = 0
$script:TestFailed = 0
$script:TestFailures = @()

function Assert-Equal($actual, $expected, [string]$what) {
  if ($actual -cne $expected) {
    $a = ("$actual" -replace "`r", '\r' -replace "`n", '\n')
    $e = ("$expected" -replace "`r", '\r' -replace "`n", '\n')
    $script:TestFailures += "${what}: expected [$e], got [$a]"
  }
}
function Assert-True($condition, [string]$what) {
  if (-not $condition) { $script:TestFailures += $what }
}
function Invoke-Test([string]$name, [scriptblock]$body) {
  $script:TestFailures = @()
  try { & $body } catch { $script:TestFailures += "Exception: $($_.Exception.Message)" }
  if ($script:TestFailures.Count -eq 0) {
    $script:TestPassed++
    Write-Host "PASS  $name" -ForegroundColor Green
  } else {
    $script:TestFailed++
    Write-Host "FAIL  $name" -ForegroundColor Red
    foreach ($f in $script:TestFailures) { Write-Host "      $f" -ForegroundColor Red }
  }
}

$script:NppCopy = $null
$script:TestFileCounter = 0

function Stop-TestNotepadProcesses {
  Get-Process notepad++ -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$script:NppCopy*" } |
    ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
}

function New-TestInstance {
  $script:TestFileCounter++
  $file = Join-Path $script:NppCopy ("test_{0:D2}_{1}.txt" -f $script:TestFileCounter, [guid]::NewGuid().ToString('N'))
  $lastError = ''
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    Stop-TestNotepadProcesses
    [IO.File]::WriteAllText($file, "placeholder`r`n")
    $p = Start-Process -FilePath (Join-Path $script:NppCopy 'notepad++.exe') -ArgumentList @('-multiInst', '-nosession', $file) -PassThru
    $deadline = (Get-Date).AddSeconds(20)
    do {
      Start-Sleep -Milliseconds 150
      $p.Refresh()
    } while ((Get-Date) -lt $deadline -and $p.MainWindowHandle -eq [IntPtr]::Zero)
    if ($p.MainWindowHandle -eq [IntPtr]::Zero) {
      $lastError = 'Notepad++ did not create its main window.'
      if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
      continue
    }
    $npp = $p.MainWindowHandle
    $deadline = (Get-Date).AddSeconds(15)
    do {
      Start-Sleep -Milliseconds 150
      $hasMenu = [W32]::FindMenuCommand([W32]::GetMenu($npp), 'UPPER CASE') -ne 0
    } while (-not $hasMenu -and (Get-Date) -lt $deadline)
    if (-not $hasMenu) {
      $lastError = 'NppTextFX plugin menu did not appear (plugin not loaded).'
      Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
      continue
    }
    $p.WaitForInputIdle(5000) | Out-Null
    $hProc = [W32]::OpenProcess(0x1F0FFF, $false, $p.Id)
    if ($hProc -eq [IntPtr]::Zero) {
      $lastError = "OpenProcess failed (Win32 error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))."
      Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
      continue
    }
    # Notepad++ creates several Scintilla controls while starting up and may
    # still be loading the command-line file. Wait until the visible editor
    # really contains the file we opened before touching it.
    $editor = [IntPtr]::Zero
    $ready = $false
    $deadline = (Get-Date).AddSeconds(15)
    do {
      Start-Sleep -Milliseconds 100
      $candidate = Get-SciEditor $npp
      if ($candidate -ne [IntPtr]::Zero) {
        try {
          if ([W32]::SciGetTextRemote($hProc, $candidate) -eq "placeholder`r`n") {
            $editor = $candidate
            $ready = $true
          }
        } catch { }
      }
    } while (-not $ready -and (Get-Date) -lt $deadline)
    if (-not $ready) {
      $lastError = 'The visible editor did not become ready with the test file content.'
      [W32]::CloseHandle($hProc) | Out-Null
      Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
      continue
    }
    Start-Sleep -Milliseconds 150
    return [pscustomobject]@{
      Process = $p; ProcessId = $p.Id; Handle = $npp; Editor = $editor
      ProcessHandle = $hProc; File = $file
    }
  }
  throw "Could not start a usable Notepad++ test instance after 3 attempts: $lastError"
}

function Close-TestInstance($inst, [switch]$Graceful) {
  if (-not $inst) { return }
  try {
    if (-not $inst.Process.HasExited) {
      if ($Graceful) {
        [W32]::PostMessage($inst.Handle, [W32]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
        if (-not $inst.Process.WaitForExit(10000)) {
          Stop-Process -Id $inst.ProcessId -Force -ErrorAction SilentlyContinue
        }
      } else {
        Stop-Process -Id $inst.ProcessId -Force -ErrorAction SilentlyContinue
        $inst.Process.WaitForExit(5000) | Out-Null
      }
    }
  } finally {
    if ($inst.ProcessHandle -and $inst.ProcessHandle -ne [IntPtr]::Zero) {
      [W32]::CloseHandle($inst.ProcessHandle) | Out-Null
      $inst.ProcessHandle = [IntPtr]::Zero
    }
  }
}

function Set-Document($inst, [string]$text) {
  [W32]::SciSetTextRemote($inst.ProcessHandle, $inst.Editor, $text)
}
function Get-Document($inst) {
  return [W32]::SciGetTextRemote($inst.ProcessHandle, $inst.Editor)
}
function Select-Range($inst, [int]$anchor, [int]$current) {
  [W32]::SciSetSel($inst.Editor, $anchor, $current)
}
function Invoke-EditorCommand($inst, [string]$menu, [switch]$ModalMessageBox, [switch]$Asynchronous) {
  Invoke-PluginCommand $inst.Handle $inst.ProcessId $menu -ModalMessageBox:$ModalMessageBox -Asynchronous:$Asynchronous
  if ($inst.Process.HasExited) { throw "Notepad++ exited after command '$menu'." }
}

function Test-PluginSuite([string]$label) {
  Write-Host "Running $label suite using $script:NppCopy" -ForegroundColor Cyan

  Invoke-Test 'UPPER CASE and lower case transforms' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "hello world`r`nsecond line`r`n"
      Select-Range $inst 0 29
      Invoke-EditorCommand $inst 'UPPER CASE'
      Assert-Equal (Get-Document $inst) "HELLO WORLD`r`nSECOND LINE`r`n" 'UPPER CASE result'
      Select-Range $inst 0 5
      Invoke-EditorCommand $inst 'lower case'
      Assert-Equal (Get-Document $inst) "hello WORLD`r`nSECOND LINE`r`n" 'lower case result'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'single-character selection with Mark Word or Find Forward' {
    $inst = New-TestInstance
    try {
      Set-Document $inst 'a b a'
      Select-Range $inst 0 1
      Invoke-EditorCommand $inst 'Mark Word or Find Forward'
      Assert-Equal ([W32]::SciMsg($inst.Editor, 2143)) 4 'selection start'
      Assert-Equal ([W32]::SciMsg($inst.Editor, 2145)) 5 'selection end'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'single-character selection with Indent lines' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "abc`r`ndef`r`n"
      [W32]::SendMessage($inst.Editor, 2124, [IntPtr]0, [IntPtr]0) | Out-Null # useTabs = false
      [W32]::SendMessage($inst.Editor, 2036, [IntPtr]4, [IntPtr]0) | Out-Null # tab width = 4
      Select-Range $inst 0 1
      Invoke-EditorCommand $inst 'Indent text sticky left margin'
      Assert-Equal (Get-Document $inst) "    abc`r`ndef`r`n" 'single-character selection must indent the line'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'brace matching with the caret at position 0' {
    $inst = New-TestInstance
    try {
      Set-Document $inst '{}'
      Select-Range $inst 0 0
      Invoke-EditorCommand $inst 'Find matching {([<Brace>])}'
      Assert-Equal ([W32]::SciMsg($inst.Editor, 2008)) 2 'caret after brace jump'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Insert (Clipboard) through lines with a long $offset$' {
    $inst = New-TestInstance
    $oldClipboard = Get-Clipboard -Raw -ErrorAction SilentlyContinue
    try {
      Set-Clipboard -Value '$40$X'
      Start-Sleep -Milliseconds 150
      Assert-Equal (Get-Clipboard -Raw) '$40$X' 'clipboard setup'
      Set-Document $inst "one`r`ntwo`r`nthree`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      $expected = "one$(' ' * 40)X`r`ntwo$(' ' * 40)X`r`nthree$(' ' * 40)X`r`n"
      Invoke-EditorCommand $inst 'Insert (Clipboard) through lines' -Asynchronous
      $ok = Wait-Until { (Get-Document $inst) -eq $expected } 2500
      Assert-True $ok 'inserted text did not appear'
      Assert-Equal (Get-Document $inst) $expected 'inserted text'
    } finally {
      Close-TestInstance $inst
      if ($null -ne $oldClipboard) { Set-Clipboard -Value $oldClipboard -ErrorAction SilentlyContinue }
    }
  }

  Invoke-Test 'singlestep next without a sequence shows a message instead of crashing' {
    $inst = New-TestInstance
    try {
      Invoke-EditorCommand $inst 'Hide/Show sequence singlestep next' -ModalMessageBox
      Assert-True (-not $inst.Process.HasExited) 'Notepad++ must still be running'
      Assert-True ([W32]::IsResponsive($inst.Handle, 1000)) 'Notepad++ must be responsive'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Sort lines at column with short lines' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "bbx`r`nb`r`naaz`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 2 $len
      Invoke-EditorCommand $inst 'Sort lines case sensitive (at column)'
      Assert-Equal (Get-Document $inst) "b`r`nbbx`r`naaz`r`n" 'sort by column 2'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Find/Replace grows search and replace buffers and survives long history' {
    $inst = New-TestInstance
    try {
      $needle = 'needlesuperlongfindstring'
      $doc = "a $needle x $needle"
      Set-Document $inst $doc
      Select-Range $inst 0 0
      Invoke-EditorCommand $inst 'Find/Replace'
      $dlg = Find-DialogWindow $inst.ProcessId 'Find/Replace' 5000
      Assert-True ($dlg -ne [IntPtr]::Zero) 'Find/Replace dialog did not open'
      if ($dlg -eq [IntPtr]::Zero) { return }
      $findEdit = [W32]::GetDlgItem($dlg, 0x480)
      $replEdit = [W32]::GetDlgItem($dlg, 0x481)
      [W32]::SciSetTextRemote($inst.ProcessHandle, $findEdit, $needle)
      # Click Find (IDOK)
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]1, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { [W32]::SciMsg($inst.Editor, 2143) -eq 2 -and [W32]::SciMsg($inst.Editor, 2145) -eq (2 + $needle.Length) } 2500
      Assert-True $ok 'first Find did not select the match'
      # Replace with a short value (replace buffer is allocated for the first time)
      [W32]::SciSetTextRemote($inst.ProcessHandle, $replEdit, 'R')
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]0x400, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { (Get-Document $inst) -eq "a R x $needle" } 2500
      Assert-Equal (Get-Document $inst) "a R x $needle" 'replace with short text'
      Assert-True $ok 'replace-and-find did not advance'
      # Replace with a much longer value (replace buffer grows)
      [W32]::SciSetTextRemote($inst.ProcessHandle, $replEdit, 'LONGREPLACEMENT')
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]0x400, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { (Get-Document $inst) -eq 'a R x LONGREPLACEMENT' } 2500
      Assert-Equal (Get-Document $inst) 'a R x LONGREPLACEMENT' 'replace with long text'
      Assert-True $ok 'long replacement failed'
      # Swap the two edit texts and check both controls
      [W32]::SciSetTextRemote($inst.ProcessHandle, $findEdit, 'AAA')
      [W32]::SciSetTextRemote($inst.ProcessHandle, $replEdit, 'BBB')
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]0x404, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { ([W32]::SciGetTextRemote($inst.ProcessHandle, $findEdit) -eq 'BBB') -and ([W32]::SciGetTextRemote($inst.ProcessHandle, $replEdit) -eq 'AAA') } 2000
      Assert-True $ok 'Swap-FR did not swap the edit texts'
      # Close and reopen the dialog: history loading for the long UTF-8 find text
      [W32]::PostMessage($dlg, [W32]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
      Start-Sleep -Milliseconds 300
      Assert-True (-not [W32]::IsWindow($dlg)) 'Find/Replace dialog did not close'
      Invoke-EditorCommand $inst 'Find/Replace'
      $dlg2 = Find-DialogWindow $inst.ProcessId 'Find/Replace' 5000
      Assert-True ($dlg2 -ne [IntPtr]::Zero) 'Find/Replace dialog could not be reopened'
      if ($dlg2 -ne [IntPtr]::Zero) {
        [W32]::PostMessage($dlg2, [W32]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
        Start-Sleep -Milliseconds 200
      }
      Assert-True (-not $inst.Process.HasExited) 'Notepad++ must still be running'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Find with Wrap does not hang and wraps to the first occurrence' {
    $inst = New-TestInstance
    try {
      Set-Document $inst 'needle middle needle end'
      Select-Range $inst 8 8
      Invoke-EditorCommand $inst 'Find/Replace'
      $dlg = Find-DialogWindow $inst.ProcessId 'Find/Replace' 5000
      Assert-True ($dlg -ne [IntPtr]::Zero) 'Find/Replace dialog did not open'
      if ($dlg -eq [IntPtr]::Zero) { return }
      $findEdit = [W32]::GetDlgItem($dlg, 0x480)
      $wrap = [W32]::GetDlgItem($dlg, 0x416)
      Assert-Equal ([W32]::SendMessage($wrap, 0x00F0, [IntPtr]::Zero, [IntPtr]::Zero).ToInt64()) 1 'Wrap checkbox must be checked'
      [W32]::SciSetTextRemote($inst.ProcessHandle, $findEdit, 'needle')
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]1, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { [W32]::SciMsg($inst.Editor, 2143) -eq 14 -and [W32]::SciMsg($inst.Editor, 2145) -eq 20 } 2500
      Assert-True $ok 'first Find did not find the second needle'
      [W32]::PostMessage($dlg, [W32]::WM_COMMAND, [IntPtr]1, [IntPtr]::Zero) | Out-Null
      $ok = Wait-Until { [W32]::SciMsg($inst.Editor, 2143) -eq 0 -and [W32]::SciMsg($inst.Editor, 2145) -eq 6 } 3000
      Assert-True $ok 'second Find did not wrap to the first needle'
      Assert-True (-not $inst.Process.HasExited -and [W32]::IsResponsive($inst.Handle, 1000)) 'Notepad++ hung after wrapped Find'
      if ([W32]::IsWindow($dlg)) { [W32]::PostMessage($dlg, [W32]::WM_CLOSE, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null; Start-Sleep -Milliseconds 200 }
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'BlockOverwrite reacts to SCN_UPDATEUI' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "abc`r`ndef`r`n"
      Invoke-EditorCommand $inst '+Cancel Overwrite Mode moving from current line'
      # Move to line 1 and enable overtype; the plugin should clear it via SCN_UPDATEUI.
      Select-Range $inst 5 5
      [W32]::SendMessage($inst.Editor, 2186, [IntPtr]1, [IntPtr]0) | Out-Null # SCI_SETOVERTYPE
      Select-Range $inst 0 0
      $ok = Wait-Until { [W32]::SciMsg($inst.Editor, 2187) -eq 0 } 2000
      Assert-True $ok 'overtype mode was not cleared by SCN_UPDATEUI'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Select as Hide/Show sequence and singlestep next' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "+*`r`n"
      Select-Range $inst 0 2
      Invoke-EditorCommand $inst 'Select as Hide/Show sequence'
      Assert-True (-not $inst.Process.HasExited) 'Select as Hide/Show sequence crashed'
      Invoke-EditorCommand $inst 'Hide/Show sequence singlestep next'
      Assert-True (-not $inst.Process.HasExited -and [W32]::IsResponsive($inst.Handle, 1000)) 'singlestep next crashed or hung'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Line up Markdown table with UTF-8 cells and padding' {
    $inst = New-TestInstance
    try {
      $fullwidthComma = [string][char]0xFF0C
      Set-Document $inst ("a${fullwidthComma}b|c`r`nxy|d`r`n")
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      Invoke-EditorCommand $inst 'Line up multiple lines by (|) Markdown table'
      Assert-Equal (Get-Document $inst) ("a${fullwidthComma}b |c`r`nxy   |d`r`n") 'UTF-8 width and one-space padding'
      # Leading pipes must stay at column 0 while later pipes get padding.
      Set-Document $inst "|a|b|`r`n|xy|z|`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      Invoke-EditorCommand $inst 'Line up multiple lines by (|) Markdown table'
      Assert-Equal (Get-Document $inst) "|a  |b |`r`n|xy |z |`r`n" 'Markdown table padding'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'Reindent C++ code, Line up comma and UUdecode edge cases' {
    $inst = New-TestInstance
    try {
      Set-Document $inst "`r`n{`r`nint x;`r`n}`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      Invoke-EditorCommand $inst 'Reindent C++ code'
      Assert-True (-not $inst.Process.HasExited) 'Reindent crashed'
      # Line up by comma with a comma in column 0 of the first line
      Set-Document $inst ",x`r`na,b`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      Invoke-EditorCommand $inst 'Line up multiple lines by (,)'
      Assert-True (-not $inst.Process.HasExited) 'Line up crashed'
      # Truncated UUencoded line (length byte says 45, only 3 data chars)
      Set-Document $inst "M`r`nabc`r`n"
      $len = [int][W32]::SciMsg($inst.Editor, 2006)
      Select-Range $inst 0 $len
      Invoke-EditorCommand $inst 'UUdecode'
      Assert-True (-not $inst.Process.HasExited) 'UUdecode crashed'
    } finally { Close-TestInstance $inst }
  }

  Invoke-Test 'graceful shutdown runs NPPN_SHUTDOWN cleanup and writes settings' {
    $inst = New-TestInstance
    $iniPath = Join-Path $script:NppCopy 'plugins\config\NppTextFX.ini'
    Remove-Item $iniPath -Force -ErrorAction SilentlyContinue
    try {
      Close-TestInstance $inst -Graceful
      Assert-True $inst.Process.HasExited 'Notepad++ did not exit on WM_CLOSE'
      Assert-True (Test-Path $iniPath) 'NppTextFX.ini was not written during shutdown'
      if (Test-Path $iniPath) {
        $ini = Get-Content $iniPath -Raw
        Assert-True ($ini -match '\[Settings\]') 'settings section missing in NppTextFX.ini'
      }
    } finally { Close-TestInstance $inst }
  }
}

$script:RunRoot = Join-Path $env:TEMP ('NppTextFX2_TESTS_' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force $script:RunRoot | Out-Null
$oldClipboard = Get-Clipboard -Raw -ErrorAction SilentlyContinue
try {
  if (-not (Test-Path $PluginX64)) { throw "Missing plugin DLL: $PluginX64" }
  $x64Source = Find-NotepadPlusPlus $NotepadPlusPlusDir
  $script:NppCopy = Join-Path $script:RunRoot 'Notepad++'
  New-IsolatedNotepadCopy $x64Source $script:NppCopy $PluginX64
  Test-PluginSuite 'x64'
  if ($NotepadPlusPlusX86Dir -or $env:NOTEPADPLUSPLUS_X86_DIR) {
    if (-not $NotepadPlusPlusX86Dir) { $NotepadPlusPlusX86Dir = $env:NOTEPADPLUSPLUS_X86_DIR }
    if (-not (Test-Path $PluginX86)) { throw "Missing x86 plugin DLL: $PluginX86" }
    $script:NppCopy = Join-Path $script:RunRoot 'Notepad++_x86'
    New-IsolatedNotepadCopy (Find-NotepadPlusPlus $NotepadPlusPlusX86Dir) $script:NppCopy $PluginX86
    Test-PluginSuite 'x86'
  } else {
    Write-Host 'SKIP  x86 tests (pass -NotepadPlusPlusX86Dir to enable them)' -ForegroundColor Yellow
  }
} finally {
  Get-Process notepad++ -ErrorAction SilentlyContinue | Where-Object { $_.Path -like "$script:NppCopy*" -or $_.Path -like "$script:RunRoot*" } | ForEach-Object {
    Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue
  }
  if ($null -ne $oldClipboard) { Set-Clipboard -Value $oldClipboard -ErrorAction SilentlyContinue }
  if (-not $KeepTemp -and (Test-Path $script:RunRoot)) {
    Remove-Item -Recurse -Force $script:RunRoot -ErrorAction SilentlyContinue
  } elseif ($KeepTemp) {
    Write-Host "Kept temporary test directory: $script:RunRoot"
  }
}

Write-Host ''
Write-Host "Tests passed: $($script:TestPassed), failed: $($script:TestFailed)"
if ($script:TestFailed -gt 0) { exit 1 } else { exit 0 }
