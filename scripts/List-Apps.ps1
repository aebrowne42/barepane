# Lists installed appx packages. Elevated: all users. Otherwise: just you.
#   List-Apps.ps1 -Csv C:\apps.csv    also save to a file
param([string]$Csv)
$id = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
$all = $id.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$apps = Get-AppxPackage -AllUsers:$all | ForEach-Object {
    [pscustomobject]@{
        Type      = if ($_.IsFramework) { 'Framework' } elseif ($_.SignatureKind -eq 'System') { 'System' } else { 'App' }
        Name      = $_.Name
        Version   = $_.Version
        Removable = -not $_.NonRemovable
    }
} | Sort-Object Type, Name, Version -Unique

$apps | Format-Table -AutoSize
$apps | Group-Object Type | ForEach-Object { "$($_.Name): $($_.Count)" }
if ($Csv) { $apps | Export-Csv $Csv -NoTypeInformation; "Saved to $Csv" }
if (-not $all) { 'Not elevated: showing the current user only.' }
