<#
 The optional barepane desktop: tiling windows, a slim bar and a launcher. Use
   barepane enable desktop      or build the ISO with -CustomDesktop
   barepane disable desktop     puts the normal taskbar back
 Your settings are in %USERPROFILE%\.config\barepane. Turning it off keeps them.
#>
param([Parameter(Mandatory)][ValidateSet('On', 'Off')][string]$Set)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'    # downloads are very slow with the progress bar
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force
Assert-BarepaneInstall $root
$folder = "$root\desktop"; $exe = "$folder\barepane-desktop.exe"; $task = 'barepane desktop'

function Stop-Desktop {
    if (-not (Test-Path $exe)) { return }
    $p = Start-Process $exe -ArgumentList '--exit' -PassThru -Wait
    if ($p.ExitCode) { Get-Process barepane-desktop -ErrorAction SilentlyContinue | Stop-Process -Force }
}
function Get-Komorebi {
    Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' | Where-Object { $_.DisplayName -eq 'komorebi' -and $_.PSChildName -like '{*}' } | Select-Object -First 1
}
function Invoke-Msi([string]$Arguments) {
    $p = Start-Process msiexec.exe -ArgumentList "$Arguments /qn /norestart" -PassThru -Wait
    if ($p.ExitCode -notin 0, 3010) { throw "the komorebi installer failed (code $($p.ExitCode))" }
}

if ($Set -eq 'Off') {
    Stop-Desktop
    if (Get-ScheduledTask $task -ErrorAction SilentlyContinue) { Unregister-ScheduledTask $task -Confirm:$false }
    $old = Get-Komorebi
    if ($old) { Invoke-Msi "/x $($old.PSChildName)" }
    Remove-Item $folder -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'The normal taskbar is back.'
    return
}

# Smart App Control blocks programs without a signature, and neither komorebi nor our own program has one.
if ((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy' -ErrorAction SilentlyContinue).VerifiedAndReputablePolicyState -eq 1) {
    throw 'Smart App Control is on and would block this desktop, so nothing was changed'
}
Write-Host 'Getting the files...'
Save-DesktopFiles "$root\config\desktop.txt" $folder
Stop-Desktop
Write-Host 'Installing komorebi...'
Invoke-Msi "/i `"$folder\komorebi.msi`""

Write-Host 'Compiling the bar and launcher...'
New-DesktopExe "$PSScriptRoot\Desktop.cs" $exe

$mine = "$env:USERPROFILE\.config\barepane"
$null = New-Item -ItemType Directory -Force $mine
foreach ($f in 'komorebi.json', 'keys.txt') { if (-not (Test-Path "$mine\$f")) { Copy-Item "$root\config\$f" $mine } }

# A task rather than the Startup folder: it starts without a delay, and without admin
# rights even when this script has them.
$new = @{
    TaskName  = $task
    Action    = New-ScheduledTaskAction -Execute $exe
    Trigger   = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    Principal = New-ScheduledTaskPrincipal -UserId "$env:USERDOMAIN\$env:USERNAME" -LogonType Interactive -RunLevel Limited
    Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit 0 -Priority 4
}
Register-ScheduledTask @new -Force | Out-Null
Start-ScheduledTask $task
Write-Host 'On. Alt+Space opens the launcher, Alt+Enter a terminal. All keys: %USERPROFILE%\.config\barepane\keys.txt'
