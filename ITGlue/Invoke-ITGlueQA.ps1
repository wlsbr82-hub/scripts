<#
.SYNOPSIS
    IT Glue Documentation QA Checker - audits every Active Customer organization in IT Glue
    against Ztek's mandatory documentation standard and exports a gap report to CSV.

.DESCRIPTION
    Read-only. The script never writes to IT Glue and never retrieves password values.
    Endpoints, filters and attribute names follow the IT Glue API reference
    (https://api.itglue.com/developer/). Flexible asset rules use Ztek's exact template
    names and trait keys (from ITGlue_FlexibleAssetFields.csv).

    Scope: only organizations with Type = Customer and Status = Active.

    Rule tiers
      Required     every customer must have at least one record, and its key fields filled
      Conditional  required only when the client has the matching gear
                   (e.g. Active Directory only if a Server configuration exists)
      IfPresent    never required, but existing records must be complete
      CountOnly    counted in the inventory, never flagged

    Extra checks
      Plaintext secrets   values typed into Text/Textbox fields that hold passwords, PSKs,
                          decrypt keys or BitLocker recovery keys (should be IT Glue Passwords)
      Expirations         anything expired or expiring within -ExpiryWarningDays
                          (domains, SSL certs, warranties, flexible asset expiry fields)
      Licensing           Renewal Date expired or due within -ExpiryWarningDays
      Datto BCDR Health   stale check-in, failed backups, unprotected volumes, warranty

    Output (in -OutputFolder):
      ITGlue_QA_Summary.csv          one row per org: readiness %, gaps by severity and section
      ITGlue_QA_Findings.csv         one row per gap - the technician work list
      ITGlue_QA_Inventory.csv        record counts per org per template (overview)
      ITGlue_QA_ConfigWarnings.csv   template/mapping problems found in IT Glue
      ITGlue_QA_AllChecks.csv        every check incl. passes (only with -IncludeAllChecks)

.EXAMPLE
    .\Invoke-ITGlueQA.ps1                                   # all Active Customers

.EXAMPLE
    .\Invoke-ITGlueQA.ps1 -OrganizationName 'Acme*' -IncludeAllChecks

.EXAMPLE
    .\Invoke-ITGlueQA.ps1 -DiscoverFields                   # re-export templates/fields
#>
[CmdletBinding()]
param(
    [string]$ApiKey = $(if ($env:ITGLUE_API_KEY) { $env:ITGLUE_API_KEY } else { '' }),
    [string]$ApiUrl = 'https://api.itglue.com',            # EU: https://api.eu.itglue.com  AU: https://api.au.itglue.com
    [string]$WebUrl = 'https://ztek-solutions.itglue.com',
    [string]$OrganizationName = '*',                        # wildcard filter, e.g. 'Acme*'
    [ValidateNotNullOrEmpty()][string[]]$OrganizationTypes = @('Customer'),     # only Customer orgs
    [ValidateNotNullOrEmpty()][string[]]$OrganizationStatuses = @('Active'),    # only Active orgs
    [int]$ExpiryWarningDays = 60,
    [int]$DattoCheckinMaxDays = 3,
    [string]$OutputFolder = (Join-Path (Get-Location) ("ITGlue_QA_" + (Get-Date -Format 'yyyyMMdd_HHmm'))),
    [switch]$DiscoverFields,
    [switch]$IncludeAllChecks,
    [switch]$IncludeTemplateRequiredFields   # also check fields IT Glue marks "required" on each template
)

# =====================================================================================
#  RULES - Ztek documentation standard
# =====================================================================================

# --- Contacts ---
# Primary contact = Contact Type matches one of these. VIP = contact marked "Important" or VIP type.
$PrimaryContactTypes = @('Primary', 'Primary Contact', 'Owner', 'Approver', 'Decision Maker')
$VipContactTypes     = @('VIP', 'Executive', 'C-Level')
$OfficePhoneLabels   = @('Work', 'Office', 'Main', 'Direct', 'Business')
$MobilePhoneLabels   = @('Mobile', 'Cell')

# --- Configurations ---
$InactiveConfigStatuses = @('Inactive', 'Retired', 'Decommissioned', 'Disposed', 'Archived')
$OsRequiredTypes        = @('Server', 'Workstation', 'Laptop', 'Desktop', 'Virtual Machine', 'VM')
$RoleRequiredTypes      = @('Server', 'Firewall', 'Switch', 'Router')   # role/function read from Notes
$ExpectedConfigTypes    = [ordered]@{ 'Firewall' = 'High'; 'Switch' = 'Medium'; 'Server' = 'Low' }

# Regex on configuration-type-name used to decide which Conditional rules apply
$ConfigTypePatterns = @{
    Server      = 'Server'
    Workstation = 'Workstation|Laptop|Desktop'
    Firewall    = 'Firewall'
    Printer     = 'Printer|Copier|MFP'
    Wireless    = 'Access Point|Wireless|WAP|\bAP\b'
    Hypervisor  = 'Hypervisor|ESX|Hyper-V|VM Host|Host'
}

# --- Flexible asset rules (exact template names and trait keys from IT Glue) ---
#   Tier      : Required | Conditional | IfPresent | CountOnly
#   Condition : (Conditional only) scriptblock receiving the org context
#   Fields    : trait keys (name-key) that must be filled on every record
$FlexibleAssetRules = @(
    # ---------------- Required for every customer ----------------
    @{ Type = 'Company Information'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('it-access-hours', 'known-issues-notes', 'primary-contact', 'service-agreements', 'account-manager', 'technical-account-manager') }

    @{ Type = 'Internet/WAN'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('provider', 'link-type', 'location-s', 'account-number-and-contact-details', 'ip-address-es', 'router-firewall') }

    @{ Type = 'LAN'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('location', 'network-name', 'network-address', 'default-gateway-address', 'dhcp-server-s') }

    @{ Type = 'Security Services'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('client-compliance-requirements', 'anti-virus', 'anti-spam', 'platform', 'firewall-devices') }

    @{ Type = 'Antivirus Solution'; Tier = 'Required'; Severity = 'Medium'; MinCount = 1
       Fields = @('solution-name') }

    @{ Type = 'Backup'; Tier = 'Required'; Severity = 'Critical'; MinCount = 1
       Fields = @('backup-platform', 'backup-description', 'backup-window-frequency', 'backup-schedule', 'protected-servers', 'local-retention', 'offsite-provider') }

    @{ Type = 'Email Platform'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('type', 'domain-s', 'service-location', 'administrator') }

    @{ Type = 'Vendors'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('vendor-name', 'account-number', 'support-phone-line', 'support-website-url') }

    @{ Type = 'Applications'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('name', 'importance', 'vendor', 'application-champion', 'support-info') }

    @{ Type = 'Licensing'; Tier = 'Required'; Severity = 'High'; MinCount = 1
       Fields = @('name', 'manufacturer', 'license-key-s', 'renewal-date') }

    # ---------------- Conditional ----------------
    @{ Type = 'Active Directory'; Tier = 'Conditional'; Severity = 'High'; MinCount = 1
       Condition = { param($c) $c.HasServer }; Reason = 'client has a Server configuration'
       Fields = @('ad-full-name', 'ad-short-name', 'ad-servers', 'dns-servers', 'dhcp-servers', 'primary-domain-controller', 'fsmo-roles-holder') }

    @{ Type = 'Active Directory Servers'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.HasServer }; Reason = 'client has a Server configuration'
       Fields = @('managed-server', 'ip') }

    @{ Type = 'Active Directory User and Computer Accounts'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.HasServer }; Reason = 'client has a Server configuration'
       Fields = @('name', 'username', 'location', 'workstation') }

    @{ Type = 'File Sharing'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.HasServer }; Reason = 'client has a Server configuration'
       Fields = @('share-name', 'servers', 'share-path', 'share-security') }

    @{ Type = 'GPOs'; Tier = 'Conditional'; Severity = 'Low'; MinCount = 1
       Condition = { param($c) $c.HasServer }; Reason = 'client has a Server configuration'
       Fields = @('file') }

    @{ Type = 'Virtualization'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.HasHypervisor }; Reason = 'client has a hypervisor/host configuration'
       Fields = @('virtualization-technology', 'version', 'host-name1', 'host1-ip-address') }

    @{ Type = 'Wireless'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.HasWireless }; Reason = 'client has a wireless access point configuration'
       Fields = @('physical-location', 'ssid-name', 'security-type', 'pre-shared-key', 'vlan') }

    @{ Type = 'Network Printers'; Tier = 'Conditional'; Severity = 'Low'; MinCount = 1
       Condition = { param($c) $c.HasPrinter }; Reason = 'client has a printer configuration'
       Fields = @('name', 'ip-address', 'locations', 'deployment') }

    @{ Type = 'Remote Sites (Office VPN)'; Tier = 'Conditional'; Severity = 'Medium'; MinCount = 1
       Condition = { param($c) $c.LocationCount -gt 1 }; Reason = 'client has more than one location'
       Fields = @('site-name', 'local-gateway', 'remote-gateway', 'local-subnet', 'remote-subnet') }

    # ---------------- If present: completeness only ----------------
    @{ Type = 'Remote Access (Client VPN)'; Tier = 'IfPresent'; Severity = 'Medium'
       Fields = @('location', 'client-vpn-software', 'external-ip-addresses-hostnames', 'remote-users-subnet') }

    @{ Type = 'VoIP/Voice/ PBX'; Tier = 'IfPresent'; Severity = 'Medium'
       Fields = @('type', 'manufacturer', 'support-number', 'location') }

    @{ Type = 'BITLOCKER INFO'; Tier = 'IfPresent'; Severity = 'Medium'
       Fields = @('os-drive') }

    @{ Type = 'CCTV'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('name', 'brand', 'internal-ip', 'username-password', 'dvr-nvr-serial-number') }

    @{ Type = 'Site Security Accounts'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('user', 'alarm-username') }

    @{ Type = 'Web Hosting Accounts'; Tier = 'IfPresent'; Severity = 'Medium'
       Fields = @('service-name', 'url', 'domain', 'username') }

    @{ Type = 'Remote Console'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('remote-console-name', 'console-type', 'ip-address', 'password') }

    @{ Type = 'Email Addresses and Passwords'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('user', 'email-address', 'type') }

    @{ Type = 'Software Licenses'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('product', 'license-number', 'user-owner') }

    @{ Type = 'KNOWLEDGE BASE'; Tier = 'IfPresent'; Severity = 'Low'
       Fields = @('tip-idea-article') }

    @{ Type = 'Datto BCDR Health'; Tier = 'IfPresent'; Severity = 'Medium'
       Fields = @('appliance-name', 'last-check-in') }

    # ---------------- Inventory only ----------------
    @{ Type = 'Automated Procedures'; Tier = 'CountOnly'; Severity = 'Low'; Fields = @() }
)

