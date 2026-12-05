# Apply-Matrix.ps1
# Applies the Matrix (green on black) look. Console output is one line per app.
# Details are written to %LOCALAPPDATA%\MatrixSetup\matrix.log.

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
Initialize-MatrixLog "Apply-Matrix"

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

function Get-NotepadPlusPlusConfigRoot([string]$ExePath) {
    $installDir = Split-Path $ExePath
    if (Test-Path -LiteralPath (Join-Path $installDir "doLocalConf.xml")) {
        return $installDir
    }
    return (Join-Path $env:APPDATA "Notepad++")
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

function Set-NotepadPlusPlusMatrix {
    $themeSrc = Join-Path $Root "notepad++\Matrix.xml"
    if (-not (Test-Path -LiteralPath $themeSrc)) {
        Write-Fail "Missing $themeSrc"
        return
    }

    $exe = Get-NotepadPlusPlusExe
    if (-not $exe) {
        Write-Skip "Notepad++ is not installed"
        Set-AppResult "SKIP" "not installed"
        return
    }

    $configRoot = Get-NotepadPlusPlusConfigRoot $exe
    $themesDir = Join-Path $configRoot "themes"
    $themeDest = Join-Path $themesDir "Matrix.xml"
    $configPath = Join-Path $configRoot "config.xml"
    $stylersPath = Join-Path $configRoot "stylers.xml"

    if ($DryRun) {
        Write-Skip "Dry run: would install Matrix.xml into $themesDir, set it as the current theme in $configPath, and copy it over stylers.xml"
        return
    }

    if (-not (Close-NotepadPlusPlusIfSafe)) { return }

    if (-not (Test-Path -LiteralPath $themesDir)) {
        New-Item -ItemType Directory -Path $themesDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $themeSrc -Destination $themeDest -Force
    Write-Ok "Copied Notepad++ theme to $themeDest"


    # If Notepad++ has never been launched, start it once so it creates config.xml, then close it.
    if (-not (Test-Path -LiteralPath $configPath)) {
        Write-Info "  Notepad++ has no config yet. Starting it once to create one..."
        if (-not (Test-Path -LiteralPath $configRoot)) {
            New-Item -ItemType Directory -Path $configRoot -Force | Out-Null
        }
        $boot = Start-Process -FilePath $exe -ArgumentList "-nosession" -PassThru
        $deadline = (Get-Date).AddSeconds(25)
        while (-not (Test-Path -LiteralPath $configPath) -and (Get-Date) -lt $deadline) {
            Start-Sleep -Milliseconds 300
        }
        Start-Sleep -Milliseconds 800
        if ($boot -and -not $boot.HasExited) {
            Stop-Process -Id $boot.Id -Force -ErrorAction SilentlyContinue
        }
        # Also close any other n++ process this start may have attached to
        if (-not (Close-NotepadPlusPlusIfSafe)) { return }
        if (-not (Test-Path -LiteralPath $configPath)) {
            Write-Fail "Notepad++ did not create $configPath. Open Notepad++ once, close it, then run this again."
            return
        }
        Write-Ok "Created a first Notepad++ config"
    }

    # stylers.xml is the live colour file Notepad++ actually displays
    if (Test-Path -LiteralPath $stylersPath) {
        $stylersBak = Join-Path $configRoot "stylers.xml.bak-before-matrix"
        if (-not (Test-Path -LiteralPath $stylersBak)) {
            Copy-Item -LiteralPath $stylersPath -Destination $stylersBak -Force
        }
    }
    Copy-Item -LiteralPath $themeSrc -Destination $stylersPath -Force
    Write-Ok "Applied Matrix colours to $stylersPath"

    $cfg = Get-Content -LiteralPath $configPath -Raw
    $themePathAttr = $themeDest
    $stylerLine = "<GUIConfig name=`"stylerTheme`" path=`"$themePathAttr`" />"
    if ($cfg -match 'name="stylerTheme"') {
        $cfg = [regex]::Replace($cfg, '<GUIConfig name="stylerTheme"[^/]*/>', $stylerLine)
        $cfg = [regex]::Replace($cfg, '<GUIConfig name="stylerTheme"[^>]*>.*?</GUIConfig>', $stylerLine)
    } else {
        if ($cfg -match '</GUIConfigs>') {
            $cfg = $cfg -replace '</GUIConfigs>', ("    $stylerLine`r`n    </GUIConfigs>")
        } elseif ($cfg -match '</NotepadPlus>') {
            $cfg = $cfg -replace '</NotepadPlus>', ("    <GUIConfigs>`r`n        $stylerLine`r`n    </GUIConfigs>`r`n</NotepadPlus>")
        }
    }

    # Notepad++ 8.x Dark Mode can switch the editor to DarkModeDefault.xml and hide Matrix.
    # Point both light and dark theme names at Matrix, and leave Dark Mode itself off
    # so the editor uses stylers.xml / stylerTheme (the Matrix look).
    if ($cfg -match 'name="DarkMode"') {
        $cfg = [regex]::Replace($cfg, 'darkThemeName="[^"]*"', 'darkThemeName="Matrix.xml"')
        $cfg = [regex]::Replace($cfg, 'lightThemeName="[^"]*"', 'lightThemeName="Matrix.xml"')
        $cfg = [regex]::Replace($cfg, '(<GUIConfig name="DarkMode" enable=")yes(")', '${1}no${2}')
    }

    # Selection look matches UEStudio: black text on silver (#C0C0C0).
    # fgColor on "Selected text colour" is used only when this option is on.
    if ($cfg -match 'selectedTextForegroundSingleColor="') {
        $cfg = [regex]::Replace($cfg, 'selectedTextForegroundSingleColor="[^"]*"', 'selectedTextForegroundSingleColor="yes"')
    }

    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($configPath, $cfg, $utf8)
    Write-Ok "Set Notepad++ current theme to Matrix in $configPath"

    $enableFgSrc = Join-Path $Root "notepad++\enableSelectFgColor.xml"
    $enableFgDest = Join-Path $configRoot "enableSelectFgColor.xml"
    if (Test-Path -LiteralPath $enableFgSrc) {
        Copy-Item -LiteralPath $enableFgSrc -Destination $enableFgDest -Force
    } elseif (-not (Test-Path -LiteralPath $enableFgDest)) {
        $enableBody = "<?xml version=`"1.0`" encoding=`"UTF-8`" ?>`r`n<NotepadPlus>`r`n</NotepadPlus>`r`n"
        [System.IO.File]::WriteAllText($enableFgDest, $enableBody, $utf8)
    }
    Write-Ok "Enabled Notepad++ selection text colour (black on silver, like UEStudio)"
}


function Set-UEStudioMatrix {
    $themeSrc = Join-Path $Root "uestudio\Matrix.ue-theme"
    if (-not (Test-Path -LiteralPath $themeSrc)) {
        Write-Fail "Missing the Matrix UEStudio theme in the kit"
        Set-AppResult "WARN" "the Matrix theme file is missing from the kit"
        return
    }

    $exe = Get-UEStudioExe
    $appData = Join-Path $env:APPDATA "IDMComp\UEStudio"
    $themesDir = Join-Path $appData "themes"
    $themeDest = Join-Path $themesDir "Matrix.ue-theme"
    $iniPath = Join-Path $appData "ues.ini"

    if (-not $exe -and -not (Test-Path -LiteralPath $appData)) {
        Set-AppResult "SKIP" "not installed"
        return
    }

    $wasOpen = [bool](Get-Process -Name "UEStudio" -ErrorAction SilentlyContinue)
    if ($DryRun) {
        Write-Skip "Dry run: would close UEStudio if it is open, copy the Matrix theme, and set it as the active theme"
        return
    }

    [void](Close-MatrixApp -ProcessNames @('UEStudio') -Label 'UEStudio')

    if (-not (Test-Path -LiteralPath $themesDir)) {
        New-Item -ItemType Directory -Path $themesDir -Force | Out-Null
    }
    Copy-Item -LiteralPath $themeSrc -Destination $themeDest -Force
    Write-Ok "Copied UEStudio theme to $themeDest"

    if (Test-Path -LiteralPath $iniPath) {
        [void](Set-UEStudioActiveTheme -ThemeValue "[USER]Matrix.ue-theme" -IniPath $iniPath)
        Write-Ok "Set UEStudio active theme to Matrix"
    } else {
        Write-Skip "UEStudio has not created ues.ini yet; the theme file is in place"
        Set-AppResult "WARN" "open UEStudio once, then run Apply again"
    }

    Start-MatrixAppIfNeeded -Exe $exe -ProcessName 'UEStudio' -Label 'UEStudio' -WasOpen $wasOpen
}


$script:PartsToRun = Resolve-MatrixParts -Only $Only -OnlySpecified:$($PSBoundParameters.ContainsKey('Only')) -Menu:$Menu -Selection $Selection -ActionWord 'Apply'
if (-not $Menu) {
    $title = "Matrix look"
    if ($DryRun) { $title = $title + " (dry run)" }
    Write-Host $title
    Write-Host ""
}

if (Should-Run 'Cmd') {
    Reset-AppResult
    $matrixReg = Join-Path $Root "cmd\Matrix-Console.reg"
    Import-RegFile $matrixReg "Matrix console settings" | Out-Null
    Set-WindowsTerminalMatrix
    Write-Log "INFO" "A Command Prompt shortcut with its own colours can override HKCU\Console in classic conhost. Shortcuts are not edited. Windows Terminal uses the Matrix scheme instead of shortcut colours."
    Write-App "Command Prompt"
}

if (Should-Run 'Notepad') {
    Reset-AppResult
    [void](Close-MatrixApp -ProcessNames @('notepad','Notepad') -Label 'Notepad')
    $darkReg = Join-Path $Root "notepad\Dark-Windows-theme.reg"
    Import-RegFile $darkReg "Windows dark mode" | Out-Null
    $hiReg = Join-Path $Root "notepad\Matrix-Highlight.reg"
    if (Import-RegFile $hiReg "Windows selection colours (black on silver)") {
        if (-not $DryRun) {
            Set-SystemHighlightColors -HilightR 192 -HilightG 192 -HilightB 192 -TextR 0 -TextG 0 -TextB 0
            Write-Ok "Applied selection colours now"
        }
    }
    Write-NotepadStoreThemeGuidance
    Write-App "Notepad"
}

if (Should-Run 'NotepadPlusPlus') {
    Reset-AppResult
    $nppWasOpen = [bool](Get-Process -Name "notepad++" -ErrorAction SilentlyContinue)
    Set-NotepadPlusPlusMatrix
    Start-MatrixAppIfNeeded -Exe (Get-NotepadPlusPlusExe) -ProcessName 'notepad++' -Label 'Notepad++' -WasOpen $nppWasOpen
    Write-App "Notepad++"
}

if (Should-Run 'UEStudio') {
    Reset-AppResult
    Set-UEStudioMatrix
    Write-App "UEStudio"
}

Write-Host ""
Write-Host "Done."
