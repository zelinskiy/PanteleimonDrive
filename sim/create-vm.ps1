# Creates an empty Hyper-V VM for the simulation stand and attaches a Debian
# installer ISO. Run from an elevated PowerShell. Install Debian minimal
# (no desktop, with SSH server) by hand once, then run sim/provision.sh inside.
param(
    [Parameter(Mandatory = $true)][string]$IsoPath,
    [string]$Name = 'panteleimon-sim',
    [string]$VmDir = 'D:\VMs',
    [int]$MemoryGB = 4,
    [int]$DiskGB = 20,
    [int]$Cpus = 4
)
$ErrorActionPreference = 'Stop'

$vhd = Join-Path $VmDir "$Name\$Name.vhdx"
New-Item -ItemType Directory -Force (Split-Path $vhd) | Out-Null
New-VHD -Path $vhd -SizeBytes ($DiskGB * 1GB) -Dynamic | Out-Null

New-VM -Name $Name -Generation 2 -MemoryStartupBytes ($MemoryGB * 1GB) `
    -VHDPath $vhd -SwitchName 'Default Switch' | Out-Null
Set-VMProcessor -VMName $Name -Count $Cpus
# Debian is not signed by the Microsoft Windows template; use the UEFI CA template.
Set-VMFirmware -VMName $Name -SecureBootTemplate 'MicrosoftUEFICertificateAuthority'
Add-VMDvdDrive -VMName $Name -Path $IsoPath
$dvd = Get-VMDvdDrive -VMName $Name
Set-VMFirmware -VMName $Name -FirstBootDevice $dvd
Write-Host "VM '$Name' created. Start it with: Start-VM $Name ; connect with vmconnect.exe localhost $Name"
