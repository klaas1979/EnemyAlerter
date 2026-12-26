"""Offline tests for Workshop release preparation and metadata promotion.

# @ref LLP 0000.001#release-flow — dry-run, upload success/failure and safeguards
"""

from pathlib import Path
from unittest.mock import patch
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
import release_workshop as rw


TEMPLATE = '''"workshopitem"
{
    "appid" "811320"
    "publishedfileid" "3354490087"
    "contentfolder" "../EnemyAlerter"
    "previewfile" "JH-stop-rushing-1-enemy.jpg"
    "visibility" "0"
    "title" "Enemy Alerter"
    "description" "Description line one\\nDescription line two"
    "changenote" "Version 0.16 - Older note"
}
'''


def make_repo(root):
    root = Path(root)
    for relative in ("EnemyAlerter", "steam-workshop"):
        (root / relative).mkdir(parents=True)
    (root / "EnemyAlerter" / "main.lua").write_text("-- mod source\n", encoding="utf-8")
    (root / "EnemyAlerter" / "meta.lua").write_text(
        'meta = {\n    id = "Enemy Alerter",\n    version = "0.16",\n    workshop_id = 3354490087,\n}\n',
        encoding="utf-8",
    )
    (root / "EnemyAlerter" / "enemy_data.lua").write_text("-- local only\n", encoding="utf-8")
    (root / "steam-workshop" / "JH-stop-rushing-1-enemy.jpg").write_bytes(b"preview")
    (root / "steam-workshop" / "ea-definition.vdf").write_text(TEMPLATE, encoding="utf-8")
    (root / "steam-workshop" / "CHANGELOG.md").write_text(
        "# Changelog\n\n## Unreleased\n\n- Improve hazard warning clarity.\n\n## 0.16\n\n- Older note.\n",
        encoding="utf-8",
    )
    return root


def test_dry_run_stages_files_without_mutating_tracked_release_notes():
    with tempfile.TemporaryDirectory() as tmp:
        repo = make_repo(tmp)
        vdf_before = (repo / "steam-workshop" / "ea-definition.vdf").read_text(encoding="utf-8")
        changelog_before = (repo / "steam-workshop" / "CHANGELOG.md").read_text(encoding="utf-8")
        meta_before = (repo / "EnemyAlerter" / "meta.lua").read_text(encoding="utf-8")
        summary = rw.release(repo=repo, version="0.17")

        stage = Path(summary["staged_mod"])
        assert summary["uploaded"] is False
        assert summary["lua_files"] == ["main.lua", "meta.lua"]
        assert sorted(path.name for path in stage.iterdir()) == ["main.lua", "meta.lua"]
        staged_meta = (stage / "meta.lua").read_text(encoding="utf-8")
        assert 'version = "0.17"' in staged_meta, "staged meta.lua carries the release version"
        assert (repo / "EnemyAlerter" / "meta.lua").read_text(encoding="utf-8") == meta_before
        generated = Path(summary["vdf_path"]).read_text(encoding="utf-8")
        assert f'"contentfolder" "{stage}"' in generated
        assert '"changenote" "Version 0.17\n- Improve hazard warning clarity."' in generated
        assert rw.read_vdf_value(generated, "changenote") == "Version 0.17\n- Improve hazard warning clarity."
        assert '"description" "Description line one\\nDescription line two"' in generated
        assert (repo / "steam-workshop" / "ea-definition.vdf").read_text(encoding="utf-8") == vdf_before
        assert (repo / "steam-workshop" / "CHANGELOG.md").read_text(encoding="utf-8") == changelog_before
    print("Workshop dry-run staging and non-mutation OK")


def test_successful_upload_promotes_changenote_and_changelog():
    with tempfile.TemporaryDirectory() as tmp:
        repo = make_repo(tmp)
        steamcmd = Path(tmp) / "steamcmd.sh"
        steamcmd.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        seen = {}

        def fake_run(command, *, cwd, check):
            seen["command"] = command
            seen["cwd"] = cwd
            seen["check"] = check
            return subprocess.CompletedProcess(command, 0)

        with patch.object(rw.subprocess, "run", side_effect=fake_run):
            summary = rw.release(
                repo=repo, version="0.17", publish=True, account="test-account", steamcmd=steamcmd
            )

        assert summary["uploaded"] is True
        assert seen["command"][1:3] == ["+login", "test-account"]
        assert "password" not in " ".join(seen["command"]).lower()
        assert seen["check"] is True
        updated_vdf = (repo / "steam-workshop" / "ea-definition.vdf").read_text(encoding="utf-8")
        updated_log = (repo / "steam-workshop" / "CHANGELOG.md").read_text(encoding="utf-8")
        updated_meta = (repo / "EnemyAlerter" / "meta.lua").read_text(encoding="utf-8")
        assert '"changenote" "Version 0.17\n- Improve hazard warning clarity."' in updated_vdf
        assert "## Unreleased\n\n<!-- Add user-facing changes here before the next release. -->" in updated_log
        assert "## 0.17\n\n- Improve hazard warning clarity." in updated_log
        assert "## 0.16" in updated_log
        assert 'version = "0.17"' in updated_meta, "successful upload updates tracked meta.lua version"
    print("Workshop successful upload metadata promotion OK")


def test_failed_upload_does_not_promote_notes():
    with tempfile.TemporaryDirectory() as tmp:
        repo = make_repo(tmp)
        steamcmd = Path(tmp) / "steamcmd.sh"
        steamcmd.touch()
        template_path = repo / "steam-workshop" / "ea-definition.vdf"
        changelog_path = repo / "steam-workshop" / "CHANGELOG.md"
        meta_path = repo / "EnemyAlerter" / "meta.lua"
        original_vdf = template_path.read_text(encoding="utf-8")
        original_log = changelog_path.read_text(encoding="utf-8")
        original_meta = meta_path.read_text(encoding="utf-8")
        with patch.object(rw.subprocess, "run", side_effect=subprocess.CalledProcessError(1, ["steamcmd"])):
            try:
                rw.release(repo=repo, version="0.17", publish=True, account="test-account", steamcmd=steamcmd)
            except subprocess.CalledProcessError:
                pass
            else:
                raise AssertionError("failed SteamCMD upload was not propagated")
        assert template_path.read_text(encoding="utf-8") == original_vdf
        assert changelog_path.read_text(encoding="utf-8") == original_log
        assert meta_path.read_text(encoding="utf-8") == original_meta
    print("Workshop failed upload preserves tracked notes OK")


def test_invalid_or_old_versions_are_refused():
    with tempfile.TemporaryDirectory() as tmp:
        repo = make_repo(tmp)
        for version in ("0.16", "0.15", "next"):
            try:
                rw.release(repo=repo, version=version)
            except ValueError:
                continue
            raise AssertionError(f"invalid/old version {version!r} was accepted")
    print("Workshop release version guards OK")


if __name__ == "__main__":
    test_dry_run_stages_files_without_mutating_tracked_release_notes()
    test_successful_upload_promotes_changenote_and_changelog()
    test_failed_upload_does_not_promote_notes()
    test_invalid_or_old_versions_are_refused()
    print("Workshop release tests OK")
