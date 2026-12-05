Windows Notepad (dark mode and selection)
=========================================

These two files change Windows dark mode and the system text-selection
colours. They do not change which app opens .txt files.

  Apply-Notepad.cmd    Turns on dark mode and sets selection to black
                       on silver. Selection colours also change other
                       classic Windows programs.
  Undo-Notepad.cmd     Puts the original blue highlight back. Dark
                       mode is left as it is.

Open Notepad windows are closed so the change can be saved. The Windows
accent colour is not changed.

You do not need Administrator rights.

The command window shows one short line. Details go to
%LOCALAPPDATA%\MatrixSetup\matrix.log.

To change everything at once, go up one folder and use Apply-Matrix.cmd
or Undo-Matrix.cmd.
