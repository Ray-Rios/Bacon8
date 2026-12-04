# Shrink Docker Desktop's disk image (docker_data.vhdx) after a prune (2026-12-03).
# Docker frees space INSIDE the image; Windows only gets it back when the image is compacted.
#
#   Right-click PowerShell > Run as administrator, then:
#   powershell -ExecutionPolicy Bypass -File C:\Bacon8\tools\win\compact_docker_disk.ps1
#
# Stops Docker Desktop (and the bacon8 hub running in its Kubernetes) for a few minutes, compacts, restarts it.

$ErrorActionPreference = "Stop"
if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host "Run this from an administrator PowerShell." -ForegroundColor Red; exit 1
}
$vhd = "$env:LOCALAPPDATA\Docker\wsl\disk\docker_data.vhdx"
if (-not (Test-Path $vhd)) { $vhd = "C:\Users\error\AppData\Local\Docker\wsl\disk\docker_data.vhdx" }
function GB($p) { [math]::Round((Get-Item $p).Length / 1GB, 1) }
Write-Host "Before: $(GB $vhd) GB"

Write-Host "Stopping Docker Desktop..."
Get-Process "Docker Desktop","com.docker.backend","com.docker.build" -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Seconds 5
wsl --shutdown
Start-Sleep -Seconds 5

$script = "select vdisk file=`"$vhd`"`r`nattach vdisk readonly`r`ncompact vdisk`r`ndetach vdisk`r`n"
$tmp = Join-Path $env:TEMP "compact_docker.txt"
Set-Content -Path $tmp -Value $script -Encoding ASCII
diskpart /s $tmp
Remove-Item $tmp

Write-Host "After:  $(GB $vhd) GB"
Write-Host "Starting Docker Desktop (the hub comes back with it)..."
Start-Process "C:\Program Files\Docker\Docker\Docker Desktop.exe"
