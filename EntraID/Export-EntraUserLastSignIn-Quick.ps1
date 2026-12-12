Import-Module Microsoft.Graph.Authentication
Import-Module Microsoft.Graph.Users

Connect-MgGraph -Scopes "User.Read.All","AuditLog.Read.All"


Get-MgUser -All -Property DisplayName,UserPrincipalName,SignInActivity |
Select-Object DisplayName,
              UserPrincipalName,
              @{Name="LastSignInDateTime";Expression={$_.SignInActivity.LastSignInDateTime}} |
Export-Csv "LastSignInReport.csv" -NoTypeInformation