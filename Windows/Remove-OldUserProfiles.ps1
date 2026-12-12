<#
.SYNOPSIS
    Deletes local Windows user profiles that are older than a specified number of days.

.DESCRIPTION
    This script uses the more reliable `LastUseTime` property from the Win32_UserProfile class to
    determine a profile's age. This version uses the more robust `Remove-CimInstance` cmdlet to
    delete the profile, resolving the "Method invocation failed" error you experienced.

.PARAMETER WhatIf
    Performs a dry run, showing which profiles would be deleted without
    actually removing them. This is highly recommended for the first run.

.NOTES
    Author: Gemini
    Date: August 13, 2025
    Version: 1.5 - Corrected logic to use Remove-CimInstance with -InputObject.
#>

[CmdletBinding(SupportsShouldProcess=$true)]
param(
    # The minimum age in days for a profile to be considered for deletion.
    [int]$DaysOld = 30
)

# Calculate the cutoff date for deletion.
$cutoffDate = (Get-Date).AddDays(-$DaysOld)

Write-Host "Searching for user profiles with a last usage date older than $DaysOld days..." -ForegroundColor Green

# Define a list of profiles to always exclude from deletion.
$excludedProfiles = "Administrator", "Public", "Default", "Default User", "All Users", "Guest", "LocalService", "NetworkService", "WDAGUtilityAccount", ".NET v4.5"

# Get all user profile instances. This is the most reliable way to get profile data.
$userProfiles = Get-CimInstance -ClassName Win32_UserProfile

# Loop through each user profile instance.
foreach ($profile in $userProfiles) {

    # Exclude system and other designated profiles by checking the profile path name.
    # We use the BaseName of the LocalPath to get the username.
    $profilePathName = Split-Path -Path $profile.LocalPath -Leaf
    if ($profilePathName -notin $excludedProfiles) {

        # Check if a last use time exists and is older than the cutoff date.
        if ($profile.LastUseTime -and $profile.LastUseTime -lt $cutoffDate) {
            Write-Host "Profile for '$profilePathName' was last used on $($profile.LastUseTime). It is older than $DaysOld days." -ForegroundColor Yellow
            
            # Use ShouldProcess for a safe operation, especially with the -WhatIf parameter.
            if ($PSCmdlet.ShouldProcess($profilePathName, "Delete user profile and its registry key")) {
                Write-Host "Deleting profile for '$profilePathName'..." -ForegroundColor Red

                try {
                    # Use the more robust Remove-CimInstance cmdlet to delete the profile.
                    Remove-CimInstance -InputObject $profile -ErrorAction Stop
                    Write-Host "Successfully deleted profile for '$profilePathName'." -ForegroundColor Green
                }
                catch {
                    Write-Error "Failed to delete profile for '$profilePathName'. Error: $_"
                }
            }
        }
    }
}

Write-Host "Script finished." -ForegroundColor Green
