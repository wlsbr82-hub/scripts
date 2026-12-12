param(
    # Full path to the font file
    [Parameter(Mandatory)][string]$fontFilePath
)

# Load user32.dll to call AddFontResource function
Add-Type @"
    using System;
    using System.Runtime.InteropServices;
    public class User32 {
        [DllImport("gdi32.dll", EntryPoint = "AddFontResourceW", SetLastError = true)]
        public static extern int AddFontResource([MarshalAs(UnmanagedType.LPWStr)] string lpszFilename);
    }
"@

# Install the font using AddFontResource function
$result = [User32]::AddFontResource($fontFilePath)

# Check the result of the installation
if ($result -ne 0) {
    Write-Host "Font installed successfully."
} else {
    Write-Host "Failed to install font."
}
