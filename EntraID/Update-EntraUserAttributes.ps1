#Install-Module Microsoft.Graph

$CsvPath = "C:\Temp\import.csv"
$Users = Import-Csv $CsvPath

foreach ($User in $Users) {
    if ([string]::IsNullOrWhiteSpace($User.UserPrincipalName)) {
        continue
    }

    try {
        Write-Host "Processing: $($User.UserPrincipalName)" -ForegroundColor Cyan
        $UpdateParams = @{}
        
        if (![string]::IsNullOrWhiteSpace($User.Office)) { $UpdateParams.OfficeLocation = $User.Office.Trim() }
        if (![string]::IsNullOrWhiteSpace($User.JobTitle)) { $UpdateParams.JobTitle = $User.JobTitle.Trim() }
        if (![string]::IsNullOrWhiteSpace($User.State)) { $UpdateParams.State = $User.State.Trim() }
        
        $UpdateParams.UsageLocation = "US"

        if (![string]::IsNullOrWhiteSpace($User.OfficePhone)) {
            $UpdateParams.BusinessPhones = @($User.OfficePhone.Trim())
        }

        if ($UpdateParams.Keys.Count -gt 0) {
            Update-MgUser -UserId $User.UserPrincipalName @UpdateParams -ErrorAction Stop
            Write-Host "Done: Attributes" -ForegroundColor Green
        }

        if (![string]::IsNullOrWhiteSpace($User.ManagerUPN)) {
            try {
                $Mgr = Get-MgUser -UserId $User.ManagerUPN -Select "Id" -ErrorAction Stop
                $MgrUri = "https://graph.microsoft.com/v1.0/users/$($Mgr.Id)"
                Set-MgUserManagerByRef -UserId $User.UserPrincipalName -BodyParameter @{"@odata.id" = $MgrUri} -ErrorAction Stop
                Write-Host "Done: Manager" -ForegroundColor Green
            }
            catch {
                Write-Host "Warn: Manager fail" -ForegroundColor Yellow
            }
        }
    }
    catch {
        Write-Host "Error on $($User.UserPrincipalName): $($_.Exception.Message)" -ForegroundColor Red
    }
}