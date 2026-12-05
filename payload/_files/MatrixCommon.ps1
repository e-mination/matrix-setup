# MatrixCommon.ps1
# Shared helpers for Apply-Matrix.ps1 and Undo-Matrix.ps1.
# Console output stays short (one line per app). Details go to the log.

$script:MatrixLogDir = Join-Path $env:LOCALAPPDATA "MatrixSetup"
$script:MatrixLogPath = Join-Path $script:MatrixLogDir "matrix.log"
$script:LastAppStatus = "OK"
$script:LastAppNote = ""

function Initialize-MatrixLog([string]$Title) {
    if (-not (Test-Path -LiteralPath $script:MatrixLogDir)) {
        New-Item -ItemType Directory -Path $script:MatrixLogDir -Force | Out-Null
    }
    $line = "======== {0}  {1}  Only={2}  DryRun={3} ========" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Title, $Only, [bool]$DryRun
    Add-Content -LiteralPath $script:MatrixLogPath -Value $line -Encoding UTF8
}

function Write-Log([string]$Level, [string]$Message) {
    try {
        if (-not (Test-Path -LiteralPath $script:MatrixLogDir)) {
            New-Item -ItemType Directory -Path $script:MatrixLogDir -Force | Out-Null
        }
        $line = "{0}  [{1}]  {2}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss"), $Level, $Message
        Add-Content -LiteralPath $script:MatrixLogPath -Value $line -Encoding UTF8
    } catch { }
}

function Write-Info([string]$Message) { Write-Log "INFO" $Message }
function Write-Ok([string]$Message)   { Write-Log "OK" $Message }
function Write-Skip([string]$Message) { Write-Log "SKIP" $Message }
function Write-Warn([string]$Message) { Write-Log "WARN" $Message }
function Write-Fail([string]$Message) { Write-Log "ERR" $Message; if ($script:LastAppStatus -eq "OK") { $script:LastAppStatus = "WARN" } }

function Reset-AppResult {
    $script:LastAppStatus = "OK"
    $script:LastAppNote = ""
}

function Set-AppResult([string]$Status, [string]$Note) {
    $script:LastAppStatus = $Status
    if ($Note) { $script:LastAppNote = $Note }
}

function Write-App([string]$Name) {
    $status = $script:LastAppStatus
    if (-not $status) { $status = "OK" }
    $tag = switch ($status) {
        "OK"   { "[OK]" }
        "SKIP" { "[--]" }
        "WARN" { "[!!]" }
        default { "[OK]" }
    }
    if ($DryRun -and $status -eq "OK") { $tag = "[--]"; $status = "SKIP" }
    $line = "$tag  $Name"
    if ($DryRun -and $status -eq "SKIP" -and -not $script:LastAppNote) {
        $line = "[--]  $Name"
    }
    if ($script:LastAppNote) {
        $note = $script:LastAppNote
        # Keep the console short and never print file paths.
        $note = [regex]::Replace($note, '[A-Za-z]:\\[^\s]+', '')
        $line = "$line - $note"
    }
    Write-Host $line
    Write-Log "APP" ("{0}  {1}  {2}" -f $tag, $Name, $script:LastAppNote)
}

function Get-AncestorPids {
    $ids = New-Object System.Collections.Generic.List[int]
    $id = $PID
    $seen = @{}
    while ($id -and -not $seen.ContainsKey($id)) {
        $seen[$id] = $true
        [void]$ids.Add($id)
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction SilentlyContinue
        if (-not $p) { break }
        $id = [int]$p.ParentProcessId
    }
    return @($ids)
}

function Get-ProtectedTerminalPids {
    $protected = @{}
    foreach ($aid in Get-AncestorPids) {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId=$aid" -ErrorAction SilentlyContinue
        if ($p -and $p.Name -match 'WindowsTerminal') {
            $protected[$p.ProcessId] = $true
            $queue = New-Object System.Collections.Generic.Queue[int]
            $queue.Enqueue($p.ProcessId)
            while ($queue.Count -gt 0) {
                $cur = $queue.Dequeue()
                $children = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$cur" -ErrorAction SilentlyContinue)
                foreach ($c in $children) {
                    if (-not $protected.ContainsKey($c.ProcessId)) {
                        $protected[$c.ProcessId] = $true
                        $queue.Enqueue($c.ProcessId)
                    }
                }
            }
        }
    }
    return $protected
}

