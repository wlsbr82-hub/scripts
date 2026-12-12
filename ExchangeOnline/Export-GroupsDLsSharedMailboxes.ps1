# Connect to Exchange Online
Connect-ExchangeOnline

# Create output folder
$OutputPath = "$PSScriptRoot\O365_Export"
New-Item -ItemType Directory -Force -Path $OutputPath | Out-Null

# Initialize arrays
$allResults = @()

# 1. Microsoft 365 Groups
$groups = Get-UnifiedGroup -ResultSize Unlimited
foreach ($group in $groups) {
    $members = Get-UnifiedGroupLinks -Identity $group.Identity -LinkType Members | Select-Object -ExpandProperty PrimarySmtpAddress
    $allResults += [PSCustomObject]@{
        Type    = "Microsoft 365 Group"
        Name    = $group.DisplayName
        Address = $group.PrimarySmtpAddress
        Members = ($members -join "; ")
    }
}

# 2. Distribution Groups
$distGroups = Get-DistributionGroup -ResultSize Unlimited
foreach ($group in $distGroups) {
    $members = Get-DistributionGroupMember -Identity $group.Identity | Select-Object -ExpandProperty PrimarySmtpAddress
    $allResults += [PSCustomObject]@{
        Type    = "Distribution List"
        Name    = $group.DisplayName
        Address = $group.PrimarySmtpAddress
        Members = ($members -join "; ")
    }
}

# 3. Shared Mailboxes
$sharedMBXs = Get-Mailbox -RecipientTypeDetails SharedMailbox -ResultSize Unlimited
foreach ($mbx in $sharedMBXs) {
    $permissions = Get-MailboxPermission -Identity $mbx.Identity | Where-Object { $_.User -notlike "NT AUTHORITY\SELF" -and $_.IsInherited -eq $false }
    $users = $permissions | Select-Object -ExpandProperty User
    $allResults += [PSCustomObject]@{
        Type    = "Shared Mailbox"
        Name    = $mbx.DisplayName
        Address = $mbx.PrimarySmtpAddress
        Members = ($users -join "; ")
    }
}

# 4. Conference Rooms (Room Mailboxes)
$roomMBXs = Get-Mailbox -RecipientTypeDetails RoomMailbox -ResultSize Unlimited
foreach ($room in $roomMBXs) {
    $permissions = Get-MailboxPermission -Identity $room.Identity | Where-Object { $_.User -notlike "NT AUTHORITY\SELF" -and $_.IsInherited -eq $false }
    $users = $permissions | Select-Object -ExpandProperty User
    $allResults += [PSCustomObject]@{
        Type    = "Conference Room"
        Name    = $room.DisplayName
        Address = $room.PrimarySmtpAddress
        Members = ($users -join "; ")
    }
}

# Export to CSV
$csvPath = Join-Path $OutputPath "O365_Groups_And_Members.csv"
$allResults | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8

# Disconnect
Disconnect-ExchangeOnline -Confirm:$false

Write-Host "Export complete: $csvPath" -ForegroundColor Green
