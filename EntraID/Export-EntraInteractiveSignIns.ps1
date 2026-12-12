Connect-MgGraph -Scopes "AuditLog.Read.All"

Get-MgAuditLogSignIn -All |
Where-Object {$_.IsInteractive -eq $true} |
Select-Object UserDisplayName,
              UserPrincipalName,
              CreatedDateTime,
              AppDisplayName,
              IPAddress,
              Status |
Export-Csv "C:\Temp\InteractiveSignIns.csv" -NoTypeInformation