#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
    Returns the member count (and optionally full member list) of a given AD group.

.PARAMETER GroupName
    Name of the AD group to check. Accepts wildcards for name search.

.PARAMETER ShowMembers
    If specified, lists all members with their name, type, and enabled status.

.PARAMETER ExportCSV
    If specified, exports the member list to a CSV file in the script directory.

.EXAMPLE
    # Just get the count
    .\Get-ADGroupMemberCount.ps1 -GroupName "IT-Admins"

    # Show full member list in console
    .\Get-ADGroupMemberCount.ps1 -GroupName "IT-Admins" -ShowMembers

    # Export member list to CSV
    .\Get-ADGroupMemberCount.ps1 -GroupName "IT-Admins" -ShowMembers -ExportCSV
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$GroupName,
    [switch]$ShowMembers,
    [switch]$ExportCSV
)

Import-Module ActiveDirectory -ErrorAction Stop

Write-Host "`n========================================" -ForegroundColor Cyan
Write-Host "  AD Group Member Count" -ForegroundColor Cyan
Write-Host "========================================" -ForegroundColor Cyan

# Resolve group
try {
    $group = Get-ADGroup -Identity $GroupName -Properties Description, ManagedBy, GroupCategory, GroupScope -ErrorAction Stop
} catch {
    Write-Error "Group '$GroupName' not found. Check the name and try again."
    exit 1
}

# Get members
$members = Get-ADGroupMember -Identity $group -Recursive:$false -ErrorAction Stop

Write-Host ""
Write-Host "  Group Name   : $($group.Name)" -ForegroundColor White
Write-Host "  Scope/Type   : $($group.GroupScope) / $($group.GroupCategory)"
Write-Host "  Description  : $($group.Description)"
Write-Host "  Member Count : $($members.Count)" -ForegroundColor Green
Write-Host ""

if ($ShowMembers -or $ExportCSV) {

    $memberDetails = foreach ($m in $members) {
        $enabled = $null
        $displayName = $m.Name

        if ($m.objectClass -eq "user") {
            try {
                $u = Get-ADUser -Identity $m.SamAccountName -Properties DisplayName, Enabled, Department, Title -ErrorAction Stop
                $enabled     = $u.Enabled
                $displayName = $u.DisplayName
            } catch {}
        }

        [PSCustomObject]@{
            Name           = $displayName
            SamAccountName = $m.SamAccountName
            ObjectType     = $m.objectClass
            Enabled        = $enabled
        }
    }

    if ($ShowMembers) {
        $memberDetails | Format-Table -AutoSize
    }

    if ($ExportCSV) {
        $csvPath = "$PSScriptRoot\$($group.Name)_Members_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
        $memberDetails | Export-Csv -Path $csvPath -NoTypeInformation -Encoding UTF8
        Write-Host "  CSV exported to: $csvPath" -ForegroundColor Cyan
    }
}