# Plaintext secret detection: Text/Textbox fields whose key matches this pattern,
# plus explicit fields that hold secrets under a non-obvious name.
$SecretKeyPattern     = 'password|passwd|passsword|secret|pre-?share|preshare|decrypt|alarm-code'
$SecretFieldOverrides = @{ 'BITLOCKER INFO' = @('os-drive', 'data-fixed-drive', 'removeable-drive', 'removable-drive') }

# =====================================================================================
#  PLUMBING
# =====================================================================================

if ([string]::IsNullOrWhiteSpace($ApiKey)) {
    throw "No API key. Set `$env:ITGLUE_API_KEY or pass -ApiKey."
}
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$ApiUrl = $ApiUrl.TrimEnd('/')
$WebUrl = $WebUrl.TrimEnd('/')
$Today  = (Get-Date).Date
$script:Headers  = @{ 'x-api-key' = $ApiKey }
$script:Checks   = New-Object System.Collections.Generic.List[object]
$script:Warnings = New-Object System.Collections.Generic.List[object]
$script:ApiCalls = 0

function Get-StatusCode($ErrorRecord) {
    try { if ($ErrorRecord.Exception.Response) { return [int]$ErrorRecord.Exception.Response.StatusCode } } catch {}
    return $null
}

# GET with pagination (page[size] max 1000 per IT Glue docs), 429 back-off and 5xx retry
function Invoke-ITGlueGet {
    param([string]$Path, [hashtable]$Query = @{})
    $results = New-Object System.Collections.Generic.List[object]
    $page = 1
    do {
        $q = @{}
        foreach ($k in $Query.Keys) { $q[$k] = $Query[$k] }
        $q['page[size]']   = 1000
        $q['page[number]'] = $page
        $qs  = ($q.GetEnumerator() | ForEach-Object { "$($_.Key)=$([uri]::EscapeDataString([string]$_.Value))" }) -join '&'
        $uri = "$ApiUrl$Path`?$qs"

        $resp = $null; $attempt = 0
        while ($null -eq $resp) {
            $attempt++
            try {
                $script:ApiCalls++
                $resp = Invoke-RestMethod -Uri $uri -Headers $script:Headers -Method Get -ContentType 'application/vnd.api+json' -ErrorAction Stop
            }
            catch {
                $code = Get-StatusCode $_
                if ($code -eq 429 -and $attempt -le 6) { Write-Verbose "Rate limited, waiting..."; Start-Sleep -Seconds (20 * $attempt); continue }
                if ($code -ge 500 -and $attempt -le 3) { Start-Sleep -Seconds 5; continue }
                throw
            }
        }
        if ($resp.data) { foreach ($d in @($resp.data)) { $results.Add($d) } }
        $page++
    } while ($resp.links -and $resp.links.next)
    return $results.ToArray()
}

