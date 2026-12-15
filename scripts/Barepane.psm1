# Shared by Build.ps1 (offline image) and Cleanup.ps1 (running Windows).

function Read-AppList([string]$Path) {
    $list = @{ keep = @(); remove = @() }
    foreach ($line in Get-Content $Path) {
        $line = ($line -replace '#.*$', '').Trim()
        if (-not $line) { continue }
        if ($line -notmatch '^(keep|remove)\s+(\S+)$') { throw "Can't read this line in ${Path}: $line" }
        $list[$Matches[1].ToLower()] += $Matches[2]
    }
    $list
}

# $Roots maps the CSV's Hive column to a registry root, for example
#   @{ SOFTWARE = 'HKLM\WB_SOFTWARE'; USER = 'HKLM\WB_USER' }   offline
#   @{ SOFTWARE = 'HKLM\SOFTWARE';    USER = 'HKCU' }           running system
function Set-RegistryRows([string]$Csv, [hashtable]$Roots) {
    $failed = 0
    foreach ($r in Import-Csv $Csv) {
        if (-not $Roots.ContainsKey($r.Hive)) { throw "Unknown hive '$($r.Hive)' in $Csv" }
        $key = "$($Roots[$r.Hive])\$($r.Path)"
        $a = $null   # stays empty when there is nothing to delete
        switch ($r.Action) {
            'set' { $a = @('add', $key, '/v', $r.Name, '/t', $r.Type, '/d', $r.Value.Replace('"', '\"'), '/f') }
            'delvalue' {
                if (Test-RegValue $key $r.Name) { $a = @('delete', $key, '/v', $r.Name, '/f') }
            }
            'delkey' {
                if (Test-RegValue $key) { $a = @('delete', $key, '/f') }
            }
            default { throw "Unknown action '$($r.Action)' in $Csv" }
        }
        if (-not $a) { continue }
        & reg.exe $a | Out-Null
        if ($LASTEXITCODE -ne 0) { $failed++; Write-Warning "Failed: $($r.Why)  [$key $($r.Name)]" }
    }
    $failed
}

# reg.exe is used instead of the HKLM: drive because PowerShell keeps handles
# open, which stops an offline hive from unloading.
function Test-RegValue([string]$Key, [string]$Name) {
    $q = if ($Name) { "reg.exe query `"$Key`" /v `"$Name`"" } else { "reg.exe query `"$Key`"" }
    cmd.exe /c "$q >nul 2>&1"
    $LASTEXITCODE -eq 0
}

function Read-TelemetryList([string]$Path) {
    $list = @{ service = @(); logger = @(); task = @() }
    foreach ($line in Get-Content $Path) {
        $line = $line.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -match '^service\s+(\S+)\s+(auto|manual|disabled)\s+(auto|manual|disabled)$') {
            $list.service += [pscustomobject]@{ Name = $Matches[1]; Start = $Matches[2]; Default = $Matches[3] }
        }
        elseif ($line -match '^logger\s+(\S+)\s+([01])$') { $list.logger += [pscustomobject]@{ Name = $Matches[1]; Default = $Matches[2] } }
        elseif ($line -match '^task\s+(\\.+\\)([^\\]+)$') { $list.task += [pscustomobject]@{ Path = $Matches[1]; Name = $Matches[2] } }
        else { throw "Can't read this line in ${Path}: $line" }
    }
    $list
}

# Services and boot loggers live in the registry, so this works offline too.
function Set-TelemetryRegistry($List, [string]$ControlSet, [switch]$Undo) {
    $failed = 0
    $code = @{ auto = 2; manual = 3; disabled = 4 }
    $rows = @()
    foreach ($s in $List.service) { $rows += , @("$ControlSet\Services\$($s.Name)", $code[$(if ($Undo) { $s.Default } else { $s.Start })]) }
    foreach ($l in $List.logger) { $rows += , @("$ControlSet\Control\WMI\Autologger\$($l.Name)", $(if ($Undo) { $l.Default } else { 0 })) }
    foreach ($row in $rows) {
        if (-not (Test-RegValue $row[0] 'Start')) { Write-Warning "Not in this Windows, skipped: $($row[0])"; continue }
        & reg.exe add $row[0] /v Start /t REG_DWORD /d $row[1] /f | Out-Null
        if ($LASTEXITCODE -ne 0) { $failed++; Write-Warning "Failed: $($row[0])" }
    }
    $failed
}

# Tasks from the list that exist on this machine.
function Get-ListedTask($List) {
    $want = @($List.task | ForEach-Object { "$($_.Path)$($_.Name)" })
    Get-ScheduledTask | Where-Object { $want -contains "$($_.TaskPath)$($_.TaskName)" }
}

function Read-FeatureList([string]$Path) {
    $list = @{ capability = @(); feature = @(); service = @(); logger = @() }
    foreach ($line in Get-Content $Path) {
        $line = $line.Trim()
        if (-not $line -or $line.StartsWith('#')) { continue }
        if ($line -match '^(capability|feature)\s+(\S+)$') { $list[$Matches[1]] += $Matches[2] }
        elseif ($line -match '^service\s+(\S+)\s+(auto|manual|disabled)\s+(auto|manual|disabled)$') {
            $list.service += [pscustomobject]@{ Name = $Matches[1]; Start = $Matches[2]; Default = $Matches[3] }
        }
        else { throw "Can't read this line in ${Path}: $line" }
    }
    $list
}

# Apps turned on with "barepane enable" are remembered, so cleanup leaves them alone.
function Get-EnabledApps([string]$Root) {
    if (Test-Path "$Root\enabled.txt") { Get-Content "$Root\enabled.txt" | Where-Object { $_ } }
}
function Set-EnabledApps([string]$Root, [string[]]$Apps, [bool]$On) {
    $now = @(Get-EnabledApps $Root | Where-Object { $Apps -notcontains $_ })
    if ($On) { $now += $Apps }
    Set-Content "$Root\enabled.txt" $now
}

# Adds a folder to the system PATH. $ControlSet is below $Hive, so this works offline too.
function Add-ToPath([Microsoft.Win32.RegistryKey]$Hive, [string]$ControlSet, [string]$Folder) {
    $k = $Hive.OpenSubKey("$ControlSet\Control\Session Manager\Environment", $true)
    if (-not $k) { throw "No environment key under $ControlSet" }
    try {
        $path = [string]$k.GetValue('Path', '', 'DoNotExpandEnvironmentNames')
        if (-not $path) { throw "The PATH under $ControlSet is empty, so it was left alone" }
        if (($path -split ';') -notcontains $Folder) { $k.SetValue('Path', "$($path.TrimEnd(';'));$Folder", 'ExpandString') }
    } finally { $k.Close() }
}

function Test-Admin {
    $id = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    $id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Build.ps1 puts image.txt in the image. Without it this is an ordinary PC, such as
# the one you build on, and these scripts must not change it.
function Assert-BarepaneInstall([string]$Root) {
    if (-not (Test-Admin)) { throw 'Run this from an elevated PowerShell.' }
    if (-not (Test-Path "$Root\image.txt")) { throw "This Windows wasn't installed from a barepane ISO, so nothing was changed." }
}

Export-ModuleMember -Function Read-AppList, Set-RegistryRows, Test-RegValue, Read-TelemetryList, Set-TelemetryRegistry, Get-ListedTask,
    Read-FeatureList, Get-EnabledApps, Set-EnabledApps, Add-ToPath, Test-Admin, Assert-BarepaneInstall
