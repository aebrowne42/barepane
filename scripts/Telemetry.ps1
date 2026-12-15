<#
 Turns off everything in config\telemetry.txt. Cleanup.ps1 sets this to run as
 SYSTEM at every startup, because Windows updates can turn items back on.
   Telemetry.ps1         turn telemetry off
   Telemetry.ps1 -Undo   restore the Windows defaults and remove the startup task
#>
param([switch]$Undo)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force
Assert-BarepaneInstall $root

$rule = 'barepane: block DiagTrack'
$list = Read-TelemetryList "$root\config\telemetry.txt"
New-Item -ItemType Directory -Force "$root\logs" | Out-Null
Start-Transcript "$root\logs\telemetry.log" | Out-Null      # overwritten each run
try {
    if ($Undo) { Unregister-ScheduledTask -TaskName 'barepane telemetry' -Confirm:$false -ErrorAction SilentlyContinue }

    $failed = Set-TelemetryRegistry $list 'HKLM\SYSTEM\CurrentControlSet' -Undo:$Undo
    foreach ($s in $list.service) {
        if (-not (Get-Service $s.Name -ErrorAction SilentlyContinue)) { continue }
        $start = if ($Undo) { $s.Default } else { $s.Start }
        try {
            Set-Service $s.Name -StartupType @{ auto = 'Automatic'; manual = 'Manual'; disabled = 'Disabled' }[$start]
            if ($start -eq 'disabled') { Stop-Service $s.Name -Force }
        } catch { $failed++; Write-Warning "Service $($s.Name): $_" }
    }
    foreach ($t in Get-ListedTask $list) {
        try {
            if ($Undo) { $t | Enable-ScheduledTask | Out-Null }
            elseif ($t.State -ne 'Disabled') { $t | Disable-ScheduledTask | Out-Null; Write-Host "Disabled $($t.TaskPath)$($t.TaskName)" }
        } catch { $failed++; Write-Warning "Task $($t.TaskPath)$($t.TaskName): $_" }
    }
    # Second layer: if an update turns the service back on, it still can't connect out.
    $have = Get-NetFirewallRule -DisplayName $rule -ErrorAction SilentlyContinue
    if ($Undo) { if ($have) { $have | Remove-NetFirewallRule } }
    elseif (-not $have) { New-NetFirewallRule -DisplayName $rule -Direction Outbound -Action Block -Service DiagTrack | Out-Null }
    Write-Host "Telemetry $(if ($Undo) { 'restored to Windows defaults' } else { 'off' }), $failed failed."
}
finally { Stop-Transcript | Out-Null }
