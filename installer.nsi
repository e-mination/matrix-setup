; © LeChiffre. All rights reserved.
; Matrix Setup installer (NSIS, Modern UI 2). Per-user, no admin rights needed.
; It installs Elie's "Matrix Setup" theme pack and runs the pack's own PowerShell scripts, unchanged,
; once per selected component:  Apply-Matrix.ps1 -Only <Cmd|Notepad|NotepadPlusPlus|UEStudio>
; (the -Only switch is fully non-interactive: no menu, no prompt, no pause).
; Build:  makensis installer.nsi   ->  MatrixSetup.exe

Unicode true
!define APPNAME   "Matrix Setup"
!define APPVER    "1.1.0"
!define PUBLISHER "LeChiffre"
!define UNINSTKEY "Software\Microsoft\Windows\CurrentVersion\Uninstall\MatrixSetup"
!define APPKEY    "Software\MatrixSetup"

Name "${APPNAME}"
OutFile "MatrixSetup.exe"
RequestExecutionLevel user
InstallDir "$LOCALAPPDATA\MatrixSetup\app"
SetCompressor /SOLID lzma
BrandingText "LeChiffre - Matrix Setup"
ShowInstDetails show
ShowUninstDetails show

VIProductVersion "1.1.0.0"
VIAddVersionKey "ProductName" "${APPNAME}"
VIAddVersionKey "CompanyName" "${PUBLISHER}"
VIAddVersionKey "LegalCopyright" "© LeChiffre. All rights reserved."
VIAddVersionKey "FileDescription" "Matrix Setup installer"
VIAddVersionKey "FileVersion" "${APPVER}"
VIAddVersionKey "ProductVersion" "${APPVER}"

!include "MUI2.nsh"
!include "LogicLib.nsh"
!include "x64.nsh"
!include "Sections.nsh"

!define MUI_ICON   "matrix.ico"
!define MUI_UNICON "matrix.ico"
!define MUI_ABORTWARNING

!define MUI_WELCOMEPAGE_TITLE "Matrix Setup"
!define MUI_WELCOMEPAGE_TEXT "This puts the green-on-black Matrix look on Command Prompt, Notepad, Notepad++ and UEStudio. All four are selected by default.$\r$\n$\r$\nIMPORTANT: Notepad, Notepad++ and UEStudio are CLOSED while the look is applied (Notepad++ and UEStudio reopen if they were open). Unsaved work in them is lost, so save your work first.$\r$\n$\r$\nCommand Prompt is also updated in Windows Terminal (the Windows 11 default host). If the new Notepad stays light, open Settings > App theme and choose Dark or Use system setting.$\r$\n$\r$\nNo administrator rights are needed."
!define MUI_COMPONENTSPAGE_TEXT_TOP "All four are selected. Leave them ticked so each one is applied. Notepad, Notepad++ and UEStudio will be closed - save your work first. If an app is not installed, that step is skipped and the others still run."
!define MUI_FINISHPAGE_TITLE "Matrix look applied"
!define MUI_FINISHPAGE_TEXT "Done. Open a new Command Prompt tab (or a new Windows Terminal Command Prompt tab), Notepad, or Notepad++ to see it.$\r$\n$\r$\nIf Notepad is still light: Notepad > Settings > App theme > Dark or Use system setting.$\r$\n$\r$\nTo take it off again, use Start Menu > Matrix Setup > Undo Matrix, or uninstall Matrix Setup from Windows Settings > Apps.$\r$\n$\r$\nDetails are in %LOCALAPPDATA%\MatrixSetup\matrix.log"

!define MUI_UNCONFIRMPAGE_TEXT_TOP "Uninstalling puts the original look back for the components that were installed (Notepad, Notepad++ and UEStudio are closed while that happens - save your work first), then removes Matrix Setup. The log file matrix.log is kept."

!insertmacro MUI_PAGE_WELCOME
!insertmacro MUI_PAGE_COMPONENTS
!insertmacro MUI_PAGE_INSTFILES
!insertmacro MUI_PAGE_FINISH

!insertmacro MUI_UNPAGE_CONFIRM
!insertmacro MUI_UNPAGE_INSTFILES

!insertmacro MUI_LANGUAGE "English"

