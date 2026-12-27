<#
.SYNOPSIS
  Makes D:\Backups\Bacon8 and E:\Backups\Bacon8 exact copies of C:\Bacon8, every night: what is gone from C: goes from them too.

.DESCRIPTION
  Everything in the folder is copied, caches and built files included, so a copy put back is a working C:\Bacon8. First the
  production databases are dumped to backups\ (the newest 14 of each stay there, and so in the copies), and what people uploaded
  to the site is copied there as a .tar (the newest 3 stay; a night without a change makes none).

  Links are not followed: their targets are written to Bacon8_links.txt beside the copy, as the commands that make them again.
  What they point to on F: (RaysSpaceSim's build output) is not in the backup.

  A sync copies mistakes too, so each drive's run stops before it changes anything when:
    - a main folder or file of C:\Bacon8 is missing, or holds far too few files ($Must, below);
    - more than 15% of the copy, or 25% of one main folder, is gone from C: or has become empty there. Files that only moved
      don't count, nor do caches, build output, scratch and snapshots ($Remade, below);
    - more than half of the files changed;
    - the drive isn't the one that was set up, or is too full.
  The uploads have a limit of their own: with fewer than half the files of the last copy, no new one is made and the old ones stay.
  Files in a folder that can't be read are never taken for deleted. A stop shows a message on the screen, and the log says why
  and lists what would have gone. When that is right (a big clean-up), run it once by hand with -AllowDeletes.

  Next to each copy: Bacon8_backup_logs (30 logs; LAST_RUN.txt has the last result) and Bacon8_mirror.txt, the mark of a drive
  that was set up for this. Only the folder Bacon8 beside that mark is ever written to or deleted from.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\Bacon8\scripts\backup.ps1 -DryRun
  What it would copy and delete, in the logs. Changes nothing else.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\Bacon8\scripts\backup.ps1 -To E:\Backups -AllowDeletes
  One drive, without the limits on how much may go. The checks for missing folders stay.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File C:\Bacon8\scripts\backup.ps1 -To G:\Backups -Setup
  Marks a new drive (then add it to $To below).
#>
param(
  [string[]]$To = @("D:\Backups", "E:\Backups"),
  [string]$Source = "C:\Bacon8",
  [switch]$DryRun,
  [switch]$AllowDeletes,
  [switch]$SkipDatabase,
  [switch]$Setup,
  [switch]$Now,
  # Not used any more: the scheduled task still passes "-Destination E:\Backups", and only an administrator can change it.
  [string]$Destination
)

$ErrorActionPreference = "Stop"
$To = @($To -split "," | ForEach-Object { $_.Trim().TrimEnd("\") } | Where-Object { $_ })
$Source = $Source.TrimEnd("\")

# What must be there, and the fewest files it may hold (about a third of what it had on 2026-12-26)
$Must = [ordered]@{
  "art\models" = 800; "art\source" = 2500; "art\pipeline" = 1500; "lib" = 80; "scripts" = 7; "docs" = 3; "k3s" = 14; "priv\static" = 1500
  "uploads" = 60; "plugins\bacon_world" = 1500; "plugins\tears_of_babylon\godot" = 7000; "plugins\city_builder\unity" = 5000
  "plugins\rays_space_sim\unreal\Content" = 3000
}
$MustFiles = @("CLAUDE.md", "BACON8.md", "TODO.md", "art\README.md", ".git\HEAD", "art\pipeline\.git\HEAD", "plugins\bacon_world\.git\HEAD",
  "plugins\tears_of_babylon\.git\HEAD", "plugins\city_builder\.git\HEAD", "plugins\rays_space_sim\.git\HEAD")

# Made again by a build, or scratch and snapshots that clean-ups move away: may shrink without stopping the run
$Remade = "(^|\\)(_build|deps|node_modules|Intermediate|DerivedDataCache|Binaries|Saved|\.vs|\.godot|__pycache__|obj|Temp|Logs|\.elixir_ls)\\" +
  "|^backups\\uploads_[^\\]+\.tar$|^(tmp|_to_delete|art\\(build|work|snapshots))\\|^plugins\\[^\\]+\\build\\|^plugins\\city_builder\\unity\\(Library|Assets\\StreamingAssets\\B8)\\|(^|\\)\.git\\objects\\"

# ---------------------------------------------------------------- reading and deleting, links never entered
# (robocopy /MIR goes through a link inside the copy and deletes what it points to, so it only copies here)
Add-Type -TypeDefinition @"
using System; using System.Collections.Generic; using System.ComponentModel; using System.Runtime.InteropServices; using System.Text.RegularExpressions;
public class B8Item { public string Path; public long Size; public long Time; public bool Dir; public bool Link; }
public class B8Tree { public Dictionary<string, B8Item> Items = new Dictionary<string, B8Item>(StringComparer.OrdinalIgnoreCase); public List<string> Unreadable = new List<string>(); public List<B8Item> Links = new List<B8Item>(); public long Files, Bytes;
  public int Under(string folder) { int n = 0; foreach (var i in Items.Values) if (!i.Dir && !i.Link && i.Path.StartsWith(folder + "\\", StringComparison.OrdinalIgnoreCase)) n++; return n; } }
public class B8Group { public string Name; public long Files, Bytes, LostFiles, LostBytes; }
public class B8Plan {
  public List<B8Item> Delete = new List<B8Item>(), Copy = new List<B8Item>();
  public long DeleteFiles, DeleteBytes, CopyBytes, ReplacedBytes, New, Changed, Moved, Emptied, Kept, KeptFiles, ChangedKept, KeptBytes, LostFiles, LostBytes;
  public SortedDictionary<string, B8Group> Groups = new SortedDictionary<string, B8Group>(StringComparer.OrdinalIgnoreCase);
}
public static class B8Disk {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] struct FD {
    public uint Attr, CtL, CtH, AtL, AtH, MtL, MtH, SizeH, SizeL, Tag, R1;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 260)] public string Name; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 14)] public string Alt; }
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr FindFirstFileExW(string n, int level, out FD d, int op, IntPtr f, int flags);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool FindNextFileW(IntPtr h, out FD d);
  [DllImport("kernel32")] static extern bool FindClose(IntPtr h);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool DeleteFileW(string n);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool RemoveDirectoryW(string n);
  [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool SetFileAttributesW(string n, uint a);

  public static B8Tree Scan(string root) {
    var t = new B8Tree(); var todo = new Stack<string>(); todo.Push("");
    while (todo.Count > 0) {
      string rel = todo.Pop(), full = @"\\?\" + root + (rel == "" ? "" : "\\" + rel); FD d;
      IntPtr h = FindFirstFileExW(full + @"\*", 1, out d, 0, IntPtr.Zero, 2);
      if (h == new IntPtr(-1)) { int e = Marshal.GetLastWin32Error(); if (rel == "") throw new Win32Exception(e, "Can't read " + root); if (e != 2) t.Unreadable.Add(rel); continue; }
      do {
        if (d.Name == "." || d.Name == "..") continue;
        var i = new B8Item(); i.Path = rel == "" ? d.Name : rel + "\\" + d.Name; i.Dir = (d.Attr & 16) != 0;
        i.Link = (d.Attr & 0x400) != 0 && (d.Tag == 0xA0000003 || d.Tag == 0xA000000C);
        i.Size = i.Dir || i.Link ? 0 : ((long)d.SizeH << 32) + d.SizeL; i.Time = ((long)d.MtH << 32) + d.MtL;
        t.Items[i.Path] = i; if (i.Link) t.Links.Add(i);
        if (i.Dir && !i.Link) todo.Push(i.Path); else if (!i.Link) { t.Files++; t.Bytes += i.Size; }
      } while (FindNextFileW(h, out d));
      if (Marshal.GetLastWin32Error() != 18) { if (rel == "") { FindClose(h); throw new Win32Exception("Can't read all of " + root); } t.Unreadable.Add(rel); }
      FindClose(h);
    }
    return t;
  }

  static string Group(string p) {
    string[] q = p.Split('\\'); if (q.Length == 1) return "(files beside the folders)";
    int n = q[0].ToLower() == "plugins" ? (q.Length > 3 && q[2].ToLower() == "unreal" ? 4 : 3) : q[0].ToLower() == "art" || q[0].ToLower() == "priv" ? 2 : 1;
    return string.Join("\\", q, 0, Math.Min(n, q.Length - 1));
  }

  public static B8Plan Compare(B8Tree src, B8Tree dst, string remade) {
    var p = new B8Plan(); var rx = new Regex(remade, RegexOptions.IgnoreCase | RegexOptions.Compiled);
    var fresh = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase); // name and size of what is new on C:, to tell a move from a loss
    foreach (var s in src.Items.Values) {
      if (s.Dir || s.Link) continue; B8Item d; bool have = dst.Items.TryGetValue(s.Path, out d) && !d.Dir && !d.Link;
      if (have && d.Size == s.Size && Math.Abs(d.Time - s.Time) <= 20000000) continue;
      p.Copy.Add(s); p.CopyBytes += s.Size;
      if (have) { p.Changed++; p.ReplacedBytes += d.Size; if (!rx.IsMatch(s.Path)) p.ChangedKept++; }
      else { p.New++; string k = s.Path.Substring(s.Path.LastIndexOf('\\') + 1) + "|" + s.Size; int c; fresh.TryGetValue(k, out c); fresh[k] = c + 1; }
    }
    foreach (var d in dst.Items.Values) {
      B8Item s; bool have = src.Items.TryGetValue(d.Path, out s), same = have && s.Dir == d.Dir && !s.Link && !d.Link, file = !d.Dir && !d.Link, gone = false;
      if (!same) {
        gone = true; foreach (string u in src.Unreadable) if (d.Path.StartsWith(u + "\\", StringComparison.OrdinalIgnoreCase)) { gone = false; break; }
        if (gone) { p.Delete.Add(d); if (file) { p.DeleteFiles++; p.DeleteBytes += d.Size; } } else p.Kept++;
      }
      if (!file || rx.IsMatch(d.Path)) continue;
      string g = Group(d.Path); B8Group G; if (!p.Groups.TryGetValue(g, out G)) { G = new B8Group(); G.Name = g; p.Groups[g] = G; }
      G.Files++; G.Bytes += d.Size; p.KeptFiles++; p.KeptBytes += d.Size;
      bool lost = gone;
      if (gone) { string k = d.Path.Substring(d.Path.LastIndexOf('\\') + 1) + "|" + d.Size; int c; if (fresh.TryGetValue(k, out c) && c > 0) { fresh[k] = c - 1; lost = false; p.Moved++; } }
      else if (same && s.Size == 0 && d.Size > 0) { lost = true; p.Emptied++; }
      if (lost) { G.LostFiles++; G.LostBytes += d.Size; p.LostFiles++; p.LostBytes += d.Size; }
    }
    p.Delete.Sort(delegate(B8Item a, B8Item b) { return string.Compare(a.Path, b.Path, StringComparison.OrdinalIgnoreCase); });
    return p;
  }

  // Files first, then the folders, deepest first. A link goes as a link; a folder only when it is empty. Returns what couldn't go.
  public static List<string> Remove(string root, List<B8Item> list) {
    var bad = new List<string>();
    for (int pass = 0; pass < 2; pass++) for (int n = list.Count - 1; n >= 0; n--) {
      B8Item i = list[n]; if ((i.Dir ? 1 : 0) != pass) continue; string f = @"\\?\" + root + "\\" + i.Path;
      if (i.Dir ? RemoveDirectoryW(f) : DeleteFileW(f)) continue;
      SetFileAttributesW(f, 128); if (i.Dir ? RemoveDirectoryW(f) : DeleteFileW(f)) continue;
      int e = Marshal.GetLastWin32Error(); if (e != 2 && e != 3) bad.Add(i.Path + " (error " + e + ")");
    }
    return bad;
  }
}
"@

