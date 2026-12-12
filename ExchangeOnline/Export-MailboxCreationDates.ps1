# Connect to Exchange Online
#$UserCredential = Get-Credential
#Connect-ExchangeOnline -UserPrincipalName $UserCredential.UserName -Password $UserCredential.Password

# Define the output file path
$OutputFile = "C:\temp\O365MailboxesCreationDates.csv"

# Get all mailboxes and their creation dates
$Mailboxes = Get-Mailbox -ResultSize Unlimited | 
    Select-Object DisplayName, UserPrincipalName, @{Name='WhenCreated';Expression={(Get-MailboxStatistics $_.UserPrincipalName).WhenCreated}}

# Export the results to a CSV file
$Mailboxes | Export-Csv -Path $OutputFile -NoTypeInformation

Write-Host "Mailbox creation dates have been exported to $OutputFile"

# Disconnect from Exchange Online
#Disconnect-ExchangeOnline -Confirm:$false
