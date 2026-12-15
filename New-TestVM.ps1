<#
 Creates the test VM, or wipes and recreates it. Run elevated:
   powershell -ExecutionPolicy Bypass -File .\New-TestVM.ps1
 It only ever deletes a VM with this name whose disks are all in the vm folder here.
#>
param(
    [string]$Name = 'barepane-test',
    [string]$Iso = "$PSScriptRoot\out\barepane-VM-WIPES-DISK.iso",
    [string]$Switch = 'Default Switch'
)
$ErrorActionPreference = 'Stop'
$vmRoot = "$PSScriptRoot\vm"
$vhd = "$vmRoot\$Name.vhdx"
if (-not (Test-Path $Iso)) { throw "Build the ISO first: $Iso not found" }
if (-not (Get-VMSwitch -Name $Switch -ErrorAction SilentlyContinue)) {
    throw "No virtual switch called '$Switch'. Pass one of these with -Switch: $((Get-VMSwitch).Name -join ', ')"
}

$old = Get-VM -Name $Name -ErrorAction SilentlyContinue
if ($old) {
    $foreign = @($old | Get-VMHardDiskDrive | Where-Object { $_.Path -notlike "$vmRoot\*" })
    if ($foreign) { throw "A VM named '$Name' uses disks outside $vmRoot, so I won't delete it." }
    Write-Host "Deleting the old '$Name' VM"
    if ($old.State -ne 'Off') { Stop-VM -VM $old -TurnOff -Force }
    Get-VMSnapshot -VM $old | Remove-VMSnapshot
    while ((Get-VM -Name $Name).Status -match 'Merging') { Start-Sleep 2 }
    Remove-VM -VM $old -Force
}
if (Test-Path $vhd) { Remove-Item $vhd -Force }
New-Item -ItemType Directory -Force $vmRoot | Out-Null

$vm = New-VM -Name $Name -Generation 2 -MemoryStartupBytes 4GB -NewVHDPath $vhd -NewVHDSizeBytes 64GB -Path $vmRoot -SwitchName $Switch
Set-VM -VM $vm -ProcessorCount 4 -AutomaticCheckpointsEnabled $false -DynamicMemory -MemoryMinimumBytes 2GB -MemoryMaximumBytes 8GB
Set-VMKeyProtector -VM $vm -NewLocalKeyProtector
Enable-VMTPM -VM $vm
$dvd = Add-VMDvdDrive -VM $vm -Path $Iso -Passthru
$disk = Get-VMHardDiskDrive -VM $vm
# Disk first: it's empty the first time, so the VM falls through to the ISO.
Set-VMFirmware -VM $vm -EnableSecureBoot On -SecureBootTemplate MicrosoftWindows -BootOrder $disk, $dvd
Start-VM -VM $vm
Start-Process vmconnect.exe "localhost `"$Name`""
Write-Host "'$Name' is running. Setup should finish on its own." -ForegroundColor Green