function Close-MatrixApp {
    param(
        [string[]]$ProcessNames,
        [string]$Label,
        [switch]$ProtectHostTerminal
    )
    $protected = @{}
    if ($ProtectHostTerminal) {
        $map = Get-ProtectedTerminalPids
        foreach ($k in $map.Keys) { $protected[$k] = $true }
    }
    $procs = @()
    foreach ($n in $ProcessNames) {
        $procs += @(Get-Process -Name $n -ErrorAction SilentlyContinue)
    }
    $targets = @($procs | Where-Object { -not $protected.ContainsKey($_.Id) } | Sort-Object Id -Unique)
    $skippedHost = [bool]($procs | Where-Object { $protected.ContainsKey($_.Id) })
    if ($targets.Count -eq 0) {
        if ($skippedHost) {
            Write-Log "INFO" "$Label is running this script; that window was left open."
        } else {
            Write-Log "INFO" "$Label is not running."
        }
        return $false
    }
    if ($DryRun) {
        Write-Log "SKIP" "Dry run: would close $Label ($($targets.Count) window(s))"
        return $true
    }
    Write-Log "WARN" "Closing $Label so the change can be saved."
    foreach ($p in $targets) {
        try { [void]$p.CloseMainWindow() } catch { }
    }
    $deadline = (Get-Date).AddSeconds(4)
    while ((Get-Date) -lt $deadline) {
        $left = @($targets | Where-Object { $_.Id -and -not $_.HasExited } | ForEach-Object { Get-Process -Id $_.Id -ErrorAction SilentlyContinue })
        if (-not $left) { break }
        Start-Sleep -Milliseconds 200
    }
    foreach ($p in $targets) {
        try {
            if ($p -and -not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
        } catch { }
    }
    Start-Sleep -Milliseconds 400
    $still = @()
    foreach ($n in $ProcessNames) {
        $still += @(Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { -not $protected.ContainsKey($_.Id) })
    }
    if ($still.Count) {
        foreach ($p in $still) {
            try {
                $tk = Start-Process -FilePath "taskkill.exe" -ArgumentList @('/F','/PID',([string]$p.Id)) -Wait -PassThru -WindowStyle Hidden -ErrorAction SilentlyContinue
                Write-Log "INFO" ("taskkill {0} exit={1}" -f $p.Id, $(if ($tk) { $tk.ExitCode } else { 'n/a' }))
            } catch {
                Write-Log "WARN" ("taskkill {0} failed: {1}" -f $p.Id, $_.Exception.Message)
            }
        }
        Start-Sleep -Milliseconds 400
        $still = @()
        foreach ($n in $ProcessNames) {
            $still += @(Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { -not $protected.ContainsKey($_.Id) })
        }
    }
    $goneDeadline = (Get-Date).AddSeconds(6)
    while ((Get-Date) -lt $goneDeadline) {
        $still = @()
        foreach ($n in $ProcessNames) {
            $still += @(Get-Process -Name $n -ErrorAction SilentlyContinue | Where-Object { -not $protected.ContainsKey($_.Id) })
        }
        if ($still.Count -eq 0) { break }
        Start-Sleep -Milliseconds 200
    }
    if ($still.Count) {
        $ids = ($still | ForEach-Object { $_.Id }) -join ','
        Write-Log "WARN" "Could not close all $Label windows (pids $ids). Continuing anyway."
    } else {
        Write-Log "OK" "Closed $Label"
        Start-Sleep -Milliseconds 600
    }
    return $true
}

function Start-MatrixAppIfNeeded {
    param(
        [string]$Exe,
        [string]$ProcessName,
        [string]$Label,
        [bool]$WasOpen
    )
    if (-not $WasOpen -or $DryRun -or -not $Exe) { return }
    $deadline = (Get-Date).AddSeconds(6)
    while ((Get-Date) -lt $deadline -and (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue)) {
        Start-Sleep -Milliseconds 200
    }
    Start-Sleep -Milliseconds 700
    $started = $null
    try {
        $started = Start-Process -FilePath $Exe -PassThru -ErrorAction Stop
        Write-Log "INFO" "Relaunched $Label"
    } catch {
        Write-Log "WARN" "Could not relaunch $Label : $($_.Exception.Message)"
        return
    }
    $upDeadline = (Get-Date).AddSeconds(8)
    $up = $false
    while ((Get-Date) -lt $upDeadline) {
        if (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue) { $up = $true; break }
        Start-Sleep -Milliseconds 300
    }
    if (-not $up) {
        try {
            [void](Start-Process -FilePath $Exe -PassThru -ErrorAction Stop)
            Write-Log "INFO" "Retried relaunch of $Label"
            Start-Sleep -Milliseconds 800
        } catch {
            Write-Log "WARN" "Retry relaunch of $Label failed: $($_.Exception.Message)"
        }
    }
}

function Set-UEStudioActiveTheme([string]$ThemeValue, [string]$IniPath) {
    if (-not (Test-Path -LiteralPath $IniPath)) {
        Write-Log "SKIP" "ues.ini not found; cannot set $ThemeValue"
        return $false
    }
    $ini = Get-Content -LiteralPath $IniPath
    $foundSection = $false
    $foundKey = $false
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($line in $ini) {
        if ($line -match '^\s*\[Theme Settings\]\s*$') {
            $foundSection = $true
            $out.Add($line)
            continue
        }
        if ($foundSection -and $line -match '^\s*\[') {
            if (-not $foundKey) {
                $out.Add(('Active Theme="{0}"' -f $ThemeValue))
                $foundKey = $true
            }
            $foundSection = $false
        }
        if ($foundSection -and $line -match '^\s*Active Theme\s*=') {
            $out.Add(('Active Theme="{0}"' -f $ThemeValue))
            $foundKey = $true
            continue
        }
        $out.Add($line)
    }
    if ($foundSection -and -not $foundKey) {
        $out.Add(('Active Theme="{0}"' -f $ThemeValue))
    } elseif (-not $foundKey) {
        $out.Add("")
        $out.Add("[Theme Settings]")
        $out.Add(('Active Theme="{0}"' -f $ThemeValue))
    }
    Set-Content -LiteralPath $IniPath -Value $out -Encoding Unicode
    Write-Log "OK" "Set UEStudio Active Theme to $ThemeValue"
    return $true
}

function Get-MatrixAppCatalog {
    return @(
        [pscustomobject]@{ Id = 1; Key = 'Cmd';              Name = 'Command Prompt' },
        [pscustomobject]@{ Id = 2; Key = 'Notepad';          Name = 'Notepad' },
        [pscustomobject]@{ Id = 3; Key = 'NotepadPlusPlus';  Name = 'Notepad++' },
        [pscustomobject]@{ Id = 4; Key = 'UEStudio';         Name = 'UEStudio' }
    )
}

function Convert-MatrixNumberSelection([string]$Raw) {
    $apps = @(Get-MatrixAppCatalog)
    $text = if ($null -eq $Raw) { '' } else { $Raw.Trim() }
    if ($text -eq '') {
        return @{ Ok = $false; Error = "Type numbers from 1 to 4, e.g. 1,2,3 or 1 3." }
    }
    $tokens = @($text.ToLower() -split '[,;\s]+' | Where-Object { $_ -ne '' })
    $ids = New-Object System.Collections.Generic.List[int]
    foreach ($t in $tokens) {
        if ($t -match '^([1-4])$') {
            $id = [int]$Matches[1]
            if ($ids -notcontains $id) { [void]$ids.Add($id) }
        } else {
            return @{ Ok = $false; Error = "I do not understand '$t'. Type numbers from 1 to 4, e.g. 1,2,3." }
        }
    }
    if ($ids.Count -eq 0) {
        return @{ Ok = $false; Error = "Nothing was selected." }
    }
    $chosen = @($apps | Where-Object { $ids -contains $_.Id })
    return @{ Ok = $true; Ids = @($chosen.Id); Keys = @($chosen.Key); Names = @($chosen.Name) }
}

function Read-MatrixChoice([string]$Prompt) {
    try { return Read-Host $Prompt } catch { return '' }
}

function Resolve-MatrixParts {
    param(
        [string]$Only,
        [switch]$OnlySpecified,
        [switch]$Menu,
        [string]$Selection,
        [string]$ActionWord
    )
    $apps = @(Get-MatrixAppCatalog)
    $allKeys = @($apps.Key)
    $allNames = @($apps.Name)

    if ($OnlySpecified -or $Only) {
        if (-not $Only -or $Only -eq 'All') { return $allKeys }
        return @($Only)
    }

    $wantMenu = [bool]$Menu
    $preset = if ($null -eq $Selection) { $null } else { $Selection.Trim() }

    if (-not $wantMenu -and -not $preset) {
        return $allKeys
    }

    $parsed = $null
    if ($preset -ne $null -and $preset -ne '') {
        $p = $preset.ToLower()
        if ($p -in @('a','all')) {
            $parsed = @{ Ok = $true; Keys = $allKeys; Names = $allNames }
        } else {
            $parsed = Convert-MatrixNumberSelection $preset
            if (-not $parsed.Ok -and -not $wantMenu) { throw $parsed.Error }
        }
    } elseif ($wantMenu) {
        Write-Host "$ActionWord Matrix look"
        Write-Host ""
        Write-Host "[A] Run all    [C] Choose"
        Write-Host ""
        $first = (Read-MatrixChoice "Choice (Enter = all)").Trim()
        $fl = $first.ToLower()
        if ($fl -eq '' -or $fl -in @('a','all')) {
            $parsed = @{ Ok = $true; Keys = $allKeys; Names = $allNames }
        } elseif ($fl -in @('c','choose')) {
            Write-Host ""
            foreach ($app in $apps) {
                Write-Host ("  {0}  {1}" -f $app.Id, $app.Name)
            }
            Write-Host ""
            while ($true) {
                $raw = Read-MatrixChoice "Type numbers (e.g. 1,2,3 or 1 3)"
                $parsed = Convert-MatrixNumberSelection $raw
                if ($parsed.Ok) { break }
                Write-Host $parsed.Error
            }
        } else {
            # Maybe they typed numbers at the first prompt; accept that too.
            $parsed = Convert-MatrixNumberSelection $first
            if (-not $parsed.Ok) {
                Write-Host "Type A for all, or C to choose."
                return (Resolve-MatrixParts -Menu -ActionWord $ActionWord)
            }
        }
    } else {
        return $allKeys
    }

    if (-not $parsed -or -not $parsed.Ok) {
        if ($wantMenu) {
            Write-Host "Type A for all, or C to choose."
            return (Resolve-MatrixParts -Menu -ActionWord $ActionWord)
        }
        throw "Could not read that selection."
    }

    Write-Host ""
    if (@($parsed.Keys).Count -eq @($apps).Count) {
        Write-Host "Selected: all"
    } else {
        Write-Host ("Selected: " + ($parsed.Names -join ', '))
    }
    Write-Host ""
    Write-Log "INFO" ("Menu selection: " + ($parsed.Keys -join ','))
    return @($parsed.Keys)
}

# ---------- Windows Terminal (Command Prompt profile) ----------
# Classic HKCU\Console colours are ignored when cmd.exe opens in Windows Terminal
# (Windows 11 default: "Let Windows decide"). These helpers add or remove a
# "Matrix" colour scheme on the Command Prompt profile in settings.json.
# settings.json is JSONC (comments and trailing commas). PowerShell 5.1 cannot
# parse that, so comments and trailing commas are stripped first. The file is
# written back as UTF-8 without a BOM, and only after the new text parses.

function Get-WindowsTerminalSettingsPaths {
    $found = @()
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\settings.json')
    )
    foreach ($p in $candidates) {
        if ($p -and (Test-Path -LiteralPath $p)) { $found += $p }
    }
    return $found
}

