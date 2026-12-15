<#
   barepane list                    what you can turn on, and what is on
   barepane enable  store hyperv    turn things on
   barepane disable store           turn them off again
   barepane check                   report on apps, settings and telemetry
   barepane cleanup                 remove apps that came back, reapply settings
   barepane apps                    list installed appx packages
   barepane trim                    delete replaced Windows Update files
   bp is short for barepane         bp enable store
#>
param([string]$Action = 'help', [Parameter(ValueFromRemainingArguments)][string[]]$Names)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force

# Kind: store/winget = package IDs, feature/capability = Windows parts, custom = On/Off/Test.
# Apps: appx names, so "barepane cleanup" knows you want to keep them.
function Item($Name, $What, $Kind, $Id, $Apps, $On, $Off, $Test) {
    [pscustomobject]@{ Name = $Name; What = $What; Kind = $Kind; Id = @($Id); Apps = @($Apps | Where-Object { $_ }); On = $On; Off = $Off; Test = $Test }
}
$items = @(
    Item store 'Microsoft Store' custom $null @('Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp') `
        { & wsreset.exe -i; Write-Host 'Waiting for the Store to install (up to 5 minutes)...'
          $end = (Get-Date).AddMinutes(5); while (-not (Get-AppxPackage Microsoft.WindowsStore)) { if ((Get-Date) -gt $end) { throw 'the Store did not appear' }; Start-Sleep 5 } } `
        { Get-AppxPackage -AllUsers | Where-Object { $_.Name -in 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp' } | Remove-AppxPackage -AllUsers } `
        { [bool](Get-AppxPackage Microsoft.WindowsStore) }
    Item terminal     'Windows Terminal'              winget Microsoft.WindowsTerminal Microsoft.WindowsTerminal
    Item notepad      'Notepad with tabs (the classic one is always there)' store 9MSMLRH6LZF3 Microsoft.WindowsNotepad
    Item calculator   'Calculator'                    store 9WZDNCRFHVN5 Microsoft.WindowsCalculator
    Item photos       'Photos'                        store 9WZDNCRFJBH4 Microsoft.Windows.Photos
    Item snipping     'Snipping Tool (Win+Shift+S; can record the screen)' store 9MZ95KL8MR0L Microsoft.ScreenSketch
    Item paint        'Paint'                         store 9PCFS5B6T72H Microsoft.Paint
    Item camera       'Camera'                        store 9WZDNCRFJBBG Microsoft.WindowsCamera
    Item clock        'Clock, alarms and timers'      store 9WZDNCRFJ3PR Microsoft.WindowsAlarms
    Item stickynotes  'Sticky Notes'                  store 9NBLGGH4QGHW Microsoft.MicrosoftStickyNotes
    Item recorder     'Sound Recorder'                store 9WZDNCRFHWKN Microsoft.WindowsSoundRecorder
    Item mediaplayer  'Media Player'                  store 9WZDNCRFJ3PT Microsoft.ZuneMusic
    Item phonelink    'Phone Link'                    store 9NMPJ99VJBWV Microsoft.YourPhone
    Item quickassist  'Quick Assist remote help'      store 9P7BP5VNWKX5 MicrosoftCorporationII.QuickAssist
    Item xbox         'Xbox app'                      store 9MV0B5HZVK9Z @('Microsoft.GamingApp', 'Microsoft.XboxIdentityProvider', 'Microsoft.Xbox.TCUI')
    Item onedrive     'OneDrive'                      winget Microsoft.OneDrive
    Item glazewm      'GlazeWM + Zebar: tiling windows and a slim bar, like i3' winget @('glzr-io.glazewm', 'glzr-io.zebar')
    Item startallback 'StartAllBack: classic taskbar (paid)' winget StartIsBack.StartAllBack
    Item explorerpatcher 'ExplorerPatcher: Windows 10 taskbar' winget valinet.ExplorerPatcher
    Item windhawk     'Windhawk: small Windows mods'  winget RamenSoftware.Windhawk
    Item hyperv       'Hyper-V'                       feature Microsoft-Hyper-V-All
    Item sandbox      'Windows Sandbox'               feature Containers-DisposableClientVM
    Item netfx3       '.NET Framework 3.5'            feature NetFx3
    Item wsl          'Windows Subsystem for Linux'   custom $null $null `
        { & wsl.exe --install --no-distribution; if ($LASTEXITCODE) { throw "wsl code $LASTEXITCODE" } } `
        { & wsl.exe --uninstall; if ($LASTEXITCODE) { throw "wsl code $LASTEXITCODE" } } `
        { Test-Path "$env:ProgramFiles\WSL\wsl.exe" }
    Item rdp          'Remote Desktop into this PC'   custom $null $null `
        { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 0; Enable-NetFirewallRule -Group '@FirewallAPI.dll,-28752'
          Write-Host 'Your account needs a password before you can connect.' } `
        { Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' fDenyTSConnections 1; Disable-NetFirewallRule -Group '@FirewallAPI.dll,-28752' } `
        { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server').fDenyTSConnections -eq 0 }
    Item hibernate    'Hibernation and Fast Startup'  custom $null $null `
        { & powercfg.exe /hibernate on; if ($LASTEXITCODE) { throw "powercfg code $LASTEXITCODE" } } `
        { & powercfg.exe /hibernate off; if ($LASTEXITCODE) { throw "powercfg code $LASTEXITCODE" } } `
        { (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Power').HibernateEnabled -eq 1 }
    Item ssh-server   'OpenSSH server (start it with: Start-Service sshd)' capability 'OpenSSH.Server~*'
    Item rsat         'Remote server admin tools (all)' capability 'Rsat.*'
    Item ise          'PowerShell ISE'                capability 'Microsoft.Windows.PowerShell.ISE~*'
    Item wmic         'WMIC'                          capability 'WMIC~*'
    Item legacy-wmp   'Legacy Windows Media Player'   capability 'Media.WindowsMediaPlayer~*'
    Item hello-face   'Windows Hello face sign-in'    capability 'Hello.Face*'
)

if ($Action -notin 'list', 'enable', 'disable', 'check', 'cleanup', 'apps', 'trim') {
    Get-Content $PSCommandPath -TotalCount 9 | Select-Object -Skip 1; return
}
$picked = @()
if ($Action -in 'enable', 'disable') {
    if (-not $Names) { Write-Host "Say what to $Action. 'barepane list' shows the names."; exit 1 }
    foreach ($n in $Names) {
        $i = $items | Where-Object { $_.Name -eq $n }
        if (-not $i) { Write-Host "There's no '$n'. 'barepane list' shows the names."; exit 1 }
        $picked += $i
    }
}
if ($Action -eq 'apps') { & "$PSScriptRoot\List-Apps.ps1"; return }

# Everything else needs admin: reopen elevated if we aren't.
if (-not (Test-Admin)) {
    $a = "-NoProfile -NoExit -ExecutionPolicy Bypass -File `"$PSCommandPath`" $Action $(($picked | ForEach-Object { $_.Name }) -join ' ')"
    Start-Process powershell.exe -Verb RunAs -ArgumentList $a; return
}
Assert-BarepaneInstall $root

function Invoke-Winget([string[]]$Arguments) {
    & winget.exe @Arguments --disable-interactivity --accept-source-agreements
    # -1978335189: already installed and up to date
    if ($LASTEXITCODE -notin 0, -1978335189) { throw "winget code $LASTEXITCODE" }
}
function Set-Item2($i, [bool]$On) {
    switch ($i.Kind) {
        'custom' { if ($On) { & $i.On } else { & $i.Off } }
        { $_ -in 'store', 'winget' } {
            $source = if ($i.Kind -eq 'store') { 'msstore' } else { 'winget' }
            foreach ($id in $i.Id) {
                if ($On) { Invoke-Winget @('install', '--id', $id, '-e', '--source', $source, '--accept-package-agreements') }
                else { Invoke-Winget @('uninstall', '--id', $id, '-e') }
            }
        }
        'feature' {
            foreach ($id in $i.Id) {
                $r = if ($On) { Enable-WindowsOptionalFeature -Online -FeatureName $id -All -NoRestart } else { Disable-WindowsOptionalFeature -Online -FeatureName $id -NoRestart }
                if ($r.RestartNeeded) { Write-Host 'Restart to finish.' -ForegroundColor Yellow }
            }
        }
        'capability' {
            $caps = @(Get-WindowsCapability -Online | Where-Object { $_.Name -like $i.Id[0] })
            if (-not $caps) { throw "Windows doesn't offer $($i.Id[0])" }
            foreach ($c in $caps) {
                if ($On -and $c.State -ne 'Installed') { Write-Host "  $($c.Name)"; $c | Add-WindowsCapability -Online | Out-Null }
                if (-not $On -and $c.State -eq 'Installed') { Write-Host "  $($c.Name)"; $c | Remove-WindowsCapability -Online | Out-Null }
            }
        }
    }
}

switch ($Action) {
    'check' { & "$PSScriptRoot\Cleanup.ps1" -Check }
    'cleanup' { & "$PSScriptRoot\Cleanup.ps1" }
    'trim' { & dism.exe /Online /Cleanup-Image /StartComponentCleanup }
    'list' {
        Write-Host 'Checking what is on...'
        $caps = @(Get-WindowsCapability -Online | Where-Object { $_.State -eq 'Installed' } | Select-Object -ExpandProperty Name)
        $feat = @(Get-WindowsOptionalFeature -Online | Where-Object { $_.State -eq 'Enabled' } | Select-Object -ExpandProperty FeatureName)
        $appx = @(Get-AppxPackage | Select-Object -ExpandProperty Name)
        $inst = & winget.exe list --source winget --accept-source-agreements --disable-interactivity | Out-String
        $items | ForEach-Object {
            $i = $_
            $on = switch ($i.Kind) {
                'custom' { [bool](& $i.Test) }
                'store' { $appx -contains $i.Apps[0] }
                'winget' { $inst -match "(?i)\s$([regex]::Escape($i.Id[0]))\s" }
                'feature' { $feat -contains $i.Id[0] }
                'capability' { [bool]($caps -like $i.Id[0]) }
            }
            [pscustomobject]@{ On = if ($on) { '*' } else { '' }; Name = $i.Name; What = $i.What }
        } | Format-Table -AutoSize
    }
    default {
        $bad = 0
        foreach ($i in $picked) {
            Write-Host "`n$Action $($i.Name)" -ForegroundColor Cyan
            try {
                Set-Item2 $i ($Action -eq 'enable')
                if ($i.Apps) { Set-EnabledApps $root $i.Apps ($Action -eq 'enable') }
                Write-Host 'Done.' -ForegroundColor Green
            } catch { $bad++; Write-Warning "$($i.Name): $_" }
        }
        if ($bad) { exit 1 }
    }
}
