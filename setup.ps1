# Run from a normal (non-admin) PowerShell:
#   iwr -useb https://raw.githubusercontent.com/uigleki/toolkit/main/setup.ps1 | iex
# Per-user changes must run unelevated: on work machines UAC often signs in as a
# separate admin account, whose HKCU and %APPDATA% are not yours.

& {
    $ErrorActionPreference = 'Stop'
    $base = 'https://raw.githubusercontent.com/uigleki/toolkit/main'

    $apps = @(
        '7zip.7zip'
        'Git.Git'
        'Microsoft.PowerToys'
        'Microsoft.VisualStudioCode'
        'Mozilla.Firefox'
    )
    $vscodeExtensions = @(
        'catppuccin.catppuccin-vsc-pack'
        'usernamehw.errorlens'
    )

    # PowerShell 5.1 turns a native command's redirected stderr into terminating
    # errors under 'Stop'
    function Invoke-Native([scriptblock]$command, [int[]]$ok = 0) {
        $ErrorActionPreference = 'Continue'
        & $command 2>&1 | ForEach-Object { "$_" }
        if ($ok -notcontains $LASTEXITCODE) { throw "exited $LASTEXITCODE" }
    }

    function Backup-File($file) {
        $dir = Split-Path $file
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        if (Test-Path $file) { Copy-Item $file "$file.bak" -Force }
    }

    function Save-Remote($path, $file) {
        Backup-File $file
        # -OutFile keeps the bytes; going through a string would re-encode them
        Invoke-WebRequest -UseBasicParsing "$base/$path" -OutFile $file
    }

    function Get-RegValue($key, $name) {
        (Get-ItemProperty $key -Name $name -ErrorAction SilentlyContinue).$name
    }

    function Set-RegValue($key, $name, $value, $type) {
        if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -Path $key -Name $name -Value $value -PropertyType $type -Force | Out-Null
    }

    function Test-WslReady {
        try { Invoke-Native { wsl.exe --status } | Out-Null; $true } catch { $false }
    }

    function Test-Done($step) {
        $step.Done -and (& $step.Done)
    }

    function New-Result($name, $status, $detail, [switch]$Reboot, [switch]$SignOut) {
        [pscustomobject]@{ Status = $status; Step = $name; Detail = $detail; Reboot = [bool]$Reboot; SignOut = [bool]$SignOut }
    }

    # A step's Run and Done see the step as $step. Run returns nothing or a detail
    # string for 'ok', or a hashtable with any of Status, Detail, Reboot and SignOut;
    # throwing records 'FAIL'. A step with Done must pass it afterwards, unless it
    # needs a reboot to take effect.
    function Invoke-Step($step) {
        if (Test-Done $step) { return New-Result $step.Name 'ok' 'already done' }
        try { $r = & $step.Run } catch { $r = @{ Status = 'FAIL'; Detail = $_.Exception.Message } }
        if ($r -isnot [hashtable]) { $r = @{ Detail = "$r" } }
        if (-not $r.Status) { $r.Status = 'ok' }
        if ($r.Status -eq 'ok' -and -not $r.Reboot -and $step.Done -and -not (Test-Done $step)) {
            $r = @{ Status = 'FAIL'; Detail = 'did not take effect' }
        }
        New-Result $step.Name $r.Status $r.Detail -Reboot:([bool]$r.Reboot) -SignOut:([bool]$r.SignOut)
    }

    # ---- steps ----

    $regDone = { (Get-RegValue $step.Key $step.ValueName) -eq $step.Value }
    $regRun = {
        Set-RegValue $step.Key $step.ValueName $step.Value $step.Type
        @{ SignOut = [bool]$step.SignOut }
    }
    $env:WSL_UTF8 = '1' # wsl.exe prints UTF-16 otherwise

    # HRESULTs from winget's returnCodes.md
    $alreadyInstalled = @(-1978335135, -1978334963, -1978335189)
    $rebootRequired = -1978334967

    $install = {
        Invoke-Native -ok (@(0, $rebootRequired) + $alreadyInstalled) {
            winget install --id $step.Name --exact --source winget --no-upgrade `
                --accept-package-agreements --accept-source-agreements --disable-interactivity
        } | Out-Host
        if ($LASTEXITCODE -eq $rebootRequired) { return @{ Detail = 'reboot needed'; Reboot = $true } }
        if ($alreadyInstalled -contains $LASTEXITCODE) { return 'already installed' }
    }
    $steps = @($apps | ForEach-Object { @{ Name = $_; Run = $install } })

    $steps += @(
        @{
            Name = 'No sleep or hibernate on AC power'
            Run  = {
                foreach ($setting in 'standby-timeout-ac', 'hibernate-timeout-ac') {
                    Invoke-Native { powercfg /change $setting 0 } | Out-Host
                }
            }
        }
        @{
            Name      = 'Cursor blink off'
            Key       = 'HKCU:\Control Panel\Desktop'
            ValueName = 'CursorBlinkRate'
            Value     = '-1'
            Type      = 'String'
            SignOut   = $true
            Done      = $regDone
            Run       = $regRun
        }
        @{
            Name = 'Terminal color scheme Gruvbox Light'
            Run  = {
                # a fragment adds the scheme without touching the user's settings file
                Save-Remote 'configs/windows-terminal.json' `
                    (Join-Path $env:LOCALAPPDATA 'Microsoft\Windows Terminal\Fragments\toolkit\schemes.json')
                $file = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json'
                if (-not (Test-Path $file)) {
                    Backup-File $file
                    # Terminal fills in everything else on first launch
                    Set-Content -Path $file -Value '{ "profiles": { "defaults": { "colorScheme": "Gruvbox Light" } } }'
                    return
                }
                $manual = 'pick Gruvbox Light in Terminal settings'
                # 5.1's Set-Content -Encoding UTF8 adds a BOM; .NET is the BOM-less way,
                # and ConstrainedLanguage blocks it
                if ($ExecutionContext.SessionState.LanguageMode -ne 'FullLanguage') { throw "ConstrainedLanguage mode; $manual" }
                try {
                    # 5.1 can't parse comments
                    $settings = Get-Content $file -Raw | ConvertFrom-Json
                    if (-not $settings.profiles.defaults) {
                        $settings.profiles | Add-Member -NotePropertyName defaults -NotePropertyValue ([pscustomobject]@{}) -Force
                    }
                    $settings.profiles.defaults | Add-Member -NotePropertyName colorScheme -NotePropertyValue 'Gruvbox Light' -Force
                } catch { throw "can't edit settings.json ($_); $manual" }
                Backup-File $file
                [System.IO.File]::WriteAllText($file, ($settings | ConvertTo-Json -Depth 32))
            }
        }
        @{
            Name      = 'Flypy double pinyin'
            Key       = 'HKCU:\Software\Microsoft\InputMethod\Settings\CHS'
            ValueName = 'UserDefinedDoublePinyinScheme0'
            # built from code points so no file encoding can mangle it
            Value     = (-join [char[]](0x5C0F, 0x9E64, 0x53CC, 0x62FC)) + '*2*^*iuvdjhcwfg^xmlnpbksqszxkrltvyovt'
            Done      = $regDone
            Run       = {
                Set-RegValue $step.Key 'Enable Double Pinyin' 1 DWord
                Set-RegValue $step.Key 'Expand Double Pinyin' 0 DWord
                Set-RegValue $step.Key 'EnableExtraDomainType' 1 DWord
                Set-RegValue $step.Key 'DoublePinyinScheme' 10 DWord
                Set-RegValue $step.Key $step.ValueName $step.Value String
                # Microsoft Pinyin reads its settings when it starts
                @{ Detail = 'if inactive after sign-out, pick it under Microsoft Pinyin > General > Double Pinyin'; SignOut = $true }
            }
        }
        @{
            Name = 'VS Code settings'
            File = Join-Path $env:APPDATA 'Code\User\settings.json'
            Done = { Test-Path $step.File }
            Run  = { Save-Remote 'configs/vscode-settings.json' $step.File }
        }
        @{
            Name = 'VS Code extensions'
            Done = { -not ($vscodeExtensions | Where-Object { -not (Test-Path "$env:USERPROFILE\.vscode\extensions\$_-*") }) }
            Run  = {
                # PATH isn't refreshed in this session after winget installs VS Code
                $code = @(
                    (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\bin\code.cmd')
                    (Join-Path $env:ProgramFiles 'Microsoft VS Code\bin\code.cmd')
                ) | Where-Object { Test-Path $_ } | Select-Object -First 1
                if (-not $code) { throw 'code.cmd not found' }
                $arguments = $vscodeExtensions | ForEach-Object { '--install-extension', $_ }
                Invoke-Native { & $code $arguments } | Out-Host
            }
        }
        @{
            Name = 'NixOS-WSL'
            Done = {
                try { @(Invoke-Native { wsl.exe --list --quiet } | ForEach-Object { $_.Trim() }) -contains 'NixOS' }
                catch { $false }
            }
            Run  = {
                if (-not (Test-WslReady)) { return @{ Status = 'skip'; Detail = 'WSL not ready; reboot, then run this again' } }
                $file = Join-Path $env:TEMP 'nixos.wsl'
                Invoke-WebRequest -UseBasicParsing 'https://github.com/nix-community/NixOS-WSL/releases/latest/download/nixos.wsl' -OutFile $file
                Invoke-Native { wsl.exe --install --from-file $file --no-launch } | Out-Host
                Remove-Item $file
                'open it with: wsl -d NixOS'
            }
        }
        @{
            Name      = 'Delivery Optimization: HTTP only'
            Admin     = $true
            Key       = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization'
            ValueName = 'DODownloadMode'
            Value     = 0
            Type      = 'DWord'
            Done      = $regDone
            Run       = $regRun
        }
        @{
            Name      = 'Fast startup off'
            Admin     = $true
            Key       = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
            ValueName = 'HiberbootEnabled'
            Value     = 0
            Type      = 'DWord'
            Done      = $regDone
            Run       = $regRun
        }
        @{
            Name  = 'WSL'
            Admin = $true
            Done  = { Test-WslReady }
            Run   = {
                Invoke-Native { wsl.exe --install --no-distribution } | Out-Host
                @{ Detail = 'reboot needed'; Reboot = $true }
            }
        }
    )

    $userSteps = @($steps | Where-Object { -not $_.Admin })
    $adminSteps = @($steps | Where-Object { $_.Admin })

    # ---- elevated part, launched by the unelevated run below ----

    if ($ToolkitAdmin) {
        $adminSteps | Where-Object { -not (Test-Done $_) } | ForEach-Object { Invoke-Step $_ } |
            Export-Clixml -Path $ToolkitAdmin
        return
    }

    # ---- plan ----

    Write-Host ''
    Write-Host 'Plan:'
    $userSteps | ForEach-Object { Write-Host "  $($_.Name)" }
    $adminSteps | ForEach-Object { Write-Host "  $($_.Name) (admin)" }
    if ((Read-Host 'Proceed? [y/N]') -notmatch '^[yY]') { Write-Host 'Aborted.'; return }

    $results = @($userSteps | ForEach-Object { Invoke-Step $_ })

    # HKLM is readable unelevated, so finished admin steps need no UAC prompt
    $pending = @($adminSteps | Where-Object { -not (Test-Done $_) })
    $results += @($adminSteps | Where-Object { $pending -notcontains $_ } | ForEach-Object { New-Result $_.Name 'ok' 'already done' })
    if ($pending) {
        $resultFile = Join-Path $env:PUBLIC "toolkit-admin-$PID.xml"
        $launched = $false
        try {
            Start-Process powershell.exe -Verb RunAs -Wait -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command',
                "`$ToolkitAdmin = '$resultFile'; irm $base/setup.ps1 | iex"
            )
            $launched = $true
        } catch { Write-Host 'Admin steps skipped' }
        if (Test-Path $resultFile) {
            $results += @(Import-Clixml $resultFile)
            Remove-Item $resultFile
        } else {
            $status, $detail = if ($launched) { 'FAIL', 'no result reported' } else { 'skip', 'UAC declined or no admin rights' }
            $results += @($pending | ForEach-Object { New-Result $_.Name $status $detail })
        }
    }

    # ---- summary ----

    Write-Host ''
    $results | Format-Table Status, Step, Detail -AutoSize | Out-Host
    if ($results | Where-Object Reboot) { Write-Host 'Reboot to finish.' }
    elseif ($results | Where-Object SignOut) { Write-Host 'Sign out to finish.' }
    Write-Host 'Manual steps are listed in the README.'
}