# Colour table taken from cmd\Matrix-Console.reg (DWORD 0x00BBGGRR -> #RRGGBB).
# ScreenColors=0x0A: background ColorTable00 (#0C0C0C), foreground ColorTable10 (#00FF41).
# ANSI slots are used so the 16 colours match conhost (red=table 4, blue=table 1, ...).
# FaceName in the .reg is __DefaultTTFont__, not Consolas, so the font is left alone.
function Get-MatrixWtScheme {
    return [pscustomobject]@{
        name                = 'Matrix'
        background          = '#0C0C0C'
        foreground          = '#00FF41'
        cursorColor         = '#00FF41'
        selectionBackground = '#C0C0C0'
        black               = '#0C0C0C'
        red                 = '#C50F1F'
        green               = '#008F11'
        yellow              = '#C19C00'
        blue                = '#0037DA'
        purple              = '#881798'
        cyan                = '#3A96DD'
        white               = '#CCCCCC'
        brightBlack         = '#767676'
        brightRed           = '#E74856'
        brightGreen         = '#00FF41'
        brightYellow        = '#F9F1A5'
        brightBlue          = '#3B78FF'
        brightPurple        = '#B4009E'
        brightCyan          = '#61D6D6'
        brightWhite         = '#F2F2F2'
    }
}