function A($Obj, [string]$Name) {
    if ($null -eq $Obj -or $null -eq $Obj.attributes) { return $null }
    $p = $Obj.attributes.PSObject.Properties[$Name]
    if ($p) { return $p.Value }
    return $null
}

function Test-Blank($Value) {
    if ($null -eq $Value) { return $true }
    if ($Value -is [string]) { return [string]::IsNullOrWhiteSpace(($Value -replace '<[^>]+>', '' -replace '&nbsp;', ' ')) }
    if ($Value -is [System.Collections.IEnumerable]) { return (@($Value).Count -eq 0) }
    if ($Value.PSObject.Properties['values']) { return (@($Value.values).Count -eq 0) }   # Tag fields
    return [string]::IsNullOrWhiteSpace([string]$Value)
}

function Test-Filled($Obj, [string]$Name) { return (-not (Test-Blank (A $Obj $Name))) }

function Get-Trait($Asset, [string]$Key) {
    $traits = A $Asset 'traits'
    if ($null -eq $traits) { return $null }
    $p = $traits.PSObject.Properties[$Key]
    if ($p) { return $p.Value }
    return $null
}

function ConvertTo-Date($Value) {
    if (Test-Blank $Value) { return $null }
    $d = [datetime]::MinValue
    if ([datetime]::TryParse([string]$Value, [ref]$d)) { return $d.Date }
    return $null
}

function Test-NameMatch([string]$Value, [string[]]$Patterns) {
    if ([string]::IsNullOrWhiteSpace($Value)) { return $false }
    foreach ($p in $Patterns) { if ($Value -like "*$p*") { return $true } }
    return $false
}

function Test-Archived($Obj) { return ((A $Obj 'archived') -eq $true) }

function Get-NormalName([string]$s) { return (($s -replace '\s+', ' ').Trim()) }

function Get-Link($Obj, $OrgId) {
    $u = A $Obj 'resource-url'
    if (-not [string]::IsNullOrWhiteSpace($u)) { return $u }
    return "$WebUrl/$OrgId"
}

function Add-Check {
    param($Org, [string]$Section, [string]$Item, [string]$Field, [string]$ApiField, [bool]$Passed,
          [string]$Link, [string]$Severity = 'Medium', [string]$Note = '', [string]$Tier = 'Required',
          [string]$FailStatus = 'MISSING')
    $script:Checks.Add([pscustomobject]@{
        Organization   = (A $Org 'name')
        OrganizationId = $Org.id
        Tier           = $Tier
        Section        = $Section
        Item           = $Item
        Field          = $Field
        ITGlueField    = $ApiField
        Status         = $(if ($Passed) { 'OK' } else { $FailStatus })
        Severity       = $Severity
        Note           = $Note
        ITGlueLink     = $Link
    })
}

function Add-Warning([string]$Area, [string]$Message) {
    Write-Warning "$Area - $Message"
    $script:Warnings.Add([pscustomobject]@{ Area = $Area; Message = $Message })
}

function Get-ContactName($c) {
    $n = ("{0} {1}" -f (A $c 'first-name'), (A $c 'last-name')).Trim()
    if ($n) { return $n }
    return (A $c 'name')
}

function Test-ContactPhone($c, [string[]]$Labels) {
    foreach ($ph in @(A $c 'contact-phones')) {
        if ($null -eq $ph -or (Test-Blank $ph.value)) { continue }
        if ($null -eq $Labels) { return $true }
        if (Test-NameMatch ([string]$ph.'label-name') $Labels) { return $true }
    }
    return $false
}

