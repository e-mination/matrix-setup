# Matrix Setup

Green-on-black "Matrix" look for Windows tools, with one-click install and uninstall.

![icon](matrix.ico)

## What it changes

| Part | What it does |
|---|---|
| Command Prompt | Green text on a very dark background for the classic console **and** the Command Prompt profile in Windows Terminal (adds a `Matrix` colour scheme). |
| Notepad | Turns on Windows dark mode and sets the classic text-selection colour to black on silver. |
| Notepad++ | Installs and activates a Matrix theme (Consolas, green on black, black on silver selection). |
| UEStudio | Installs and activates a Matrix theme. |

No administrator rights are needed. Everything is per-user.

## Install (easiest)

1. Download `MatrixSetup.exe` from the [Releases](../../releases) page.
2. Run it. Windows may say "Windows protected your PC" because the file isn't signed: click **More info** → **Run anyway**.
3. Tick the parts you want (all four are ticked by default) and click Install.
4. Open a **new** Command Prompt tab / window to see the change.

Save your work first: Notepad, Notepad++ and UEStudio are closed while their settings are saved (Notepad++ and UEStudio are reopened).

## Uninstall

Settings → Apps → **Matrix Setup** → Uninstall. This puts the original look back for the parts that were installed. Start Menu → Matrix Setup also has *Apply Matrix*, *Undo Matrix* and *Uninstall* shortcuts.

## Without the installer

The `payload` folder is the same pack as plain scripts:

- `Apply-Matrix.cmd` / `Undo-Matrix.cmd` – all parts at once, or choose with `[C]`.
- `1 - Command Prompt`, `2 - Notepad (dark + selection)`, `3 - Notepad++`, `4 - UEStudio` – Apply and Undo for one app. Each folder has its own README.
- `_files` – the PowerShell scripts (`Apply-Matrix.ps1`, `Undo-Matrix.ps1`, `MatrixCommon.ps1`), `.reg` colour files and themes.

PowerShell can also be run directly: `powershell -ExecutionPolicy Bypass -File _files\Apply-Matrix.ps1 -Only Cmd` (values: `Cmd`, `Notepad`, `NotepadPlusPlus`, `UEStudio`).

A log is written to `%LOCALAPPDATA%\MatrixSetup\matrix.log`.

## Notes

- Windows Terminal: `settings.json` is backed up once as `settings.json.matrix-backup`. Undo removes only the Matrix scheme and the profile's `colorScheme`; your other Terminal settings are kept.
- The new Windows 11 Notepad follows dark mode when its App theme is "Use system setting". If it stays light, set Notepad → Settings → App theme → Dark. Its selection colour can't be changed.

## Build the installer

Requires [NSIS](https://nsis.sourceforge.io/) 3 (`makensis`, works on Windows or Linux):

```
makensis installer.nsi
```

`tests/test-wt-jsonc.ps1` tests the Windows Terminal settings logic (PowerShell 7).

## Licence

© LeChiffre. All rights reserved.
