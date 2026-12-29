"""Preview the packaged release offline. Publish only from the release workflow."""
import argparse
from dataclasses import dataclass
from hashlib import sha256
from http.client import HTTPException, HTTPSConnection
from io import BytesIO
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
REPO = "flowgon/LootFlow"
PROJECT = 1917014
FOREVER_TYPE = 88568
GAME = "1.60.1"


def check(ok, message):
    if not ok:
        raise ValueError(message)


def numbers(version):
    check(re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", version),
          "Expected a stable version such as 0.1.4")
    return tuple(map(int, version.split(".")))


@dataclass(frozen=True)
class Release:
    tag: str
    archive: Path
    digest: str
    notes: str
    changelog: str


def inspect_release(version, root=ROOT):
    numbers(version)
    tag = "v" + version
    archive = root / "dist" / f"LootFlow-{version}-forever.zip"
    data = archive.read_bytes()
    with ZipFile(BytesIO(data)) as package:
        toc = package.read("LootFlow/LootFlow.toc")
        check(toc == (root / "src/LootFlow.toc").read_bytes(), "Stale packaged manifest")
        lines = toc.decode().splitlines()
        check([s for s in lines if s.startswith("## Version:")] == [f"## Version: {version}"]
              and "## Interface: 16001" in lines, "Check the version and Forever interface")
    notes = (root / "docs/releases" / f"{tag}.md").read_text(encoding="utf-8").strip()
    changes, marker, links = notes.partition("\n[Full changelog](")
    check(notes.startswith(f"# LootFlow {tag}\n") and marker and "\n- " in changes
          and f"/releases/download/{tag}/{archive.name})" in links, "Check release notes and links")
    check(not re.search(r"https?://|\.zip\b|/lf demo|-dev\b", changes, re.I),
          "Keep links and development details out of the CurseForge notes")
    return Release(tag, archive, sha256(data).hexdigest(), notes, changes.strip())


def github(*args):
    # Keep the CurseForge credential out of the CLI and its child processes.
    env = os.environ.copy()
    env.pop("CF_API_TOKEN", None)
    result = subprocess.run(["gh", *args], env=env, capture_output=True, timeout=120)
    check(result.returncode == 0, f"gh {args[0]} {args[1]} failed. Check the tag and release before recovery.")
    return result.stdout


def curseforge(endpoint, payload=None, content_type=None):
    headers = {"X-Api-Token": os.environ["CF_API_TOKEN"], "User-Agent": "LootFlow-release"}
    if payload is not None:
        headers["Content-Type"] = content_type
    conn = HTTPSConnection("wow.curseforge.com", timeout=60)
    try:
        conn.request("GET" if payload is None else "POST", endpoint, payload, headers)
        response = conn.getresponse()
        check(200 <= response.status < 300, f"CurseForge returned HTTP {response.status}")
        return json.load(response)
    finally:
        conn.close()


def forever_version(rows):
    ids = [row.get("id") for row in rows
           if row.get("gameVersionTypeID") == FOREVER_TYPE and row.get("name") == GAME]
    check(len(ids) == 1 and type(ids[0]) is int and ids[0] > 0,
          f"Expected exactly one Forever {GAME} version ID")
    return ids[0]


def upload_body(release, game_id, data):
    metadata = {
        "displayName": f"LootFlow {release.tag}",
        "releaseType": "release",
        "gameVersions": [game_id],
        "changelogType": "markdown",
        "changelog": release.changelog,
        "isMarkedForManualRelease": False,
    }
    boundary = secrets.token_hex(24)
    parts = [
        f"--{boundary}".encode(),
        b'Content-Disposition: form-data; name="metadata"',
        b"Content-Type: application/json", b"", json.dumps(metadata).encode(),
        f"--{boundary}".encode(),
        f'Content-Disposition: form-data; name="file"; filename="{release.archive.name}"'.encode(),
        b"Content-Type: application/zip", b"", data, f"--{boundary}--".encode(), b"",
    ]
    return b"\r\n".join(parts), f"multipart/form-data; boundary={boundary}"


