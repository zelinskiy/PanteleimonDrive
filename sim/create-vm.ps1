# Creates an empty Hyper-V VM for the simulation stand and attaches a Debian
# installer ISO. Run from an elevated PowerShell. Install Debian minimal
# (no desktop, with SSH server) by hand once, then run sim/provision.sh inside.
# The VM sits on its own internal switch with NAT, so its address is fixed:
# host 192.168.77.1, VM 192.168.77.10 (set it statically in the installer).
#Requires -RunAsAdministrator
param(
    [Parameter(Mandatory = $true)][string]$IsoPath,
    [string]$Name = 'panteleimon-sim',
    [string]$VmDir = 'D:\VMs',
    [int]$MemoryGB = 4,
    [int]$DiskGB = 20,
    [int]$Cpus = 4,
    [string]$SwitchName = 'panteleimon-sim',
    [string]$Subnet = '192.168.77'
)
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $IsoPath)) { throw "ISO not found: $IsoPath" }

if (-not (Get-VMSwitch -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-VMSwitch -Name $SwitchName -SwitchType Internal | Out-Null
}
$nic = Get-NetAdapter | Where-Object Name -like "*($SwitchName)"
if (-not (Get-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress "$Subnet.1" -ErrorAction SilentlyContinue)) {
    New-NetIPAddress -InterfaceIndex $nic.ifIndex -IPAddress "$Subnet.1" -PrefixLength 24 | Out-Null
}
if (-not (Get-NetNat -Name $SwitchName -ErrorAction SilentlyContinue)) {
    New-NetNat -Name $SwitchName -InternalIPInterfaceAddressPrefix "$Subnet.0/24" | Out-Null
}

$vhd = Join-Path $VmDir "$Name\$Name.vhdx"
New-Item -ItemType Directory -Force (Split-Path $vhd) | Out-Null
New-VHD -Path $vhd -SizeBytes ($DiskGB * 1GB) -Dynamic | Out-Null

New-VM -Name $Name -Generation 2 -MemoryStartupBytes ($MemoryGB * 1GB) `
    -VHDPath $vhd -SwitchName $SwitchName | Out-Null
Set-VMProcessor -VMName $Name -Count $Cpus
# Secure Boot off: DKMS modules (v4l2loopback) are unsigned and the kernel rejects them.
Set-VMFirmware -VMName $Name -EnableSecureBoot Off
Add-VMDvdDrive -VMName $Name -Path $IsoPath
$dvd = Get-VMDvdDrive -VMName $Name
Set-VMFirmware -VMName $Name -FirstBootDevice $dvd
Write-Host "In the installer set: address $Subnet.10/24, gateway $Subnet.1, DNS 1.1.1.1"
Write-Host "VM '$Name' created. Start it with: Start-VM $Name ; connect with vmconnect.exe localhost $Name"
