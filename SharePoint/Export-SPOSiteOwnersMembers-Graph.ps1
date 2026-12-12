param(
    # e.g. https://contoso-admin.sharepoint.com
    [Parameter(Mandatory)][string]$adminUrl
)

# Install required modules (if not already installed)
if (!(Get-Module -ListAvailable -Name Microsoft.Online.SharePoint.PowerShell)) {
    Install-Module -Name Microsoft.Online.SharePoint.PowerShell -Force
}
if (!(Get-Module -ListAvailable -Name Microsoft.Graph)) {
    Install-Module -Name Microsoft.Graph -Scope CurrentUser
}

# Import modules
Import-Module Microsoft.Online.SharePoint.PowerShell
Import-Module Microsoft.Graph

# Connect to SharePoint Online
Connect-SPOService -Url $adminUrl

# Connect to Microsoft Graph
Connect-MgGraph -Scopes "Sites.Read.All Group.Read.All"

# Get list of all SharePoint sites
$sites = Get-SPOSite -Limit All

# Initialize results array
$results = @()

# Loop through each site to retrieve owners, members, and guests
foreach ($site in $sites) {
    # Get site details
    $siteDetails = Get-MgSite -SiteId $site.Id

    # Get group owners
    $owners = (Get-MgGroupOwner -GroupId $siteDetails.GroupId).DisplayName -join ", "

    # Get group members
    $members = (Get-MgGroupMember -GroupId $siteDetails.GroupId).DisplayName -join ", "

    # Get site guests
    $guests = (Get-MgGroupMember -GroupId $siteDetails.GroupId | Where-Object {$_.UserType -eq "Guest"}).DisplayName -join ", "

    # Add result to array
    $results += [PSCustomObject]@{
        SiteUrl = $site.Url
        SiteTitle = $site.Title
        Owners = $owners
        Members = $members
        Guests = $guests
    }
}

# Export results to CSV
$results | Export-Csv -Path "SharePoint_Sites_Owners_Members_Guests.csv" -NoTypeInformation -Encoding UTF8

Write-Host "Export complete! CSV file saved as SharePoint_Sites_Owners_Members_Guests.csv"
