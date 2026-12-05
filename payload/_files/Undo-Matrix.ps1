# Undo-Matrix.ps1
# Undoes the Matrix look. Console output is one line per app.
# Details are written to %LOCALAPPDATA%\MatrixSetup\matrix.log.
# UEStudio is switched to the built-in Studio Dark theme.
# Does not change the Windows accent colour.

[CmdletBinding()]
param(
    [switch]$DryRun,
    [switch]$Menu,
    [ValidateSet('All','Cmd','Notepad','NotepadPlusPlus','UEStudio')]
    [string]$Only,
    [string]$Selection
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Root) { $Root = (Get-Location).Path }

. (Join-Path $Root "MatrixCommon.ps1")
Initialize-MatrixLog "Undo-Matrix"

function Should-Run([string]$Part) {
    return ($script:PartsToRun -contains $Part)
}


function Test-ProcessRunning([string]$Name) {
    return [bool](Get-Process -Name $Name -ErrorAction SilentlyContinue)
}

function Close-NotepadPlusPlusIfSafe {
    [void](Close-MatrixApp -ProcessNames @('notepad++') -Label 'Notepad++')
    return $true
}

function Get-NotepadPlusPlusExe {
    $candidates = @(
        "${env:ProgramFiles}\Notepad++\notepad++.exe",
        "${env:ProgramFiles(x86)}\Notepad++\notepad++.exe",
        "$env:LOCALAPPDATA\Programs\Notepad++\notepad++.exe"
    )
    $fromReg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad++.exe" -ErrorAction SilentlyContinue
    if ($fromReg -and $fromReg.'(default)') { $candidates = @($fromReg.'(default)') + $candidates }
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) { return $p }
    }
    $cmd = Get-Command "notepad++.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function Get-NotepadPlusPlusConfigRoot([string]$ExePath) {
    $installDir = Split-Path $ExePath
    if ($ExePath -and (Test-Path -LiteralPath (Join-Path $installDir "doLocalConf.xml"))) {
        return $installDir
    }
    return (Join-Path $env:APPDATA "Notepad++")
}

function Import-RegFile([string]$Path, [string]$Label) {
    if (-not (Test-Path -LiteralPath $Path)) {
        Write-Fail "$Label not found: $Path"
        return $false
    }
    if ($DryRun) {
        Write-Skip "Dry run: would import $Label ($Path)"
        return $true
    }
    $prev = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    $out = & reg.exe import $Path 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $prev
    if ($code -eq 0) {
        Write-Ok "Imported $Label"
        return $true
    }
    Write-Fail "Failed to import $Label : $out"
    return $false
}

