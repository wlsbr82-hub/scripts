<#
.SYNOPSIS
    Checks the Authenticode signer certificate for each file in a folder
    and outputs a list of unique signers.

.PARAMETER FolderPath
    The folder to scan.

.PARAMETER Recurse
    Include subfolders. Default: true.

.PARAMETER ExportCsv
    Optional path to export results as CSV.

.EXAMPLE
    .\Get-UniqueSigners.ps1 -FolderPath "C:\Program Files\MyApp"

.EXAMPLE
    .\Get-UniqueSigners.ps1 -FolderPath "C:\Apps" -ExportCsv "C:\Temp\signers.csv"
#>

param(
    [Parameter(Mandatory = $true)]
    [string]$FolderPath,

    [switch]$Recurse = $true,

    [string]$ExportCsv
)

$getChildParams = @{
    Path = $FolderPath
    File = $true
}
if ($Recurse) { $getChildParams.Recurse = $true }

$results = Get-ChildItem @getChildParams | ForEach-Object {
    $sig = Get-AuthenticodeSignature -FilePath $_.FullName
    [PSCustomObject]@{
        File       = $_.FullName
        Signer     = if ($sig.SignerCertificate) { $sig.SignerCertificate.Subject } else { "Not Signed" }
        Thumbprint = if ($sig.SignerCertificate) { $sig.SignerCertificate.Thumbprint } else { $null }
        Status     = $sig.Status
    }
}

# Group by THUMBPRINT (the value you whitelist with, e.g. 72105B6D5F370B62FD5C82F1512F7AD7DEE5F2C0),
# not by signer name — a renewed cert keeps the same subject but gets a new thumbprint.
# Skip unsigned files.
$uniqueSigners = $results |
    Where-Object { $_.Status -ne 'NotSigned' } |
    Group-Object Thumbprint |
    ForEach-Object {
        [PSCustomObject]@{
            Thumbprint  = $_.Name
            Signer      = $_.Group[0].Signer
            Status      = $_.Group[0].Status
            FileCount   = $_.Count
            ExampleFile = $_.Group[0].File
        }
    } |
    Sort-Object Signer

$uniqueSigners | Format-Table Thumbprint, Signer, FileCount, Status -AutoSize -Wrap

if ($ExportCsv) {
    $uniqueSigners | Export-Csv -Path $ExportCsv -NoTypeInformation
    Write-Host "Exported to $ExportCsv"
}
