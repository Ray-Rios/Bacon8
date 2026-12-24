#!/usr/bin/env python3
"""sign_windows.py against pretend tools: python scripts/release/sign_windows_test.py. Signs nothing, needs no Azure.

The pretend signtool adds a few random bytes, since a real one never makes the same file twice either.
"""
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parent / "sign_windows.py"
SIGNTOOL = r'''
import json, os, sys
d = os.environ["FAKE"]
a = sys.argv[1:]
open(os.path.join(d, "calls"), "a").write(a[0] + "\n")
if a[0] == "sign":
    if os.path.exists(os.path.join(d, "forbid")): print("Status: 403 (Forbidden)"); sys.exit(1)
    if os.path.exists(os.path.join(d, "flaky")): os.remove(os.path.join(d, "flaky")); print("timeout"); sys.exit(1)
    m = json.load(open(a[a.index("/dmdf") + 1]))
    assert m["CodeSigningAccountName"] and m["CertificateProfileName"] and "/tr" in a
    assert "AzureCliCredential" not in m["ExcludeCredentials"]
    open(a[-1], "ab").write(b"SIGNED" + os.urandom(8))
elif a[0] == "verify":
    sys.exit(1 if os.path.exists(os.path.join(d, "distrust")) or b"SIGNED" not in open(a[-1], "rb").read() else 0)
'''
AZ = "import os, sys\nsys.exit(1 if os.path.exists(os.path.join(os.environ['FAKE'], 'signedout')) else 0)\n"


class Signing(unittest.TestCase):
    def setUp(self):
        t = tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.d = Path(t.name)
        tools = self.d / "tools dir"
        tools.mkdir()
        self.tool("signtool", SIGNTOOL, tools)
        self.tool("az", AZ, tools)
        (self.d / "dlib.dll").write_bytes(b"x")
        self.signtool = tools / ("signtool.cmd" if os.name == "nt" else "signtool")
        self.env = dict(os.environ, FAKE=str(self.d), PATH=str(tools) + os.pathsep + os.environ["PATH"], SIGNTOOL_EXE=str(self.signtool),
                        SIGNING_DLIB=str(self.d / "dlib.dll"), SIGNING_CONFIG=str(self.d / "signing.json"), SIGNING_RETRY_SECONDS="0")
        self.exe, self.store = self.d / "built" / "My Launcher.exe", self.d / "signed"
        self.exe.parent.mkdir()
        self.exe.write_bytes(b"one")
        self.kept = self.store / self.exe.name
        self.config("main")

    def tool(self, name, code, folder):
        (folder / (name + ".py")).write_text(code)
        if os.name == "nt":
            (folder / (name + ".cmd")).write_text('@"%s" "%%~dp0%s.py" %%*\n' % (sys.executable, name))
        else:
            p = folder / name
            p.write_text('#!/bin/sh\nexec "%s" "%s" "$@"\n' % (sys.executable, folder / (name + ".py")))
            p.chmod(0o755)

    def config(self, profile, endpoint="https://wus3.codesigning.azure.net"):
        (self.d / "signing.json").write_text(json.dumps({"endpoint": endpoint, "account": "A", "profile": profile}))

    def run_it(self, *args, ok=True):
        r = subprocess.run([sys.executable, str(SCRIPT)] + [str(a) for a in args], env=self.env, capture_output=True, text=True)
        self.assertEqual(r.returncode == 0, ok, r.stdout + r.stderr)
        return r.stdout + r.stderr

    def launcher(self, ok=True):
        return self.run_it("--store", self.store, self.exe, ok=ok)

    def signings(self):
        p = self.d / "calls"
        return p.read_text().split().count("sign") if p.exists() else 0

    def test_same_build_keeps_its_signed_copy(self):
        self.launcher()
        first = self.kept.read_bytes()
        self.assertIn(b"SIGNED", first)
        self.assertEqual(self.exe.read_bytes(), b"one")
        self.launcher()
        self.assertEqual((self.kept.read_bytes(), self.signings()), (first, 1))
        self.exe.write_bytes(b"two")
        self.launcher()
        self.assertTrue(self.kept.read_bytes().startswith(b"two"))
        self.assertEqual(self.signings(), 2)

    def test_new_profile_or_damaged_copy_signs_again(self):
        self.launcher()
        self.config("other")
        self.launcher()
        self.kept.write_bytes(b"damaged")
        self.launcher()
        self.kept.unlink()
        self.launcher()
        self.assertEqual(self.signings(), 4)

    def test_in_place(self):
        go = lambda: self.run_it("--store", self.store, "--in-place", self.exe)
        go()
        signed = self.exe.read_bytes()
        self.assertIn(b"SIGNED", signed)
        go()                                      # published again without a build
        self.exe.write_bytes(b"one")              # built again, the same
        go()
        self.assertEqual((self.exe.read_bytes(), self.signings()), (signed, 1))

    def test_off_until_there_is_a_profile(self):
        for off in (lambda: self.config(""), (self.d / "signing.json").unlink):
            off()
            self.assertIn("NOT SIGNED", self.launcher())
            self.assertEqual(self.kept.read_bytes(), b"one")
            self.run_it("--store", self.store, "--in-place", self.exe)
            self.assertIn("SIGNING IS OFF", self.run_it("--check"))
        self.assertEqual(self.signings(), 0)

    def test_never_back_to_unsigned(self):
        self.launcher()
        before = self.kept.read_bytes()
        self.config("")
        self.assertIn("signed before", self.launcher(ok=False))
        self.assertEqual(self.kept.read_bytes(), before)

    def test_failures_stop_and_leave_the_old_copy(self):
        self.launcher()
        before = self.kept.read_bytes()
        self.exe.write_bytes(b"two")
        for trouble, says in (("forbid", "Profile Signer"), ("distrust", "Public Trust"), ("signedout", "az login")):
            (self.d / trouble).touch()
            self.assertIn(says, self.launcher(ok=False))
            self.run_it("--check", ok=False)
            (self.d / trouble).unlink()
            self.assertEqual(self.kept.read_bytes(), before)
            self.assertEqual(sorted(p.name for p in self.store.iterdir()), [self.exe.name, self.exe.name + ".json"])
        self.assertIn("No such file", self.run_it("--store", self.store, self.d / "none.exe", ok=False))
        self.config("main", "https://example.com")
        self.launcher(ok=False)

    def test_tries_again_and_check(self):
        (self.d / "flaky").touch()
        self.launcher()
        self.assertEqual(self.signings(), 2)
        self.assertIn("accepted", self.run_it("--check"))


if __name__ == "__main__":
    unittest.main()
