"""Exercise the distribution workflow without credentials or network access."""
from email import policy
from email.parser import BytesParser
import json
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "scripts"))
import release


class Pipeline(unittest.TestCase):
    def setUp(self):
        # Simulated uploads must never appear as real publication notices in CI.
        self.enterContext(patch("release.print"))
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for folder in ("src", "dist", "docs/releases"):
            (self.root / folder).mkdir(parents=True)
        self.manifest = self.root / "src/LootFlow.toc"
        self.manifest.write_bytes(b"## Interface: 16001\n## Version: 1.2.3\n")
        self.archive = self.root / "dist/LootFlow-1.2.3-forever.zip"
        with ZipFile(self.archive, "w") as z:
            z.write(self.manifest, "LootFlow/LootFlow.toc")
        self.notes = self.root / "docs/releases/v1.2.3.md"
        self.notes.write_text(
            "# LootFlow v1.2.3\n\n- Improved Farms → Compare.\n\n"
            "[Full changelog](https://example.org/compare) · "
            "[ZIP](https://example.org/releases/download/v1.2.3/LootFlow-1.2.3-forever.zip)\n",
            encoding="utf-8")
        self.candidate = release.inspect_release("1.2.3", self.root)
        self.sha = "a" * 40
        self.env = dict(GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_REPOSITORY="flowgon/LootFlow",
                        GITHUB_ACTOR="flowgon", GITHUB_TRIGGERING_ACTOR="flowgon",
                        GITHUB_SHA=self.sha, GITHUB_REF="refs/heads/main", GITHUB_RUN_ATTEMPT="1",
                        GITHUB_WORKFLOW_REF="flowgon/LootFlow/.github/workflows/release.yml@refs/heads/main",
                        RELEASE_MODE="publish", VERIFIED_DIGEST=self.candidate.digest,
                        GH_TOKEN="test", CF_API_TOKEN="test")
        self.live = dict(tag_name="v1.2.3", draft=False, prerelease=False,
                         body=self.candidate.notes.replace("\n", "\r\n"),
                         assets=[{"name": self.archive.name}])
        self.game = dict(id=45, gameVersionTypeID=88568, name="1.60.1")
        self.cf = Mock(side_effect=[[self.game], {"id": 123}])
        self.download = self.archive.read_bytes()
        self.gh = Mock(side_effect=self.github)
        self.latest = "v1.2.2"
        self.main = self.sha
        self.tagged = False

    def github(self, *args):
        if args[:2] == ("release", "download"):
            self.assertIn("--output", args)
            return self.download
        if args[:2] == ("release", "create"):
            self.assertTrue(self.tagged)
            self.assertIn("--verify-tag", args)
            self.assertIn(self.candidate.notes, args)
            self.assertIn(str(self.archive), args)
            return b""
        self.assertEqual(args[0], "api")
        if args[1].endswith("/releases/latest"):
            return json.dumps(self.live if self.tagged else {"tag_name": self.latest})
        if args[1].endswith("/heads/main"):
            return json.dumps({"object": {"sha": self.main}})
        self.assertEqual(args[1], "repos/flowgon/LootFlow/git/refs")
        self.assertIn("POST", args)
        self.assertIn("ref=refs/tags/v1.2.3", args)
        self.assertIn("sha=" + self.sha, args)
        self.tagged = True
        return json.dumps({"ref": "refs/tags/v1.2.3", "object": {"sha": self.sha}})

    def publish(self):
        release.publish(self.candidate, self.env, self.gh, self.cf)

    def test_exact_published_asset_and_short_markdown(self):
        self.publish()
        self.assertEqual(self.cf.call_count, 2)
        self.assertEqual(self.cf.call_args_list[0].args, ("/api/game/wow/versions",))
        path, data, kind = self.cf.call_args.args
        self.assertEqual(path, "/api/projects/1917014/upload-file")
        mime = BytesParser(policy=policy.default).parsebytes(
            f"Content-Type: {kind}\r\n\r\n".encode() + data)
        meta, file = mime.iter_parts()
        self.assertEqual(file.get_filename(), self.archive.name)
        self.assertEqual(file.get_payload(decode=True), self.download)
        self.assertEqual(json.loads(meta.get_payload(decode=True)), {
            "displayName": "LootFlow v1.2.3", "gameVersions": [45], "releaseType": "release",
            "changelogType": "markdown", "isMarkedForManualRelease": False,
            "changelog": "# LootFlow v1.2.3\n\n- Improved Farms → Compare.",
        })

    def test_invalid_input_and_notes(self):
        for bad in ("v1.2.3", "1.2.3-dev", "01.2.3", "../1.2.3", "1.2.3\n"):
            with self.assertRaises(ValueError):
                release.inspect_release(bad, self.root)
        original = self.candidate.notes
        for bad in (original.replace("v1.2.3", "v1.2.2"), original.replace("- Improved", "- https://example.org"),
                    original.replace("[Full changelog]", "[More]")):
            self.notes.write_text(bad, encoding="utf-8")
            with self.assertRaises(ValueError):
                release.inspect_release("1.2.3", self.root)
        self.manifest.write_bytes(b"## Version: 1.2.4-dev")
        with self.assertRaisesRegex(ValueError, "Stale"):
            release.inspect_release("1.2.3", self.root)

    def test_dispatch_guards_precede_network(self):
        for key in self.env:
            with self.subTest(key=key), self.assertRaises(ValueError):
                release.publish(self.candidate, {**self.env, key: ""}, self.gh, self.cf)
        self.gh.assert_not_called()
        self.cf.assert_not_called()

    def test_duplicate_or_older_version(self):
        for self.latest in ("v1.2.3", "v1.2.10", "v2.0.0"):
            with self.assertRaises(ValueError):
                self.publish()
        self.cf.assert_not_called()
        self.assertFalse(self.tagged)

    def test_forever_must_be_unambiguous(self):
        wrong = dict(self.game, gameVersionTypeID=1)
        self.assertEqual(release.forever_version([wrong, self.game]), 45)
        for rows in ([], [wrong], [self.game, self.game], [dict(self.game, id=False)],
                     [dict(self.game, name="1.60.2")]):
            with self.assertRaises(ValueError):
                release.forever_version(rows)

    def test_main_moved(self):
        self.main = "b" * 40
        with self.assertRaisesRegex(ValueError, "advanced"):
            self.publish()
        self.assertFalse(self.tagged)

    def test_existing_tag_stops_both_uploads(self):
        self.gh.side_effect = [json.dumps({"tag_name": self.latest}),
                               json.dumps({"object": {"sha": self.sha}}), ValueError("tag exists")]
        with self.assertRaisesRegex(ValueError, "tag exists"):
            self.publish()
        self.assertEqual(self.gh.call_count, 3)
        self.assertEqual(self.cf.call_count, 1)

    def test_changed_local_archive(self):
        self.archive.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "ZIP changed"):
            self.publish()
        self.assertFalse(self.tagged)

    def test_changed_github_download_or_notes_prevent_submission(self):
        self.live["body"] = "different"
        with self.assertRaisesRegex(ValueError, "release differs"):
            self.publish()
        self.cf.assert_called_once()
        self.tagged = False
        self.live["body"] = self.candidate.notes
        self.download = b"wrong bytes"
        self.cf.side_effect = [[self.game]]
        with self.assertRaisesRegex(ValueError, "ZIP differs"):
            self.publish()
        self.assertEqual(self.cf.call_count, 2)

    def test_uncertain_upload_is_never_retried(self):
        self.cf.side_effect = [[self.game], TimeoutError()]
        with self.assertRaises(TimeoutError):
            self.publish()
        self.assertEqual(self.cf.call_count, 2)
        self.assertTrue(self.tagged)

    def test_bad_file_id_is_not_success(self):
        self.cf.side_effect = [[self.game], {"id": 0}]
        with self.assertRaisesRegex(ValueError, "file ID"):
            self.publish()
        self.assertEqual(self.cf.call_count, 2)

    def test_separate_credentials(self):
        with patch.dict(os.environ, self.env), patch.object(release.subprocess, "run") as run:
            run.return_value.returncode = 0
            release.github("release", "view")
            self.assertNotIn("CF_API_TOKEN", run.call_args.kwargs["env"])
        with patch.dict(os.environ, self.env), patch.object(release, "HTTPSConnection") as https:
            conn = https.return_value
            conn.getresponse.return_value.status = 302
            with self.assertRaisesRegex(ValueError, "HTTP 302"):
                release.curseforge("/api/game/wow/versions")
            self.assertEqual(https.call_args.args, ("wow.curseforge.com",))
            self.assertEqual(conn.request.call_args.args[3]["X-Api-Token"], "test")
            self.assertNotIn("Authorization", conn.request.call_args.args[3])
            conn.request.assert_called_once()


if __name__ == "__main__":
    unittest.main()
