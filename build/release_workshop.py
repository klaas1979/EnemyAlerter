#!/usr/bin/env python3
"""Build and optionally publish an Enemy Alerter Steam Workshop release.

# @ref LLP 0000.001#release-flow — stage repo-owned mod files and promote notes only after upload
# @ref LLP 0000.001#credential-safety — use SteamCMD's interactive authentication, no stored password
"""

from pathlib import Path
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile


REPO = Path(__file__).resolve().parents[1]
EXPECTED_APP_ID = "811320"
VERSION_RE = re.compile(r"\d+\.\d+(?:\.\d+)?\Z")


def version_key(version):
    if not VERSION_RE.fullmatch(version):
        raise ValueError("Version must be numeric, for example 0.17 or 1.0.0")
    return tuple(int(part) for part in version.split(".")) + (0,) * (3 - len(version.split(".")))


def vdf_pattern(key):
    return re.compile(
        rf'(?m)^(?P<prefix>[ \t]*"{re.escape(key)}"[ \t]+")'
        r'(?P<value>(?:\\.|[^"\\])*)(?P<suffix>"[ \t]*)$'
    )


def meta_version_pattern():
    return re.compile(
        r'(?m)^(?P<prefix>[ \t]*version[ \t]*=[ \t]*")(?P<value>[^"]*)(?P<suffix>"[^\n]*)$'
    )


def read_meta_version(meta_text):
    matches = list(meta_version_pattern().finditer(meta_text))
    if len(matches) != 1:
        raise ValueError("Expected exactly one version string in EnemyAlerter/meta.lua")
    return matches[0].group("value")


def replace_meta_version(meta_text, version):
    pattern = meta_version_pattern()
    matches = list(pattern.finditer(meta_text))
    if len(matches) != 1:
        raise ValueError("Expected exactly one version string in EnemyAlerter/meta.lua")
    match = matches[0]
    return meta_text[:match.start()] + match.group("prefix") + version + match.group("suffix") + meta_text[match.end():]


def read_vdf_value(text, key):
    matches = list(vdf_pattern(key).finditer(text))
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one {key!r} field in Workshop VDF")
    return matches[0].group("value").replace(r"\n", "\n").replace(r"\"", '"').replace(r"\\", "\\")


def replace_vdf_value(text, key, value):
    pattern = vdf_pattern(key)
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise ValueError(f"Expected exactly one {key!r} field in Workshop VDF")
    # Keep real newlines: the Steam Workshop changelog page renders literal "\n"
    # escape sequences as text instead of line breaks (the description already uses
    # multiline quoted values and renders its newlines correctly).
    escaped = str(value).replace("\\", "\\\\").replace('"', r'\"').replace("\r\n", "\n")
    match = matches[0]
    return text[:match.start()] + match.group("prefix") + escaped + match.group("suffix") + text[match.end():]


def clean_notes(text):
    text = re.sub(r"<!--.*?-->", "", text, flags=re.DOTALL)
    lines = [line.rstrip() for line in text.strip().splitlines()]
    return "\n".join(lines).strip()


def unreleased_notes(changelog_text):
    matches = list(re.finditer(r"(?m)^## Unreleased\s*$", changelog_text))
    if len(matches) != 1:
        raise ValueError("Changelog must have exactly one '## Unreleased' section")
    start = matches[0].end()
    next_section = re.search(r"(?m)^## \S.*$", changelog_text[start:])
    end = start + next_section.start() if next_section else len(changelog_text)
    notes = clean_notes(changelog_text[start:end])
    if not notes or notes.lower() in {"tbd", "todo", "add release notes here"}:
        raise ValueError("Add user-facing release notes under '## Unreleased' first")
    return notes


def promote_changelog(changelog_text, version, notes):
    header = re.search(r"(?m)^## Unreleased\s*$", changelog_text)
    if not header:
        raise ValueError("Changelog has no '## Unreleased' section")
    existing_versions = re.findall(r"(?m)^## (\d+\.\d+(?:\.\d+)?)\s*$", changelog_text)
    if version in existing_versions:
        raise ValueError(f"Changelog already contains release {version}")
    next_header = re.search(r"(?m)^## \S.*$", changelog_text[header.end():])
    archive_start = header.end() + next_header.start() if next_header else len(changelog_text)
    prefix = changelog_text[:header.start()]
    archive = changelog_text[archive_start:].lstrip()
    blocks = ["## Unreleased", "", "<!-- Add user-facing changes here before the next release. -->", "", f"## {version}", "", notes]
    if archive:
        blocks.extend(["", archive])
    return prefix + "\n".join(blocks).rstrip() + "\n"


