<#
  Backs up the GarageDesk database to C:\GarageDesk\backups (and optionally a second folder,
  e.g. a USB drive or a OneDrive folder), keeping the last 30 days.

  Run by hand:   powershell -ExecutionPolicy Bypass -File C:\GarageDesk\deploy\backup.ps1
  Nightly:       run register-backup-task.ps1 once
#>
param(
    [string]$InstallDir = "C:\GarageDesk",
    [string]$CopyTo = "",
    [int]$KeepDays = 30
)
$ErrorActionPreference = "Stop"

$config = Get-Content -Raw (Join-Path $InstallDir "config\application.yml")
$password = [regex]::Match($config, '(?m)^\s*password:\s*"?([^"\r\n]+)"?').Groups[1].Value
$user = [regex]::Match($config, '(?m)^\s*username:\s*"?([^"\r\n]+)"?').Groups[1].Value
if (-not $user) { $user = "garagedesk" }
if (-not $password) { throw "No database password found in config\application.yml" }

$pgDump = Get-ChildItem "C:\Program Files\PostgreSQL\*\bin\pg_dump.exe" -ErrorAction SilentlyContinue |
    Sort-Object FullName -Descending | Select-Object -First 1
if (-not $pgDump) { throw "pg_dump.exe not found under C:\Program Files\PostgreSQL" }

$backupDir = Join-Path $InstallDir "backups"
New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
$file = Join-Path $backupDir ("garagedesk-{0}.dump" -f (Get-Date -Format "yyyy-MM-dd_HHmm"))

$env:PGPASSWORD = $password
try {
    & $pgDump.FullName --host=localhost --port=5432 --username=$user --format=custom --file=$file garagedesk
    if ($LASTEXITCODE -ne 0) { throw "pg_dump failed with exit code $LASTEXITCODE" }
} finally {
    Remove-Item Env:PGPASSWORD -ErrorAction SilentlyContinue
}
Write-Host "Backup written: $file ($([math]::Round((Get-Item $file).Length / 1MB, 2)) MB)"

if ($CopyTo) {
    New-Item -ItemType Directory -Force -Path $CopyTo | Out-Null
    Copy-Item $file $CopyTo
    Write-Host "Copied to $CopyTo"
    Get-ChildItem $CopyTo -Filter "garagedesk-*.dump" | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } | Remove-Item
}

Get-ChildItem $backupDir -Filter "garagedesk-*.dump" | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$KeepDays) } | Remove-Item
