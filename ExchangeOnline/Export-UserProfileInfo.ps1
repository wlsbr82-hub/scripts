# Connect to Exchange Online
Connect-ExchangeOnline

# Prepare output folder
$OutputPath = "$PSScriptRoot\UserProfileExport"
New-Item -ItemType Directory -Force -Path $OutputPath | Out-Null

# Initialize array
$userData = @()

# Get all user mailboxes (this includes the SMTP address)
$users = Get-Recipient -RecipientTypeDetails UserMailbox -ResultSize Unlimited

foreach ($user in $users) {
    # Get manager
    $managerName = ""
    try {
        $manager = Get-User -Identity $user.Identity | Select-Object -ExpandProperty Manager
        if ($manager) {
            $managerName = (Get-User -Identity $manager).DisplayName
        }
    } catch {}

    $userDetails = Get-User -Identity $user.Identity

    $userData += [PSCustomObject]@{
        FirstName   = $userDetails.FirstName
        LastName    = $userDetails.LastName
        DisplayName = $user.DisplayName
        Alias       = $user.Alias
        Email       = $user.PrimarySmtpAddress
        Location    = $userDetails.Office
        Title       = $userDetails.Title
        Department  = $userDetails.Department
        Manager     = $managerName
    }
}

# Export to CSV
$csvPath = Join-Path $OutputPath "User_Profile_Info.csv"
$userData | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8

# Disconnect
Disconnect-ExchangeOnline -Confirm:$false

Write-Host "User export complete: $csvPath" -ForegroundColor Green
