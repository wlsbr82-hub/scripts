# Install required modules if not installed
# Install-Module Microsoft.Graph -Scope CurrentUser -Force
# Install-Module ExchangeOnlineManagement -Scope CurrentUser -Force

# Connect to Microsoft Graph with required scopes
Connect-MgGraph -Scopes "User.Read.All", "Directory.Read.All", "Reports.Read.All", "AuditLog.Read.All"

# Connect to Exchange Online to detect shared mailboxes
Connect-ExchangeOnline

# Get all user mailboxes excluding shared mailboxes
$mailboxUsers = Get-EXOMailbox -ResultSize Unlimited | Where-Object { $_.RecipientTypeDetails -ne "SharedMailbox" }

# Get MFA registration details from Graph
$mfaDetails = Get-MgReportAuthenticationMethodUserRegistrationDetail -All |
    Where-Object { $_.UserType -ne "Guest" }

# Combine results
$report = foreach ($mbx in $mailboxUsers) {
    $mfaInfo = $mfaDetails | Where-Object { $_.UserPrincipalName -eq $mbx.UserPrincipalName }

    $status = if ($mfaInfo.IsMfaRegistered) {
        if ($mfaInfo.IsMfaCapable) { "Enabled" }
        else { "Registered (Not Enforced)" }
    }
    else {
        "Disabled"
    }

    [PSCustomObject]@{
        DisplayName       = $mbx.DisplayName
        UserPrincipalName = $mbx.UserPrincipalName
        MFAStatus         = $status
        MethodsRegistered = ($mfaInfo.MethodsRegistered -join ", ")
    }
}

# Export to CSV
$report | Export-Csv ".\MFAStatusReport.csv" -NoTypeInformation

Write-Host "MFA report exported to MFAStatusReport.csv" -ForegroundColor Green
