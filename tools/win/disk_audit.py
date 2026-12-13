# tools\win\disk_audit.py (2026-12-12): every folder of the given drives sized to a depth, links and junctions skipped,
# into a JSON a later run can be compared with. 4.5 minutes for C: (1.7 million files).
#   python tools\win\disk_audit.py "C:\\" 6 C:\Bacon8\tmp\disk_audit_<date>.json
# Disk audit: sizes per folder down to a depth, skipping reparse points (links/junctions).
# usage: python sizes.py "C:\\;D:\\" 3 out.json
import os, sys, json, time, stat
ROOTS = sys.argv[1].split(';')
DEPTH = int(sys.argv[2])
OUT = sys.argv[3]
REPARSE = 0x400
res = {}
nfiles = [0]


def walk(path, depth):
    total = 0
    cnt = 0
    mt = 0
    try:
        it = os.scandir(path)
    except Exception:
        return 0, 0, 0
    with it:
        for e in it:
            try:
                st = e.stat(follow_symlinks=False)
            except Exception:
                continue
            if getattr(st, 'st_file_attributes', 0) & REPARSE:
                continue
            if stat.S_ISDIR(st.st_mode):
                s, c, m = walk(e.path, depth + 1)
                total += s
                cnt += c
                mt = max(mt, m)
            else:
                total += st.st_size
                cnt += 1
                mt = max(mt, st.st_mtime)
                nfiles[0] += 1
    if depth <= DEPTH:
        res[path] = [total, cnt, int(mt)]
    return total, cnt, mt


t0 = time.time()
for r in ROOTS:
    walk(r, 0)
json.dump({'took': time.time() - t0, 'files': nfiles[0], 'dirs': res}, open(OUT, 'w'))
open(OUT + '.done', 'w').write('ok')