def validate_version_is_newer(version, template_text, changelog_text, meta_version=None):
    requested = version_key(version)
    current_note = read_vdf_value(template_text, "changenote")
    current_match = re.match(r"Version\s+(\d+\.\d+(?:\.\d+)?)\b", current_note)
    known = [m.group(1) for m in re.finditer(r"(?m)^## (\d+\.\d+(?:\.\d+)?)\s*$", changelog_text)]
    if current_match:
        known.append(current_match.group(1))
    if meta_version is not None:
        if not VERSION_RE.fullmatch(meta_version):
            raise ValueError("EnemyAlerter/meta.lua version must be numeric, for example 0.17")
        known.append(meta_version)
    if any(version_key(old) == requested for old in known):
        raise ValueError(f"Release {version} already exists in Workshop metadata, changelog, or meta.lua")
    if known and requested <= max(version_key(old) for old in known):
        raise ValueError(f"Release {version} must be newer than the latest recorded release {max(known, key=version_key)}")


def prepare_release(repo, version):
    repo = Path(repo).resolve()
    template_path = repo / "steam-workshop" / "ea-definition.vdf"
    changelog_path = repo / "steam-workshop" / "CHANGELOG.md"
    source_dir = repo / "EnemyAlerter"
    meta_path = source_dir / "meta.lua"
    preview_path = repo / "steam-workshop" / "JH-stop-rushing-1-enemy.jpg"
    template_text = template_path.read_text(encoding="utf-8")
    changelog_text = changelog_path.read_text(encoding="utf-8")
    if not meta_path.is_file():
        raise ValueError(f"Mod metadata file not found: {meta_path}")
    meta_text = meta_path.read_text(encoding="utf-8")
    meta_version = read_meta_version(meta_text)
    notes = unreleased_notes(changelog_text)
    validate_version_is_newer(version, template_text, changelog_text, meta_version)

    app_id = read_vdf_value(template_text, "appid")
    if app_id != EXPECTED_APP_ID:
        raise ValueError(f"Refusing unexpected Workshop app ID {app_id!r}; expected {EXPECTED_APP_ID}")
    workshop_id = read_vdf_value(template_text, "publishedfileid")
    if not workshop_id.isdigit() or workshop_id == "0":
        raise ValueError("Refusing to create a new Workshop item; set the existing numeric publishedfileid")
    if not preview_path.is_file():
        raise ValueError(f"Workshop preview image not found: {preview_path}")

    release_note = f"Version {version}\n{notes}"
    output = repo / ".release"
    output.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix=f"{version}-", dir=output))
    staged_mod = run_dir / "EnemyAlerter"
    staged_mod.mkdir()
    lua_files = sorted(path for path in source_dir.glob("*.lua") if path.name != "enemy_data.lua")
    if not lua_files:
        raise ValueError(f"No repository mod Lua files found in {source_dir}")
    for source in lua_files:
        if source.name == "meta.lua":
            (staged_mod / source.name).write_text(
                replace_meta_version(meta_text, version), encoding="utf-8"
            )
        else:
            shutil.copy2(source, staged_mod / source.name)
    shutil.copy2(preview_path, run_dir / preview_path.name)

    vdf_text = replace_vdf_value(template_text, "contentfolder", staged_mod)
    vdf_text = replace_vdf_value(vdf_text, "previewfile", run_dir / preview_path.name)
    vdf_text = replace_vdf_value(vdf_text, "changenote", release_note)
    vdf_path = run_dir / "ea-definition.vdf"
    vdf_path.write_text(vdf_text, encoding="utf-8")
    return {
        "repo": repo,
        "version": version,
        "notes": notes,
        "release_note": release_note,
        "workshop_id": workshop_id,
        "run_dir": run_dir,
        "staged_mod": staged_mod,
        "vdf_path": vdf_path,
        "lua_files": [path.name for path in lua_files],
        "template_text": template_text,
        "changelog_text": changelog_text,
        "meta_path": meta_path,
        "meta_text": meta_text,
    }


