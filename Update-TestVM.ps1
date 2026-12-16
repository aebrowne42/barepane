<#
 Copies the scripts and config from here into a running test VM, so you can try a
 change without building the ISO again. Run elevated:
   powershell -ExecutionPolicy Bypass -File .\Update-TestVM.ps1
 Changes to what gets removed from the image itself still need a new build.
#>
param([string]$Name = 'barepane-test')
$ErrorActionPreference = 'Stop'
$vm = Get-VM -Name $Name
if ($vm.State -ne 'Running') { throw "Start '$Name' and sign in first." }
# Matched by ID because the name is translated on non-English Windows.
$guest = Get-VMIntegrationService -VM $vm | Where-Object { $_.Id -like '*6C09BB55-D683-4DA0-8931-C9BF705F6480' }
if (-not $guest) { throw "'$Name' has no Guest Service Interface." }
if (-not $guest.Enabled) { $guest | Enable-VMIntegrationService; Start-Sleep 5 }

$files = @(Get-ChildItem "$PSScriptRoot\config", "$PSScriptRoot\scripts" -File) + @(Get-Item "$PSScriptRoot\barepane.cmd", "$PSScriptRoot\bp.cmd")
foreach ($f in $files) {
    $to = 'C:\barepane' + $f.FullName.Substring($PSScriptRoot.Length)
    Write-Host "  $to"
    Copy-VMFile -VM $vm -SourcePath $f.FullName -DestinationPath $to -FileSource Host -CreateFullPath -Force
}
Write-Host "Done. In the VM, run: bp ui" -ForegroundColor Green
