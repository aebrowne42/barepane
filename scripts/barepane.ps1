<#
   barepane ui                      the menu in a window
   barepane list                    what you can turn on, and what is on
   barepane enable  store hyperv    turn things on
   barepane enable  linux           packs turn on several things at once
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

. "$PSScriptRoot\Menu.ps1"    # $items
$packs = Read-PackList "$root\config\packs.txt" $items.Name

if ($Action -notin 'ui', 'list', 'state', 'enable', 'disable', 'check', 'cleanup', 'apps', 'trim') {
    Get-Content $PSCommandPath -TotalCount 11 | Select-Object -Skip 1; return
}
$picked = @()
if ($Action -in 'enable', 'disable') {
    if (-not $Names) { Write-Host "Say what to $Action. 'barepane list' shows the names."; exit 1 }
    $all = foreach ($n in $Names) {
        if (-not $packs.Contains($n)) { $n; continue }
        # Turning a pack off could remove things you use for other reasons, so name them yourself.
        if ($Action -eq 'disable') { Write-Host "$n is a pack. Name the things to turn off: $($packs[$n] -join ' ')"; exit 1 }
        $packs[$n]
    }
    foreach ($n in $all | Select-Object -Unique) {
        $i = $items | Where-Object { $_.Name -eq $n }
        if (-not $i) { Write-Host "There's no '$n'. 'barepane list' shows the names."; exit 1 }
        $picked += $i
    }
}
if ($Action -eq 'ui') { & "$PSScriptRoot\Ui.ps1"; return }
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
        'reg' { Set-RegItem $i.Id $On }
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

# Names of the menu items that are on.
function Get-ItemsOn {
    $caps = @(Get-WindowsCapability -Online | Where-Object { $_.State -eq 'Installed' } | Select-Object -ExpandProperty Name)
    $feat = @(Get-WindowsOptionalFeature -Online | Where-Object { $_.State -eq 'Enabled' } | Select-Object -ExpandProperty FeatureName)
    $appx = @(Get-AppxPackage | Select-Object -ExpandProperty Name)
    $inst = & winget.exe list --source winget --accept-source-agreements --disable-interactivity | Out-String
    foreach ($i in $items) {
        $on = switch ($i.Kind) {
            'custom' { [bool](& $i.Test) }
            'reg' { Test-RegItem $i.Id }
            'store' { $appx -contains $i.Apps[0] }
            'winget' { $inst -match "(?i)\s$([regex]::Escape($i.Id[0]))\s" }
            'feature' { $feat -contains $i.Id[0] }
            'capability' { [bool]($caps -like $i.Id[0]) }
        }
        if ($on) { $i.Name }
    }
}

switch ($Action) {
    'check' { & "$PSScriptRoot\Cleanup.ps1" -Check }
    'cleanup' { & "$PSScriptRoot\Cleanup.ps1" }
    'trim' { & dism.exe /Online /Cleanup-Image /StartComponentCleanup }
    'state' { Get-ItemsOn | ForEach-Object { "on $_" }; 'state done' }    # for the window
    'list' {
        Write-Host 'Checking what is on...'
        $on = @(Get-ItemsOn)
        foreach ($g in $items | Group-Object Group) {
            Write-Host "`n$($g.Name)" -ForegroundColor Cyan
            foreach ($i in $g.Group) { Write-Host (' {0} {1,-16} {2}' -f $(if ($on -contains $i.Name) { '*' } else { ' ' }), $i.Name, $i.What) }
        }
        Write-Host "`nPacks" -ForegroundColor Cyan
        foreach ($p in $packs.Keys) { Write-Host ('   {0,-16} {1}' -f $p, ($packs[$p] -join ', ')) }
        Write-Host "`n* = on"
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
