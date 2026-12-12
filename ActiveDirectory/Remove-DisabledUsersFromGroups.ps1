#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Finds all disabled AD users that still belong to groups, removes them, and exports a full audit report.

.PARAMETER WhatIf
    Simulates all removals without making any changes. Recommended for first run.

.PARAMETER SearchBase
    Optional OU DN to limit scope. Defaults to entire domain.

.PARAMETER ExcludeGroups
    Array of group names to skip (in addition to "Domain Users").

.PARAMETER ReportPath
    Path for the CSV output file. Defaults to script directory.

.EXAMPLE
    # Dry run - see what WOULD be removed
    .\Remove-DisabledUsersFromGroups.ps1 -WhatIf

    # Live run against entire domain
    .\Remove-DisabledUsersFromGroups.ps1

    # Scoped to a specific OU
    .\Remove-DisabledUsersFromGroups.ps1 -SearchBase "OU=Employees,DC=ztek,DC=local"

    # Exclude specific groups from removal
    .\Remove-DisabledUsersFromGroups.ps1 -ExcludeGroups @("VPN-Archive","Audit-Readonly")
#>

param(
    [switch]$WhatIf,
    [string]$SearchBase = "",
    [string[]]$ExcludeGroups = @(),
    [string]$ReportPath = "$PSScriptRoot\DisabledUsers_GroupRemoval_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
)

# --- Preflight ---
Import-Module ActiveDirectory -ErrorAction Stop

$defaultExclusions = @("Domain Users")
$allExclusions = $defaultExclusions + $ExcludeGroups

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "  Disabled AD Users - Group Removal Tool" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

if ($WhatIf) {
    Write-Host "  MODE: DRY RUN (-WhatIf) - No changes will be made" -ForegroundColor Yellow
} else {
    Write-Host "  MODE: LIVE - Group memberships WILL be removed" -ForegroundColor Red
}
Write-Host ""

# --- Query Disabled Users ---
$adParams = @{
    Filter     = { Enabled -eq $false }
    Properties = @("DisplayName","SamAccountName","DistinguishedName","MemberOf","Department","Title","whenChanged","LastLogonDate","Manager")
}
if ($SearchBase -ne "") {
    $adParams["SearchBase"] = $SearchBase
}

Write-Host "Querying disabled users..." -ForegroundColor Gray

try {
    $disabledUsers = Get-ADUser @adParams
} catch {
    Write-Error "Failed to query Active Directory: $_"
    exit 1
}

Write-Host "  Found $($disabledUsers.Count) disabled user(s)" -ForegroundColor White

# --- Process Users ---
$auditLog        = New-Object System.Collections.Generic.List[PSCustomObject]
$totalRemoved    = 0
$totalSkipped    = 0
$totalErrors     = 0
$usersWithGroups = 0

foreach ($user in $disabledUsers) {

    $groupsToProcess = New-Object System.Collections.Generic.List[object]

    if ($user.MemberOf) {
        foreach ($groupDN in $user.MemberOf) {
            try {
                $group = Get-ADGroup -Identity $groupDN -Properties Name -ErrorAction Stop
                if ($allExclusions -notcontains $group.Name) {
                    $groupsToProcess.Add($group)
                }
            } catch {
                Write-Warning "Could not resolve group DN: $groupDN"
            }
        }
    }

    if ($groupsToProcess.Count -eq 0) {
        continue
    }

    $usersWithGroups++

    $managerName = ""
    if ($user.Manager) {
        try {
            $mgr = Get-ADUser -Identity $user.Manager -Properties DisplayName -ErrorAction Stop
            $managerName = $mgr.DisplayName
        } catch {
            $managerName = ""
        }
    }

    Write-Host ""
    Write-Host "  [$($user.SamAccountName)] $($user.DisplayName)" -ForegroundColor White
    Write-Host "  +-- $($groupsToProcess.Count) group(s) to remove" -ForegroundColor Gray

    foreach ($group in $groupsToProcess) {

        $action = ""
        $notes  = ""

        if ($WhatIf) {
            $action = "WHATIF"
            $totalSkipped++
            Write-Host "     ~ WhatIf: Would remove from: $($group.Name)" -ForegroundColor Yellow
        } else {
            try {
                Remove-ADGroupMember -Identity $group -Members $user -Confirm:$false -ErrorAction Stop
                $action = "REMOVED"
                $totalRemoved++
                Write-Host "     + Removed from: $($group.Name)" -ForegroundColor Green
            } catch {
                $action = "ERROR"
                $notes  = $_.Exception.Message
                $totalErrors++
                Write-Host "     X Error removing from $($group.Name): $notes" -ForegroundColor Red
            }
        }

        $entry = [PSCustomObject]@{
            Timestamp       = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
            SamAccountName  = $user.SamAccountName
            DisplayName     = $user.DisplayName
            Department      = $user.Department
            Title           = $user.Title
            Manager         = $managerName
            LastLogonDate   = $user.LastLogonDate
            AccountModified = $user.whenChanged
            GroupName       = $group.Name
            GroupDN         = $group.DistinguishedName
            Action          = $action
            Notes           = $notes
        }
        $auditLog.Add($entry)
    }
}

# --- Export CSV ---
if ($auditLog.Count -gt 0) {
    $auditLog | Export-Csv -Path $ReportPath -NoTypeInformation -Encoding UTF8
    Write-Host ""
    Write-Host "  CSV Report saved to:" -ForegroundColor Cyan
    Write-Host "  $ReportPath" -ForegroundColor White
} else {
    Write-Host ""
    Write-Host "  No group memberships found on disabled users. No CSV generated." -ForegroundColor Yellow
}

# --- Summary ---
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  SUMMARY" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Disabled users found         : $($disabledUsers.Count)"
Write-Host "  Users with group memberships : $usersWithGroups"
Write-Host "  Groups removed               : $totalRemoved" -ForegroundColor Green
Write-Host "  Skipped (WhatIf)             : $totalSkipped" -ForegroundColor Yellow

if ($totalErrors -gt 0) {
    Write-Host "  Errors                       : $totalErrors" -ForegroundColor Red
} else {
    Write-Host "  Errors                       : $totalErrors" -ForegroundColor Gray
}

Write-Host "  Excluded groups (always)     : $($allExclusions -join ', ')" -ForegroundColor Gray
Write-Host ""
