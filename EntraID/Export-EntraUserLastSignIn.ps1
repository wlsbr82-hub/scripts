# Ensure Microsoft Graph module is imported
#Import-Module Microsoft.Graph

# Connect to Microsoft Graph
#Connect-MgGraph -Scopes "AuditLog.Read.All" -TenantID "<tenant-id>"

# Retrieve all users
$users = Get-MgUser -All -Property UserPrincipalName, DisplayName, SignInActivity

# Specify the output file
$outputFile = "Office365UsersLastSignIn.csv"

# Create an array to store results
$results = @()

foreach ($user in $users) {
    $lastSignIn = if ($user.SignInActivity) {
        $user.SignInActivity.LastSignInDateTime
    } else {
        "No Sign-In Recorded"
    }

    # Add user details to the results
    $results += [PSCustomObject]@{
        UserPrincipalName = $user.UserPrincipalName
        DisplayName       = $user.DisplayName
        LastSignIn        = $lastSignIn
    }
}

# Export the results to a CSV file
$results | Export-Csv -Path $outputFile -NoTypeInformation

Write-Output "Results exported to $outputFile"
