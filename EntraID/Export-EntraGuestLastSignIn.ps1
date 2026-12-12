# Import Microsoft Graph module
#Import-Module Microsoft.Graph

# Authenticate to Microsoft Graph
#Connect-MgGraph -Scopes "User.Read.All", "AuditLog.Read.All"

# Get all guest users
$guestUsers = Get-MgUser -Filter "userType eq 'Guest'" -All

# Initialize an array to store user data
$guestUserLogins = @()

# Loop through each guest user to retrieve last login information
foreach ($user in $guestUsers) {
    # Get the sign-in logs for the user
    $signIns = Get-MgAuditLogSignIn -Filter "userPrincipalName eq '$($user.UserPrincipalName)'" -Top 1

    # Get the last login date or mark as 'No logins found'
    $lastSignIn = if ($signIns) {
        $signIns[0].CreatedDateTime
    } else {
        "No logins found"
    }

    # Add to the array
    $guestUserLogins += [PSCustomObject]@{
        DisplayName      = $user.DisplayName
        Email            = $user.Mail
        UserPrincipalName = $user.UserPrincipalName
        LastLogin        = $lastSignIn
    }
}

# Export to CSV
$guestUserLogins | Export-Csv -Path "GuestUsers_LastLogin.csv" -NoTypeInformation -Encoding UTF8

Write-Host "Export completed. File saved as GuestUsers_LastLogin.csv"
