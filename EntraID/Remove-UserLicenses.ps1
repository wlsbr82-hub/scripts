param(
    # Text file with one UPN per line
    [Parameter(Mandatory)][string]$UserListPath
)

# Connect to Microsoft Graph
Connect-MgGraph -Scopes User.ReadWrite.All, Organization.Read.All

# Path to text file
$UserList = $UserListPath

# Read UPNs from file
$Users = Get-Content $UserList

foreach ($User in $Users) {
    try {
        Write-Host "Processing $User..." -ForegroundColor Yellow

        # Get assigned licenses
        $LicenseIds = (Get-MgUserLicenseDetail -UserId $User).SkuId

        if ($LicenseIds.Count -gt 0) {
            # Remove all licenses
            Set-MgUserLicense `
                -UserId $User `
                -AddLicenses @() `
                -RemoveLicenses $LicenseIds

            Write-Host "Successfully removed licenses from $User" -ForegroundColor Green
        }
        else {
            Write-Host "No licenses assigned to $User" -ForegroundColor Cyan
        }
    }
    catch {
        Write-Host "Failed to process $User : $($_.Exception.Message)" -ForegroundColor Red
    }
}