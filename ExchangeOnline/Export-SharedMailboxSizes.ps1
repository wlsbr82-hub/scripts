# 1. Connect to Exchange Online
# If you don't have the module, install it with: Install-Module -Name ExchangeOnlineManagement
Connect-ExchangeOnline

# 2. Define the output file path for the CSV
$csvPath = "C:\Temp\SharedMailboxSizes_Bytes.csv"

# 3. Get all shared mailboxes and their sizes (in bytes)
# The script gets all shared mailboxes, pipes them to Get-MailboxStatistics,
# and then selects the desired properties for the report.
Get-Mailbox -RecipientTypeDetails SharedMailbox -ResultSize Unlimited | Get-MailboxStatistics | Select-Object `
    DisplayName, `
    PrimarySmtpAddress, `
    @{Name='TotalItemSize_Bytes';Expression={$_.TotalItemSize.Value}} `
| Export-Csv -Path $csvPath -NoTypeInformation

# 4. Disconnect the Exchange Online session
Disconnect-ExchangeOnline

Write-Host "Shared mailbox sizes report (in bytes) has been exported to: $csvPath"