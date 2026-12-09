#!/usr/bin/env python3
"""Create and validate RaviOS agent-delivery ZIP archives."""
import argparse
import datetime as dt
import hashlib
import json
import os
import re
import subprocess
import sys
import tempfile
import zipfile
from pathlib import Path, PurePosixPath

SCHEMA_VERSION = 1
PROJECT = "RaviOS"
REQUIRED_MEMBERS = {
    "README.md",
    "manifest.json",
    "patches/changes.patch",
    "reports/validation.md",
}
MAX_MANIFEST_BYTES = 2 * 1024 * 1024


def fail(message, code=1):
    print("ERROR:", message, file=sys.stderr)
    raise SystemExit(code)


def run(args, cwd=None, check=True, capture=True):
    result = subprocess.run(
        args, cwd=cwd, text=True,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.PIPE if capture else None,
    )
    if check and result.returncode:
        detail = (result.stderr or result.stdout or "").strip()
        fail("command failed: " + " ".join(map(str, args)) + ("\n" + detail if detail else ""))
    return result


def repo_root():
    return Path(run(["git", "rev-parse", "--show-toplevel"]).stdout.strip()).resolve()


def ensure_clean(root):
    status = run(["git", "status", "--porcelain", "--untracked-files=all"], cwd=root).stdout
    if status.strip():
        fail("working tree is not clean; commit intended changes and remove unrelated/untracked files first:\n" + status.rstrip())


def safe_member(name):
    path = PurePosixPath(name)
    return (not path.is_absolute() and ".." not in path.parts and "\\" not in name and name not in ("", "."))


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def changed_paths(root, base, head):
    raw = run(["git", "diff", "--name-only", "-z", "--find-renames", base + "..." + head], cwd=root).stdout
    return sorted({p for p in raw.split("\0") if p})