def publish(release, env, gh=github, cf=curseforge):
    required = {
        "GITHUB_EVENT_NAME": "workflow_dispatch", "GITHUB_REPOSITORY": REPO,
        "GITHUB_REF": "refs/heads/main", "GITHUB_ACTOR": "flowgon",
        "GITHUB_TRIGGERING_ACTOR": "flowgon", "GITHUB_RUN_ATTEMPT": "1",
        "RELEASE_MODE": "publish", "VERIFIED_DIGEST": release.digest,
        "GITHUB_WORKFLOW_REF": f"{REPO}/.github/workflows/release.yml@refs/heads/main",
    }
    for key, value in required.items():
        check(env.get(key) == value, f"Publication blocked by {key}")
    check(env.get("GH_TOKEN") and env.get("CF_API_TOKEN"), "Missing release credentials")
    sha = env.get("GITHUB_SHA", "")
    check(re.fullmatch("[0-9a-f]{40}", sha), "Invalid release commit")
    api = f"repos/{REPO}"
    latest = json.loads(gh("api", api + "/releases/latest"))["tag_name"]
    check(latest.startswith("v") and numbers(release.tag[1:]) > numbers(latest[1:]),
          "Only a newer stable release can be published")
    game_id = forever_version(cf("/api/game/wow/versions"))
    main = json.loads(gh("api", api + "/git/ref/heads/main"))
    check(main["object"]["sha"] == sha, "Main advanced. Start a new preview.")
    check(sha256(release.archive.read_bytes()).hexdigest() == release.digest, "ZIP changed")

    # Create only. An existing tag blocks a second upload after a partial failure.
    ref = "refs/tags/" + release.tag
    created = json.loads(gh("api", api + "/git/refs", "--method", "POST",
                            "-f", "ref=" + ref, "-f", "sha=" + sha))
    check(created["ref"] == ref and created["object"]["sha"] == sha, "Unexpected tag response")
    gh("release", "create", release.tag, str(release.archive), "--repo", REPO,
       "--verify-tag", "--latest", "--title", f"LootFlow {release.tag}", "--notes", release.notes)
    print(f"Published {release.tag} on GitHub. Verifying the release before upload.", flush=True)
    live = json.loads(gh("api", api + "/releases/latest"))
    check(live["tag_name"] == release.tag and not live["draft"] and not live["prerelease"]
          and live["body"].replace("\r\n", "\n").strip() == release.notes
          and [a["name"] for a in live["assets"]] == [release.archive.name],
          "Published GitHub release differs from preview")
    data = gh("release", "download", release.tag, "--repo", REPO,
              "--pattern", release.archive.name, "--output", "-")
    check(sha256(data).hexdigest() == release.digest, "Downloaded GitHub ZIP differs from preview")
    print(f"Submitting to CurseForge project {PROJECT}. Check Files before any retry.", flush=True)
    result = cf(f"/api/projects/{PROJECT}/upload-file", *upload_body(release, game_id, data))
    check(isinstance(result, dict) and type(result.get("id")) is int and result["id"] > 0,
          "Missing CurseForge file ID. Inspect Files before recovery.")
    print("Submitted for moderation. CurseForge file ID", result["id"])


def main():
    # Redirected output on Windows can otherwise reject Unicode release notes.
    sys.stdout.reconfigure(encoding="utf-8")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version")
    parser.add_argument("--publish", action="store_true")
    args = parser.parse_args()
    try:
        release = inspect_release(args.version)
        print(release.archive.name, release.digest, flush=True)
        if args.publish:
            publish(release, os.environ)
        else:
            print(f"Preview for CurseForge {PROJECT}, Forever {GAME}\n{release.changelog}")
            if os.environ.get("GITHUB_OUTPUT"):
                with open(os.environ["GITHUB_OUTPUT"], "a", encoding="utf-8") as output:
                    print("digest=" + release.digest, file=output)
    except (ValueError, KeyError, OSError, HTTPException, BadZipFile, subprocess.TimeoutExpired) as exc:
        raise SystemExit(f"Release stopped. {exc}") from None


if __name__ == "__main__":
    main()
