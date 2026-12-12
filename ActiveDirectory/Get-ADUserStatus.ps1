# Load the Active Directory module
Import-Module ActiveDirectory

# Get all user accounts with proper filtering
$users = Get-ADUser -Filter * -Properties Enabled, SamAccountName |
    Where-Object { $_.SamAccountName -ne $null } |  # Filter out non-user/system objects
    Select-Object Name, SamAccountName, Enabled,
        @{Name="Status"; Expression={ if ($_.Enabled -eq $true) { "Enabled" } elseif ($_.Enabled -eq $false) { "Disabled" } else { "Unknown" } }}

# Display results
$users

# (Optional) Export to CSV
$users | Export-Csv -Path "AD_Users_Status.csv" -NoTypeInformation
