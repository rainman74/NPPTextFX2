# NPPTextFX2

TextFX2 is a maintained fork of the classic TextFX plugin for Notepad++. It
provides many text transformations and editing helpers (case conversion, quote
conversion, sorting, indentation, wrapping, hex/Base64/UUdecode, column
editing, line hiding, and more).

The original TextFX project has been unmaintained since 2008. Notepad++ 8.4.3
started to block the old plugin build, so this fork was created to adapt the
source to current Notepad++/Scintilla and to provide both 32-bit and 64-bit
builds from one code base.

## Current version

Version 3.0.0 includes the first code-review and robustness pass over the
plugin:

- fixed Find/Replace buffer handling and wrap-around search
- fixed single-character selection handling for Mark Word and Indent Lines
- fixed several out-of-bounds reads and writes in processing helpers
- fixed 64-bit notification handling (`SCNotification` layout)
- moved shutdown cleanup out of `DllMain` into `NPPN_SHUTDOWN`
- hardened path construction and plugin configuration handling
- avoided the `fprintf` format-string issue in the (currently hidden) W3C
  validator command
- made line-up commands UTF-8 aware and added
  `Line up multiple lines by (|) Markdown table`, which keeps at least one
  space before every non-leading pipe (addresses issues #68 and #69)

## Requirements

- Windows
- Notepad++ 8.4.3 or newer
- 64-bit or 32-bit Notepad++ matching the plugin architecture

The tests in this repository are currently verified with Notepad++ 8.9.9
(x64 and x86).

## Installation

A Notepad++ plugin must be placed in a folder whose name is identical to the
DLL's base name.

1. Close Notepad++.
2. Download the archive matching your Notepad++ architecture:
   - `NppTextFX2.3.0.0.x64.zip` for 64-bit Notepad++
   - `NppTextFX2.3.0.0.x86.zip` for 32-bit Notepad++
3. Extract `NppTextFX.dll` to:
   - `<Notepad++>\plugins\NppTextFX\NppTextFX.dll`
4. Remove any older duplicate installation of TextFX (for example a
   `plugins\NppTextFX64` folder from an old manual setup), because the plugin
   refuses to load twice.
5. Start Notepad++.

Both release archives contain the DLL under the name `NppTextFX.dll`. The
download is still architecture-specific: use the x64 archive with 64-bit
Notepad++ and the x86 archive with 32-bit Notepad++.

The plugin stores its settings in Notepad++'s plugin configuration directory:

- portable/local Notepad++: `<Notepad++>\plugins\config\NppTextFX.ini`
- installed Notepad++: `%APPDATA%\Notepad++\plugins\Config\NppTextFX.ini`

## Lining up columns and Markdown tables

The **TextFX Edit** menu contains several ways to align columns:

- `Line up multiple lines by (,)` and `Line up multiple lines by (=)` for the
  common separators
- `Line up multiple lines by (|) Markdown table` for Markdown tables; the
  leading pipe is left at column 0 and every other pipe gets at least one
  space before it
- `Line up multiple lines by (Clipboard Character)` for any other single
  character: copy that character to the clipboard (exactly one character),
  select the lines and run the command

The line-up commands count UTF-8 characters by their display width, so
multibyte characters (for example a fullwidth comma) no longer shift the
columns.

## Changes from the original TextFX

- HTML Tidy support was removed.
- Obsolete/non-working menu entries were removed or hidden.
- The code was adapted to current Scintilla APIs and Notepad++.
- The 64-bit build is fully supported and shares the same feature set as the
  32-bit build.
- The 32-bit and 64-bit builds use the same source code and version resource.

## Building

Requirements:

- Visual Studio 2022 or 2026 with the "Desktop development with C++" workload
- Windows SDK

The project uses `$(DefaultPlatformToolset)`, so Visual Studio selects the
platform toolset that belongs to the installed Visual Studio version.

Build both architectures:

```powershell
.\TESTS\build-plugin.ps1 -Rebuild
```

Alternatively open `VC\TextFX.sln` or `VC\TextFX.vcxproj` in Visual Studio and
build the configurations `Release Unicode|Win32` and `Release Unicode|x64`.

Outputs:

- `VC\NppTextFX.dll` – 32-bit plugin
- `VC\NppTextFX64.dll` – 64-bit plugin

The release archives rename the x64 DLL to `NppTextFX.dll` so both
architectures use the same installation folder name.

## Tests

The repository contains GUI integration tests that start isolated portable
copies of Notepad++, load the built plugin and drive it through the Win32 API:

```powershell
.\TESTS\run-tests.ps1 -NotepadPlusPlusDir 'C:\Program Files\Notepad++'
```

To also run the complete suite against the 32-bit plugin, pass a 32-bit
Notepad++ directory:

```powershell
.\TESTS\run-tests.ps1 `
  -NotepadPlusPlusDir 'D:\Apps\Notepad++' `
  -NotepadPlusPlusX86Dir 'C:\Tools\Notepad++-x86'
```

See [TESTS/README.md](TESTS/README.md) for details.

## Credits and license

NppTextFX2 is based on TextFX by Chris Severance and is maintained by
rainman74. The original source for TextFX 0.25 (2008) is available from
<https://sourceforge.net/projects/npp-plugins/files/TextFX/>.

This project is licensed under the GNU General Public License v3. See
[LICENSE](LICENSE).
