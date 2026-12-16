# The menu that "barepane list", "barepane enable" and the window all use.
# Kind: store/winget = package IDs, feature/capability = Windows parts, custom = On/Off/Test,
#       reg = Id rows of: key, name, value when on, value when off ($null deletes it).
# Apps: appx names, so "barepane cleanup" knows you want to keep them.
function Item($Name, $What, $Kind, $Id, $Apps, $On, $Off, $Test) {
    [pscustomobject]@{ Group = $script:group; Name = $Name; What = $What; Kind = $Kind; Id = @($Id); Apps = @($Apps | Where-Object { $_ }); On = $On; Off = $Off; Test = $Test }
}
$sysmon = "$env:windir\System32\Sysmon.exe"    # not the Sysinternals copy
$classicMenu = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}'
$items = @(
    $group = 'Microsoft apps'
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

    $group = 'Desktop and taskbar'
    Item desktop      'barepane desktop: tiling windows, slim bar, launcher (personal use only)' custom $null $null `
        { & "$PSScriptRoot\Desktop.ps1" On } { & "$PSScriptRoot\Desktop.ps1" Off } `
        { [bool](Get-ScheduledTask 'barepane desktop' -ErrorAction SilentlyContinue) }
    Item startallback 'StartAllBack: classic taskbar (paid)' winget StartIsBack.StartAllBack
    Item explorerpatcher 'ExplorerPatcher: Windows 10 taskbar' winget valinet.ExplorerPatcher
    Item windhawk     'Windhawk: small Windows mods'  winget RamenSoftware.Windhawk

    $group = 'Tools'
    Item pwsh         'PowerShell 7'                  winget Microsoft.PowerShell
    Item git          'Git'                           winget Git.Git
    Item vscode       'Visual Studio Code'            winget Microsoft.VisualStudioCode
    Item neovim       'Neovim'                        winget Neovim.Neovim
    Item fastfetch    'fastfetch: system info in the terminal' winget Fastfetch-cli.Fastfetch
    Item starship     'Starship shell prompt'         winget Starship.Starship
    Item sysinternals 'Sysinternals Suite'            winget Microsoft.Sysinternals.Suite
    Item powertoys    'PowerToys'                     winget Microsoft.PowerToys
    Item everything   'Everything: instant file search' winget voidtools.Everything
    Item 7zip         '7-Zip'                         winget 7zip.7zip
    Item firefox      'Firefox'                       winget Mozilla.Firefox
    Item vlc          'VLC media player'              winget VideoLAN.VLC
    Item steam        'Steam'                         winget Valve.Steam
    Item vcredist     'Visual C++ runtime that many games need' winget 'Microsoft.VCRedist.2015+.x64'

    $group = 'Tweaks'
    Item sudo         'sudo, in the same window like Linux' custom $null $null `
        { & sudo.exe config --enable normal; if ($LASTEXITCODE) { throw "sudo code $LASTEXITCODE" } } `
        { & sudo.exe config --enable disable; if ($LASTEXITCODE) { throw "sudo code $LASTEXITCODE" } } `
        { (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo' -ErrorAction SilentlyContinue).Enabled -gt 0 }
    Item update-delay 'Wait 4 days for monthly updates, 6 months for yearly ones' reg @(
        , @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferQualityUpdates', 1, $null)
        , @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferQualityUpdatesPeriodInDays', 4, $null)
        , @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferFeatureUpdates', 1, $null)
        , @('HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate', 'DeferFeatureUpdatesPeriodInDays', 180, $null))
    Item long-paths   'File paths over 260 characters' reg @(, @('HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem', 'LongPathsEnabled', 1, 0))
    Item end-task     'End task when you right-click the taskbar' reg @(, @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced\TaskbarDeveloperSettings', 'TaskbarEndTask', 1, 0))
    Item hidden-files 'Explorer: show hidden files'   reg @(, @('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced', 'Hidden', 1, 2))
    Item classic-menu 'Explorer: full right-click menu (sign out to see it)' custom $null $null `
        { $null = New-Item "$classicMenu\InprocServer32" -Force -Value '' } `
        { if (Test-Path $classicMenu) { Remove-Item $classicMenu -Recurse -Force } } `
        { Test-Path "$classicMenu\InprocServer32" }

    $group = 'Windows features'
    Item hyperv       'Hyper-V'                       feature Microsoft-Hyper-V-All
    Item sandbox      'Windows Sandbox'               feature Containers-DisposableClientVM
    Item netfx3       '.NET Framework 3.5'            feature NetFx3
    Item wsl          'Windows Subsystem for Linux'   custom $null $null `
        { & wsl.exe --install --no-distribution; if ($LASTEXITCODE) { throw "wsl code $LASTEXITCODE" } } `
        { & wsl.exe --uninstall; if ($LASTEXITCODE) { throw "wsl code $LASTEXITCODE" } } `
        { Test-Path "$env:ProgramFiles\WSL\wsl.exe" }
    Item sysmon       'Sysmon: detailed activity log, kept on this PC' custom $null $null `
        { $r = Enable-WindowsOptionalFeature -Online -FeatureName Sysmon -NoRestart
          if (-not (Test-Path $sysmon)) { throw $(if ($r.RestartNeeded) { 'restart Windows, then turn it on again' } else { 'sysmon.exe did not appear' }) }
          & $sysmon -i; if ($LASTEXITCODE) { throw "sysmon code $LASTEXITCODE" } } `
        { if (Get-Service Sysmon* -ErrorAction SilentlyContinue) { & $sysmon -u; if ($LASTEXITCODE) { throw "sysmon code $LASTEXITCODE" } }
          $null = Disable-WindowsOptionalFeature -Online -FeatureName Sysmon -NoRestart } `
        { [bool](Get-Service Sysmon* -ErrorAction SilentlyContinue) }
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
    Item legacy-wmp   'Legacy Windows Media Player'   capability 'Media.WindowsMediaPlayer~*'
    Item hello-face   'Windows Hello face sign-in'    capability 'Hello.Face*'
)
