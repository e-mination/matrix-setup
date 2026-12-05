# Tests the Windows Terminal JSONC helpers (Apply + Undo) without touching a real Terminal.
$ErrorActionPreference = 'Stop'
$DryRun = $false
if (-not $env:LOCALAPPDATA) { $env:LOCALAPPDATA = Join-Path $PSScriptRoot 'test-tmp-localapp' }

function Write-Info([string]$Message) { Write-Host "INFO $Message" }
function Write-Ok([string]$Message)   { Write-Host "OK   $Message" }
function Write-Skip([string]$Message) { Write-Host "SKIP $Message" }
function Write-Warn([string]$Message) { Write-Host "WARN $Message" }
function Set-AppResult([string]$Status, [string]$Note) { Write-Host "RESULT $Status $Note" }

# Load only from the closing helpers downward by dot-sourcing the whole file
# after stubbing the earlier Windows-only functions that run at parse time?
# MatrixCommon has no top-level code besides functions, so this is safe.
. $PSScriptRoot/payload/_files/MatrixCommon.ps1

$fail = 0
function Assert-True($cond, $msg) {
    if ($cond) { Write-Host "PASS $msg" }
    else { Write-Host "FAIL $msg"; $script:fail++ }
}

$tmp = Join-Path $PSScriptRoot 'test-tmp-wt'
if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
New-Item -ItemType Directory -Path $tmp | Out-Null

$sample = @'
{
    // comment at the top
    "$schema": "https://aka.ms/terminal-profiles-schema",
    "defaultProfile": "{0caa0dad-35be-5f56-a8ff-afceeeaa6101}",
    "schemes": [
        {
            "name": "Campbell",
            "background": "#0C0C0C",
            "foreground": "#CCCCCC",
        }, // trailing comma after object
    ],
    "profiles": {
        "defaults": { },
        "list": [
            {
                "guid": "{0caa0dad-35be-5f56-a8ff-afceeeaa6101}",
                "name": "Command Prompt",
                "commandline": "%SystemRoot%\\System32\\cmd.exe",
                "hidden": false,
            },
            {
                "guid": "{61c54bbd-c2c6-5271-96e7-009a87ff44bf}",
                "name": "Windows PowerShell",
                "colorScheme": "Campbell",
                "note": "keep // slash and /* block */ and a, trailing, comma in this string",
            },
        ],
    },
    /* block comment
       spanning lines */
    "theme": "system",
}
'@

$path = Join-Path $tmp 'settings.json'
[IO.File]::WriteAllText($path, $sample)

# 1) comment / trailing-comma strip, strings preserved
$clean = Convert-JsoncToJson -Text $sample
Assert-True (($clean -replace '"[^"]*"','' ) -notmatch '//' -and ($clean -replace '"[^"]*"','' ) -notmatch '/\*') 'comments stripped outside strings'
$parsed = $clean | ConvertFrom-Json
$ps = $parsed.profiles.list | Where-Object { $_.name -eq 'Windows PowerShell' }
Assert-True ($ps.note -eq 'keep // slash and /* block */ and a, trailing, comma in this string') 'comment-like text inside strings is kept'
Assert-True ($parsed.schemes.Count -eq 1 -and $parsed.schemes[0].name -eq 'Campbell') 'Campbell scheme still there after parse'

# 2) Apply
Set-WindowsTerminalMatrixOne -Path $path
$after = Get-Content -Raw $path | ConvertFrom-Json
$names = @($after.schemes | ForEach-Object { $_.name })
Assert-True ($names -contains 'Matrix' -and $names -contains 'Campbell') 'Apply adds Matrix and keeps Campbell'
$cmd = @($after.profiles.list | Where-Object { $_.guid -match '0caa0dad' })[0]
Assert-True ($cmd.colorScheme -eq 'Matrix') 'Command Prompt profile uses Matrix'
$psh = @($after.profiles.list | Where-Object { $_.name -eq 'Windows PowerShell' })[0]
Assert-True ($psh.colorScheme -eq 'Campbell') 'PowerShell profile unchanged'
Assert-True ($after.defaultProfile -eq '{0caa0dad-35be-5f56-a8ff-afceeeaa6101}') 'other keys preserved'
$scheme = @($after.schemes | Where-Object { $_.name -eq 'Matrix' })[0]
Assert-True ($scheme.background -eq '#0C0C0C' -and $scheme.foreground -eq '#00FF41' -and $scheme.cursorColor -eq '#00FF41' -and $scheme.selectionBackground -eq '#C0C0C0' -and $scheme.brightGreen -eq '#00FF41') 'Matrix colours match the .reg table'
$bak = $path + '.matrix-backup'
Assert-True (Test-Path $bak) 'backup created once'
$bakText = [IO.File]::ReadAllText($bak)
Assert-True ($bakText.Contains('// comment at the top')) 'backup is the original JSONC'
$bakTime = (Get-Item $bak).LastWriteTimeUtc

# 3) Re-apply must not overwrite the backup, and stay valid
Start-Sleep -Milliseconds 200
Set-WindowsTerminalMatrixOne -Path $path
$bakTime2 = (Get-Item $bak).LastWriteTimeUtc
Assert-True ($bakTime2 -eq $bakTime) 'existing backup is not overwritten'
$after2 = Get-Content -Raw $path | ConvertFrom-Json
Assert-True ((@($after2.schemes | Where-Object { $_.name -eq 'Matrix' })).Count -eq 1) 're-apply does not duplicate the Matrix scheme'