def resolve_steamcmd(explicit_path=None):
    candidate = explicit_path or os.environ.get("STEAMCMD") or shutil.which("steamcmd.sh") or shutil.which("steamcmd")
    if not candidate:
        raise RuntimeError("SteamCMD not found; pass --steamcmd /path/to/steamcmd.sh or set STEAMCMD")
    path = Path(candidate).expanduser().resolve()
    if not path.is_file():
        raise RuntimeError(f"SteamCMD executable not found: {path}")
    return path


def release(*, repo=REPO, version, publish=False, account=None, steamcmd=None):
    """Prepare a release; upload and promote notes only with explicit publish=True."""
    prepared = prepare_release(repo, version)
    summary = {
        "version": version,
        "workshop_id": prepared["workshop_id"],
        "run_dir": str(prepared["run_dir"]),
        "vdf_path": str(prepared["vdf_path"]),
        "staged_mod": str(prepared["staged_mod"]),
        "lua_files": prepared["lua_files"],
        "release_note": prepared["release_note"],
        "uploaded": False,
    }
    if not publish:
        return summary

    account = (account or os.environ.get("STEAM_ACCOUNT", "")).strip()
    if not account:
        raise RuntimeError("Steam account required via --account or STEAM_ACCOUNT")
    steamcmd_path = resolve_steamcmd(steamcmd)
    command = [
        str(steamcmd_path),
        "+login", account,
        "+workshop_build_item", str(prepared["vdf_path"]),
        "+quit",
    ]
    subprocess.run(command, cwd=str(prepared["run_dir"]), check=True)

    uploaded_vdf = prepared["vdf_path"].read_text(encoding="utf-8")
    uploaded_id = read_vdf_value(uploaded_vdf, "publishedfileid")
    if uploaded_id != prepared["workshop_id"]:
        raise RuntimeError(
            f"Workshop ID changed during upload ({prepared['workshop_id']} to {uploaded_id}); "
            "tracked metadata was not updated"
        )

    repo = prepared["repo"]
    template_path = repo / "steam-workshop" / "ea-definition.vdf"
    changelog_path = repo / "steam-workshop" / "CHANGELOG.md"
    updated_template = replace_vdf_value(
        prepared["template_text"], "changenote", prepared["release_note"]
    )
    updated_changelog = promote_changelog(
        prepared["changelog_text"], version, prepared["notes"]
    )
    updated_meta = replace_meta_version(prepared["meta_text"], version)
    template_path.write_text(updated_template, encoding="utf-8")
    changelog_path.write_text(updated_changelog, encoding="utf-8")
    prepared["meta_path"].write_text(updated_meta, encoding="utf-8")
    summary["uploaded"] = True
    return summary


def cli(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--version", required=True, help="New mod release version, for example 0.17")
    parser.add_argument("--publish", action="store_true", help="Upload to Workshop; without this flag only prepare a dry run")
    parser.add_argument("--account", help="Steam account name (default: STEAM_ACCOUNT)")
    parser.add_argument("--steamcmd", help="SteamCMD executable (default: STEAMCMD or PATH)")
    args = parser.parse_args(argv)
    try:
        summary = release(
            version=args.version,
            publish=args.publish,
            account=args.account,
            steamcmd=args.steamcmd,
        )
    except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError) as exc:
        print(f"Workshop release failed: {exc}", file=sys.stderr)
        return 1
    if summary["uploaded"]:
        print(f"Updated Workshop item {summary['workshop_id']} with release {summary['version']}.")
        print(f"Item page: https://steamcommunity.com/sharedfiles/filedetails/?id={summary['workshop_id']}")
        print("Workshop changenote, steam-workshop/CHANGELOG.md, and EnemyAlerter/meta.lua were updated after upload.")
    else:
        print(f"Dry run prepared for Workshop item {summary['workshop_id']} (version {summary['version']}).")
        print(f"Staged {len(summary['lua_files'])} Lua files at {summary['staged_mod']} with meta.lua version {summary['version']}.")
        print(f"Generated VDF: {summary['vdf_path']}")
        print("No upload or tracked-file change. Review the staged mod and VDF before using --publish.")
    return 0


if __name__ == "__main__":
    raise SystemExit(cli())
