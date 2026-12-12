#Requires -Modules Microsoft.Graph.Authentication

<#
.SYNOPSIS
    Retrieves interactive and non-interactive last sign-in info for a list of users.

.DESCRIPTION
    Authenticates to Microsoft Graph exactly once, extracts the bearer token,
    then uses plain Invoke-RestMethod for all lookups - no repeated auth prompts.

.PARAMETER InputFile
    Path to the text file - one UserPrincipalName or Object ID per line.
    Lines starting with # and blank lines are ignored.

.PARAMETER OutputFile
    Path for the CSV output. Defaults to "SignInReport_<timestamp>.csv".

.PARAMETER TenantId
    Optional. Azure AD Tenant ID.

.EXAMPLE
    .\Get-UserSignInInfo.ps1 -InputFile ".\users.txt"

.EXAMPLE
    .\Get-UserSignInInfo.ps1 -InputFile ".\users.txt" -OutputFile "C:\Reports\signin.csv"

.NOTES
    Required permissions (one of):
      - Entra role : Global Reader  OR  Reports Reader
      - Graph scope: AuditLog.Read.All + User.Read.All

    Install SDK if needed:
      Install-Module Microsoft.Graph.Authentication -Scope CurrentUser
#>

[CmdletBinding()]
param (
    [Parameter(Mandatory)]
    [ValidateScript({ Test-Path $_ -PathType Leaf })]
    [string]$InputFile,

    [Parameter()]
    [string]$OutputFile = "SignInReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv",

    [Parameter()]
    [string]$TenantId
)

$ErrorActionPreference = 'Continue'

# Fields to retrieve - only what we need to keep payloads small
$script:SELECT  = 'id,displayName,userPrincipalName,accountEnabled,signInActivity'

# Reusable HTTP headers populated after a single login
$script:Headers = $null

#region --- Functions ---

function Connect-AndGetToken {
    param([string]$TenantId)

    Write-Host ""
    Write-Host "[INFO] Connecting to Microsoft Graph (one-time login)..." -ForegroundColor Cyan

    $params = @{
        Scopes    = @('AuditLog.Read.All', 'User.Read.All')
        NoWelcome = $true
    }
    if ($TenantId) { $params['TenantId'] = $TenantId }

    try {
        Connect-MgGraph @params -ErrorAction Stop
    }
    catch {
        Write-Error "Graph connection failed: $_"
        exit 1
    }

    $ctx = Get-MgContext
    Write-Host "[OK]   Signed in as : $($ctx.Account)" -ForegroundColor Green
    Write-Host "[OK]   Tenant       : $($ctx.TenantId)" -ForegroundColor Green

    # Fire one lightweight probe and intercept the Authorization header the SDK used.
    # This gives us the raw bearer token so all subsequent calls can use
    # Invoke-RestMethod directly - the SDK auth stack is never invoked again.
    Write-Host "[INFO] Extracting access token from session..." -ForegroundColor Cyan
    try {
        $probe = Invoke-MgGraphRequest `
            -Method GET `
            -Uri 'https://graph.microsoft.com/v1.0/me?$select=id' `
            -OutputType HttpResponseMessage `
            -ErrorAction Stop

        $token = $probe.RequestMessage.Headers.Authorization.Parameter
        if ($token) {
            Write-Host "[OK]   Token cached - no further auth prompts will occur." -ForegroundColor Green
            Write-Host ""
            return $token
        }
    }
    catch { }

    Write-Host "[WARN] Token extraction failed; SDK will handle auth per-request." -ForegroundColor Yellow
    Write-Host ""
    return $null
}

function Invoke-GraphGet {
    param([string]$Uri)
    try {
        if ($script:Headers) {
            return Invoke-RestMethod -Method GET -Uri $Uri -Headers $script:Headers -ErrorAction Stop
        }
        else {
            return Invoke-MgGraphRequest -Method GET -Uri $Uri -ErrorAction Stop
        }
    }
    catch {
        return $null
    }
}

function Find-GraphUser {
    param([string]$Identifier)

    # URL-encode for path segment use
    $enc = [Uri]::EscapeDataString($Identifier)
    # Escape single quotes for OData $filter values
    $odt = $Identifier -replace "'", "''"

    # Method A: direct /users/{upn-or-id}
    # Fastest, but known to fail when the domain portion contains a hyphen
    $r = Invoke-GraphGet "https://graph.microsoft.com/v1.0/users/$($enc)?`$select=$($script:SELECT)"
    if ($r -and $r.id) { return $r }

    # Method B: $filter on userPrincipalName
    # Reliable for all UPN formats; $top=1 stops scanning after the first match
    $url = "https://graph.microsoft.com/v1.0/users?`$filter=userPrincipalName eq '$odt'&`$select=$($script:SELECT)&`$top=1"
    $r = Invoke-GraphGet $url
    if ($r -and $r.value -and $r.value.Count -gt 0) { return $r.value[0] }

    # Method C: $filter on mail
    # Handles accounts where the primary SMTP address differs from the UPN
    if ($Identifier -match '@') {
        $url = "https://graph.microsoft.com/v1.0/users?`$filter=mail eq '$odt'&`$select=$($script:SELECT)&`$top=1"
        $r = Invoke-GraphGet $url
        if ($r -and $r.value -and $r.value.Count -gt 0) { return $r.value[0] }
    }

    return $null
}

