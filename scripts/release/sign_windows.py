#!/usr/bin/env python3
"""Sign our Windows programs with Azure Artifact Signing: every game's launcher and its own .exe.

    python scripts/release/sign_windows.py --check
        Is this PC ready? Signs a scratch copy of signtool.exe for real, so a missing role or a wrong profile shows
        now and not after an hour of building.
    python scripts/release/sign_windows.py --store <folder> <file.exe> ...
        <folder>/<file.exe> is the signed copy; the file itself is left alone. For launchers.
    python scripts/release/sign_windows.py --store <folder> --in-place <file.exe> ...
        The same, then the signed copy replaces the file. For a game's .exe among the files that are published.

Each game's deploy-game.sh calls it. Windows only (signtool), from any shell.

NOT TWICE. Every signing makes a different file, and a launcher that differs is an update for every player. So the store
remembers which unsigned file each signed copy came from (<file.exe>.json beside it), and the same unsigned file gets the
same signed copy again. Losing a store costs players one needless launcher update, nothing else.

SETTINGS: scripts/release/signing.json (not in git; signing.example.json is the pattern). Until "profile" is filled in,
nothing is signed: it says so, the store gets the unsigned file, and a release goes on as before. Once it is filled in, or
once this store has a signed copy of that program, any failure stops the release. Nothing in it is secret: the sign-in is
the Azure CLI's (`az login`), and the certificate's key never leaves Azure.

NEEDS: winget install -e --id Microsoft.Azure.ArtifactSigningClientTools, and Microsoft.AzureCLI. SIGNTOOL_EXE and
SIGNING_DLIB name the tools if they are somewhere unusual.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
CONFIG = Path(os.environ.get("SIGNING_CONFIG") or HERE / "signing.json")
# The certificates live three days: the timestamp is what keeps a signature good after that.
TIMESTAMP = "http://timestamp.acs.microsoft.com"
TRIES = 3
WAIT = float(os.environ.get("SIGNING_RETRY_SECONDS") or 10)
# Only the Azure CLI's sign-in: the others are tried first, slowly, and can be another account's.
OTHER_SIGN_INS = ["EnvironmentCredential", "ManagedIdentityCredential", "WorkloadIdentityCredential",
                  "SharedTokenCacheCredential", "VisualStudioCredential", "VisualStudioCodeCredential",
                  "AzurePowerShellCredential", "AzureDeveloperCliCredential", "InteractiveBrowserCredential"]


class SigningError(Exception):
    pass


def log(msg):
    print(msg, flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(8 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load_config():
    """The settings, or None while there is no certificate profile yet."""
    if not CONFIG.is_file():
        return None
    try:
        c = json.loads(CONFIG.read_text(encoding="utf-8-sig"))
        c = {k: str(c.get(k) or "").strip() for k in ("endpoint", "account", "profile")}
    except (ValueError, AttributeError) as e:
        raise SigningError("%s can't be read: %s" % (CONFIG, e))
    if not c["profile"]:
        return None
    if not c["account"] or not re.fullmatch(r"https://[a-z0-9]+\.codesigning\.azure\.net/?", c["endpoint"]):
        raise SigningError("%s needs an account, and an endpoint like https://wus3.codesigning.azure.net" % CONFIG)
    return c


# ---------------------------------------------------------------------------------------------------- the tools

def find_signtool():
    named = os.environ.get("SIGNTOOL_EXE")
    if named:
        if Path(named).is_file():
            return named
        raise SigningError("SIGNTOOL_EXE names no file: " + named)
    kits = Path(os.environ.get("ProgramFiles(x86)") or r"C:\Program Files (x86)") / "Windows Kits" / "10" / "bin"
    found = []
    for p in kits.glob("10.*/x64/signtool.exe"):
        version = tuple(int(n) for n in re.findall(r"\d+", p.parent.parent.name))
        # older ones, and 20348 by name, can't load Azure's library
        if version >= (10, 0, 22621):
            found.append((version, str(p)))
    if not found:
        raise SigningError("No signtool.exe (Windows SDK 10.0.22621 or newer) under %s.\n"
                           "  winget install -e --id Microsoft.Azure.ArtifactSigningClientTools" % kits)
    return max(found)[1]


def find_dlib():
    named = os.environ.get("SIGNING_DLIB")
    if named:
        if Path(named).is_file():
            return named
        raise SigningError("SIGNING_DLIB names no file: " + named)
    roots = [Path(os.environ[v]) / "Microsoft" for v in ("LOCALAPPDATA", "ProgramFiles", "ProgramFiles(x86)")
             if os.environ.get(v)]
    for root in roots:
        for folder in sorted(root.glob("*SigningClientTools")):
            found = [p for p in folder.rglob("Azure.CodeSigning.Dlib.dll") if p.parent.name.lower() not in ("x86", "arm64")]
            if found:
                return str(sorted(found)[-1])
    raise SigningError("Azure.CodeSigning.Dlib.dll isn't installed for this Windows user.\n"
                       "  winget install -e --id Microsoft.Azure.ArtifactSigningClientTools")


def check_sign_in():
    az = shutil.which("az")
    if not az:
        raise SigningError("The Azure CLI (az) isn't on PATH: open a new terminal after installing it.\n"
                           "  winget install -e --id Microsoft.AzureCLI")
    # `az account show` answers from memory; asking for a token finds out whether the sign-in still works. The token
    # itself is not printed.
    r = subprocess.run([az, "account", "get-access-token", "--resource", "https://codesigning.azure.net",
                        "--query", "expiresOn", "-o", "tsv"], capture_output=True, text=True, errors="replace")
    if r.returncode != 0:
        raise SigningError("Azure isn't signed in, or the sign-in has run out: run `az login`, then this again.\n  "
                           + (r.stderr or r.stdout).strip()[-600:])


class Signer:
    def __init__(self, config):
        self.config = config
        self.tools = None

    def ready(self):
        if self.tools is None:
            tools = (find_signtool(), find_dlib())
            check_sign_in()
            self.tools = tools
        return self.tools

    def sign(self, path):
        """Signs the file where it is, and makes sure Windows accepts the result."""
        signtool, dlib = self.ready()
        with tempfile.TemporaryDirectory() as tmp:
            meta = Path(tmp) / "metadata.json"
            meta.write_text(json.dumps({
                "Endpoint": self.config["endpoint"], "CodeSigningAccountName": self.config["account"],
                "CertificateProfileName": self.config["profile"], "ExcludeCredentials": OTHER_SIGN_INS}), encoding="utf-8")
            cmd = [signtool, "sign", "/v", "/fd", "SHA256", "/tr", TIMESTAMP, "/td", "SHA256",
                   "/dlib", dlib, "/dmdf", str(meta), str(path)]
            for n in range(1, TRIES + 1):
                r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
                if r.returncode == 0:
                    break
                if n == TRIES or "403" in r.stdout:
                    raise SigningError(
                        "signtool couldn't sign %s:\n%s\n"
                        "403 (Forbidden): your login needs the role \"Artifact Signing Certificate Profile Signer\" on the signing\n"
                        "account, or the endpoint, account or profile name in %s is wrong."
                        % (Path(path).name, r.stdout.strip()[-3000:], CONFIG))
                log("  signing failed, trying again (%d of %d)" % (n + 1, TRIES))
                time.sleep(WAIT)
        if not Path(path).is_file():
            raise SigningError("%s is gone right after signing: an antivirus took it (docs/UPDATING.md, §5)." % path)
        # /pa: as Windows judges a download. /tw: no timestamp is a warning, and a warning isn't 0 either.
        r = subprocess.run([signtool, "verify", "/pa", "/all", "/tw", str(path)],
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
        if r.returncode != 0:
            raise SigningError("%s was signed, but Windows doesn't accept it (the profile must be Public Trust, not a test one):\n%s"
                               % (Path(path).name, r.stdout.strip()[-3000:]))


# ---------------------------------------------------------------------------------------------------- the store

def read_record(path):
    try:
        r = json.loads(path.read_text(encoding="utf-8"))
        return r if isinstance(r, dict) else {}
    except (OSError, ValueError):
        return {}


def replace_with(source, target):
    """A whole file or the old one, never half of it."""
    tmp = target.with_name(target.name + ".new.tmp")
    try:
        shutil.copyfile(source, tmp)
        os.replace(tmp, target)
    finally:
        if tmp.exists():
            tmp.unlink()


def process(source, store, in_place, signer):
    kept, record_file = store / source.name, store / (source.name + ".json")
    if kept.resolve() == source.resolve():
        raise SigningError("%s is in the store itself: give the built file." % source)
    record = read_record(record_file)

    if signer is None:
        if record:
            raise SigningError("%s has been signed before, and %s has no certificate profile now. Players would go back to an "
                               "unsigned program: put the settings back." % (source.name, CONFIG))
        if not in_place:
            replace_with(source, kept)
        log("  NOT SIGNED: %s" % source.name)
        return

    who = "%(endpoint)s %(account)s %(profile)s" % signer.config
    have = sha256(source)
    good = record.get("by") == who and kept.is_file() and record.get("signed") == sha256(kept)
    if good and have == record["signed"]:
        log("  already signed: %s" % source.name)
        return
    if good and have == record.get("unsigned"):
        log("  unchanged, the same signed copy as before: %s" % source.name)
    else:
        log("  signing %s" % source.name)
        # .exe at the end: signtool goes by the name
        work = store / ("signing-" + source.name)
        try:
            shutil.copyfile(source, work)
            signer.sign(work)
            signed = sha256(work)
            # Between these two steps the record doesn't match the copy, and what doesn't match is signed again.
            os.replace(work, kept)
        finally:
            if work.exists():
                work.unlink()
        tmp = record_file.with_name(record_file.name + ".tmp")
        tmp.write_text(json.dumps({"unsigned": have, "signed": signed, "by": who}, indent=1), encoding="utf-8")
        os.replace(tmp, record_file)
    if in_place:
        replace_with(kept, source)


def check(signer):
    if signer is None:
        log("SIGNING IS OFF: no certificate profile in %s. This release will not be signed." % CONFIG)
        return
    signtool, dlib = signer.ready()
    log("Signing: %s, profile %s\n  %s\n  %s" % (signer.config["account"], signer.config["profile"], signtool, dlib))
    with tempfile.TemporaryDirectory() as tmp:
        trial = Path(tmp) / "trial.exe"
        shutil.copyfile(signtool, trial)
        signer.sign(trial)
    log("  a trial file was signed and accepted")


def main():
    ap = argparse.ArgumentParser(description="Sign our Windows programs with Azure Artifact Signing.")
    ap.add_argument("--check", action="store_true", help="is this PC ready to sign?")
    ap.add_argument("--store", type=Path, help="the folder of signed copies")
    ap.add_argument("--in-place", action="store_true", help="also put the signed copy where the file was")
    ap.add_argument("files", nargs="*", type=Path)
    a = ap.parse_args()
    if not a.check and not (a.store and a.files):
        ap.error("give --check, or --store and the files")
    try:
        config = load_config()
        signer = Signer(config) if config else None
        if a.check:
            check(signer)
        if a.files:
            if not a.store:
                raise SigningError("--store is missing")
            names = [f.name.lower() for f in a.files]
            if len(set(names)) != len(names):
                raise SigningError("Two files of the same name can't share a store: " + ", ".join(map(str, a.files)))
            for f in a.files:
                if not f.is_file():
                    raise SigningError("No such file (an antivirus? docs/UPDATING.md, §5): %s" % f)
            a.store.mkdir(parents=True, exist_ok=True)
            for f in a.files:
                process(f, a.store, a.in_place, signer)
    except (SigningError, OSError) as e:
        print("SIGNING FAILED: %s" % e, file=sys.stderr, flush=True)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
