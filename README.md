# Scripts

PowerShell admin scripts for Microsoft 365, Active Directory and Windows endpoints. Most reports export to CSV.

No secrets or client data are stored here. Scripts that need credentials read them from environment variables, and client-specific values (users, mailboxes, tenant URLs) are passed as parameters.

## ActiveDirectory
| Script | Purpose |
|---|---|
| `Get-ADUserStatus.ps1` | All AD users with enabled/disabled status, exported to CSV |
| `Get-ADGroupMemberCount.ps1` | Member count of a group, with optional member list and CSV (`-GroupName`, `-ShowMembers`, `-ExportCSV`) |
| `Remove-DisabledUsersFromGroups.ps1` | Removes disabled users from their groups and writes an audit CSV (run with `-WhatIf` first) |

## EntraID (Microsoft Graph)
| Script | Purpose |
|---|---|
| `Export-EntraUserLastSignIn.ps1` | Last sign-in for all users |
| `Export-EntraUserLastSignIn-Quick.ps1` | Short version of the same report |
| `Get-EntraUserSignInInfoFromList.ps1` | Interactive and non-interactive last sign-in for a list of users (`-InputFile`) |
| `Export-EntraInteractiveSignIns.ps1` | All interactive sign-in log entries |
| `Export-EntraGuestLastSignIn.ps1` | Guest users and their last sign-in |
| `Export-MFAStatusReport.ps1` | MFA registration status for all mailbox users |
| `Block-UserSignInAndRevokeSessions.ps1` | Blocks sign-in and revokes sessions for users (`-Users` or `-UserListPath`), with a results CSV |
| `Remove-UserLicenses.ps1` | Removes all licenses from the users in a list (`-UserListPath`) |
| `Update-EntraUserAttributes.ps1` | Bulk-updates office, title, state, phone and manager from `C:\Temp\import.csv` |

## ExchangeOnline
| Script | Purpose |
|---|---|
| `Export-MailboxCreationDates.ps1` | Creation date of every mailbox |
| `Export-SharedMailboxSizes.ps1` | Shared mailbox sizes |
| `Export-MailboxStatsFromList.ps1` | Size, item count and last logon for a list of mailboxes (`-emailListPath`) |
| `Export-MailboxPermissions.ps1` | Full Access, Send As and Send on Behalf permissions |
| `Export-GroupsDLsSharedMailboxes.ps1` | M365 groups, distribution lists and shared mailboxes with their members |
| `Export-UserProfileInfo.ps1` | Name, title, department, office and manager for all users |
| `Get-GroupMailboxCalendarItems.ps1` | Calendar items from a Team's group mailbox (`-GroupMailbox`) |

## Teams
| Script | Purpose |
|---|---|
| `Export-TeamsMembersOwners.ps1` | Owners, members and guests of every Team |
| `Export-TeamsChannelMembers.ps1` | Members of every channel, including private and shared channels |
| `Get-UserTeamsAndChannels.ps1` | Teams and channels one user belongs to (`-userEmail`) |

## SharePoint
| Script | Purpose |
|---|---|
| `Export-SPOSiteMemberships.ps1` | Owners, members and guests per site (`-AdminUrl`) |
| `Export-SPOSiteOwnersMembers-Graph.ps1` | Site owners and members via the linked M365 group (`-adminUrl`) |
| `Export-SPOSiteGroupMembers.ps1` | Site owners, members and visitors via SharePoint site groups (`-adminUrl`) |
| `Test-SharePointAppAccess.py` | Python: tests app-registration access to a SharePoint site. Needs `AZURE_TENANT_ID`, `AZURE_CLIENT_ID`, `AZURE_CLIENT_SECRET` and `SHAREPOINT_SITE_URL` |

## Windows
| Script | Purpose |
|---|---|
| `Invoke-DiskCleanup.ps1` | Clears temp files older than 7 days and empties the Recycle Bin |
| `Remove-OldUserProfiles.ps1` | Deletes local profiles unused for `-DaysOld` days (default 30; supports `-WhatIf`) |
| `Get-HardwareReadiness.ps1` | TPM version, UEFI, Secure Boot, GPU and bus info on one line |
| `Find-LongPaths.ps1` | Files with paths over 260 characters (`-Path`) |
| `Install-Fonts.ps1` | Installs every font in a folder (`-SourceDir`; meant as a GPO startup script) |
| `Install-SingleFont.ps1` | Installs one font file (`-fontFilePath`) |
| `Get-UniqueSigners.ps1` | Unique Authenticode signer certificates in a folder |
| `Reset-RDSGracePeriod.ps1` | Shows and resets the RDS licensing grace period |
| `Get-WindowsAutoPilotInfo.ps1` | Microsoft's Autopilot hardware hash script (MIT license) |

## ITGlue
| Script | Purpose |
|---|---|
| `Invoke-ITGlueQA.ps1` | Read-only documentation audit of all active customers in IT Glue. Set `ITGLUE_API_KEY` first |