function Format-DateUtc {
    param($d)
    if (-not $d) { return 'Never / No data' }
    try {
        return ([datetime]$d).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss UTC')
    }
    catch {
        return 'Never / No data'
    }
}

function Get-DaysSince {
    param($d)
    if (-not $d) { return 'N/A' }
    try {
        $diff = (Get-Date).ToUniversalTime() - ([datetime]$d).ToUniversalTime()
        return [math]::Round($diff.TotalDays, 1)
    }
    catch {
        return 'N/A'
    }
}

#endregion

#region --- Main ---

# 1. Load user list
$userList = Get-Content -Path $InputFile |
    ForEach-Object { $_.Trim() } |
    Where-Object { $_ -ne '' -and $_ -notmatch '^\s*#' }

if (-not $userList -or $userList.Count -eq 0) {
    Write-Error "No valid entries found in '$InputFile'."
    exit 1
}
Write-Host "[INFO] $($userList.Count) user(s) loaded from '$InputFile'." -ForegroundColor Cyan

# 2. Authenticate once and cache the token
$token = Connect-AndGetToken -TenantId $TenantId
if ($token) {
    $script:Headers = @{
        'Authorization' = "Bearer $token"
        'Content-Type'  = 'application/json'
    }
}

# 3. Process each user
$results = [System.Collections.Generic.List[PSCustomObject]]::new()
$i = 0

foreach ($identifier in $userList) {
    $i++
    Write-Progress `
        -Activity 'Querying sign-in info' `
        -Status   "[$i / $($userList.Count)]  $identifier" `
        -PercentComplete ([int](($i / $userList.Count) * 100))

    $row = [PSCustomObject]@{
        InputIdentifier                  = $identifier
        DisplayName                      = ''
        UserPrincipalName                = ''
        ObjectId                         = ''
        AccountEnabled                   = ''
        LastInteractiveSignIn_UTC        = ''
        LastInteractiveSignIn_DaysAgo    = ''
        LastNonInteractiveSignIn_UTC     = ''
        LastNonInteractiveSignIn_DaysAgo = ''
        LastSuccessfulSignIn_UTC         = ''
        Status                           = ''
    }

    $user = Find-GraphUser -Identifier $identifier

    if ($null -eq $user) {
        $row.Status = 'NOT FOUND'
        Write-Warning "  [!] Not found (tried direct, UPN filter, mail filter): $identifier"
    }
    else {
        $activity = $user.signInActivity
        $lastI    = if ($activity) { $activity.lastSignInDateTime }                else { $null }
        $lastNI   = if ($activity) { $activity.lastNonInteractiveSignInDateTime }  else { $null }

        $dates      = @($lastI, $lastNI) | Where-Object { $_ }
        $mostRecent = if ($dates) { ($dates | Sort-Object -Descending)[0] } else { $null }

        $row.DisplayName                      = $user.displayName
        $row.UserPrincipalName                = $user.userPrincipalName
        $row.ObjectId                         = $user.id
        $row.AccountEnabled                   = $user.accountEnabled
        $row.LastInteractiveSignIn_UTC        = Format-DateUtc $lastI
        $row.LastInteractiveSignIn_DaysAgo    = Get-DaysSince  $lastI
        $row.LastNonInteractiveSignIn_UTC     = Format-DateUtc $lastNI
        $row.LastNonInteractiveSignIn_DaysAgo = Get-DaysSince  $lastNI
        $row.LastSuccessfulSignIn_UTC         = Format-DateUtc $mostRecent
        $row.Status                           = 'OK'

        Write-Host "  [OK] $($user.userPrincipalName)" -ForegroundColor Green
    }

    $results.Add($row)
}

Write-Progress -Activity 'Querying sign-in info' -Completed

# 4. Export to CSV
$results | Export-Csv -Path $OutputFile -NoTypeInformation -Encoding UTF8

# 5. Print summary
$sep = '-' * 52
Write-Host ""
Write-Host $sep
Write-Host "  Results Summary"
Write-Host $sep
Write-Host "  Total   : $($userList.Count)"
Write-Host "  Found   : $(($results | Where-Object { $_.Status -eq 'OK' }).Count)"        -ForegroundColor Green
Write-Host "  Missing : $(($results | Where-Object { $_.Status -eq 'NOT FOUND' }).Count)" -ForegroundColor Yellow
Write-Host "  Output  : $OutputFile" -ForegroundColor Cyan
Write-Host $sep
Write-Host ""

# 6. Console table
$results | Format-Table -AutoSize `
    InputIdentifier, DisplayName, AccountEnabled,
    LastInteractiveSignIn_UTC, LastInteractiveSignIn_DaysAgo,
    LastNonInteractiveSignIn_UTC, LastNonInteractiveSignIn_DaysAgo

# 7. Disconnect
Disconnect-MgGraph | Out-Null
Write-Host "[INFO] Disconnected." -ForegroundColor Cyan

#endregion