# Connect to Exchange Online
Connect-ExchangeOnline

# Output file
$output = "MailboxPermissionsReport.csv"
$results = @()

# Get all user mailboxes
$mailboxes = Get-Mailbox -RecipientTypeDetails UserMailbox -ResultSize Unlimited

foreach ($mbx in $mailboxes) {
    $mbxIdentity = $mbx.Identity

    # Full Access Permissions
    $fullAccess = Get-MailboxPermission -Identity $mbxIdentity | Where-Object {
        $_.User.ToString() -ne "NT AUTHORITY\SELF" -and
        $_.AccessRights -contains "FullAccess"
    }

    foreach ($perm in $fullAccess) {
        $results += [PSCustomObject]@{
            Mailbox            = $mbxIdentity
            PermissionType     = "FullAccess"
            GrantedTo          = $perm.User
            AccessRights       = ($perm.AccessRights -join ", ")
            IsInherited        = $perm.IsInherited
        }
    }

    # Send As Permissions
    $sendAs = Get-RecipientPermission -Identity $mbxIdentity -ErrorAction SilentlyContinue | Where-Object {
        $_.Trustee -ne "NT AUTHORITY\SELF" -and
        $_.AccessRights -contains "SendAs"
    }

    foreach ($perm in $sendAs) {
        $results += [PSCustomObject]@{
            Mailbox            = $mbxIdentity
            PermissionType     = "SendAs"
            GrantedTo          = $perm.Trustee
            AccessRights       = ($perm.AccessRights -join ", ")
            IsInherited        = $perm.IsInherited
        }
    }

    # Send on Behalf (stored in mailbox properties)
    if ($mbx.GrantSendOnBehalfTo.Count -gt 0) {
        foreach ($delegate in $mbx.GrantSendOnBehalfTo) {
            $results += [PSCustomObject]@{
                Mailbox            = $mbxIdentity
                PermissionType     = "SendOnBehalf"
                GrantedTo          = $delegate.Name
                AccessRights       = "SendOnBehalf"
                IsInherited        = "False"
            }
        }
    }
}

# Export to CSV
$results | Export-Csv -Path $output -NoTypeInformation -Encoding UTF8

Write-Output "Report generated: $output"

# Disconnect
Disconnect-ExchangeOnline