# 4) Undo removes Matrix only; does not restore the backup; keeps other edits
# Simulate a later user change:
$tweak = Get-Content -Raw $path | ConvertFrom-Json
$tweak | Add-Member -NotePropertyName 'launchMode' -NotePropertyValue 'maximized' -Force
# ConvertTo-Json and write, then undo should keep launchMode
$utf8 = New-Object System.Text.UTF8Encoding $false
[IO.File]::WriteAllText($path, ($tweak | ConvertTo-Json -Depth 30), $utf8)
Undo-WindowsTerminalMatrixOne -Path $path
$undone = Get-Content -Raw $path | ConvertFrom-Json
Assert-True ((@($undone.schemes | ForEach-Object { $_.name })) -notcontains 'Matrix') 'Undo removes the Matrix scheme'
Assert-True ((@($undone.schemes | ForEach-Object { $_.name })) -contains 'Campbell') 'Undo keeps other schemes'
$cmd2 = @($undone.profiles.list | Where-Object { $_.guid -match '0caa0dad' })[0]
Assert-True (-not ($cmd2.PSObject.Properties.Name -contains 'colorScheme')) 'Undo removes colorScheme from Command Prompt only when it was Matrix'
$psh2 = @($undone.profiles.list | Where-Object { $_.name -eq 'Windows PowerShell' })[0]
Assert-True ($psh2.colorScheme -eq 'Campbell') 'Undo leaves other profiles alone'
Assert-True ($undone.launchMode -eq 'maximized') 'Undo does not blindly restore the backup (later settings are kept)'
Assert-True (Test-Path $bak) 'backup file is still there after undo'

# 5) Parse error leaves the file untouched
$badPath = Join-Path $tmp 'broken.json'
$bad = '{ "profiles": { "list": [ { "guid": "{0caa0dad-35be-5f56-a8ff-afceeeaa6101}"  }  '  # truncated
[IO.File]::WriteAllText($badPath, $bad)
$before = [IO.File]::ReadAllText($badPath)
$threw = $false
try { Set-WindowsTerminalMatrixOne -Path $badPath } catch { $threw = $true }
$afterBad = [IO.File]::ReadAllText($badPath)
Assert-True $threw 'broken JSON throws'
Assert-True ($afterBad -eq $before) 'broken file is left untouched'
Assert-True (-not (Test-Path ($badPath + '.matrix-backup'))) 'no backup written for a file that failed to parse'
Assert-True (-not (Test-Path ($badPath + '.matrix-tmp'))) 'no temp file left behind'

# 6) Missing Command Prompt profile: a stub is added
$noCmd = '{ "schemes": [], "profiles": { "list": [ { "guid": "{aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee}", "name": "Other" } ] } }'
$p2 = Join-Path $tmp 'nocmd.json'
[IO.File]::WriteAllText($p2, $noCmd)
Set-WindowsTerminalMatrixOne -Path $p2
$added = Get-Content -Raw $p2 | ConvertFrom-Json
$stub = @($added.profiles.list | Where-Object { $_.guid -match '0caa0dad' })
Assert-True ($stub.Count -eq 1 -and $stub[0].colorScheme -eq 'Matrix') 'a Command Prompt profile stub is added when missing'

# 7) commandline match (no official guid)
$byCmd = '{ "schemes": [], "profiles": { "list": [ { "name": "My Cmd", "commandline": "C:\\Windows\\System32\\cmd.exe" } ] } }'
$p3 = Join-Path $tmp 'bycmd.json'
[IO.File]::WriteAllText($p3, $byCmd)
Set-WindowsTerminalMatrixOne -Path $p3
$m = Get-Content -Raw $p3 | ConvertFrom-Json
Assert-True ($m.profiles.list[0].colorScheme -eq 'Matrix') 'profiles whose command line contains cmd.exe are updated'
Undo-WindowsTerminalMatrixOne -Path $p3
$m2 = Get-Content -Raw $p3 | ConvertFrom-Json
Assert-True (-not ($m2.profiles.list[0].PSObject.Properties.Name -contains 'colorScheme')) 'undo removes Matrix from a commandline-matched profile'

# 8) UTF-8 without BOM
$bytes = [IO.File]::ReadAllBytes($path)
$hasBom = ($bytes.Length -ge 3 -and $bytes[0] -eq 239 -and $bytes[1] -eq 187 -and $bytes[2] -eq 191)
Assert-True (-not $hasBom) 'written settings.json has no UTF-8 BOM'

# 9) FaceName is not Consolas in the .reg, so font is not set
Assert-True (-not ($cmd.PSObject.Properties.Name -contains 'font' -or $cmd.PSObject.Properties.Name -contains 'fontFace')) 'font is not forced (the .reg uses __DefaultTTFont__, not Consolas)'

Remove-Item -Recurse -Force $tmp
if ($fail -eq 0) { Write-Host 'ALL TESTS PASSED'; exit 0 }
Write-Host "FAILED $fail assertion(s)"; exit 1