function Convert-JsoncToJson {
    param([Parameter(Mandatory=$true)][string]$Text)
    if ($Text.Length -gt 0 -and [int][char]$Text[0] -eq 0xFEFF) {
        $Text = $Text.Substring(1)
    }
    $sb = New-Object System.Text.StringBuilder
    $n = $Text.Length
    $i = 0
    $inStr = $false
    $escape = $false
    while ($i -lt $n) {
        $c = $Text[$i]
        if ($inStr) {
            [void]$sb.Append($c)
            if ($escape) { $escape = $false }
            elseif ($c -eq [char]92) { $escape = $true }
            elseif ($c -eq '"') { $inStr = $false }
            $i++
            continue
        }
        if ($c -eq '"') { $inStr = $true; [void]$sb.Append($c); $i++; continue }
        if ($c -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '/') {
            $i += 2
            while ($i -lt $n -and $Text[$i] -ne [char]10) { $i++ }
            continue
        }
        if ($c -eq '/' -and ($i + 1) -lt $n -and $Text[$i + 1] -eq '*') {
            $i += 2
            while (($i + 1) -lt $n -and -not ($Text[$i] -eq '*' -and $Text[$i + 1] -eq '/')) { $i++ }
            $i += 2
            continue
        }
        [void]$sb.Append($c)
        $i++
    }
    $noComments = $sb.ToString()
    $sb2 = New-Object System.Text.StringBuilder
    $n = $noComments.Length
    $i = 0
    $inStr = $false
    $escape = $false
    while ($i -lt $n) {
        $c = $noComments[$i]
        if ($inStr) {
            [void]$sb2.Append($c)
            if ($escape) { $escape = $false }
            elseif ($c -eq [char]92) { $escape = $true }
            elseif ($c -eq '"') { $inStr = $false }
            $i++
            continue
        }
        if ($c -eq '"') { $inStr = $true; [void]$sb2.Append($c); $i++; continue }
        if ($c -eq ',') {
            $j = $i + 1
            while ($j -lt $n -and [char]::IsWhiteSpace($noComments[$j])) { $j++ }
            if ($j -lt $n -and ($noComments[$j] -eq '}' -or $noComments[$j] -eq ']')) {
                $i++
                continue
            }
        }
        [void]$sb2.Append($c)
        $i++
    }
    return $sb2.ToString()
}