function Show-Size([long]$b) { if ($b -ge 1GB) { "{0:N1} GB" -f ($b / 1GB) } else { "{0:N1} MB" -f ($b / 1MB) } }
$script:log = $null
$script:early = @()
function Say($text) { Write-Host $text; if ($script:log) { Add-Content -LiteralPath $script:log -Value $text -Encoding UTF8 } else { $script:early += $text } }

if ($Setup) {
  foreach ($d in $To) {
    New-Item -ItemType Directory -Force -Path "$d\Bacon8", "$d\Bacon8_backup_logs" | Out-Null
    Set-Content -LiteralPath "$d\Bacon8_mirror.txt" -Encoding ASCII -Value ("The folder Bacon8 beside this file is made the same as C:\Bacon8 every night by C:\Bacon8\scripts\backup.ps1.`r`n" +
      "Anything else put into it is deleted by the next run. Without this file the backup leaves this drive alone.")
    Write-Host "$d is set up."
  }
  exit 0
}

# A release, a build or an import must not share the drives with this. While tmp\backup_hold_until.txt names a later
# time ("2026-12-27 06:10"), wait for it (-Now doesn't); the file is read again every minute, so the time can still be moved.
$hold = Join-Path $Source "tmp\backup_hold_until.txt"
while (-not $DryRun -and -not $Now -and (Test-Path $hold)) {
  $until = [datetime]::MinValue
  if (-not [datetime]::TryParse(((Get-Content $hold -TotalCount 1) + "").Trim(), [ref]$until) -or (Get-Date) -ge $until) { break }
  Start-Sleep -Seconds 60
}