; Run one of the pack's PowerShell scripts for one component.
; 64-bit PowerShell is used on 64-bit Windows (same as running the .cmd files), so Program Files paths and the
; registry are seen exactly as the original scripts expect. nsExec keeps the window hidden and never waits for a key.
!macro RunMatrix SCRIPT KEY LABEL
  ${If} ${RunningX64}
    ${DisableX64FSRedirection}
  ${EndIf}
  DetailPrint "${LABEL}: running ${SCRIPT} -Only ${KEY}"
  nsExec::ExecToLog '"$WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "$INSTDIR\_files\${SCRIPT}" -Only ${KEY}'
  Pop $R0
  ${If} ${RunningX64}
    ${EnableX64FSRedirection}
  ${EndIf}
  ${If} $R0 == "0"
    DetailPrint "${LABEL}: finished"
  ${Else}
    DetailPrint "${LABEL}: finished with code $R0 (see matrix.log)"
  ${EndIf}
!macroend

Var Comps

; ---------------------------------------------------------------- sections
Section "Matrix files (required)" SecCore
  SectionIn RO
  SetOutPath "$INSTDIR"
  File /r "payload/*.*"
  WriteUninstaller "$INSTDIR\Uninstall.exe"
  File "/oname=$INSTDIR\matrix.ico" "matrix.ico"
SectionEnd

Section "Command Prompt" SecCmd
  !insertmacro RunMatrix "Apply-Matrix.ps1" "Cmd" "Command Prompt"
  WriteRegDWORD HKCU "${APPKEY}" "Cmd" 1
  StrCpy $Comps "$Comps Cmd"
SectionEnd

Section "Notepad (dark + selection)" SecNotepad
  !insertmacro RunMatrix "Apply-Matrix.ps1" "Notepad" "Notepad"
  WriteRegDWORD HKCU "${APPKEY}" "Notepad" 1
  StrCpy $Comps "$Comps Notepad"
SectionEnd

Section "Notepad++" SecNpp
  !insertmacro RunMatrix "Apply-Matrix.ps1" "NotepadPlusPlus" "Notepad++"
  WriteRegDWORD HKCU "${APPKEY}" "NotepadPlusPlus" 1
  StrCpy $Comps "$Comps NotepadPlusPlus"
SectionEnd

Section "UEStudio" SecUE
  !insertmacro RunMatrix "Apply-Matrix.ps1" "UEStudio" "UEStudio"
  WriteRegDWORD HKCU "${APPKEY}" "UEStudio" 1
  StrCpy $Comps "$Comps UEStudio"
SectionEnd

Section "-Register"
  ; what is installed (used by the uninstaller)
  WriteRegStr HKCU "${APPKEY}" "InstallDir" "$INSTDIR"
  WriteRegStr HKCU "${APPKEY}" "Components" "$Comps"

  ; Windows Settings > Apps entry (per user)
  WriteRegStr   HKCU "${UNINSTKEY}" "DisplayName" "${APPNAME}"
  WriteRegStr   HKCU "${UNINSTKEY}" "Publisher" "${PUBLISHER}"
  WriteRegStr   HKCU "${UNINSTKEY}" "DisplayVersion" "${APPVER}"
  WriteRegStr   HKCU "${UNINSTKEY}" "DisplayIcon" "$INSTDIR\matrix.ico"
  WriteRegStr   HKCU "${UNINSTKEY}" "InstallLocation" "$INSTDIR"
  WriteRegStr   HKCU "${UNINSTKEY}" "UninstallString" '"$INSTDIR\Uninstall.exe"'
  WriteRegStr   HKCU "${UNINSTKEY}" "QuietUninstallString" '"$INSTDIR\Uninstall.exe" /S'
  WriteRegDWORD HKCU "${UNINSTKEY}" "NoModify" 1
  WriteRegDWORD HKCU "${UNINSTKEY}" "NoRepair" 1
  WriteRegDWORD HKCU "${UNINSTKEY}" "EstimatedSize" 700

  ; Start Menu (current user)
  CreateDirectory "$SMPROGRAMS\Matrix Setup"
  CreateShortcut "$SMPROGRAMS\Matrix Setup\Apply Matrix.lnk" "$INSTDIR\Apply-Matrix.cmd" "" "$INSTDIR\matrix.ico" 0 SW_SHOWNORMAL "" "Put the Matrix look on"
  CreateShortcut "$SMPROGRAMS\Matrix Setup\Undo Matrix.lnk"  "$INSTDIR\Undo-Matrix.cmd"  "" "$INSTDIR\matrix.ico" 0 SW_SHOWNORMAL "" "Take the Matrix look off"
  CreateShortcut "$SMPROGRAMS\Matrix Setup\Uninstall Matrix Setup.lnk" "$INSTDIR\Uninstall.exe" "" "$INSTDIR\matrix.ico" 0
SectionEnd

