# Runs once, at the first sign-in after installing. Each part is separate, so one
# failure doesn't stop the rest. Log: C:\barepane\logs\firstlogon.log
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force
Assert-BarepaneInstall $root

New-Item -ItemType Directory -Force "$root\logs" | Out-Null
try { & "$PSScriptRoot\Cleanup.ps1" } catch { Write-Warning "Cleanup: $_" }

Start-Transcript "$root\logs\firstlogon.log" | Out-Null
function Part($Name, [scriptblock]$Do) {
    try { & $Do; Write-Host "ok      $Name" } catch { Write-Warning "$Name failed: $_" }
}
Part 'Look' {
    $n = Set-RegistryRows "$root\config\look.csv" @{ SOFTWARE = 'HKLM\SOFTWARE'; USER = 'HKCU' }
    if ($n) { throw "$n settings failed" }
}
Part 'Black desktop, no animations' {
    Add-Type -Namespace WB -Name Native -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool SystemParametersInfo(uint a, uint p, string v, uint f);
[DllImport("user32.dll", EntryPoint = "SystemParametersInfoW", SetLastError = true)] public static extern bool SystemParametersInfoPtr(uint a, uint p, IntPtr v, uint f);
[DllImport("user32.dll")] public static extern bool SetSysColors(int n, int[] e, int[] c);
'@
    Set-ItemProperty 'HKCU:\Control Panel\Colors' Background '0 0 0'
    [void][WB.Native]::SetSysColors(1, @(1), @(0))
    [void][WB.Native]::SystemParametersInfo(0x14, 0, '', 3)                   # no wallpaper
    [void][WB.Native]::SystemParametersInfoPtr(0x1043, 0, [IntPtr]::Zero, 3)  # "Animation effects" off
}
Part 'Reserved storage off' { Set-WindowsReservedStorageState -State Disabled | Out-Null }
Part 'Hibernation' {
    if (Get-CimInstance Win32_Battery) { Write-Host 'Battery found, leaving hibernation on.' }
    else { & powercfg.exe /hibernate off; if ($LASTEXITCODE) { throw "powercfg code $LASTEXITCODE" } }
}
Part 'barepane command' { Add-ToPath ([Microsoft.Win32.Registry]::LocalMachine) 'SYSTEM\CurrentControlSet' $root }   # already in the image
Part 'Start menu entry' { Add-BarepaneShortcut $root }
if (Test-Path "$root\desktop") { Part 'Custom desktop' { & "$PSScriptRoot\Desktop.ps1" On } }    # only in images built with -CustomDesktop
Stop-Transcript | Out-Null
Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue    # restarts itself with the new look
