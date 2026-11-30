"""The C: cleanup the owner approved on 2026-11-29 (with tools/win's notes on why each is safe):
  1. old game releases: blobs and release rows not needed by each game's live release + the 2 newest others
  2. old Docker images (raysspacesim-server: all but the kept releases' builds; tob-zone-server: all but the newest),
     and Docker's build cache
  3. Temp files older than 5 days, WSL crash dumps, Windows crash dumps
  4. RaysSpaceSim's packaged-build copies (Saved/StagedBuilds, ClientBuild, ServerBuild) emptied, and those folders,
     Saved/Cooked and Intermediate/Build/Win64/x64/RSS put back on F: as junctions (scripts/move_build_to_f.ps1's
     layout; copying C:\\Bacon8 had turned its junctions back into folders on C:)
  5. art/snapshots and art/work/backup_models moved to the Bacon8 backup on D:
Log: C:\\Bacon8\\tmp\\cleanup_2026-11-29.log
"""
import os
import shutil
import subprocess
import sys
import time

LOG = r"C:\Bacon8\tmp\cleanup_2026-11-29_builds.log"
NOWIN = 0x08000000
log_f = open(LOG, "w", encoding="utf-8")


def w(s):
    log_f.write(time.strftime("%H:%M:%S ") + s + "\n")
    log_f.flush()


def run(cmd, timeout=1800):
    r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, creationflags=NOWIN)
    return r.returncode, (r.stdout or "") + (r.stderr or "")


def free():
    return shutil.disk_usage("C:\\").free / 1e9


def is_junction(p):
    try:
        return bool(os.lstat(p).st_file_attributes & 0x400)
    except OSError:
        return False


def busy():
    """A build or cook under way: UBT and UAT run as dotnet.exe, so by their command lines (a VS Code .NET helper is
    always about), and the compiler, linker, UBA and UnrealPak by name."""
    _, out = run(["powershell", "-NoProfile", "-Command",
                  "Get-CimInstance Win32_Process | ForEach-Object { $_.Name + ' :: ' + $_.CommandLine }"], 120)
    hits = []
    for line in out.splitlines():
        name, _, cmd = line.partition(" :: ")
        n = name.strip().lower()
        if n in ("cl.exe", "link.exe", "ubahost.exe", "unrealpak.exe", "unrealbuildtool.exe", "automationtool.exe") \
                or (n == "dotnet.exe" and ("UnrealBuildTool" in cmd or "AutomationTool" in cmd)):
            hits.append(name.strip() + " [" + cmd.strip()[:160] + "]")
    return sorted(set(hits))


w(f"start: C: free {free():.1f} GB")
# ---------------------------------------------------------------- 4. RaysSpaceSim's build folders
U = r"C:\Bacon8\plugins\rays_space_sim\unreal"
F = r"F:\UnrealBuild"
building = busy()
if building:
    w(f"build folders: skipped, a build is running ({', '.join(building)})")
else:
    def onerr(func, path, exc):
        try:
            os.chmod(path, 0o666); func(path)
        except Exception:  # noqa: BLE001
            pass
    for name in ("StagedBuilds", "ClientBuild", "ServerBuild"):
        src, dst = os.path.join(U, "Saved", name), os.path.join(F, "Saved-" + name)
        if is_junction(src):
            w(f"{src}: already a junction")
            continue
        if os.path.isdir(src):
            s = sum(os.lstat(os.path.join(r, f)).st_size for r, _, fs in os.walk(src) for f in fs)
            shutil.rmtree(src, onerror=onerr)
            w(f"{src}: {s/1e9:.2f} GB deleted" + ("" if not os.path.exists(src) else " (some files left)"))
        if not os.path.exists(src):
            os.makedirs(dst, exist_ok=True)
            rc, out = run(["cmd", "/c", "mklink", "/J", src, dst])
            w(f"  junction -> {dst}: {'ok' if rc == 0 else out.strip()}")
    for rel, name in ((r"Intermediate\Build\Win64\x64\RSS", "Intermediate-Win64-RSS"), (r"Saved\Cooked", "Saved-Cooked")):
        src, dst = os.path.join(U, rel), os.path.join(F, name)
        if is_junction(src):
            w(f"{src}: already a junction")
            continue
        os.makedirs(dst, exist_ok=True)
        if os.path.isdir(src):
            rc, out = run(["robocopy", src, dst, "/E", "/MOVE", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NP"], 3600)
            w(f"{src} -> {dst}: robocopy {rc}" + (" FAILED: " + out.strip()[-300:] if rc >= 8 else ""))
            if rc >= 8:
                continue
            if os.path.exists(src):
                shutil.rmtree(src, onerror=onerr)
        if not os.path.exists(src):
            rc, out = run(["cmd", "/c", "mklink", "/J", src, dst])
            w(f"  junction -> {dst}: {'ok' if rc == 0 else out.strip()}")
        else:
            w(f"  {src} not empty after the move: left as it is")

w(f"DONE: C: free {free():.1f} GB")