function Test-ContactEmail($c) {
    foreach ($em in @(A $c 'contact-emails')) { if ($em -and -not (Test-Blank $em.value)) { return $true } }
    return $false
}

function Test-ConfigType($Configs, [string]$Pattern) {
    return (@($Configs | Where-Object { (A $_ 'configuration-type-name') -match $Pattern }).Count -gt 0)
}

New-Item -ItemType Directory -Path $OutputFolder -Force | Out-Null

# =====================================================================================
#  FLEXIBLE ASSET TYPES (+ discovery mode)
# =====================================================================================

Write-Host "Loading flexible asset types..." -ForegroundColor Cyan
$faTypes = @(Invoke-ITGlueGet '/flexible_asset_types')
$faFieldCache = @{}
function Get-FaFields($TypeId) {
    if (-not $faFieldCache.ContainsKey($TypeId)) {
        $faFieldCache[$TypeId] = @(Invoke-ITGlueGet "/flexible_asset_types/$TypeId/relationships/flexible_asset_fields")
    }
    return $faFieldCache[$TypeId]
}

if ($DiscoverFields) {
    $rows = foreach ($t in $faTypes) {
        foreach ($f in (Get-FaFields $t.id)) {
            [pscustomobject]@{
                FlexibleAssetType = (A $t 'name')
                TypeId            = $t.id
                TypeEnabled       = (A $t 'enabled')
                FieldName         = (A $f 'name')
                TraitKey          = (A $f 'name-key')
                Kind              = (A $f 'kind')
                RequiredInITGlue  = (A $f 'required')
                ShowInList        = (A $f 'show-in-list')
                Order             = (A $f 'order')
            }
        }
    }
    $path = Join-Path $OutputFolder 'ITGlue_FlexibleAssetFields.csv'
    $rows | Export-Csv -Path $path -NoTypeInformation -Encoding UTF8
    Write-Host "Exported $(@($rows).Count) fields across $($faTypes.Count) flexible asset types to $path" -ForegroundColor Green
    return
}

# Resolve each rule to its type, field labels and plaintext-secret fields
$ResolvedRules = foreach ($rule in $FlexibleAssetRules) {
    $type = $faTypes | Where-Object { (Get-NormalName (A $_ 'name')) -eq (Get-NormalName $rule.Type) } | Select-Object -First 1
    $fields = @(); $secretFields = @()
    if (-not $type) {
        Add-Warning $rule.Type "Flexible asset type not found in IT Glue - rule skipped."
        continue
    }
    $tplFields = Get-FaFields $type.id
    foreach ($key in $rule.Fields) {
        $f = $tplFields | Where-Object { (A $_ 'name-key') -eq $key } | Select-Object -First 1
        if ($f) { $fields += [pscustomobject]@{ Label = (A $f 'name'); Key = $key } }
        else    { Add-Warning $rule.Type "Field key '$key' not found on the template - not checked." }
    }
    if ($IncludeTemplateRequiredFields) {
        foreach ($f in @($tplFields | Where-Object { (A $_ 'required') -eq $true -and (A $_ 'kind') -ne 'Header' })) {
            if (-not ($fields | Where-Object { $_.Key -eq (A $f 'name-key') })) {
                $fields += [pscustomobject]@{ Label = (A $f 'name'); Key = (A $f 'name-key') }
            }
        }
    }
    # Plaintext secret fields: Text/Textbox (not Password / Tag) that hold credentials
    $overrides = @()
    if ($SecretFieldOverrides.ContainsKey($rule.Type)) { $overrides = $SecretFieldOverrides[$rule.Type] }
    foreach ($f in $tplFields) {
        $kind = A $f 'kind'; $key = A $f 'name-key'
        if (@('Text', 'Textbox') -notcontains $kind) { continue }
        if ($key -match $SecretKeyPattern -or $overrides -contains $key) {
            $secretFields += [pscustomobject]@{ Label = (A $f 'name'); Key = $key }
        }
    }
    if ($secretFields.Count -gt 0) {
        Add-Warning $rule.Type ("Template stores secrets in plain-text fields: " + (($secretFields | ForEach-Object { $_.Label }) -join ', ') +
            ". Change these to Password fields or link an IT Glue Password via a Tag field.")
    }
    [pscustomobject]@{ Rule = $rule; Type = $type; Fields = $fields; SecretFields = $secretFields }
}

# =====================================================================================
#  ORGANIZATIONS  (filter[organization_type_id] + filter[organization_status_id])
# =====================================================================================

Write-Host "Loading organizations (Type: $($OrganizationTypes -join ', ') | Status: $($OrganizationStatuses -join ', '))..." -ForegroundColor Cyan

$allTypes    = @(Invoke-ITGlueGet '/organization_types')
$allStatuses = @(Invoke-ITGlueGet '/organization_statuses')
$typeIds     = @($allTypes    | Where-Object { $OrganizationTypes    -contains (A $_ 'name') } | ForEach-Object { $_.id })
$statusIds   = @($allStatuses | Where-Object { $OrganizationStatuses -contains (A $_ 'name') } | ForEach-Object { $_.id })

if ($typeIds.Count -eq 0) {
    throw "Organization type(s) '$($OrganizationTypes -join ', ')' not found. Available: $((@($allTypes | ForEach-Object { A $_ 'name' })) -join ', ')"
}
if ($statusIds.Count -eq 0) {
    throw "Organization status(es) '$($OrganizationStatuses -join ', ')' not found. Available: $((@($allStatuses | ForEach-Object { A $_ 'name' })) -join ', ')"
}

$orgList = New-Object System.Collections.Generic.List[object]
foreach ($tId in $typeIds) {
    foreach ($sId in $statusIds) {
        foreach ($o in @(Invoke-ITGlueGet '/organizations' @{ 'filter[organization_type_id]' = $tId; 'filter[organization_status_id]' = $sId })) {
            $orgList.Add($o)
        }
    }
}

