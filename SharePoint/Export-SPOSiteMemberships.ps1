param(
    # e.g. https://contoso-admin.sharepoint.com
    [Parameter(Mandatory)][string]$AdminUrl
)

# Connect to SharePoint Online
Connect-SPOService -Url $AdminUrl

# Get all site collections
$sites = Get-SPOSite -Limit All

# Initialize an array to store site membership details
$siteMemberships = @()

foreach ($site in $sites){
	#Get site owners
	$owners = Get-SPOUser -Site $site.Url -Role Owner

	#Get site members
	$members = Get-SPOUser -Site $site.Url -Role Member

	#Get site guests
	$guests = Get-SPOUser -Site $site.Url -Role Guest

	# Add site and membership details to the array
	$siteMemberships += [PSCustomObject]@{
	  SiteUrl = $site.Url
	  Owners = $owners.Email
	  Members = $members.Email
	  Guests = $guests.Email

	}
}

# Export the results to a CSV file
$siteMemberships | Export-Csv -Path "SharePointSiteMemberships.csv" -NoTypeInformation