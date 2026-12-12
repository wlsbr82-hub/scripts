<#
.SYNOPSIS
    Blocks sign-in and revokes all active sessions for a list of Microsoft 365 users,
    then exports the results to CSV.

.NOTES
    Requires: Microsoft.Graph PowerShell SDK
      Install-Module Microsoft.Graph.Users -Scope CurrentUser
      Install-Module Microsoft.Graph.Users.Actions -Scope CurrentUser
    Run as: Global Admin or User Administrator (Privileged Auth Admin if any target is an admin)
#>

# ---------------- Configuration ----------------
param(
    # UPNs to block, e.g. -Users 'a@contoso.com','b@contoso.com'
    [string[]]$Users,
    # Or a text file with one UPN per line
    [string]$UserListPath
)
if ($UserListPath) { $Users = Get-Content $UserListPath | Where-Object { $_.Trim() } }
if (-not $Users) { throw "Provide -Users or -UserListPath." }

$Timestamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$CsvPath   = Join-Path -Path $PSScriptRoot -ChildPath "BlockSignIn_Results_$Timestamp.csv"
if (-not $PSScriptRoot) { $CsvPath = ".\BlockSignIn_Results_$Timestamp.csv" }

# ---------------- Connect ----------------
Import-Module Microsoft.Graph.Users -ErrorAction Stop
Import-Module Microsoft.Graph.Users.Actions -ErrorAction Stop

Connect-MgGraph -Scopes 'User.ReadWrite.All','User.RevokeSessions.All' -NoWelcome -ErrorAction Stop
Write-Host "Connected to tenant: $((Get-MgContext).TenantId)" -ForegroundColor Cyan

# ---------------- Process ----------------
$Results = foreach ($Upn in $Users) {

    $Row = [ordered]@{
        UserPrincipalName = $Upn
        DisplayName       = ''
        UserFound         = $false
        SignInBlocked     = $false
        SessionsRevoked   = $false
        VerifiedDisabled  = $false
        Error             = ''
        Timestamp         = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    }

    try {
        $User = Get-MgUser -UserId $Upn -Property Id,DisplayName,AccountEnabled -ErrorAction Stop
        $Row.DisplayName = $User.DisplayName
        $Row.UserFound   = $true

        # 1. Block sign-in first so the user cannot re-authenticate after revocation
        Update-MgUser -UserId $User.Id -AccountEnabled:$false -ErrorAction Stop
        $Row.SignInBlocked = $true

        # 2. Revoke all refresh tokens / sessions (signs out of all devices & apps)
        $null = Revoke-MgUserSignInSession -UserId $User.Id -ErrorAction Stop
        $Row.SessionsRevoked = $true

        # 3. Verify
        $Check = Get-MgUser -UserId $User.Id -Property AccountEnabled -ErrorAction Stop
        $Row.VerifiedDisabled = -not $Check.AccountEnabled

        Write-Host "[OK]   $Upn - blocked and signed out" -ForegroundColor Green
    }
    catch {
        $Row.Error = $_.Exception.Message
        Write-Host "[FAIL] $Upn - $($_.Exception.Message)" -ForegroundColor Red
    }

    [pscustomobject]$Row
}

# ---------------- Export & Summary ----------------
$Results | Export-Csv -Path $CsvPath -NoTypeInformation -Encoding UTF8

$Results | Format-Table UserPrincipalName, DisplayName, SignInBlocked, SessionsRevoked, VerifiedDisabled -AutoSize

$Ok   = ($Results | Where-Object { $_.VerifiedDisabled -and $_.SessionsRevoked }).Count
$Fail = $Results.Count - $Ok
Write-Host "`nCompleted: $Ok succeeded, $Fail failed." -ForegroundColor Cyan
Write-Host "Results exported to: $CsvPath" -ForegroundColor Cyan

Disconnect-MgGraph | Out-Null