$orgs = @($orgList | Where-Object {
        $OrganizationTypes    -contains (A $_ 'organization-type-name') -and
        $OrganizationStatuses -contains (A $_ 'organization-status-name') -and
        ((A $_ 'name') -like $OrganizationName)
    } | Sort-Object -Property id -Unique | Sort-Object { A $_ 'name' })

if ($orgs.Count -eq 0) { Write-Warning "No organizations matched the filters."; return }
Write-Host "Auditing $($orgs.Count) organization(s)..." -ForegroundColor Cyan

$passwordsAvailable = $true
$documentsAvailable = $true
$inventory = New-Object System.Collections.Generic.List[object]
$i = 0

foreach ($org in $orgs) {
    $i++
    $orgName = A $org 'name'
    $orgId   = $org.id
    $orgLink = "$WebUrl/$orgId"
    $inv     = [ordered]@{ Organization = $orgName }
    Write-Progress -Activity "IT Glue QA" -Status "$orgName ($i of $($orgs.Count))" -PercentComplete (($i / $orgs.Count) * 100)

    try {
        # ---------- Organization ----------
        Add-Check $org 'Organization' $orgName 'Organization Name'   'name'                     (Test-Filled $org 'name') $orgLink 'Critical'
        Add-Check $org 'Organization' $orgName 'Organization Type'   'organization-type-name'   (Test-Filled $org 'organization-type-name') $orgLink 'High'
        Add-Check $org 'Organization' $orgName 'Organization Status' 'organization-status-name' (Test-Filled $org 'organization-status-name') $orgLink 'High'

        # ---------- Locations ----------
        $locs = @(Invoke-ITGlueGet '/locations' @{ 'filter[organization_id]' = $orgId })
        $inv['Locations'] = $locs.Count
        Add-Check $org 'Locations' $orgName 'At least one location' 'locations' ($locs.Count -gt 0) $orgLink 'Critical'
        if ($locs.Count -gt 0) {
            $hasPrimary = @($locs | Where-Object { (A $_ 'primary') -eq $true }).Count -gt 0
            Add-Check $org 'Locations' $orgName 'Primary location flagged' 'primary' $hasPrimary $orgLink 'High'
        }
        foreach ($loc in $locs) {
            $ln = A $loc 'name'; if (Test-Blank $ln) { $ln = "Location $($loc.id)" }
            $ll = Get-Link $loc $orgId
            Add-Check $org 'Locations' $ln 'Name'                     'name'         (Test-Filled $loc 'name')         $ll 'High'
            Add-Check $org 'Locations' $ln 'Address'                  'address-1'    (Test-Filled $loc 'address-1')    $ll 'High'
            Add-Check $org 'Locations' $ln 'City'                     'city'         (Test-Filled $loc 'city')         $ll 'High'
            Add-Check $org 'Locations' $ln 'State / Region'           'region-name'  (Test-Filled $loc 'region-name')  $ll 'Medium'
            Add-Check $org 'Locations' $ln 'Postal Code'              'postal-code'  (Test-Filled $loc 'postal-code')  $ll 'Medium'
            Add-Check $org 'Locations' $ln 'Country'                  'country-name' (Test-Filled $loc 'country-name') $ll 'Medium'
            Add-Check $org 'Locations' $ln 'Phone'                    'phone'        (Test-Filled $loc 'phone')        $ll 'Low'
            Add-Check $org 'Locations' $ln 'Notes (access/site info)' 'notes'        (Test-Filled $loc 'notes')        $ll 'Low'
        }

        # ---------- Contacts / VIP ----------
        $contacts = @(Invoke-ITGlueGet '/contacts' @{ 'filter[organization_id]' = $orgId })
        $inv['Contacts'] = $contacts.Count
        $primary  = @($contacts | Where-Object { Test-NameMatch (A $_ 'contact-type-name') $PrimaryContactTypes })
        $vips     = @($contacts | Where-Object { (A $_ 'important') -eq $true -or (Test-NameMatch (A $_ 'contact-type-name') $VipContactTypes) })

        Add-Check $org 'Contacts' $orgName 'Primary contact defined' 'contact-type-name' ($primary.Count -gt 0) $orgLink 'Critical' "Set Contact Type to one of: $($PrimaryContactTypes -join ', ')"
        foreach ($c in $primary) {
            $cn = Get-ContactName $c; $cl = Get-Link $c $orgId
            Add-Check $org 'Contacts' $cn 'First Name'   'first-name'     (Test-Filled $c 'first-name') $cl 'High'
            Add-Check $org 'Contacts' $cn 'Last Name'    'last-name'      (Test-Filled $c 'last-name')  $cl 'High'
            Add-Check $org 'Contacts' $cn 'Title'        'title'          (Test-Filled $c 'title')      $cl 'Medium'
            Add-Check $org 'Contacts' $cn 'Email'        'contact-emails' (Test-ContactEmail $c)        $cl 'High'
            Add-Check $org 'Contacts' $cn 'Office Phone' 'contact-phones (label: Work)'   (Test-ContactPhone $c $OfficePhoneLabels) $cl 'High'
            Add-Check $org 'Contacts' $cn 'Mobile Phone' 'contact-phones (label: Mobile)' (Test-ContactPhone $c $MobilePhoneLabels) $cl 'Medium'
        }
        Add-Check $org 'VIP Contacts' $orgName 'At least one VIP' 'important' ($vips.Count -gt 0) $orgLink 'High' 'Mark the contact as Important in IT Glue'
        foreach ($c in $vips) {
            $cn = Get-ContactName $c; $cl = Get-Link $c $orgId
            Add-Check $org 'VIP Contacts' $cn 'Role / Title' 'title'          (Test-Filled $c 'title')     $cl 'Medium'
            Add-Check $org 'VIP Contacts' $cn 'Email'        'contact-emails' (Test-ContactEmail $c)       $cl 'High'
            Add-Check $org 'VIP Contacts' $cn 'Phone'        'contact-phones' (Test-ContactPhone $c $null) $cl 'High'
        }

        # ---------- Configurations ----------
        $configs = @(Invoke-ITGlueGet '/configurations' @{ 'filter[organization_id]' = $orgId } |
                     Where-Object { -not (Test-Archived $_) -and ($InactiveConfigStatuses -notcontains (A $_ 'configuration-status-name')) })
        $inv['Configurations'] = $configs.Count
        Add-Check $org 'Configurations' $orgName 'Active configurations exist' 'configurations' ($configs.Count -gt 0) $orgLink 'Critical' 'Sync from RMM or add manually'
        foreach ($t in $ExpectedConfigTypes.Keys) {
            $has = @($configs | Where-Object { (A $_ 'configuration-type-name') -like "*$t*" }).Count -gt 0
            Add-Check $org 'Configurations' $orgName "At least one $t" 'configuration-type-name' $has $orgLink $ExpectedConfigTypes[$t]
        }
        foreach ($cfg in $configs) {
            $cn    = A $cfg 'name'; if (Test-Blank $cn) { $cn = "Config $($cfg.id)" }
            $ctype = A $cfg 'configuration-type-name'
            $cl    = Get-Link $cfg $orgId
            $label = "$cn [$ctype]"
            Add-Check $org 'Configurations' $label 'Device Name'           'name'                      (Test-Filled $cfg 'name')                      $cl 'High'
            Add-Check $org 'Configurations' $label 'Type'                  'configuration-type-name'   (Test-Filled $cfg 'configuration-type-name')   $cl 'High'
            Add-Check $org 'Configurations' $label 'Status'                'configuration-status-name' (Test-Filled $cfg 'configuration-status-name') $cl 'Low'
            Add-Check $org 'Configurations' $label 'Manufacturer'          'manufacturer-name'         (Test-Filled $cfg 'manufacturer-name')         $cl 'Medium'
            Add-Check $org 'Configurations' $label 'Model'                 'model-name'                (Test-Filled $cfg 'model-name')                $cl 'Medium'
            Add-Check $org 'Configurations' $label 'Serial Number'         'serial-number'             (Test-Filled $cfg 'serial-number')             $cl 'Medium'
            Add-Check $org 'Configurations' $label 'IP Address / Hostname' 'primary-ip | hostname'     ((Test-Filled $cfg 'primary-ip') -or (Test-Filled $cfg 'hostname')) $cl 'Medium'
            Add-Check $org 'Configurations' $label 'Linked Location'       'location-id'               ($null -ne (A $cfg 'location-id'))             $cl 'Medium'
            if (Test-NameMatch $ctype $OsRequiredTypes) {
                Add-Check $org 'Configurations' $label 'OS Version' 'operating-system-name | operating-system-notes' ((Test-Filled $cfg 'operating-system-name') -or (Test-Filled $cfg 'operating-system-notes')) $cl 'Medium'
            }
            if (Test-NameMatch $ctype $RoleRequiredTypes) {
                Add-Check $org 'Configurations' $label 'Role / Function' 'notes' (Test-Filled $cfg 'notes') $cl 'Low'
            }
        }

        # Org context for Conditional rules
        $ctx = @{
            HasServer     = (Test-ConfigType $configs $ConfigTypePatterns.Server)
            HasWorkstation= (Test-ConfigType $configs $ConfigTypePatterns.Workstation)
            HasFirewall   = (Test-ConfigType $configs $ConfigTypePatterns.Firewall)
            HasPrinter    = (Test-ConfigType $configs $ConfigTypePatterns.Printer)
            HasWireless   = (Test-ConfigType $configs $ConfigTypePatterns.Wireless)
            HasHypervisor = (Test-ConfigType $configs $ConfigTypePatterns.Hypervisor)
            LocationCount = $locs.Count
        }

        # ---------- Passwords (metadata only) ----------
        if ($passwordsAvailable) {
            try {
                $pwds = @(Invoke-ITGlueGet '/passwords' @{ 'filter[organization_id]' = $orgId } | Where-Object { -not (Test-Archived $_) })
                $inv['Passwords'] = $pwds.Count
                Add-Check $org 'Passwords' $orgName 'Passwords documented' 'passwords' ($pwds.Count -gt 0) $orgLink 'High'
                foreach ($p in $pwds) {
                    $pn = A $p 'name'; if (Test-Blank $pn) { $pn = "Password $($p.id)" }
                    $pl = Get-Link $p $orgId
                    Add-Check $org 'Passwords' $pn 'Username'                   'username'             (Test-Filled $p 'username')               $pl 'Medium'
                    Add-Check $org 'Passwords' $pn 'URL / Access Path'          'url'                  (Test-Filled $p 'url')                    $pl 'Low'
                    Add-Check $org 'Passwords' $pn 'Linked Configuration/Asset' 'resource-id'          ($null -ne (A $p 'resource-id'))          $pl 'Medium'
                    Add-Check $org 'Passwords' $pn 'Category'                   'password-category-id' ($null -ne (A $p 'password-category-id')) $pl 'Low'
                }
            }
            catch {
                $code = Get-StatusCode $_
                if ($code -eq 401 -or $code -eq 403) {
                    $passwordsAvailable = $false
                    Add-Warning 'Passwords' "API key has no password access (HTTP $code). Password checks skipped for all orgs."
                } else { throw }
            }
        }

        # ---------- Flexible assets ----------
        $faCounts = @{}
        foreach ($rr in $ResolvedRules) {
            $rule  = $rr.Rule
            $tName = A $rr.Type 'name'
            $tier  = $rule.Tier
            $assets = @(Invoke-ITGlueGet '/flexible_assets' @{ 'filter[flexible_asset_type_id]' = $rr.Type.id; 'filter[organization_id]' = $orgId } |
                        Where-Object { -not (Test-Archived $_) })
            $faCounts[$rule.Type] = $assets.Count
            $inv[$rule.Type] = $assets.Count
            if ($tier -eq 'CountOnly') { continue }

            # Presence check
            if ($tier -eq 'Required') {
                Add-Check $org $rule.Type $orgName "At least $($rule.MinCount) record(s)" 'flexible_assets' ($assets.Count -ge $rule.MinCount) $orgLink $rule.Severity '' $tier
            }
            elseif ($tier -eq 'Conditional') {
                $applies = [bool](& $rule.Condition $ctx)
                if ($applies) {
                    Add-Check $org $rule.Type $orgName "At least $($rule.MinCount) record(s)" 'flexible_assets' ($assets.Count -ge $rule.MinCount) $orgLink $rule.Severity "Required because $($rule.Reason)" $tier
                }
            }

            # Completeness of each existing record
            $fieldSev = $(if ($rule.Severity -eq 'Critical') { 'High' } else { 'Medium' })
            if ($tier -eq 'IfPresent') { $fieldSev = $rule.Severity }
            foreach ($fa in $assets) {
                $fn = A $fa 'name'; if (Test-Blank $fn) { $fn = "Record $($fa.id)" }
                $fl = Get-Link $fa $orgId
                foreach ($f in $rr.Fields) {
                    Add-Check $org $rule.Type $fn $f.Label "traits.$($f.Key)" (-not (Test-Blank (Get-Trait $fa $f.Key))) $fl $fieldSev '' $tier
                }

                # Plaintext secrets stored in Text/Textbox fields
                foreach ($s in $rr.SecretFields) {
                    if (-not (Test-Blank (Get-Trait $fa $s.Key))) {
                        Add-Check $org 'Security - Plaintext Secrets' "$tName / $fn" $s.Label "traits.$($s.Key)" $false $fl 'High' `
                            'Secret stored as plain text. Move it to an IT Glue Password and clear this field.' 'Security' 'PLAINTEXT SECRET'
                    }
                }

                # Licensing renewal health
                if ($rule.Type -eq 'Licensing') {
                    $rd = ConvertTo-Date (Get-Trait $fa 'renewal-date')
                    if ($rd) {
                        if ($rd -lt $Today) {
                            Add-Check $org 'Licensing' $fn 'Renewal Date' 'traits.renewal-date' $false $fl 'High' "Expired on $($rd.ToString('yyyy-MM-dd'))" $tier 'EXPIRED'
                        } elseif ($rd -le $Today.AddDays($ExpiryWarningDays)) {
                            Add-Check $org 'Licensing' $fn 'Renewal Date' 'traits.renewal-date' $false $fl 'Medium' "Renews on $($rd.ToString('yyyy-MM-dd'))" $tier 'EXPIRING'
                        }
                    }
                }

                # Datto BCDR health
                if ($rule.Type -eq 'Datto BCDR Health') {
                    $ci = ConvertTo-Date (Get-Trait $fa 'last-check-in')
                    if ($ci -and $ci -lt $Today.AddDays(-$DattoCheckinMaxDays)) {
                        Add-Check $org 'Datto BCDR Health' $fn 'Last Check-in' 'traits.last-check-in' $false $fl 'High' "Last check-in $($ci.ToString('yyyy-MM-dd'))" $tier 'STALE'
                    }
                    if (-not (Test-Blank (Get-Trait $fa 'agents-with-failed-backups'))) {
                        Add-Check $org 'Datto BCDR Health' $fn 'Agents with Failed Backups' 'traits.agents-with-failed-backups' $false $fl 'High' 'One or more agents failing backups' $tier 'ISSUE'
                    }
                    if (-not (Test-Blank (Get-Trait $fa 'agents-with-unprotected-volumes'))) {
                        Add-Check $org 'Datto BCDR Health' $fn 'Agents with Unprotected Volumes' 'traits.agents-with-unprotected-volumes' $false $fl 'Medium' 'Volumes not protected' $tier 'ISSUE'
                    }
                    $we = ConvertTo-Date (Get-Trait $fa 'warranty-expiration-date')
                    if ($we -and $we -le $Today.AddDays($ExpiryWarningDays)) {
                        Add-Check $org 'Datto BCDR Health' $fn 'Warranty Expiration' 'traits.warranty-expiration-date' $false $fl 'Medium' "Warranty ends $($we.ToString('yyyy-MM-dd'))" $tier $(if ($we -lt $Today) { 'EXPIRED' } else { 'EXPIRING' })
                    }
                }
            }
        }

        # ---------- SOPs: Documents or KNOWLEDGE BASE records ----------
        $docCount = 0
        if ($documentsAvailable) {
            try {
                $docCount = @(Invoke-ITGlueGet "/organizations/$orgId/relationships/documents" | Where-Object { -not (Test-Archived $_) }).Count
            }
            catch {
                $documentsAvailable = $false
                Add-Warning 'SOPs' "Documents endpoint not available for this API key (HTTP $(Get-StatusCode $_)). Only KNOWLEDGE BASE records count toward SOPs."
            }
        }
        $inv['Documents'] = $docCount
        $kbCount = 0; if ($faCounts.ContainsKey('KNOWLEDGE BASE')) { $kbCount = $faCounts['KNOWLEDGE BASE'] }
        Add-Check $org 'SOPs' $orgName 'At least one SOP (Document or KNOWLEDGE BASE record)' 'documents' (($docCount + $kbCount) -gt 0) $orgLink 'Medium'

        # ---------- Domains ----------
        $domains = @(Invoke-ITGlueGet '/domains' @{ 'filter[organization_id]' = $orgId })
        $inv['Domains'] = $domains.Count
        Add-Check $org 'Domains' $orgName 'At least one domain in Domain Tracker' 'domains' ($domains.Count -gt 0) $orgLink 'Medium'

        # ---------- Expirations (domains, SSL, warranties, flexible asset expiry fields) ----------
        foreach ($ex in @(Invoke-ITGlueGet '/expirations' @{ 'filter[organization_id]' = $orgId })) {
            $ed = ConvertTo-Date (A $ex 'expiration-date')
            if (-not $ed -or $ed -gt $Today.AddDays($ExpiryWarningDays)) { continue }
            $expired = $ed -lt $Today
            Add-Check $org 'Expirations' (A $ex 'resource-name') (A $ex 'resource-type-name') 'expiration-date' $false (Get-Link $ex $orgId) `
                $(if ($expired) { 'High' } else { 'Medium' }) "$(A $ex 'description') - $($ed.ToString('yyyy-MM-dd'))" 'Health' $(if ($expired) { 'EXPIRED' } else { 'EXPIRING' })
        }
    }
    catch {
        Add-Warning $orgName "Audit failed: $($_.Exception.Message)"
    }
    $inventory.Add([pscustomobject]$inv)
}
Write-Progress -Activity "IT Glue QA" -Completed

# =====================================================================================
#  REPORTS
# =====================================================================================

$findings = @($script:Checks | Where-Object { $_.Status -ne 'OK' })
$sevRank  = @{ 'Critical' = 0; 'High' = 1; 'Medium' = 2; 'Low' = 3 }
$sections = @($script:Checks | Select-Object -ExpandProperty Section -Unique | Sort-Object)

$summary = foreach ($grp in ($script:Checks | Group-Object OrganizationId)) {
    $all  = @($grp.Group)
    $miss = @($all | Where-Object { $_.Status -ne 'OK' })
    $row  = [ordered]@{
        Organization     = $all[0].Organization
        ReadinessPct     = [math]::Round(((($all.Count - $miss.Count) / [math]::Max($all.Count, 1)) * 100), 1)
        TotalChecks      = $all.Count
        Gaps             = $miss.Count
        Critical         = @($miss | Where-Object { $_.Severity -eq 'Critical' }).Count
        High             = @($miss | Where-Object { $_.Severity -eq 'High' }).Count
        Medium           = @($miss | Where-Object { $_.Severity -eq 'Medium' }).Count
        Low              = @($miss | Where-Object { $_.Severity -eq 'Low' }).Count
        PlaintextSecrets = @($miss | Where-Object { $_.Status -eq 'PLAINTEXT SECRET' }).Count
        ExpiredOrDue     = @($miss | Where-Object { $_.Status -in @('EXPIRED', 'EXPIRING') }).Count
    }
    foreach ($s in $sections) { $row["Gaps: $s"] = @($miss | Where-Object { $_.Section -eq $s }).Count }
    $row['ITGlueLink'] = "$WebUrl/$($grp.Name)"
    [pscustomobject]$row
}

$summaryPath   = Join-Path $OutputFolder 'ITGlue_QA_Summary.csv'
$findingsPath  = Join-Path $OutputFolder 'ITGlue_QA_Findings.csv'
$inventoryPath = Join-Path $OutputFolder 'ITGlue_QA_Inventory.csv'
$warnPath      = Join-Path $OutputFolder 'ITGlue_QA_ConfigWarnings.csv'

$summary | Sort-Object ReadinessPct | Export-Csv -Path $summaryPath -NoTypeInformation -Encoding UTF8
$findings | Sort-Object Organization, @{ Expression = { $sevRank[$_.Severity] } }, Section, Item |
    Select-Object Organization, Severity, Status, Tier, Section, Item, Field, ITGlueField, Note, ITGlueLink |
    Export-Csv -Path $findingsPath -NoTypeInformation -Encoding UTF8

# Inventory: union of all columns so every org row lines up
$invCols = New-Object System.Collections.Generic.List[string]
foreach ($r in $inventory) { foreach ($p in $r.PSObject.Properties.Name) { if (-not $invCols.Contains($p)) { $invCols.Add($p) } } }
$inventory | Select-Object -Property @($invCols) | Export-Csv -Path $inventoryPath -NoTypeInformation -Encoding UTF8

if ($script:Warnings.Count -gt 0) { $script:Warnings | Export-Csv -Path $warnPath -NoTypeInformation -Encoding UTF8 }
if ($IncludeAllChecks) {
    $script:Checks | Export-Csv -Path (Join-Path $OutputFolder 'ITGlue_QA_AllChecks.csv') -NoTypeInformation -Encoding UTF8
}

Write-Host ""
Write-Host "IT Glue QA complete" -ForegroundColor Green
Write-Host ("  Organizations audited : {0}" -f $orgs.Count)
Write-Host ("  Checks run            : {0}" -f $script:Checks.Count)
Write-Host ("  Gaps found            : {0}  (Critical {1} / High {2})" -f $findings.Count,
    @($findings | Where-Object Severity -eq 'Critical').Count, @($findings | Where-Object Severity -eq 'High').Count)
Write-Host ("  Plaintext secrets     : {0}" -f @($findings | Where-Object Status -eq 'PLAINTEXT SECRET').Count)
Write-Host ("  Expired / expiring    : {0}" -f @($findings | Where-Object { $_.Status -in @('EXPIRED', 'EXPIRING') }).Count)
Write-Host ("  API calls             : {0}" -f $script:ApiCalls)
if ($script:Warnings.Count -gt 0) { Write-Host "  Template warnings     : $($script:Warnings.Count) - see $warnPath" -ForegroundColor Yellow }
Write-Host "  Reports               : $OutputFolder"
