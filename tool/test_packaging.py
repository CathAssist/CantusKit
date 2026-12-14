"""Check release tooling without a signing key, Apple account or Xcode."""
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import check_bundle


class AppleAssetsTest(unittest.TestCase):
    library = "cantus_playback.framework/cantus_playback"

    def check(self, target, entry, symbols=check_bundle.SYMBOLS):
        manifest = {target + "_arm64": {check_bundle.DEVICE: entry}}
        exports = " ".join("_" + name for name in symbols)
        with patch.object(check_bundle, "check_assets", return_value=manifest), \
                patch.object(subprocess, "check_output", side_effect=["arm64", exports]):
            check_bundle.check_apple(target, Path("Demo.app"))

    def test_framework_paths(self):
        for target in ("ios", "macos"):
            self.check(target, ["absolute", "@rpath/" + self.library])
        self.check("macos", ["absolute", self.library])

    def test_reject_unexpected_mapping(self):
        for target, entry in (
            ("ios", ["absolute", self.library]),
            ("macos", ["absolute", "/tmp/" + self.library]),
            ("macos", ["relative", self.library]),
        ):
            with self.subTest(target=target, entry=entry), self.assertRaisesRegex(
                SystemExit, "Incorrect native asset"
            ):
                self.check(target, entry)

    def test_plain_framework_path_still_requires_exports(self):
        with self.assertRaisesRegex(SystemExit, "cantus_open"):
            self.check("macos", ["absolute", self.library], check_bundle.SYMBOLS - {"cantus_open"})


class NotaryProfileTest(unittest.TestCase):
    def setup_profile(self, **settings):
        script = Path(__file__).with_name("package_demo_macos.sh")
        with tempfile.TemporaryDirectory() as tmp:
            for name, command in (("uname", "echo Darwin"), ("xcrun", 'echo "$@"')):
                stub = Path(tmp, name)
                stub.write_text("#!/bin/sh\n" + command + "\n")
                stub.chmod(0o755)
            return subprocess.run(
                [script, "--setup-notary", "you@example.com"],
                env={"PATH": f"{tmp}:/usr/bin:/bin", "HOME": tmp, **settings},
                stdin=subprocess.DEVNULL, capture_output=True, text=True,
            )

    def test_default_profile_uses_secure_prompt(self):
        result = self.setup_profile()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("store-credentials CantusKit-Kenahan --keychain", result.stdout)
        self.assertIn("--team-id 9N2X3NEXD7 --validate", result.stdout)
        self.assertNotIn("--password", result.stdout)

    def test_other_team_requires_its_own_profile(self):
        result = self.setup_profile(MACOS_TEAM_ID="ABC1234567")
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("NOTARY_PROFILE", result.stderr)
        self.assertNotIn("store-credentials", result.stdout)
        result = self.setup_profile(MACOS_TEAM_ID="ABC1234567", NOTARY_PROFILE="AnotherTeam")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("store-credentials AnotherTeam --keychain", result.stdout)


if __name__ == "__main__":
    unittest.main()