$one = New-Object Threading.Mutex($false, "Global\Bacon8Backup")
try { $free = $one.WaitOne(0) } catch [Threading.AbandonedMutexException] { $free = $true }
if (-not $free) { Write-Host "Another backup is running."; exit 2 }

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
$began = (Get-Date).ToUniversalTime()
$problems = @()   # anything here: exit 1, and a message on the screen
Say "Bacon8 backup $stamp$(if ($DryRun) { ', DRY RUN: nothing is copied or deleted' })"

# ---------------------------------------------------------------- 1. the databases
if (-not $SkipDatabase -and -not $DryRun) {
  $pod = ""
  try { $pod = (kubectl get pods -n bacon8 -l app=postgres -o jsonpath="{.items[0].metadata.name}" 2>$null) } catch {}
  if (-not $pod) {
    $problems += "The production database can't be reached (kubectl, namespace bacon8): no fresh dump. The files were still synced."
  } else {
    $pw = if ($env:PGPASSWORD) { $env:PGPASSWORD } else { "postgres" }
    foreach ($db in @(@("bacon8_prod", "db_backup"), @("bacon8_games_prod", "games_backup"))) {
      $out = Join-Path $Source "backups\$($db[1])_$stamp.sql"
      # cmd's redirection writes the dump byte for byte (PowerShell's would re-encode it)
      cmd /c "kubectl exec -n bacon8 $pod -- env PGPASSWORD=$pw pg_dump -U postgres -h db -d $($db[0]) > `"$out.part`""
      if ($LASTEXITCODE -eq 0 -and (Test-Path "$out.part") -and (Get-Item "$out.part").Length -gt 1000) {
        Move-Item "$out.part" $out -Force
        Say ("Dumped {0}: {1:N0} KB" -f $db[0], ((Get-Item $out).Length / 1KB))
        # only after a good dump: the newest 14 stay (deploy-prod.sh needs the newest). Names only: dumps are never opened.
        Get-ChildItem (Join-Path $Source "backups") -Filter "$($db[1])_*.sql" -File | Sort-Object Name -Descending | Select-Object -Skip 14 |
          ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Say "Old dump deleted: $($_.Name)" }
      } else {
        Remove-Item "$out.part" -ErrorAction SilentlyContinue
        $problems += "The dump of $($db[0]) failed."
      }
    }
  }
}

# What people uploaded to the site is only in a Docker volume. One .tar, named after the number of files and a sum of every name, size
# and time: the same sum as the last one means nothing changed. A .tar and not a folder: their names may not be allowed on Windows.
if (-not $SkipDatabase -and -not $DryRun) {
  $keep = Join-Path $Source "backups"
  $part = "$keep\uploads_$stamp.tar.part"
  $look = 'cd /app/uploads && find . -type f -exec stat -c %n/%s/%Y {} + | sort | sha256sum && find . -type f | wc -l'
  try {
    $web = ""
    try { $web = (kubectl get pods -n bacon8 -l app=bacon8-web --field-selector=status.phase=Running -o jsonpath="{.items[0].metadata.name}" 2>$null) } catch {}
    if (-not $web) { throw "the site can't be reached (kubectl, namespace bacon8)." }
    for ($try = 1; ; $try++) {
      $seen = @(kubectl exec -n bacon8 $web -c bacon8 -- sh -c $look)
      if ($LASTEXITCODE -ne 0 -or $seen.Count -lt 2 -or $seen[0] -notmatch "^[0-9a-f]{64}") { throw "the list of files couldn't be read." }
      $sum = $seen[0].Substring(0, 12); $count = [int]$seen[1]
      $last = Get-ChildItem $keep -Filter "uploads_*.tar" -File | Sort-Object Name -Descending | Select-Object -First 1
      if ($last -and $last.Name -match "_(\d+)files_([0-9a-f]{12})\.tar$") {
        if ($Matches[2] -eq $sum) { Say "Uploads: no change, $count files, already in $($last.Name)"; break }
        if ($count -lt [int]$Matches[1] / 2 -and -not $AllowDeletes) { throw "the site has $count files, the last copy has $($Matches[1]). No new copy was made and the old ones stay. If that is right, run it once by hand with -AllowDeletes." }
      }
      cmd /c "kubectl exec -n bacon8 $web -c bacon8 -- tar cf - -C /app/uploads . > `"$part`""
      $whole = $LASTEXITCODE -eq 0
      if ($whole) { # all of it arrived, and nothing came or went on the way
        $inside = @(& "$env:SystemRoot\System32\tar.exe" -tvf $part | Where-Object { $_ -match "^[-h]" }).Count
        $whole = $LASTEXITCODE -eq 0 -and $inside -eq $count -and "$(@(kubectl exec -n bacon8 $web -c bacon8 -- sh -c $look)[0])" -eq $seen[0]
      }
      if ($whole) {
        $out = "$keep\uploads_${stamp}_${count}files_$sum.tar"
        Move-Item -LiteralPath $part $out -Force
        Say "Uploads: $count files, $(Show-Size (Get-Item -LiteralPath $out).Length)"
        Get-ChildItem $keep -Filter "uploads_*.tar" -File | Sort-Object Name -Descending | Select-Object -Skip 3 |
          ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Say "Old copy of the uploads deleted: $($_.Name)" }
        break
      }
      if ($try -ge 3) { throw "three tries gave no whole copy." }
    }
  } catch { $problems += "What people uploaded to the site wasn't backed up: $($_.Exception.Message)" }
  Remove-Item -LiteralPath $part -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- 2. is the source whole?