function ConvertFrom-Jsonc {
    param([Parameter(Mandatory=$true)][string]$Text)
    $json = Convert-JsoncToJson -Text $Text
    return ($json | ConvertFrom-Json)
}

function ConvertTo-WtJsonText {
    param($Object)
    return ($Object | ConvertTo-Json -Depth 30)
}

function Test-WtJsonText {
    param([Parameter(Mandatory=$true)][string]$Text)
    $null = $Text | ConvertFrom-Json
    return $true
}

function Get-WtCmdPromptProfiles {
    param($Profiles)
    $cmdGuid = '0caa0dad-35be-5f56-a8ff-afceeeaa6101'
    $hits = @()
    foreach ($p in @($Profiles)) {
        if ($null -eq $p) { continue }
        $guid = ''
        $cmdl = ''
        try { $guid = [string]$p.guid } catch { }
        try { $cmdl = [string]$p.commandline } catch { }
        if ($guid -and ($guid.ToLower().IndexOf($cmdGuid) -ge 0)) {
            $hits += $p
            continue
        }
        if ($cmdl -and $cmdl -match '(?i)cmd\.exe') {
            $hits += $p
        }
    }
    return $hits
}

function Get-WtProfileList {
    param($Root)
    if ($null -eq $Root.profiles) {
        return @{ Mode = 'missing'; List = @() }
    }
    $p = $Root.profiles
    $isList = $false
    if ($p -is [System.Array]) { $isList = $true }
    elseif ($p -is [System.Collections.IList] -and -not ($p.PSObject.Properties.Name -contains 'list')) { $isList = $true }
    if ($isList) {
        return @{ Mode = 'array'; List = @($p) }
    }
    $list = @()
    if ($null -ne $p.list) { $list = @($p.list) }
    return @{ Mode = 'object'; List = $list; Container = $p }
}

