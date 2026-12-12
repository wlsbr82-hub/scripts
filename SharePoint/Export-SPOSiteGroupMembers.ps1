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

# Loop through each site to retrieve owners, members, and visitors
foreach ($site in $sites) {
    # Initialize owner, member, and visitor variables
    $owners = @()
    $members = @()
    $visitors = @()

    # Retrieve SharePoint site-level permissions
    $siteGroups = Get-SPOSiteGroup -Site $site.Url

    foreach ($group in $siteGroups) {
        # Get all users in the group
        $groupUsers = Get-SPOUser -Site $site.Url -Group $group.Title | Select-Object -ExpandProperty LoginName

        # Classify users based on group title
        if ($group.Title -match "Owner") {
            $owners += $groupUsers
        }
        elseif ($group.Title -match "Member") {
            $members += $groupUsers
        }
        elseif ($group.Title -match "Visitor") {
            $visitors += $groupUsers
        }
    }

    # Remove duplicates and convert arrays to comma-separated strings
    $owners = ($owners | Sort-Object -Unique) -join ", "
    $members = ($members | Sort-Object -Unique) -join ", "
    $visitors = ($visitors | Sort-Object -Unique) -join ", "

    # Add result to array
    $results += [PSCustomObject]@{
        SiteUrl = $site.Url
        SiteTitle = $site.Title
        Owners = $owners
        Members = $members
        Visitors = $visitors
    }
}

# Export results to CSV
$results | Export-Csv -Path "SharePoint_Sites_Membership.csv" -NoTypeInformation -Encoding UTF8

Write-Host "Export complete! CSV file saved as SharePoint_Sites_Membership.csv"
