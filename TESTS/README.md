# NppTextFX2 tests

These are GUI integration tests for the Notepad++ plugin. They start isolated
Notepad++ copies in portable/local mode, load the DLL built from this
repository and drive Notepad++ through Win32 messages. Nothing in the normal
Notepad++ installation or its configuration is modified.

The tests require Windows PowerShell 5.1 (or PowerShell 7) and a real
Notepad++ installation. They do not need Visual Studio unless you want to build
the plugin first.

## Build

```powershell
.\TESTS\build-plugin.ps1 -Rebuild
```

Outputs:

- `VC\NppTextFX64.dll` – 64-bit plugin
- `VC\NppTextFX.dll` – 32-bit plugin

If MSBuild is not found automatically, pass its path:

```powershell
.\TESTS\build-plugin.ps1 -MSBuild 'C:\Program Files\Microsoft Visual Studio\2022\Community\MSBuild\Current\Bin\MSBuild.exe'
```

## Run the tests

```powershell
.\TESTS\run-tests.ps1 -NotepadPlusPlusDir 'C:\Program Files\Notepad++'
```

If an x86 Notepad++ directory is supplied, the same suite is also run against
the 32-bit plugin:

```powershell
.\TESTS\run-tests.ps1 `
  -NotepadPlusPlusDir 'D:\Apps\Notepad++' `
  -NotepadPlusPlusX86Dir 'C:\Tools\Notepad++-x86'
```

Without `-NotepadPlusPlusX86Dir` the 32-bit run is reported as skipped. A
32-bit Notepad++ can be downloaded from the official Notepad++ release page
(e.g. `npp.8.9.9.portable.zip`). The x64 build is tested automatically with the
x64 Notepad++ supplied via `-NotepadPlusPlusDir`.

Each test gets a fresh Notepad++ process and a fresh test file. The temporary
directory is removed afterwards; use `-KeepTemp` to keep it for debugging.

The suite checks:

- basic text transformations (case conversion)
- single-character selections with Mark Word and Indent Lines
- brace matching at document position 0
- Insert (Clipboard) through lines with a long `$offset$`
- Hide/Show sequence singlestep handling with and without a sequence
- sorting at a column when lines are shorter than the column
- UTF-8-aware line-up of Markdown tables with one-space cell padding
- Find/Replace with growing search and replacement buffers, Swap-FR and
  reopening the dialog (including long UTF-8 history entries)
- Find with Wrap enabled (must not hang and must wrap to the first occurrence)
- SCN_UPDATEUI handling via the BlockOverwrite setting
- Reindent, Line up and truncated UUdecode input
- graceful shutdown (`NPPN_SHUTDOWN`) writes the plugin INI file and exits

The tests use remote memory for Scintilla text/pointer messages because Windows
does not marshal pointers passed through messages in the `WM_USER` range.