function Set-SystemHighlightColors {
    param(
        [Parameter(Mandatory=$true)][int]$HilightR,
        [Parameter(Mandatory=$true)][int]$HilightG,
        [Parameter(Mandatory=$true)][int]$HilightB,
        [Parameter(Mandatory=$true)][int]$TextR,
        [Parameter(Mandatory=$true)][int]$TextG,
        [Parameter(Mandatory=$true)][int]$TextB
    )
    if (-not ("GrokSysColor" -as [type])) {
        Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class GrokSysColor {
    [DllImport("user32.dll")]
    public static extern bool SetSysColors(int cElements, int[] lpaElements, int[] lpaRgbValues);
    [DllImport("user32.dll", CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, IntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out IntPtr lpdwResult);
}
"@
    }
    $COLOR_HIGHLIGHT = 13
    $COLOR_HIGHLIGHTTEXT = 14
    $hilight = $HilightR -bor ($HilightG -shl 8) -bor ($HilightB -shl 16)
    $text = $TextR -bor ($TextG -shl 8) -bor ($TextB -shl 16)
    [void][GrokSysColor]::SetSysColors(2, [int[]]@($COLOR_HIGHLIGHT, $COLOR_HIGHLIGHTTEXT), [int[]]@($hilight, $text))
    $hwndBroadcast = [IntPtr]0xffff
    $WM_SETTINGCHANGE = 0x1A
    $SMTO_ABORTIFHUNG = 0x2
    $ignored = [IntPtr]::Zero
    [void][GrokSysColor]::SendMessageTimeout($hwndBroadcast, $WM_SETTINGCHANGE, [IntPtr]::Zero, "colors", $SMTO_ABORTIFHUNG, 1000, [ref]$ignored)
}


function Restore-NotepadPlusPlusDefault {
    $exe = Get-NotepadPlusPlusExe
    $configRoot = if ($exe) { Get-NotepadPlusPlusConfigRoot $exe } else { Join-Path $env:APPDATA "Notepad++" }
    if (-not (Test-Path -LiteralPath $configRoot)) {
        Write-Skip "Notepad++ settings folder not found; nothing to restore"
        return
    }
    $configPath = Join-Path $configRoot "config.xml"
    $stylersPath = Join-Path $configRoot "stylers.xml"
    $enableFg = Join-Path $configRoot "enableSelectFgColor.xml"
    $defaultStylers = Join-Path $Root "notepad++\stylers-default.xml"
    $liveBak = Join-Path $configRoot "stylers.xml.bak-before-matrix"
    $modelStylers = Join-Path (Split-Path $exe) "stylers.model.xml"

    if ($DryRun) {
        Write-Skip "Dry run: would restore the default Notepad++ colours in $configRoot"
        return
    }

    if (-not (Close-NotepadPlusPlusIfSafe)) { return }

    $stylersSrc = $null
    if (Test-Path -LiteralPath $defaultStylers) { $stylersSrc = $defaultStylers }
    elseif (Test-Path -LiteralPath $liveBak) { $stylersSrc = $liveBak }
    elseif ($exe -and (Test-Path -LiteralPath $modelStylers)) { $stylersSrc = $modelStylers }

    if ($stylersSrc) {
        Copy-Item -LiteralPath $stylersSrc -Destination $stylersPath -Force
        Write-Ok "Restored default Notepad++ colours from $(Split-Path $stylersSrc -Leaf)"
    } else {
        Write-Warn "Could not find a default stylers file to restore"
    }

    if (Test-Path -LiteralPath $enableFg) {
        Remove-Item -LiteralPath $enableFg -Force
        Write-Ok "Removed Notepad++ selection-text override"
    }

    if (Test-Path -LiteralPath $configPath) {
        $cfg = Get-Content -LiteralPath $configPath -Raw
        $cfg = [regex]::Replace($cfg, '(?m)^\s*<GUIConfig name="stylerTheme"[^/]*/>\s*\r?\n?', '')
        $cfg = [regex]::Replace($cfg, '(?s)<GUIConfig name="stylerTheme"[^>]*>.*?</GUIConfig>\s*', '')
        if ($cfg -match 'name="DarkMode"') {
            $cfg = [regex]::Replace($cfg, 'darkThemeName="[^"]*"', 'darkThemeName="DarkModeDefault.xml"')
            $cfg = [regex]::Replace($cfg, 'lightThemeName="[^"]*"', 'lightThemeName=""')
        }
        if ($cfg -match 'selectedTextForegroundSingleColor="') {
            $cfg = [regex]::Replace($cfg, 'selectedTextForegroundSingleColor="[^"]*"', 'selectedTextForegroundSingleColor="no"')
        }
        $utf8 = New-Object System.Text.UTF8Encoding $false
        [System.IO.File]::WriteAllText($configPath, $cfg, $utf8)
        Write-Ok "Set Notepad++ back to its default theme in $configPath"
    }
}

function Get-UEStudioExe {
    $candidates = @(
        "${env:ProgramFiles}\IDM Computer Solutions\UEStudio\UEStudio.exe",
        "${env:ProgramFiles(x86)}\IDM Computer Solutions\UEStudio\UEStudio.exe"
    )
    foreach ($p in $candidates) {
        if (Test-Path -LiteralPath $p) { return $p }
    }
    return $null
}

function Set-UEStudioUndoTheme {
    $appData = Join-Path $env:APPDATA "IDMComp\UEStudio"
    $iniPath = Join-Path $appData "ues.ini"
    $exe = Get-UEStudioExe
    if (-not $exe -and -not (Test-Path -LiteralPath $appData)) {
        Set-AppResult "SKIP" "not installed"
        return
    }
    $wasOpen = [bool](Get-Process -Name "UEStudio" -ErrorAction SilentlyContinue)
    if ($DryRun) {
        Write-Skip "Dry run: would close UEStudio if it is open and set the built-in Studio Dark theme"
        return
    }
    [void](Close-MatrixApp -ProcessNames @('UEStudio') -Label 'UEStudio')
    if (Test-Path -LiteralPath $iniPath) {
        [void](Set-UEStudioActiveTheme -ThemeValue "[DEFAULT]Studio Dark.ue-theme" -IniPath $iniPath)
        Write-Ok "Set UEStudio active theme to Studio Dark"
    } else {
        Write-Skip "ues.ini not found; nothing to restore"
    }
    Start-MatrixAppIfNeeded -Exe $exe -ProcessName 'UEStudio' -Label 'UEStudio' -WasOpen $wasOpen
}


$script:PartsToRun = Resolve-MatrixParts -Only $Only -OnlySpecified:$($PSBoundParameters.ContainsKey('Only')) -Menu:$Menu -Selection $Selection -ActionWord 'Undo'
if (-not $Menu) {
    $title = "Undo Matrix look"
    if ($DryRun) { $title = $title + " (dry run)" }
    Write-Host $title
    Write-Host ""
}

if (Should-Run 'Cmd') {
    Reset-AppResult
    Import-RegFile (Join-Path $Root "cmd\Original-Console.reg") "original Command Prompt colours" | Out-Null
    Undo-WindowsTerminalMatrix
    Write-App "Command Prompt"
}

if (Should-Run 'Notepad') {
    Reset-AppResult
    [void](Close-MatrixApp -ProcessNames @('notepad','Notepad') -Label 'Notepad')
    $hiReg = Join-Path $Root "notepad\Original-Highlight.reg"
    if (Import-RegFile $hiReg "original Windows selection colours") {
        if (-not $DryRun) {
            Set-SystemHighlightColors -HilightR 0 -HilightG 120 -HilightB 212 -TextR 255 -TextG 255 -TextB 255
            Write-Ok "Restored original selection colours now"
        }
    }
    Write-App "Notepad"
}

if (Should-Run 'NotepadPlusPlus') {
    Reset-AppResult
    $nppWasOpen = [bool](Get-Process -Name "notepad++" -ErrorAction SilentlyContinue)
    Restore-NotepadPlusPlusDefault
    Start-MatrixAppIfNeeded -Exe (Get-NotepadPlusPlusExe) -ProcessName 'notepad++' -Label 'Notepad++' -WasOpen $nppWasOpen
    Write-App "Notepad++"
}

if (Should-Run 'UEStudio') {
    Reset-AppResult
    Set-UEStudioUndoTheme
    Write-App "UEStudio"
}

Write-Host ""
Write-Host "Done."
