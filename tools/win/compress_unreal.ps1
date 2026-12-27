# Compress Unreal's build files in place: the engine's debugging data (.pdb, .debug) and compiler leftovers (.obj, .pch, .o, .gch).
# Windows unpacks them by itself when a program reads them; nothing is deleted, dates don't change, so nothing is rebuilt.
# A file that a build writes again comes back uncompressed: run this again after a rebuild of the engine.
# Covers the engine and RaysSpaceSim. First run, 2026-12-26: 193 GB of the engine's files took 134 GB less, in ten minutes.
#
#   powershell -ExecutionPolicy Bypass -File C:\Bacon8\tools\win\compress_unreal.ps1            compress
#   powershell -ExecutionPolicy Bypass -File C:\Bacon8\tools\win\compress_unreal.ps1 -Undo      put them back (needs the space)
#
# Not while Unreal builds, cooks or packages.
param([string[]]$Roots = @("C:\UnrealEngine\Engine", "C:\Bacon8\plugins\rays_space_sim\unreal"), [string]$Algorithm = "XPRESS16K", [int]$Jobs = 4, [switch]$Undo)

$busy = Get-Process | Where-Object { $_.ProcessName -match '^(UnrealEditor|UnrealEditor-Cmd|UnrealBuildTool|ShaderCompileWorker|cl|link|lld-link|clang|clang\+\+)$' }
if ($busy) { Write-Host "Unreal or a compiler is running ($(($busy | Select-Object -Expand ProcessName -Unique) -join ', ')): run this when it is done."; exit 1 }

$before = (Get-PSDrive C).Free
$folders = foreach ($r in $Roots) { "$r\Binaries", "$r\Plugins", "$r\Intermediate\Build" }
$files = foreach ($f in $folders) {
  Get-ChildItem $f -Recurse -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Extension -in '.pdb', '.obj', '.pch', '.o', '.gch', '.debug' -and $_.Length -gt 64KB }
}
$total = ($files | Measure-Object Length -Sum).Sum
Write-Host ("{0} files, {1:n1} GB" -f $files.Count, ($total / 1GB))

# spread over the jobs by size, a few hundred names a call
$lists = 1..$Jobs | ForEach-Object { , (New-Object 'System.Collections.Generic.List[string]') }
$sizes = New-Object 'long[]' $Jobs
foreach ($x in ($files | Sort-Object Length -Descending)) {
  $i = [array]::IndexOf($sizes, ($sizes | Measure-Object -Minimum).Minimum)
  $lists[$i].Add($x.FullName); $sizes[$i] += $x.Length
}
$work = {
  param($names, $alg, $undo)
  for ($i = 0; $i -lt $names.Count; $i += 60) {
    $part = $names[$i..([math]::Min($i + 59, $names.Count - 1))]
    if ($undo) { & compact.exe /u /exe /i /q $part | Out-Null } else { & compact.exe /c /i /q "/exe:$alg" $part | Out-Null }
  }
}
$running = foreach ($l in $lists) { if ($l.Count) { Start-Job $work -ArgumentList $l.ToArray(), $Algorithm, $Undo.IsPresent } }
$running | Wait-Job | Receive-Job
$running | Remove-Job
Write-Host ("C: free {0:n1} GB, was {1:n1} GB" -f ((Get-PSDrive C).Free / 1GB), ($before / 1GB))
