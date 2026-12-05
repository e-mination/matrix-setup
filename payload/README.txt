Matrix Setup
============

This folder puts on the green-on-black "Matrix" look, or takes it off
again.

To change everything at once, or to pick several apps, use the two files
at the top of this folder:

  Apply-Matrix.cmd    Put the Matrix look on
  Undo-Matrix.cmd     Take the Matrix look off

Each one asks [A] Run all  or  [C] Choose (Enter = all). If you choose,
type the numbers you want, e.g. 1,2,3 or 1 3. The window then shows what
it will change, and runs.

To change only one app, open its numbered folder and use the Apply and
Undo files there:

  1 - Command Prompt
  2 - Notepad (dark + selection)
  3 - Notepad++
  4 - UEStudio

Each of those folders has its own short README. Double-click a file to
run it. The window shows one short line per app. More detail is written
to a log file in this folder:

  %LOCALAPPDATA%\MatrixSetup\matrix.log

You do not need to run anything as Administrator.

Apply and Undo close the app they are changing (Notepad++, UEStudio,
and Notepad) so the setting can be saved, then reopen Notepad++ or
UEStudio if they were open. Unsaved work in an app that is closed is
not saved, so save first if you need it.

The other files used by these commands are kept in the _files folder,
which is hidden. You can leave that folder alone.

What the full Apply does
------------------------

- Command Prompt: green text (#00FF41) on a very dark background
  (#0C0C0C).
- Notepad: Windows dark mode is turned on, and selection is black text
  on silver (#C0C0C0). The selection colour also changes selection in
  other classic Windows programs, such as File Explorer when you
  rename a file, the Run box, and Registry Editor. .txt files keep
  the usual Windows Notepad (the new / tabbed app).
- Notepad++: the Matrix theme (Consolas, green on black) and the same
  black-on-silver selection as UEStudio. Install Notepad++ first if it
  is not already there.
- UEStudio: the Matrix theme is copied and set as the active theme.
  Install UEStudio first if you still use it.

What the full Undo does
-----------------------

- Command Prompt: back to the original colours from 30 Sep 2026.
- Windows selection colours: back to the original blue highlight and
  white text (no sign-out needed). Dark mode is left as it is.
- Notepad++: back to the default (white) theme.
- UEStudio: switched to the built-in Studio Dark theme.

Undo does not change the Windows accent colour or which app opens
.txt files.

What to do after a reformat
---------------------------

1. Install Windows and sign in as usual.
2. Install Notepad++ from https://notepad-plus-plus.org if you want it.
3. Install UEStudio if you still use it.
4. Copy this whole "Matrix Setup" folder back to your Desktop.
5. Double-click Apply-Matrix.cmd (or only the app folders you want).
6. Open a new Command Prompt, Notepad, or Notepad++ window to see it.

You can run Apply again later. It is safe to re-apply.

To preview a command without changing anything, open a Command Prompt
in this folder and run:

    powershell -ExecutionPolicy Bypass -File _files\Apply-Matrix.ps1 -DryRun
    powershell -ExecutionPolicy Bypass -File _files\Undo-Matrix.ps1 -DryRun

Add -Only Cmd, Notepad, NotepadPlusPlus, or UEStudio to preview just
one app.

Limits
------

- The Windows accent colour is not changed (that would also recolour
  Start, the taskbar, and title bars).
- Classic Command Prompt selection only inverts colours; that is left
  as it is.
- The system highlight (selection) change also affects other classic
  Windows apps. Use Undo-Matrix.cmd, or Undo-Notepad.cmd in folder 2,
  to put the original selection colour back.
