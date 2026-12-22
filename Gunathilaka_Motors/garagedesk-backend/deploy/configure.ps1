<#
  Creates C:\GarageDesk\config\application.yml with a random token secret and your database password.
  Run once, in PowerShell as Administrator, from the folder that holds this script:
    powershell -ExecutionPolicy Bypass -File .\configure.ps1
#>
param(
    [string]$InstallDir = "C:\GarageDesk"
)
$ErrorActionPreference = "Stop"

$configDir = Join-Path $InstallDir "config"
$target = Join-Path $configDir "application.yml"
New-Item -ItemType Directory -Force -Path $configDir, (Join-Path $InstallDir "logs"), (Join-Path $InstallDir "backups") | Out-Null

if (Test-Path $target) {
    $answer = Read-Host "$target already exists. Replace it? Everyone will have to sign in again. (y/N)"
    if ($answer -ne "y") { Write-Host "Kept the existing settings."; exit 0 }
}

$dbPassword = Read-Host "Password of the PostgreSQL user 'garagedesk' (from create-database.sql)" -AsSecureString
$plain = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($dbPassword))
if ([string]::IsNullOrWhiteSpace($plain)) { throw "The database password cannot be empty." }
if ($plain.Contains('"')) { throw "Please use a database password without double quotes." }

# 48 random bytes -> 64 characters
$bytes = New-Object byte[] 48
[System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
$secret = [Convert]::ToBase64String($bytes)

$template = Get-Content -Raw (Join-Path $PSScriptRoot "application.yml.example")
$content = $template.Replace("__DB_PASSWORD__", $plain).Replace("__JWT_SECRET__", $secret)
Set-Content -Path $target -Value $content -Encoding UTF8

# Only Administrators and the service account (SYSTEM) may read it
icacls $configDir /inheritance:r /grant:r "Administrators:(OI)(CI)F" "SYSTEM:(OI)(CI)F" | Out-Null

Write-Host "Saved $target (readable by Administrators and SYSTEM only)."
