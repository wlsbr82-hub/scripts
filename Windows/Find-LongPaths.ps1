param(
    # Folder to scan
    [Parameter(Mandatory)][string]$Path
)

Set-Location $Path

# Find files with path length > 260
Get-ChildItem -Recurse -File | Where-Object {
    ($_.FullName.Length -gt 260)
} | Select-Object FullName, @{Name="Length";Expression={$_.FullName.Length}} |
Sort-Object Length -Descending
