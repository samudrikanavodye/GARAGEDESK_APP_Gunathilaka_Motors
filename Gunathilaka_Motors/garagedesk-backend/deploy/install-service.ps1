<#
  Installs GarageDesk as a Windows service that starts with the PC, and opens port 8080
  on the private (garage) network.

  Before running:
    1. Build the jar (mvn -DskipTests package) and copy target\garagedesk-api.jar to C:\GarageDesk\
    2. Download WinSW-x64.exe from https://github.com/winsw/winsw/releases (version 2.12 or newer)
       and copy it to C:\GarageDesk\garagedesk-service.exe
    3. Run configure.ps1

  Run in PowerShell as Administrator:
    powershell -ExecutionPolicy Bypass -File .\install-service.ps1
#>
param(
    [string]$InstallDir = "C:\GarageDesk",
    [int]$Port = 8080
)
$ErrorActionPreference = "Stop"

function Require($path, $what) {
    if (-not (Test-Path $path)) { throw "Missing $what at $path. See the steps at the top of this script." }
}

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw "Run this script in PowerShell as Administrator."
}

if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME "bin\java.exe"))) {
    throw "JAVA_HOME is not set. Install Java 21 (Eclipse Temurin) with the option 'Set JAVA_HOME variable', then open a new PowerShell."
}
$javaVersion = (& (Join-Path $env:JAVA_HOME "bin\java.exe") -version 2>&1 | Select-Object -First 1).ToString()
Write-Host "Java: $javaVersion"
if ($javaVersion -notmatch '"(2[1-9]|[3-9]\d)') { throw "Java 21 or newer is needed (found: $javaVersion)." }

Require (Join-Path $InstallDir "garagedesk-api.jar") "the server jar"
Require (Join-Path $InstallDir "garagedesk-service.exe") "WinSW (garagedesk-service.exe)"
Require (Join-Path $InstallDir "config\application.yml") "the settings file (run configure.ps1)"
Copy-Item (Join-Path $PSScriptRoot "garagedesk-service.xml") (Join-Path $InstallDir "garagedesk-service.xml") -Force

$exe = Join-Path $InstallDir "garagedesk-service.exe"
if (Get-Service -Name "GarageDesk" -ErrorAction SilentlyContinue) {
    Write-Host "Service exists: stopping it to update."
    & $exe stop | Out-Null
    & $exe uninstall | Out-Null
    Start-Sleep -Seconds 2
}
& $exe install
& $exe start

# Firewall: phones on the garage Wi-Fi (Private network profile) may reach the port
if (-not (Get-NetFirewallRule -DisplayName "GarageDesk $Port" -ErrorAction SilentlyContinue)) {
    New-NetFirewallRule -DisplayName "GarageDesk $Port" -Direction Inbound -Protocol TCP -LocalPort $Port -Profile Private -Action Allow | Out-Null
    Write-Host "Firewall rule added for TCP $Port on private networks."
}

Write-Host "Waiting for the server to start..."
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep -Seconds 3
    try {
        $health = Invoke-RestMethod -Uri "http://localhost:$Port/api/health" -TimeoutSec 5
        $ok = $true
        break
    } catch { }
}
if (-not $ok) {
    Write-Warning "The server did not answer. Look at $InstallDir\logs\garagedesk.log"
    exit 1
}

$ips = Get-NetIPAddress -AddressFamily IPv4 | Where-Object { $_.IPAddress -notlike "127.*" -and $_.IPAddress -notlike "169.254.*" } | Select-Object -ExpandProperty IPAddress
Write-Host ""
Write-Host "GarageDesk is running ($($health.postgres))."
if ($health.setupRequired) { Write-Host "New server: open the app and choose 'Set up the garage and owner account'." }
Write-Host "Server address for the phones:"
foreach ($ip in $ips) { Write-Host "  http://${ip}:$Port" }
Write-Host "Staff web app on the garage network:"
foreach ($ip in $ips) { Write-Host "  http://${ip}:$Port/staff" }
Write-Host "Give this PC a fixed IP address in the router (DHCP reservation) so the address does not change."
Write-Host "For customers on the internet, follow deploy\cloudflare-tunnel.md (never forward port $Port on the router)."
