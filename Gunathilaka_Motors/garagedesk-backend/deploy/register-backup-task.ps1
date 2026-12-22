<#
  Schedules backup.ps1 every night at 21:00 (runs as SYSTEM, also when nobody is signed in).
  Run once in PowerShell as Administrator:
    powershell -ExecutionPolicy Bypass -File .\register-backup-task.ps1 -CopyTo "D:\GarageDeskBackups"
  -CopyTo is optional: a second place for the backups, such as a USB drive or a OneDrive folder.
#>
param(
    [string]$InstallDir = "C:\GarageDesk",
    [string]$CopyTo = "",
    [string]$At = "21:00"
)
$ErrorActionPreference = "Stop"

$script = Join-Path $InstallDir "deploy\backup.ps1"
if (-not (Test-Path $script)) { throw "Copy the deploy folder to $InstallDir\deploy first." }

$taskArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$script`" -InstallDir `"$InstallDir`""
if ($CopyTo) { $taskArgs += " -CopyTo `"$CopyTo`"" }

$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $taskArgs
$trigger = New-ScheduledTaskTrigger -Daily -At $At
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1)
Register-ScheduledTask -TaskName "GarageDesk backup" -Action $action -Trigger $trigger -Settings $settings `
    -User "SYSTEM" -RunLevel Highest -Force | Out-Null

Write-Host "Nightly backup scheduled at $At. Test it now with: Start-ScheduledTask -TaskName 'GarageDesk backup'"