$stop = @()
$src = $null
try { $src = [B8Disk]::Scan($Source) } catch { $stop += "$Source can't be read: $($_.Exception.InnerException.Message)" }
if ($src) {
  Say ("{0}: {1:N0} files, {2}" -f $Source, $src.Files, (Show-Size $src.Bytes))
  foreach ($u in $src.Unreadable) { $problems += "Can't be read, so not backed up again (the copy keeps what it had): $u" }
  foreach ($f in $MustFiles) { if (-not $src.Items.ContainsKey($f) -or $src.Items[$f].Size -lt 20) { $stop += "$f is missing or empty." } }
  foreach ($m in $Must.Keys) { $n = $src.Under($m); if ($n -lt $Must[$m]) { $stop += "$m holds $n files; at least $($Must[$m]) are expected." } }
}
$links = @(if ($src) { $src.Links | ForEach-Object {
  $full = "$Source\$($_.Path)"; $target = ""; try { $target = @((Get-Item -LiteralPath $full -Force).Target)[0] } catch {}
  "mklink $(if ($_.Dir) { '/J ' })`"$full`" `"$target`"" } | Sort-Object })

# ---------------------------------------------------------------- 3. each drive by itself
foreach ($dest in $To) {
  $script:log = $null
  $target = "$dest\Bacon8"; $logDir = "$dest\Bacon8_backup_logs"
  $bad = @($stop); $wrong = @(); $notes = @(); $result = ""
  try {
    if (-not (Test-Path -LiteralPath "$dest\Bacon8_mirror.txt") -and -not $DryRun) { throw "$dest isn't there, or isn't set up for this (no Bacon8_mirror.txt). Is it the right drive? See -Setup." }
    if ($dest.Length -lt 4 -or "$target\".StartsWith("$Source\", "OrdinalIgnoreCase") -or "$Source\".StartsWith("$target\", "OrdinalIgnoreCase")) { throw "$dest can't be used: the copy needs a folder of its own, outside $Source." }
    if (-not (Test-Path -LiteralPath "$($dest.Substring(0,3))")) { throw "Drive $($dest.Substring(0,2)) isn't there." }
    if ((Test-Path -LiteralPath $target) -and ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "$target is a link." }
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
    $script:log = "$logDir\backup_$stamp$(if ($DryRun) { '_dryrun' }).log"
    Set-Content -LiteralPath $script:log -Value $script:early -Encoding UTF8
    Say "`r`n=== $Source -> $target"

    $plan = $null
    if ($src) {
      $dst = if (Test-Path -LiteralPath $target) { [B8Disk]::Scan($target) } else { New-Object B8Tree }
      if ($dst.Unreadable.Count) { $bad += "Parts of the copy can't be read: $($dst.Unreadable -join ', ')" }
      $plan = [B8Disk]::Compare($src, $dst, $Remade)
      Say ("The copy has {0:N0} files, {1}. To copy: {2:N0} new and {3:N0} changed files, {4}. To delete: {5:N0} files, {6}." -f $dst.Files, (Show-Size $dst.Bytes), $plan.New, $plan.Changed, (Show-Size $plan.CopyBytes), $plan.DeleteFiles, (Show-Size $plan.DeleteBytes))

      # the limits
      if ($plan.KeptFiles -gt 0) {
        $many = @()
        $f = 100 * $plan.LostFiles / $plan.KeptFiles; $b = 100 * $plan.LostBytes / [math]::Max([double]1, [double]$plan.KeptBytes)
        Say ("Gone for good, without caches and moved files: {0:N0} files ({1:N1}%), {2} ({3:N1}%)." -f $plan.LostFiles, $f, (Show-Size $plan.LostBytes), $b)
        if ($f -gt 15 -or $b -gt 15) { $many += "{0:N0}% of the files and {1:N0}% of the data would go (the limit is 15%)." -f $f, $b }
        foreach ($g in $plan.Groups.Values) {
          if (($g.LostFiles -ge 50 -and $g.LostFiles -gt $g.Files * 0.25) -or ($g.LostBytes -ge 500MB -and $g.LostBytes -gt $g.Bytes * 0.25)) {
            $many += "{0} would lose {1:N0} of {2:N0} files, {3} of {4} (the limit is 25%)." -f $g.Name, $g.LostFiles, $g.Files, (Show-Size $g.LostBytes), (Show-Size $g.Bytes)
          }
        }
        if ($plan.ChangedKept -gt 1000 -and $plan.ChangedKept -gt $plan.KeptFiles * 0.5) { $many += "{0:N0} of {1:N0} files changed since the last run: more than half." -f $plan.ChangedKept, $plan.KeptFiles }
        if ($AllowDeletes) { $many | ForEach-Object { Say "Allowed by -AllowDeletes: $_" } } else { $bad += $many }
      }
      $room = (New-Object IO.DriveInfo $dest.Substring(0, 1)).AvailableFreeSpace
      $after = $room + $plan.DeleteBytes + $plan.ReplacedBytes - $plan.CopyBytes
      Say "Free on $($dest.Substring(0,2)) now $(Show-Size $room), after this run about $(Show-Size $after)."
      if ($after -lt 5GB) { $bad += "$($dest.Substring(0,2)) is too full: about $(Show-Size $after) would be left, and 5 GB must stay free." }

      if ($plan.Delete.Count) {
        Say "$(if ($DryRun -or $bad.Count) { 'Would delete' } else { 'Deleting' }) (bytes, path):"
        $lines = New-Object Collections.Generic.List[string]
        foreach ($i in $plan.Delete) { $lines.Add($(if ($i.Link) { "        link  " } elseif ($i.Dir) { "      folder  " } else { "{0,12}  " -f $i.Size }) + $i.Path) }
        [IO.File]::AppendAllLines($script:log, $lines, (New-Object Text.UTF8Encoding $false))
      }
    }

    if ($bad.Count) {
      $result = "STOPPED, nothing was changed on this drive"
    } elseif ($DryRun) {
      $result = "DRY RUN finished"
    } else {
      # what is gone goes first: it makes the room, and a folder can't be copied over a file
      New-Item -ItemType Directory -Force -Path $target | Out-Null
      foreach ($x in [B8Disk]::Remove($target, $plan.Delete)) { $wrong += "Couldn't delete $x" }

      $robo = "$logDir\robocopy_$stamp.tmp"
      & robocopy $Source $target /E /XJ /FFT /R:1 /W:1 /MT:8 /NP /NDL /NFL /NJH "/UNILOG:$robo" | Out-Null
      $code = $LASTEXITCODE
      $said = @(Get-Content -LiteralPath $robo -Encoding Unicode | Where-Object { $_.Trim() })
      Remove-Item -LiteralPath $robo -Force
      $said | ForEach-Object { Add-Content -LiteralPath $script:log -Value $_ -Encoding UTF8 }
      if ($code -ge 16) { $wrong += "robocopy failed (exit $code); its message is above." }

      # look again at both sides
      $again = [B8Disk]::Compare([B8Disk]::Scan($Source), [B8Disk]::Scan($target), $Remade)
      $busy = @{}; foreach ($l in $said) { if ($l -match "ERROR (32|33) .*?([A-Za-z]:\\.+)$") { $busy[$Matches[2].Trim()] = 1 } }
      $inUse = 0; $moving = 0
      foreach ($i in $again.Copy) {
        if ($busy.ContainsKey("$Source\$($i.Path)")) { $inUse++; Say "In use, tomorrow's run takes it: $($i.Path)" }
        elseif (-not $src.Items.ContainsKey($i.Path) -or [datetime]::FromFileTimeUtc($i.Time) -ge $began) { $moving++ }
        else { $wrong += "Not copied: $($i.Path)" }
      }
      if ($inUse) { $notes += "files in use: $inUse" }
      if ($moving) { $notes += "files written during the run: $moving" }
      if ($wrong.Count -gt 30) { $more = $wrong.Count - 30; $wrong | ForEach-Object { Say $_ }; $wrong = @($wrong[0..29]) + "and $more more, in the log" }
      Set-Content -LiteralPath "$dest\Bacon8_links.txt" -Value $links -Encoding UTF8
      $result = if ($wrong.Count) { "FINISHED WITH PROBLEMS" } elseif ($src.Unreadable.Count) { "DONE, except what could not be read on C:" } else { "OK: the copy is the same as $Source" }
      if ($notes.Count) { $result += " (" + ($notes -join "; ") + "; the next run takes them)" }
    }
  } catch { $bad += "$($_.Exception.Message)"; if (-not $result) { $result = "STOPPED" } }

  Say "$dest $result"
  ($bad + $wrong) | ForEach-Object { Say "  - $_"; $problems += $(if ("$_".Contains($dest)) { "$_" } else { "${dest}: $_" }) }
  if ($script:log) {
    if (-not $DryRun) { Set-Content -LiteralPath "$logDir\LAST_RUN.txt" -Encoding UTF8 -Value (@("$(Get-Date -Format 'yyyy-MM-dd HH:mm')  $result") + $bad + $wrong + $script:log) }
    Get-ChildItem -LiteralPath $logDir -Filter "backup_*.log" -File | Sort-Object LastWriteTime -Descending | Select-Object -Skip 30 | Remove-Item -Force
  }
}

# ---------------------------------------------------------------- 4. what is not on GitHub
if (-not $DryRun -and $src) {
  $ErrorActionPreference = "Continue"   # git only warning about line endings must not end this
  foreach ($repo in @($Source, "$Source\art\pipeline", "$Source\plugins\bacon_world", "$Source\plugins\tears_of_babylon", "$Source\plugins\city_builder", "$Source\plugins\rays_space_sim")) {
    if (-not (Test-Path -LiteralPath "$repo\.git")) { continue }
    try {
      $ahead = [int](git -C $repo rev-list --count "@{u}..HEAD" 2>$null)
      $dirty = @(git -C $repo status --porcelain 2>$null).Count
      if ($ahead -or $dirty) { Say "Only here and in the backup, not on GitHub: $repo, $ahead commits and $dirty changed files" }
    } catch {}
  }
}

$one.ReleaseMutex()
if ($problems.Count) {
  Say "`r`nPROBLEMS:"; $problems | Select-Object -Unique | ForEach-Object { Say "  - $_" }
  if (-not $DryRun) {
    # nobody reads a log that nobody knows of: a message box, up to a day (the task runs in the owner's session)
    $text = "Bacon8 backup: a problem on $(Get-Date -Format 'MMM d, HH:mm').`r`n`r`n" + ((@($problems | Select-Object -Unique) | Select-Object -First 4) -join "`r`n") + "`r`n`r`nThe rest: LAST_RUN.txt in $($To[0])\Bacon8_backup_logs (and on the other drive)."
    try { $text | & "$env:SystemRoot\System32\msg.exe" $env:USERNAME /TIME:86400 } catch {}
  }
  exit 1
}
exit 0
