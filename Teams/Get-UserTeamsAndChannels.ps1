param(
    [Parameter(Mandatory)][string]$userEmail,
    [string]$outputFile = "C:\Temp\UserTeamsAndChannels.txt"
)

# Connect to Microsoft Teams
Connect-MicrosoftTeams

# Variables

# Clear or create the file
"" | Out-File -FilePath $outputFile

# Get all Teams
$teams = Get-Team

# For each Team, check if the user is a member
foreach ($team in $teams) {
    $members = Get-TeamUser -GroupId $team.GroupId -Role Member
    if ($members.User -contains $userEmail) {
        # Write Team name to file
        "Team: $($team.DisplayName)" | Out-File -FilePath $outputFile -Append
        
        # Get channels for this Team
        $channels = Get-TeamChannel -GroupId $team.GroupId
        foreach ($ch in $channels) {
            " - Channel: $($ch.DisplayName)" | Out-File -FilePath $outputFile -Append
        }
        
        # Add a blank line after each team
        "" | Out-File -FilePath $outputFile -Append
    }
}

Write-Host "Results saved to $outputFile"
