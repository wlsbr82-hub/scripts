# Define paths for cleanup
$TempPaths = @(
    "$env:SystemRoot\Temp",
    "$env:TEMP",
    "$env:TMP",
    "$env:USERPROFILE\AppData\Local\Temp"
)

$RecycleBinPath = "$env:SystemDrive\$Recycle.Bin"

# Function to delete files and directories older than a specified number of days
function Cleanup-OldFiles {
    param (
        [string]$Path,
        [int]$Days = 7
    )

    if (Test-Path $Path) {
        Get-ChildItem -Path $Path -Recurse | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$Days) } | Remove-Item -Force -Recurse
        Write-Output "Cleaned: $Path"
    } else {
        Write-Output "Path not found: $Path"
    }
}

# Cleanup temporary files
foreach ($TempPath in $TempPaths) {
    Cleanup-OldFiles -Path $TempPath -Days 7
}

# Empty the Recycle Bin
function Empty-RecycleBin {
    if (Test-Path $RecycleBinPath) {
        Remove-Item "$RecycleBinPath\*" -Force -Recurse
        Write-Output "Recycle Bin emptied."
    } else {
        Write-Output "Recycle Bin not found."
    }
}

Empty-RecycleBin

# Optional: Cleanup Windows Update files (uncomment to enable)
# Cleanup-OldFiles -Path "$env:SystemRoot\SoftwareDistribution\Download" -Days 30
# Cleanup-OldFiles -Path "$env:SystemRoot\WinSxS\Backup" -Days 30

Write-Output "Disk cleanup completed."
