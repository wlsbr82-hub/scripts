Install-Module MicrosoftTeams -Force

Connect-MicrosoftTeams

# Output file
$OutputFile = "C:\Temp\Teams_Channel_Members.csv"

# Array to store results
$Results = @()

# Get all Teams
$Teams = Get-Team

foreach ($Team in $Teams) {

    Write-Host "Processing Team: $($Team.DisplayName)" -ForegroundColor Cyan

    # Get Team members
    $TeamMembers = Get-TeamUser -GroupId $Team.GroupId

    # Get Channels
    $Channels = Get-TeamChannel -GroupId $Team.GroupId

    foreach ($Channel in $Channels) {

        Write-Host "  Processing Channel: $($Channel.DisplayName)"

        # Standard channels inherit team membership
        if ($Channel.MembershipType -eq "Standard") {

            foreach ($Member in $TeamMembers) {

                $Results += [PSCustomObject]@{
                    TeamName        = $Team.DisplayName
                    TeamId          = $Team.GroupId
                    ChannelName     = $Channel.DisplayName
                    ChannelType     = $Channel.MembershipType
                    User            = $Member.User
                    Role            = $Member.Role
                    MembershipScope = "Inherited from Team"
                }
            }
        }

        # Private or Shared Channels have separate membership
        elseif ($Channel.MembershipType -in @("Private","Shared")) {

            try {

                $ChannelMembers = Get-TeamChannelUser `
                    -GroupId $Team.GroupId `
                    -DisplayName $Channel.DisplayName

                foreach ($Member in $ChannelMembers) {

                    $Results += [PSCustomObject]@{
                        TeamName        = $Team.DisplayName
                        TeamId          = $Team.GroupId
                        ChannelName     = $Channel.DisplayName
                        ChannelType     = $Channel.MembershipType
                        User            = $Member.User
                        Role            = $Member.Role
                        MembershipScope = "Channel Specific"
                    }
                }
            }
            catch {

                $Results += [PSCustomObject]@{
                    TeamName        = $Team.DisplayName
                    TeamId          = $Team.GroupId
                    ChannelName     = $Channel.DisplayName
                    ChannelType     = $Channel.MembershipType
                    User            = "ERROR"
                    Role            = ""
                    MembershipScope = $_.Exception.Message
                }
            }
        }
    }
}

# Export CSV
$Results | Export-Csv -Path $OutputFile -NoTypeInformation -Encoding UTF8

Write-Host "Export completed: $OutputFile" -ForegroundColor Green