function Write-WtSettingsAtomic {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][string]$JsonText
    )
    Test-WtJsonText -Text $JsonText | Out-Null
    $tmp = $Path + '.matrix-tmp'
    $utf8 = New-Object System.Text.UTF8Encoding $false
    try {
        [System.IO.File]::WriteAllText($tmp, $JsonText, $utf8)
        $written = [System.IO.File]::ReadAllText($tmp)
        Test-WtJsonText -Text $written | Out-Null
        Move-Item -LiteralPath $tmp -Destination $Path -Force
    } catch {
        if (Test-Path -LiteralPath $tmp) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function Backup-WtSettingsOnce {
    param([Parameter(Mandatory=$true)][string]$Path)
    $bak = $Path + '.matrix-backup'
    if (Test-Path -LiteralPath $bak) {
        Write-Info "Windows Terminal backup already exists; left it unchanged ($bak)"
        return
    }
    Copy-Item -LiteralPath $Path -Destination $bak -Force
    Write-Ok "Backed up Windows Terminal settings to settings.json.matrix-backup"
}

function Set-WindowsTerminalMatrixOne {
    param([Parameter(Mandatory=$true)][string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path)
    $root = ConvertFrom-Jsonc -Text $raw
    $scheme = Get-MatrixWtScheme
    $schemes = @()
    if ($null -ne $root.schemes) { $schemes = @($root.schemes) }
    $schemes = @($schemes | Where-Object { [string]$_.name -ne 'Matrix' })
    $schemes += $scheme
    $root.schemes = $schemes

    $info = Get-WtProfileList -Root $root
    $list = @($info.List)
    $targets = @(Get-WtCmdPromptProfiles -Profiles $list)
    if ($targets.Count -eq 0) {
        $stub = [pscustomobject]@{
            guid        = '{0caa0dad-35be-5f56-a8ff-afceeeaa6101}'
            colorScheme = 'Matrix'
        }
        $list += $stub
        $targets = @($stub)
    } else {
        foreach ($p in $targets) {
            if ($p.PSObject.Properties.Name -contains 'colorScheme') {
                $p.colorScheme = 'Matrix'
            } else {
                Add-Member -InputObject $p -NotePropertyName 'colorScheme' -NotePropertyValue 'Matrix'
            }
        }
    }
    if ($info.Mode -eq 'array') {
        $root.profiles = $list
    } elseif ($info.Mode -eq 'object') {
        $info.Container.list = $list
    } else {
        $root.profiles = [pscustomobject]@{ list = $list }
    }

    $out = ConvertTo-WtJsonText -Object $root
    $check = $out | ConvertFrom-Json
    $hasScheme = $false
    foreach ($s in @($check.schemes)) {
        if ([string]$s.name -eq 'Matrix') { $hasScheme = $true; break }
    }
    if (-not $hasScheme) { throw "Matrix scheme missing from generated JSON" }
    $checkInfo = Get-WtProfileList -Root $check
    $checkTargets = @(Get-WtCmdPromptProfiles -Profiles $checkInfo.List)
    $okProfile = $false
    foreach ($p in $checkTargets) {
        if ([string]$p.colorScheme -eq 'Matrix') { $okProfile = $true; break }
    }
    if (-not $okProfile) { throw "Command Prompt profile is missing colorScheme Matrix in generated JSON" }

    if ($DryRun) {
        Write-Skip "Dry run: would set the Matrix scheme on the Windows Terminal Command Prompt profile"
        return
    }
    Backup-WtSettingsOnce -Path $Path
    Write-WtSettingsAtomic -Path $Path -JsonText $out
    Write-Ok "Set Windows Terminal Command Prompt profile to the Matrix scheme"
}

function Undo-WindowsTerminalMatrixOne {
    param([Parameter(Mandatory=$true)][string]$Path)
    $raw = [System.IO.File]::ReadAllText($Path)
    $root = ConvertFrom-Jsonc -Text $raw
    $changed = $false

    if ($null -ne $root.schemes) {
        $kept = @($root.schemes | Where-Object { [string]$_.name -ne 'Matrix' })
        if (@($root.schemes).Count -ne $kept.Count) {
            $root.schemes = $kept
            $changed = $true
        }
    }

    $info = Get-WtProfileList -Root $root
    $list = @($info.List)
    foreach ($p in $list) {
        if ($null -eq $p) { continue }
        $isCmd = $false
        $matches = @(Get-WtCmdPromptProfiles -Profiles @($p))
        if ($matches.Count -gt 0) { $isCmd = $true }
        if ($isCmd -and ($p.PSObject.Properties.Name -contains 'colorScheme') -and ([string]$p.colorScheme -eq 'Matrix')) {
            $p.PSObject.Properties.Remove('colorScheme')
            $changed = $true
        }
    }
    if ($info.Mode -eq 'array') {
        $root.profiles = $list
    } elseif ($info.Mode -eq 'object') {
        $info.Container.list = $list
    }

    if (-not $changed) {
        Write-Skip "Windows Terminal settings had no Matrix scheme or Command Prompt colour scheme to remove"
        return
    }
    $out = ConvertTo-WtJsonText -Object $root
    $null = $out | ConvertFrom-Json
    if ($DryRun) {
        Write-Skip "Dry run: would remove the Matrix scheme from the Windows Terminal Command Prompt profile"
        return
    }
    Write-WtSettingsAtomic -Path $Path -JsonText $out
    Write-Ok "Removed the Matrix scheme from the Windows Terminal Command Prompt profile"
}

function Set-WindowsTerminalMatrix {
    $paths = @(Get-WindowsTerminalSettingsPaths)
    if ($paths.Count -eq 0) {
        Write-Skip "Windows Terminal settings.json was not found. Classic Command Prompt colours were still applied. If cmd opens in Windows Terminal, open Terminal once so it can create settings, then run Apply again."
        return
    }
    $ok = 0
    $fail = 0
    foreach ($p in $paths) {
        try {
            Set-WindowsTerminalMatrixOne -Path $p
            $ok++
        } catch {
            $fail++
            Write-Warn "Left Windows Terminal settings unchanged after an error: $($_.Exception.Message)"
            Set-AppResult "WARN" "Windows Terminal settings could not be updated"
        }
    }
    if ($ok -gt 0 -and $fail -eq 0) {
        Write-Ok "Windows Terminal Command Prompt profile now uses the Matrix colours (open a new Command Prompt tab to see it)"
    }
}

function Undo-WindowsTerminalMatrix {
    $paths = @(Get-WindowsTerminalSettingsPaths)
    if ($paths.Count -eq 0) {
        Write-Skip "Windows Terminal settings.json was not found"
        return
    }
    foreach ($p in $paths) {
        try {
            Undo-WindowsTerminalMatrixOne -Path $p
        } catch {
            Write-Warn "Left Windows Terminal settings unchanged after an error: $($_.Exception.Message)"
            Set-AppResult "WARN" "Windows Terminal settings could not be restored"
        }
    }
}

function Write-NotepadStoreThemeGuidance {
    $pkg = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsNotepad_8wekyb3d8bbwe'
    if (-not (Test-Path -LiteralPath $pkg)) {
        Write-Info "Classic Notepad: Windows dark mode and the system selection colours were applied."
        return
    }
    Write-Info "Windows 11 Notepad (Store app) follows its own App theme: System, Light, or Dark. Dark mode was turned on, so Notepad is dark when App theme is Use system setting (the default) or Dark."
    Write-Info "If Notepad stays light, open Notepad > Settings > App theme and choose Dark or Use system setting. That value is stored in the app's settings.dat, which is not edited here (loading that hive needs administrator rights; a bad write could break Notepad settings)."
    Write-Info "The black-on-silver selection colour applies to classic Windows programs. The Store Notepad app has its own selection look and cannot be set to black-on-silver."
}
