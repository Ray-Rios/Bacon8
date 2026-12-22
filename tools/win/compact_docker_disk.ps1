# Shrink Docker Desktop's disk image (docker_data.vhdx) and give the space back to Windows.
# Docker frees space INSIDE the image; Windows only gets it back when the image is compacted. The deploy scripts keep it from
# growing (scripts/docker-tidy.sh), so this is for after something big has been removed.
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

# what nothing uses any more goes first, and the image is told which of its space is free (else there is little to compact)
$ErrorActionPreference = "Continue"
docker image prune -f | Select-Object -Last 1
docker builder prune -f --max-used-space 4gb | Select-Object -Last 1
docker run --rm --privileged --pid=host alpine:3.22 nsenter -t 1 -m -- fstrim -v /var/lib
$ErrorActionPreference = "Stop"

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