def create(args):
    root = repo_root()
    ensure_clean(root)
    branch = run(["git", "branch", "--show-current"], cwd=root).stdout.strip()
    if not branch:
        fail("detached HEAD is not supported; create/use a named task branch")
    head = run(["git", "rev-parse", "HEAD"], cwd=root).stdout.strip()
    base_arg = args.base_commit
    base = run(["git", "rev-parse", "--verify", base_arg + "^{commit}"], cwd=root).stdout.strip()
    if run(["git", "merge-base", "--is-ancestor", base, head], cwd=root, check=False).returncode != 0:
        fail("base commit is not an ancestor of HEAD")
    merge_base = run(["git", "merge-base", base, head], cwd=root).stdout.strip()
    if merge_base != base:
        fail("the supplied base is not the branch merge-base; supply the exact task base commit")
    if base == head:
        fail("branch contains no commits beyond the base commit")

    diff = run(["git", "diff", "--binary", "--full-index", "--find-renames", base + "..." + head], cwd=root).stdout
    patch = diff.encode("utf-8", "surrogateescape")
    if not patch:
        fail("no patch content found between base and HEAD")
    check = run(["git", "diff", "--check", base + "..." + head], cwd=root, check=False)
    if check.returncode:
        fail("patch has whitespace errors:\n" + (check.stdout + check.stderr).strip())

    paths = changed_paths(root, base, head)
    task_id = args.task_id or branch
    created = dt.datetime.now(dt.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")
    manifest = {
        "schema_version": SCHEMA_VERSION,
        "project": PROJECT,
        "task_id": task_id,
        "branch": branch,
        "base_commit": base,
        "head_commit": head,
        "created_at_utc": created,
        "patch_file": "patches/changes.patch",
        "patch_sha256": sha256(patch),
        "patch_bytes": len(patch),
        "changed_files": paths,
    }

    # Verify that the patch applies to a disposable worktree at the declared base.
    with tempfile.TemporaryDirectory(prefix="ravios-agent-patch-check-") as temp:
        temp_path = Path(temp) / "worktree"
        run(["git", "worktree", "add", "--quiet", "--detach", str(temp_path), base], cwd=root)
        try:
            proc = subprocess.run(["git", "apply", "--check", "--whitespace=error", "-"], cwd=temp_path,
                                  input=patch, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
            if proc.returncode:
                fail("patch does not apply to the declared base:\n" + proc.stderr.decode(errors="replace"))
        finally:
            run(["git", "worktree", "remove", "--force", str(temp_path)], cwd=root, check=False)

    readme = (
        "# RaviOS Agent Delivery\n\n"
        f"- Task: `{task_id}`\n- Branch: `{branch}`\n- Base: `{base}`\n- Head: `{head}`\n"
        f"- Created: `{created}`\n- Changed files: {len(paths)}\n\n"
        "Validate from a clean checkout at the exact base commit with:\n\n"
        "```bash\nscripts/development/validate-patch.sh /path/to/this-delivery.zip\n```\n\n"
        "This archive is a reviewable source patch, not proof of correctness or acceptance.\n"
    )
    validation = (
        "# Delivery generation checks\n\n"
        "- [x] Repository working tree was clean at generation time.\n"
        "- [x] Base commit is an ancestor and equals the branch merge-base.\n"
        "- [x] `git diff --check` passed for the generated change set.\n"
        "- [x] Patch was checked against a disposable worktree at the declared base.\n"
        "- [ ] Build/runtime/hardware tests: see branch records; not inferred by this packaging tool.\n\n"
        "Packaging checks do not replace code review or task-specific validation.\n"
    )

    output = Path(args.output).expanduser() if args.output else (
        root.parent / (root.name + "-agent-delivery-" + re.sub(r"[^A-Za-z0-9._-]+", "-", branch).strip("-")
                       + "-" + dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ") + ".zip")
    )
    output = output.resolve()
    if output == root or root in output.parents:
        fail("delivery archive must be outside the repository working tree")
    output.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as zf:
        zf.writestr("README.md", readme)
        zf.writestr("manifest.json", json.dumps(manifest, indent=2, ensure_ascii=False) + "\n")
        zf.writestr("patches/changes.patch", patch)
        zf.writestr("reports/validation.md", validation)
    print("Created delivery:", output)
    print("Branch:", branch)
    print("Base:", base)
    print("Head:", head)
    print("Changed files:", len(paths))
    print("Patch SHA-256:", manifest["patch_sha256"])


def validate(args):
    archive = Path(args.archive).expanduser().resolve()
    if not archive.is_file():
        fail("delivery archive does not exist: " + str(archive))
    try:
        with zipfile.ZipFile(archive, "r") as zf:
            infos = zf.infolist()
            names = [i.filename for i in infos]
            if len(names) != len(set(names)):
                fail("archive contains duplicate member names")
            if set(names) != REQUIRED_MEMBERS:
                fail("unexpected archive layout; expected exactly: " + ", ".join(sorted(REQUIRED_MEMBERS)))
            for info in infos:
                if not safe_member(info.filename) or info.is_dir():
                    fail("unsafe or unexpected archive member: " + info.filename)
                if (info.external_attr >> 16) & 0o170000 == 0o120000:
                    fail("symbolic links are not allowed in delivery archives")
            manifest_bytes = zf.read("manifest.json")
            if len(manifest_bytes) > MAX_MANIFEST_BYTES:
                fail("manifest is unexpectedly large")
            manifest = json.loads(manifest_bytes.decode("utf-8"))
            patch = zf.read("patches/changes.patch")
    except (zipfile.BadZipFile, KeyError, UnicodeDecodeError, json.JSONDecodeError) as exc:
        fail("invalid delivery archive: " + str(exc))

    required = ["schema_version", "project", "task_id", "branch", "base_commit", "head_commit",
                "created_at_utc", "patch_file", "patch_sha256", "patch_bytes", "changed_files"]
    missing = [key for key in required if key not in manifest]
    if missing:
        fail("manifest missing required fields: " + ", ".join(missing))
    if manifest["schema_version"] != SCHEMA_VERSION or manifest["project"] != PROJECT:
        fail("unsupported manifest schema or project")
    if manifest["patch_file"] != "patches/changes.patch":
        fail("manifest references an unexpected patch path")
    if not re.fullmatch(r"[0-9a-f]{40,64}", str(manifest["base_commit"])):
        fail("manifest base_commit is not a full Git object ID")
    if not re.fullmatch(r"[0-9a-f]{40,64}", str(manifest["head_commit"])):
        fail("manifest head_commit is not a full Git object ID")
    if manifest["patch_bytes"] != len(patch) or manifest["patch_sha256"] != sha256(patch):
        fail("patch size or SHA-256 does not match manifest")
    if not isinstance(manifest["changed_files"], list) or not all(isinstance(x, str) and x for x in manifest["changed_files"]):
        fail("manifest changed_files must be a list of paths")
    if len(manifest["changed_files"]) != len(set(manifest["changed_files"])):
        fail("manifest changed_files contains duplicate paths")
    for changed_path in manifest["changed_files"]:
        if not safe_member(changed_path):
            fail("manifest contains an unsafe changed path: " + changed_path)
    if not patch:
        fail("patch is empty")

    root = repo_root()
    ensure_clean(root)
    current = run(["git", "rev-parse", "HEAD"], cwd=root).stdout.strip()
    if current != manifest["base_commit"]:
        fail("current HEAD does not match delivery base_commit\nCurrent: " + current + "\nExpected: " + manifest["base_commit"])
    proc = subprocess.run(["git", "apply", "--check", "--whitespace=error", "-"], cwd=root,
                          input=patch, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if proc.returncode:
        fail("git apply --check failed:\n" + proc.stderr.decode(errors="replace"))
    print("VALID: delivery structure and manifest")
    print("VALID: patch SHA-256 and size")
    print("VALID: exact base commit match")
    print("VALID: git apply --check")
    print("Branch:", manifest["branch"])
    print("Changed files:", len(manifest["changed_files"]))
    print("No files were extracted, applied, or modified.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    p_create = sub.add_parser("create")
    p_create.add_argument("base_commit")
    p_create.add_argument("output", nargs="?")
    p_create.add_argument("--task-id")
    p_create.set_defaults(func=create)
    p_validate = sub.add_parser("validate")
    p_validate.add_argument("archive")
    p_validate.set_defaults(func=validate)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
