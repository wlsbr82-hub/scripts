# Check TPM version
$tpm = Get-WmiObject -Namespace "Root\CIMv2\Security\MicrosoftTpm" -Class Win32_Tpm -ErrorAction SilentlyContinue
$tpmVersion = if ($tpm) { $tpm.SpecVersion } else { "Not Available" }

# Check if UEFI is supported
$firmware = Get-WmiObject -Class Win32_BIOS -ErrorAction SilentlyContinue
$uefiCapable = if ($firmware.SMBIOSBIOSVersion -match "UEFI") { "Yes" } else { "No" }

# Check Secure Boot status
$secureBootCapable = if ((Confirm-SecureBootUEFI -ErrorAction SilentlyContinue) -eq $true) { "Yes" } else { "No" }

# Get display adapter information
$display = Get-WmiObject -Class Win32_VideoController -ErrorAction SilentlyContinue
$displayName = if ($display) { ($display | Select-Object -ExpandProperty Name) -join ", " } else { "Not Available" }

# Get available slots (PCI, PCIe, etc.)
$slots = Get-WmiObject -Class Win32_SystemSlot -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq "OK" }
$availableSlots = if ($slots) { ($slots | Select-Object -ExpandProperty SlotDesignation) -join ", " } else { "Not Available" }

# Get bus type
$busTypes = Get-WmiObject -Class Win32_Bus -ErrorAction SilentlyContinue
$busType = if ($busTypes) { ($busTypes | Select-Object -ExpandProperty Name) -join ", " } else { "Not Available" }

# Print results in a single line, CSV-style
Write-Output "$tpmVersion; $uefiCapable; $secureBootCapable; $displayName; $availableSlots; $busType"
