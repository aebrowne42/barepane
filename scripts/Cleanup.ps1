<#
 Runs once at first sign-in, and again whenever you like - for example after a
 feature update brings apps back. Run from an elevated PowerShell.
   Cleanup.ps1          remove listed apps, reapply settings, then report
   Cleanup.ps1 -Check   report only, change nothing
#>
param([switch]$Check)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
Import-Module "$PSScriptRoot\Barepane.psm1" -Force

Assert-BarepaneInstall $root

New-Item -ItemType Directory -Force "$root\logs" | Out-Null
Start-Transcript "$root\logs\cleanup-$(Get-Date -Format yyyyMMdd-HHmmss).log" | Out-Null
try {
    $apps = Read-AppList "$root\config\apps.txt"
    $mine = @(Get-EnabledApps $root)
    $apps.remove = @($apps.remove | Where-Object { $mine -notcontains $_ })
    $csv = "$root\config\registry.csv"
    $tele = Read-TelemetryList "$root\config\telemetry.txt"

    if (-not $Check) {
        foreach ($p in Get-AppxProvisionedPackage -Online | Where-Object { $apps.remove -contains $_.DisplayName }) {
            Write-Host "Removing for new users: $($p.DisplayName)"
            try { Remove-AppxProvisionedPackage -Online -PackageName $p.PackageName | Out-Null } catch { Write-Warning $_ }
        }
        foreach ($p in Get-AppxPackage -AllUsers | Where-Object { $apps.remove -contains $_.Name }) {
            Write-Host "Removing: $($p.Name)"
            try { Remove-AppxPackage -Package $p.PackageFullName -AllUsers } catch { Write-Warning $_ }
        }
        $failed = Set-RegistryRows $csv @{ SOFTWARE = 'HKLM\SOFTWARE'; SYSTEM = 'HKLM\SYSTEM\CurrentControlSet'; USER = 'HKCU' }
        Write-Host "Registry settings applied, $failed failed."

        # Turn telemetry off now, and again at every startup.
        $ps = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f "$PSScriptRoot\Telemetry.ps1"
        $task = @{
            TaskName  = 'barepane telemetry'
            Action    = New-ScheduledTaskAction -Execute powershell.exe -Argument $ps
            Trigger   = New-ScheduledTaskTrigger -AtStartup
            Principal = New-ScheduledTaskPrincipal -UserId SYSTEM -RunLevel Highest
            Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
        }
        Register-ScheduledTask @task -Force | Out-Null
        Start-ScheduledTask 'barepane telemetry'
        $until = (Get-Date).AddMinutes(3)
        do { Start-Sleep 3 } while ((Get-ScheduledTask 'barepane telemetry').State -ne 'Ready' -and (Get-Date) -lt $until)
    }

    Write-Host "`n=== barepane report ==="
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    Write-Host "Windows: $($cv.EditionID) $($cv.DisplayVersion) build $($cv.CurrentBuild).$($cv.UBR)"
    $left = @(Get-AppxPackage -AllUsers | Where-Object { $apps.remove -contains $_.Name } | Select-Object -ExpandProperty Name -Unique)
    Write-Host "Unwanted apps still present: $(if ($left) { $left -join ', ' } else { 'none' })"
    $gone = @($apps.keep | Where-Object { -not (Get-AppxPackage -AllUsers -Name $_) })
    Write-Host "Kept apps that are missing:  $(if ($gone) { $gone -join ', ' } else { 'none' })"
    $wrong = @()
    foreach ($r in Import-Csv $csv) {
        $key = "$(@{ USER = 'HKCU:'; SOFTWARE = 'HKLM:\SOFTWARE'; SYSTEM = 'HKLM:\SYSTEM\CurrentControlSet' }[$r.Hive])\$($r.Path)"
        if ($r.Action -eq 'delkey') { if (Test-Path $key) { $wrong += $r.Why }; continue }
        $v = (Get-ItemProperty $key -ErrorAction SilentlyContinue).$($r.Name)
        if ($r.Action -eq 'set' -and "$v" -ne $r.Value) { $wrong += $r.Why }
        if ($r.Action -eq 'delvalue' -and $null -ne $v) { $wrong += $r.Why }
    }
    Write-Host "Settings not applied:        $(if ($wrong) { $wrong -join '; ' } else { 'none' })"
    $on = @(foreach ($s in $tele.service) {
        $svc = Get-Service $s.Name -ErrorAction SilentlyContinue
        $want = @{ auto = 'Automatic'; manual = 'Manual'; disabled = 'Disabled' }[$s.Start]
        if ($svc -and ("$($svc.StartType)" -ne $want -or ($s.Start -eq 'disabled' -and $svc.Status -ne 'Stopped'))) { "$($s.Name) ($($svc.Status), $($svc.StartType))" }
    })
    $on += @(Get-ListedTask $tele | Where-Object { $_.State -ne 'Disabled' } | ForEach-Object { $_.TaskName })
    Write-Host "Telemetry still on:          $(if ($on) { $on -join ', ' } else { 'none' })"
    $keep = @(Get-ScheduledTask -TaskPath '\Microsoft\Windows\PI\' -TaskName 'Secure-Boot-Update' -ErrorAction SilentlyContinue)
    Write-Host "Secure Boot update task:     $(if ($keep) { $keep[0].State } else { 'not found' })"
    $parts = Read-FeatureList "$root\config\features.txt"
    $caps = @(Get-WindowsCapability -Online | Where-Object { $_.State -eq 'Installed' } | Select-Object -ExpandProperty Name)
    $still = @($parts.capability | Where-Object { $c = $_; $caps | Where-Object { $_.StartsWith($c) } })
    Write-Host "Optional parts present:      $(if ($still) { $still -join ', ' } else { 'none' })"
    Write-Host "Turned on by you:            $(if ($mine) { $mine -join ', ' } else { 'none' })"
    foreach ($s in 'WinDefend', 'wuauserv', 'mpssvc') {
        $svc = Get-Service $s -ErrorAction SilentlyContinue
        Write-Host "Service ${s}: $(if ($svc) { "$($svc.Status), $($svc.StartType)" } else { 'MISSING' })"
    }
    Write-Host "winget: $(if (Get-Command winget -ErrorAction SilentlyContinue) { 'found' } else { 'not found (can take a few minutes after first sign-in)' })"
}
finally { Stop-Transcript | Out-Null }
