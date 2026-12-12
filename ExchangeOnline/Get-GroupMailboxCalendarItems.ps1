param(
    # Team / M365 Group alias or email
    [Parameter(Mandatory)][string]$GroupMailbox,
    [string]$StartDate = "01/01/2023",
    [string]$EndDate   = (Get-Date -Format "MM/dd/yyyy")
)

# Connect to Exchange Online
Connect-ExchangeOnline

# Get the Group mailbox (replace with your Team's group alias/email)

# Export calendar items
Get-MailboxFolderStatistics -Identity $GroupMailbox | Where-Object {$_.FolderType -eq "Calendar"}

# To actually export calendar items:
Get-CalendarDiagnosticObjects -Identity $GroupMailbox -StartDate $StartDate -EndDate $EndDate
