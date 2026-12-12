Connect-MicrosoftTeams

# Create an array to hold the data
$data = @()

# Get all Teams
$teams = Get-Team

# Loop through each Team
foreach ($team in $teams) {
    # Get owners
    $owners = Get-TeamUser -GroupId $team.GroupId -Role Owner
    foreach ($owner in $owners) {
        $data += New-Object PSObject -Property @{
            'Team' = $team.DisplayName
            'Role' = 'Owner'
            'Name' = $owner.Name
            'Email' = $owner.UserPrincipalName
        }
    }

    # Get members
    $members = Get-TeamUser -GroupId $team.GroupId -Role Member
    foreach ($member in $members) {
        $data += New-Object PSObject -Property @{
            'Team' = $team.DisplayName
            'Role' = 'Member'
            'Name' = $member.Name
            'Email' = $member.UserPrincipalName
        }
    }

    # Get guests
    $guests = Get-TeamUser -GroupId $team.GroupId -Role Guest
    foreach ($guest in $guests) {
        $data += New-Object PSObject -Property @{
            'Team' = $team.DisplayName
            'Role' = 'Guest'
            'Name' = $guest.Name
            'Email' = $guest.UserPrincipalName
        }
    }
}

# Export data to CSV
$data | Export-Csv -Path 'TeamsData.csv' -NoTypeInformation
