<#
 Turns the official Windows 11 ISO into your custom one. Run elevated:
   powershell -ExecutionPolicy Bypass -File .\Build.ps1

 -Target VM  (default) fully automatic. WIPES DISK 0, but shuts down on anything
             that isn't a Hyper-V VM.
 -Target PC  asks you which disk to use.
 -CustomDesktop  adds the optional barepane desktop: tiling windows, a slim bar and a
             launcher. For personal use only, because of komorebi's license.
#>
param(
    [ValidateSet('VM', 'PC')][string]$Target = 'VM',
    [string]$Iso,
    [ValidatePattern('^[A-Za-z0-9_-]{1,20}$')][string]$UserName = 'user',
    [string]$Edition = 'Windows 11 Pro',
    [switch]$CustomDesktop
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = $PSScriptRoot
$work = "$root\work"; $tree = "$work\iso"; $mount = "$work\mount"; $tempWim = "$work\install.wim"
Import-Module "$root\scripts\Barepane.psm1" -Force
function Step($t) { Write-Host "`n[$(Get-Date -Format HH:mm:ss)] $t" -ForegroundColor Cyan }

# --- Checks ---
if (-not (Test-Admin)) { throw 'Run this from an elevated PowerShell.' }
if (-not $Iso) {
    $Iso = Get-ChildItem "$root\iso\*.iso" | Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
}
if (-not $Iso -or -not (Test-Path $Iso)) { throw "No ISO found in $root\iso" }
$vol = Get-Volume -DriveLetter $root.Substring(0, 1)
if ($vol.FileSystem -ne 'NTFS') { throw 'The build folder must be on an NTFS drive.' }
if ($vol.SizeRemaining -lt 60GB) { throw 'Need at least 60 GB free.' }
$apps = Read-AppList "$root\config\apps.txt"
$tele = Read-TelemetryList "$root\config\telemetry.txt"
$parts = Read-FeatureList "$root\config\features.txt"

function Find-Oscdimg {
    $c = Get-Command oscdimg.exe -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\Microsoft.OSCDIMG*", "$env:ProgramFiles\WinGet\Packages\Microsoft.OSCDIMG*",
        "${env:ProgramFiles(x86)}\Windows Kits\10\Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg" `
        -Filter oscdimg.exe -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1 -ExpandProperty FullName
}
$oscdimg = Find-Oscdimg
if (-not $oscdimg) { throw "oscdimg is missing. Install it, then run this again:`n  winget install --id Microsoft.OSCDIMG -e --source winget" }

# First, so a failed download stops the build before the slow part.
if ($CustomDesktop) {
    Step 'Getting the custom desktop'
    Save-DesktopFiles "$root\config\desktop.txt" "$root\downloads"
}

# --- Clear leftovers from an earlier run ---
foreach ($h in 'WB_SOFTWARE', 'WB_SYSTEM', 'WB_USER') { if (Test-RegValue "HKLM\$h") { & reg.exe unload "HKLM\$h" | Out-Null } }
if (Get-WindowsImage -Mounted | Where-Object { $_.Path -eq $mount }) {
    Step 'Discarding an image left mounted by an earlier run'
    Dismount-WindowsImage -Path $mount -Discard | Out-Null
}
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory -Force $tree, $mount, "$root\out", "$root\logs" | Out-Null
Start-Transcript "$root\logs\build-$(Get-Date -Format yyyyMMdd-HHmmss).log" | Out-Null

$isoMounted = $false; $imgMounted = $false; $hives = @()
try {
    Step "Copying files from $(Split-Path $Iso -Leaf)"
    $letter = (Mount-DiskImage $Iso -PassThru | Get-Volume).DriveLetter
    $isoMounted = $true
    & robocopy.exe "${letter}:\" $tree /E /A-:R /XF install.wim install.esd /NFL /NDL /NJH /NJS /NP | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy failed (robocopy code $LASTEXITCODE)" }

    Step "Extracting $Edition"
    $src = Get-ChildItem "${letter}:\sources\install.*" | Where-Object { $_.Extension -in '.wim', '.esd' } | Select-Object -First 1 -ExpandProperty FullName
    $index = (Get-WindowsImage -ImagePath $src | Where-Object { $_.ImageName -eq $Edition }).ImageIndex
    if (-not $index) { throw "'$Edition' is not in this ISO" }
    Export-WindowsImage -SourceImagePath $src -SourceIndex $index -DestinationImagePath $tempWim -CompressionType Max | Out-Null
    Dismount-DiskImage $Iso | Out-Null; $isoMounted = $false

    Step 'Opening the image'
    Mount-WindowsImage -ImagePath $tempWim -Index 1 -Path $mount | Out-Null
    $imgMounted = $true

    Step 'Removing apps'
    foreach ($p in Get-AppxProvisionedPackage -Path $mount | Sort-Object DisplayName) {
        if ($apps.remove -contains $p.DisplayName) {
            Write-Host "  remove  $($p.DisplayName)"
            Remove-AppxProvisionedPackage -Path $mount -PackageName $p.PackageName | Out-Null
        }
        elseif ($apps.keep -contains $p.DisplayName) { Write-Host "  keep    $($p.DisplayName)" }
        else { Write-Warning "Not in apps.txt, leaving it in: $($p.DisplayName)" }
    }

    Step 'Removing optional parts'
    $caps = @(Get-WindowsCapability -Path $mount | Where-Object { $_.State -eq 'Installed' })
    foreach ($name in $parts.capability) {
        $found = @($caps | Where-Object { $_.Name.StartsWith($name) })
        if (-not $found) { Write-Warning "Not installed, skipped: $name" }
        foreach ($c in $found) {
            Write-Host "  remove  $($c.Name)"
            try { Remove-WindowsCapability -Path $mount -Name $c.Name | Out-Null } catch { Write-Warning "Couldn't remove $($c.Name): $_" }
        }
    }
    foreach ($name in $parts.feature) {
        $f = Get-WindowsOptionalFeature -Path $mount -FeatureName $name -ErrorAction SilentlyContinue
        if (-not $f -or $f.State -ne 'Enabled') { Write-Host "  already off  $name"; continue }
        Write-Host "  turn off  $name"
        try { Disable-WindowsOptionalFeature -Path $mount -FeatureName $name | Out-Null } catch { Write-Warning "Couldn't turn off ${name}: $_" }
    }

    if (Get-ChildItem "$root\drivers" -Filter *.inf -Recurse -ErrorAction SilentlyContinue) {
        Step 'Adding drivers'
        Add-WindowsDriver -Path $mount -Driver "$root\drivers" -Recurse | ForEach-Object { Write-Host "  $($_.ProviderName)  $(Split-Path $_.OriginalFileName -Leaf)" }
    }

    Step 'Applying settings'
    & reg.exe load HKLM\WB_SOFTWARE "$mount\Windows\System32\config\SOFTWARE" | Out-Null
    if ($LASTEXITCODE) { throw 'Could not load the SOFTWARE hive' }
    $hives += 'WB_SOFTWARE'
    & reg.exe load HKLM\WB_SYSTEM "$mount\Windows\System32\config\SYSTEM" | Out-Null
    if ($LASTEXITCODE) { throw 'Could not load the SYSTEM hive' }
    $hives += 'WB_SYSTEM'
    & reg.exe load HKLM\WB_USER "$mount\Users\Default\NTUSER.DAT" | Out-Null
    if ($LASTEXITCODE) { throw 'Could not load the default user hive' }
    $hives += 'WB_USER'
    $failed = Set-RegistryRows "$root\config\registry.csv" @{ SOFTWARE = 'HKLM\WB_SOFTWARE'; SYSTEM = 'HKLM\WB_SYSTEM\ControlSet001'; USER = 'HKLM\WB_USER' }
    # Cosmetic, so a refused setting only warns.
    $null = Set-RegistryRows "$root\config\look.csv" @{ SOFTWARE = 'HKLM\WB_SOFTWARE'; USER = 'HKLM\WB_USER' }
    $failed += Set-TelemetryRegistry $tele 'HKLM\WB_SYSTEM\ControlSet001'
    $failed += Set-TelemetryRegistry $parts 'HKLM\WB_SYSTEM\ControlSet001'
    if ($failed) { throw "$failed registry settings failed - see the warnings above" }
    # Makes the barepane and bp commands work from the first sign-in.
    Add-ToPath ([Microsoft.Win32.Registry]::LocalMachine) 'WB_SYSTEM\ControlSet001' 'C:\barepane'
    foreach ($h in @($hives)) {
        & reg.exe unload "HKLM\$h" | Out-Null
        if ($LASTEXITCODE) { throw "Could not unload $h" }
        $hives = @($hives | Where-Object { $_ -ne $h })
    }

    Step 'Adding barepane and the black theme to the image'
    New-Item -ItemType Directory -Force "$mount\barepane" | Out-Null
    # These scripts run as SYSTEM, so only SYSTEM and Administrators may change them.
    & icacls.exe "$mount\barepane" /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
    if ($LASTEXITCODE) { throw 'Could not set permissions on the barepane folder' }
    Copy-Item "$root\config", "$root\scripts", "$root\barepane.cmd", "$root\bp.cmd" "$mount\barepane" -Recurse -Force
    Set-Content "$mount\barepane\image.txt" "Built $(Get-Date -Format 'yyyy-MM-dd HH:mm') from $(Split-Path $Iso -Leaf), target $Target$(if ($CustomDesktop) { ', custom desktop' })"
    # FirstLogon.ps1 turns the desktop on when it finds this folder.
    if ($CustomDesktop) { Copy-Item "$root\downloads" "$mount\barepane\desktop" -Recurse }
    Copy-Item "$root\config\barepane.theme" "$mount\Windows\Resources\Themes\barepane.theme" -Force
    Add-Type -AssemblyName System.Drawing
    $bmp = New-Object Drawing.Bitmap 1920, 1080
    $g = [Drawing.Graphics]::FromImage($bmp); $g.Clear([Drawing.Color]::Black); $g.Dispose()
    $bmp.Save("$mount\barepane\black.jpg", [Drawing.Imaging.ImageFormat]::Jpeg); $bmp.Dispose()

    Step 'Saving the image (slow)'
    Dismount-WindowsImage -Path $mount -Save | Out-Null
    $imgMounted = $false
    Export-WindowsImage -SourceImagePath $tempWim -SourceIndex 1 -DestinationImagePath "$tree\sources\install.wim" -CompressionType Max | Out-Null
    Remove-Item $tempWim -Force

    Step "Writing autounattend.xml ($Target)"
    $xml = Get-Content "$root\config\autounattend.template.xml" -Raw
    $drop = if ($Target -eq 'VM') { 'PC' } else { 'VM' }
    $xml = [regex]::Replace($xml, "(?s)<!--$drop-ONLY-BEGIN-->.*?<!--$drop-ONLY-END-->", '')
    $guard = 'cmd.exe /c reg query HKLM\HARDWARE\DESCRIPTION\System\BIOS /v SystemProductName | find "Virtual Machine" || (echo VM-only ISO. Shutting down. & wpeutil shutdown & ping -n 9999 127.0.0.1)'
    $values = @{
        GUARD       = $guard
        USER        = $UserName
        LOCALE      = (Get-Culture).Name
        INPUTLOCALE = (Get-WinUserLanguageList)[0].InputMethodTips[0]
        TIMEZONE    = (Get-TimeZone).Id
        HIDEWIFI    = if ($Target -eq 'VM') { 'true' } else { 'false' }
    }
    foreach ($k in $values.Keys) { $xml = $xml.Replace("{{$k}}", [Security.SecurityElement]::Escape($values[$k])) }
    if ($xml -match '\{\{[A-Z]+\}\}') { throw "Unfilled value in autounattend.xml: $($Matches[0])" }
    $null = [xml]$xml
    [IO.File]::WriteAllText("$tree\autounattend.xml", $xml, (New-Object Text.UTF8Encoding $false))

    Step 'Creating the ISO'
    $name = if ($Target -eq 'VM') { 'barepane-VM-WIPES-DISK' } else { 'barepane-PC' }
    $out = "$root\out\$name$(if ($CustomDesktop) { '-desktop' }).iso"
    # The VM version skips "Press any key to boot from CD". New-TestVM.ps1 boots the
    # disk first, so Setup doesn't start over after its first restart.
    $efi = if ($Target -eq 'VM') { 'efisys_noprompt.bin' } else { 'efisys.bin' }
    $boot = "2#p0,e,b$tree\boot\etfsboot.com#pEF,e,b$tree\efi\microsoft\boot\$efi"
    & $oscdimg -m -o -u2 -udfver102 "-bootdata:$boot" -lBAREPANE $tree $out
    if ($LASTEXITCODE) { throw "oscdimg failed (code $LASTEXITCODE)" }
    Remove-Item $work -Recurse -Force

    Step 'Done'
    Write-Host ("{0}  ({1:N1} GB)" -f $out, ((Get-Item $out).Length / 1GB)) -ForegroundColor Green
}
finally {
    foreach ($h in $hives) { & reg.exe unload "HKLM\$h" | Out-Null }
    if ($imgMounted) { Write-Host 'Discarding the unfinished image...'; Dismount-WindowsImage -Path $mount -Discard | Out-Null }
    if ($isoMounted) { Dismount-DiskImage $Iso | Out-Null }
    Stop-Transcript | Out-Null
}
