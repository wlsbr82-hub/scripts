param(
    # Text file with one email address per line
    [Parameter(Mandatory)][string]$emailListPath,
    [string]$outputCsvPath = ".\MailboxStats.csv"
)

# Connect to Exchange Online
Connect-ExchangeOnline

# Optional: Connect to Microsoft Graph for richer sign-in info
# Connect-MgGraph -Scopes "AuditLog.Read.All", "User.Read.All"

$results = @()

# Read emails
$emails = Get-Content -Path $emailListPath

foreach ($email in $emails) {
    Write-Host "Processing $email..."

    try {
        # Get mailbox
        $mailbox = Get-Mailbox -Identity $email -ErrorAction Stop
        $mailboxStats = Get-MailboxStatistics -Identity $email -ErrorAction Stop

        # Determine mailbox type
        $mailboxType = $mailbox.RecipientTypeDetails

        # Get last logon (Exchange)
        $lastSignIn = $mailboxStats.LastLogonTime

        # Optional: Get more detailed last sign-in using Graph (if needed)
        # $user = Get-MgUser -UserId $email -Property Id,DisplayName
        # $signIn = Get-MgUserSignIn -UserId $user.Id -Top 1 -SortBy "createdDateTime desc"
        # $lastSignIn = if ($signIn) { $signIn.createdDateTime } else { "No sign-in found" }

        $results += [PSCustomObject]@{
    Email         = $email
    DisplayName   = $mailbox.DisplayName
    MailboxType   = $mailbox.RecipientTypeDetails
    LastSignIn    = $mailboxStats.LastLogonTime
    TotalSizeMB   = [math]::Round(($mailboxStats.TotalItemSize.Value -replace '[^\d.]') / 1MB, 2)
    ItemCount     = $mailboxStats.ItemCount
}

    }
    catch {
    Write-Warning "Error processing ${email}: $($_.Exception.Message)"

    $results += [PSCustomObject]@{
        Email         = $email
        DisplayName   = "Error"
        MailboxType   = "Unknown"
        LastSignIn    = "Error"
        TotalSizeMB   = "Error"
        ItemCount     = "Error"
    }
}

}

# Export results
$results | Export-Csv -Path $outputCsvPath -NoTypeInformation -Encoding UTF8
Write-Host "Report saved to $outputCsvPath"

# Disconnect
Disconnect-ExchangeOnline -Confirm:$false
