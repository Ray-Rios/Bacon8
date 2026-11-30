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

LOG = r"C:\Bacon8\tmp\cleanup_2026-11-29.log"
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


def busy(names):
    _, out = run(["tasklist", "/fo", "csv", "/nh"])
    running = {line.split(",")[0].strip('"').lower() for line in out.splitlines() if line}
    return sorted(n for n in names if n.lower() in running)


w(f"start: C: free {free():.1f} GB")

# ---------------------------------------------------------------- 1. releases
ELIXIR = r'''
import Ecto.Query
alias Bacon8.Games.{Releases, GameRelease}
rels = Bacon8.GamesRepo.all(from r in GameRelease, order_by: [desc: r.inserted_at])
keep = rels |> Enum.group_by(& &1.game_id) |> Enum.flat_map(fn {_g, rs} -> Enum.uniq_by(Enum.filter(rs, & &1.is_live) ++ Enum.take(rs, 3), & &1.id) end)
keep_ids = MapSet.new(keep, & &1.id)
shas = fn r -> Enum.map(r.manifest["files"] || [], & &1["sha256"]) ++ [((r.manifest["launcher"] || %{})["sha256"])] end
keep_set = keep |> Enum.flat_map(shas) |> MapSet.new()
dir = Releases.blob_dir()
del = Enum.reject(File.ls!(dir), &MapSet.member?(keep_set, &1))
freed = Enum.reduce(del, 0, fn b, a -> p = Path.join(dir, b); s = File.stat!(p).size; File.rm!(p); a + s end)
old = Enum.reject(rels, &MapSet.member?(keep_ids, &1.id))
{n, _} = Bacon8.GamesRepo.delete_all(from r in GameRelease, where: r.id in ^Enum.map(old, & &1.id))
IO.puts("KEPT:" <> Enum.map_join(keep, ",", & &1.build_id))
IO.puts("releases: deleted #{length(del)} blobs (#{div(freed, 1_000_000)} MB) and #{n} old release records")
'''
kept = set()
try:
    rc, out = run(["kubectl", "exec", "-n", "bacon8", "deploy/bacon8-web", "-c", "bacon8", "--", "/app/bin/bacon8", "rpc", ELIXIR], 600)
    for line in out.splitlines():
        if line.startswith("KEPT:"):
            kept = set(x for x in line[5:].split(",") if x)
        elif line.strip():
            w(line.strip())
    w(f"releases kept: {sorted(kept)}")
except Exception as e:  # noqa: BLE001
    w(f"releases: FAILED {e}")

# ---------------------------------------------------------------- 2. docker
try:
    rc, out = run(["docker", "images", "--format", "{{.Repository}}\t{{.Tag}}\t{{.CreatedAt}}"])
    rows = [l.split("\t") for l in out.splitlines() if l.count("\t") == 2]
    rss = [r for r in rows if r[0] == "raysspacesim-server"]
    tob = sorted([r for r in rows if r[0] == "tob-zone-server"], key=lambda r: r[2], reverse=True)
    rc2, live = run(["kubectl", "get", "deployment/rss-world-server", "-n", "raysspacesim", "-o", "jsonpath={.spec.template.spec.containers[0].image}"])
    live_tag = live.strip().split(":")[-1] if rc2 == 0 else ""
    keep_rss = set(kept) | ({live_tag} if live_tag else set())
    if not kept:
        w("docker: no release list came back, so no RaysSpaceSim image is removed")
        keep_rss = {r[1] for r in rss}
    gone = [f"{r[0]}:{r[1]}" for r in rss if r[1] not in keep_rss] + [f"{r[0]}:{r[1]}" for r in tob[1:]]
    w(f"docker: keeping raysspacesim-server {sorted(t for t in keep_rss if any(r[1] == t for r in rss))}, tob-zone-server {tob[0][1] if tob else '-'}")
    for img in gone:
        rc, out = run(["docker", "rmi", img])
        w(f"docker rmi {img}: {'ok' if rc == 0 else out.strip()[:200]}")
    rc, out = run(["docker", "builder", "prune", "-a", "-f"])
    w("docker build cache: " + (out.strip().splitlines()[-1] if out.strip() else str(rc)))
except Exception as e:  # noqa: BLE001
    w(f"docker: FAILED {e}")

# ---------------------------------------------------------------- 3. temp and dumps
LOCAL = os.environ["LOCALAPPDATA"]
cut = time.time() - 5 * 86400
n = b = 0
for d in [os.path.join(LOCAL, "Temp", "wsl-crashes"), os.path.join(LOCAL, "CrashDumps")]:
    for root, dirs, files in os.walk(d, topdown=False):
        for f in files:
            p = os.path.join(root, f)
            try:
                s = os.lstat(p).st_size; os.remove(p); n += 1; b += s
            except OSError:
                pass
w(f"crash dumps: {n} files, {b/1e9:.2f} GB")
n = b = 0
T = os.path.join(LOCAL, "Temp")
for root, dirs, files in os.walk(T, topdown=False):
    for f in files:
        p = os.path.join(root, f)
        try:
            st = os.lstat(p)
            if st.st_mtime < cut:
                os.remove(p); n += 1; b += st.st_size
        except OSError:
            pass
    for x in dirs:
        try:
            os.rmdir(os.path.join(root, x))
        except OSError:
            pass
w(f"Temp: {n} files older than 5 days, {b/1e9:.2f} GB")

# ---------------------------------------------------------------- 4. RaysSpaceSim's build folders
U = r"C:\Bacon8\plugins\rays_space_sim\unreal"
F = r"F:\UnrealBuild"
building = busy(["UnrealBuildTool.exe", "AutomationTool.exe", "dotnet.exe", "cl.exe", "link.exe", "UbaHost.exe", "UnrealPak.exe"])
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

# ---------------------------------------------------------------- 5. art backups to D:
for rel in (r"art\snapshots", r"art\work\backup_models"):
    src, dst = os.path.join(r"C:\Bacon8", rel), os.path.join(r"D:\Bacon8", rel)
    if not os.path.isdir(src):
        w(f"{src}: not there")
        continue
    # /IS /IT: copy files D: already has identically too, so /MOVE removes every one of them from C:
    rc, out = run(["robocopy", src, dst, "/E", "/MOVE", "/IS", "/IT", "/COPY:DAT", "/DCOPY:T", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NP"], 3600)
    w(f"{src} -> {dst}: robocopy {rc}" + (" FAILED: " + out.strip()[-300:] if rc >= 8 else "") + ("" if not os.path.exists(src) else " (source still has files)"))

w(f"DONE: C: free {free():.1f} GB")