; ---------------------------------------------------------------- descriptions
!insertmacro MUI_FUNCTION_DESCRIPTION_BEGIN
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCore}    "The theme files and scripts (installed to %LOCALAPPDATA%\MatrixSetup\app)."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecCmd}     "Command Prompt: green text (#00FF41) on a very dark background (#0C0C0C), including the Command Prompt profile in Windows Terminal."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecNotepad} "Windows dark mode on, and classic selection = black text on silver (#C0C0C0). The new Windows 11 Notepad follows its App theme (System/Dark). Its own selection colour cannot be changed. Open Notepad windows are closed."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecNpp}     "Notepad++: Matrix theme (Consolas, green on black) and black-on-silver selection. Notepad++ is closed and reopened if it was open."
  !insertmacro MUI_DESCRIPTION_TEXT ${SecUE}      "UEStudio: copies the Matrix theme and sets it as the active theme. UEStudio is closed and reopened if it was open."
!insertmacro MUI_FUNCTION_DESCRIPTION_END

; ---------------------------------------------------------------- install init: detect Notepad++ / UEStudio
Function .onInit
  StrCpy $Comps ""

  ; --- Notepad++ ---
  StrCpy $1 0
  SetRegView 64
  ReadRegStr $2 HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad++.exe" ""
  SetRegView 32
  ${If} $2 == ""
    ReadRegStr $2 HKLM "SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad++.exe" ""
  ${EndIf}
  ${If} $2 != ""
  ${AndIf} ${FileExists} "$2"
    StrCpy $1 1
  ${EndIf}
  ${If} ${FileExists} "$PROGRAMFILES64\Notepad++\notepad++.exe"
    StrCpy $1 1
  ${EndIf}
  ${If} ${FileExists} "$PROGRAMFILES32\Notepad++\notepad++.exe"
    StrCpy $1 1
  ${EndIf}
  ${If} ${FileExists} "$LOCALAPPDATA\Programs\Notepad++\notepad++.exe"
    StrCpy $1 1
  ${EndIf}
  ${If} $1 == 0
    SectionSetText ${SecNpp} "Notepad++ (not found now; skipped only if still missing)"
  ${EndIf}

  ; --- UEStudio ---
  StrCpy $1 0
  ${If} ${FileExists} "$PROGRAMFILES64\IDM Computer Solutions\UEStudio\UEStudio.exe"
    StrCpy $1 1
  ${EndIf}
  ${If} ${FileExists} "$PROGRAMFILES32\IDM Computer Solutions\UEStudio\UEStudio.exe"
    StrCpy $1 1
  ${EndIf}
  ${If} ${FileExists} "$APPDATA\IDMComp\UEStudio\*.*"
    StrCpy $1 1
  ${EndIf}
  ${If} $1 == 0
    SectionSetText ${SecUE} "UEStudio (not found now; skipped only if still missing)"
  ${EndIf}
FunctionEnd

; ---------------------------------------------------------------- uninstall
!macro UndoIfInstalled KEY LABEL
  ReadRegDWORD $R1 HKCU "${APPKEY}" "${KEY}"
  ${If} $R1 == 1
    !insertmacro RunMatrix "Undo-Matrix.ps1" "${KEY}" "${LABEL}"
  ${EndIf}
!macroend

Section "Uninstall"
  ; 1) put the original look back for every installed component (the scripts are still on disk here)
  !insertmacro UndoIfInstalled "Cmd" "Command Prompt"
  !insertmacro UndoIfInstalled "Notepad" "Notepad"
  !insertmacro UndoIfInstalled "NotepadPlusPlus" "Notepad++"
  !insertmacro UndoIfInstalled "UEStudio" "UEStudio"

  ; 2) shortcuts
  Delete "$SMPROGRAMS\Matrix Setup\Apply Matrix.lnk"
  Delete "$SMPROGRAMS\Matrix Setup\Undo Matrix.lnk"
  Delete "$SMPROGRAMS\Matrix Setup\Uninstall Matrix Setup.lnk"
  RMDir  "$SMPROGRAMS\Matrix Setup"

  ; 3) registry
  DeleteRegKey HKCU "${APPKEY}"
  DeleteRegKey HKCU "${UNINSTKEY}"

  ; 4) files: only the app folder. matrix.log in %LOCALAPPDATA%\MatrixSetup is left untouched.
  SetOutPath "$TEMP"
  RMDir /r "$INSTDIR"
  RMDir "$LOCALAPPDATA\MatrixSetup"   ; removed only if empty (it keeps the log, so normally stays)
SectionEnd
