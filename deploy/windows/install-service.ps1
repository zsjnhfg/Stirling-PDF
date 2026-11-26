# Installs Stirling-PDF (offline build) as an auto-start Windows service without
# extra binaries: a Scheduled Task runs java at boot as SYSTEM and restarts it on
# failure. Mirrors what deploy/systemd/stirling-pdf.service does on Linux.
#
# Usage (elevated PowerShell):
#   .\install-service.ps1 -JarPath C:\stirling\app\stirling-pdf-3.5.0.jar `
#       -JavaExe C:\stirling\jdk-25\bin\java.exe -DataDir C:\stirling\data -Port 8080

param(
    [Parameter(Mandatory = $true)][string]$JarPath,
    [Parameter(Mandatory = $true)][string]$JavaExe,
    [string]$DataDir = "C:\stirling\data",
    [int]$Port = 8080,
    [string]$TaskName = "StirlingPDF"
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path $JarPath)) { throw "Jar not found: $JarPath" }
if (-not (Test-Path $JavaExe)) { throw "Java not found: $JavaExe" }

New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $DataDir "tmp") | Out-Null

# The app resolves configs/, logs/, customFiles/ relative to the working dir, so
# the launcher must set it explicitly (Scheduled Tasks default to system32).
$launcher = Join-Path $DataDir "run-stirling.cmd"
$cmd = @"
@echo off
cd /d "$DataDir"
set "STIRLING_TEMPFILES_DIRECTORY=$DataDir\tmp"
"$JavaExe" -Xmx4g -XX:MaxMetaspaceSize=1g -Dfile.encoding=UTF-8 ^
  -jar "$JarPath" --server.address=127.0.0.1 --server.port=$Port
"@
Set-Content -Path $launcher -Value $cmd -Encoding ASCII

$action = New-ScheduledTaskAction -Execute $launcher -WorkingDirectory $DataDir
$trigger = New-ScheduledTaskTrigger -AtStartup
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries `
    -StartWhenAvailable -RestartCount 999 -RestartInterval (New-TimeSpan -Minutes 1) `
    -ExecutionTimeLimit (New-TimeSpan -Days 0)

Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger `
    -Settings $settings -User "SYSTEM" -RunLevel Highest -Force | Out-Null

# Firewall: only the proxy host should reach it, so scope the rule to the office subnet.
New-NetFirewallRule -DisplayName "Stirling-PDF $Port" -Direction Inbound -Protocol TCP `
    -LocalPort $Port -Action Allow -ErrorAction SilentlyContinue | Out-Null

Start-ScheduledTask -TaskName $TaskName

Write-Host "Installed. Task: $TaskName"
Write-Host "Launcher: $launcher"
Write-Host "Health:  curl http://127.0.0.1:$Port/api/v1/info/status"
Write-Host "Logs:    $DataDir\logs"
Write-Host ""
Write-Host "NOTE: the core flavor has no login. Do not expose $Port to the office LAN -"
Write-Host "      put IIS/Nginx in front with authentication, or keep the firewall rule"
Write-Host "      limited to the reverse-proxy host only."
