# Branch Development Workflow

## 1. Branch purpose

Use a focused branch for one coherent objective. Branches may be feature, maintenance, integration, architecture or experimental work. Avoid mixing unrelated changes merely because they touch nearby files.

## 2. Start a branch

1. Inspect `git status`; do not overwrite or discard existing user work.
2. Identify the base branch and record its commit (`git rev-parse HEAD`) when available.
3. Read root `AGENTS.md`, project navigation and only the relevant module docs/instructions.
4. Create a branch using the repository's established naming convention. Do not rename existing branches without approval.
5. Create `docs/development/branches/<branch-slug>/README.md` and `worklog.md`.
6. Copy `templates/change-record.md` into the branch directory as `change-record.md`.
7. Complete `checklists/branch-start.md`.
8. Record the baseline behavior, intended scope, excluded scope and validation plan before substantial edits.

## 3. Develop and record

1. Inspect source-of-truth files and their callers before editing.
2. Make one coherent implementation step.
3. Run targeted validation as early as possible.
4. Decide documentation impact and update module/central docs in the same workstream.
5. Add a branch-local commit record for each meaningful commit/change unit using `templates/commit-record.md`.
6. Update `worklog.md` with date, change/commit record, result and remaining work.
7. Run `checklists/commit.md` before each commit and `checklists/development.md` at suitable checkpoints.
8. Keep generated artifacts and unrelated local state out of Git.

## 4. Branch-local documentation layout

```text
docs/development/branches/<branch-slug>/
├── README.md
├── change-record.md
├── worklog.md
├── commits/
│   ├── 0001-short-topic.md
│   └── 0002-another-topic.md
└── evidence/                 # optional, only small and reviewable evidence
```

Use a zero-padded sequence per branch. The record filename is a stable branch-local identifier, not a Git hash. Record the exact commit subject. If a commit hash is known after the commit, it may be added, but the record must not require a self-referential hash.

For tiny typo/format-only commits, group them in `worklog.md` instead of creating noisy individual files. Do not omit records for meaningful behavioral or interface changes.

## 5. Validation

Use the narrowest relevant checks first, then integration checks. Examples already used by this repository include shell syntax checks, `./build.sh --status`, payload validation and loop-device installer tests. Confirm exact current commands in the relevant module and central guide before running them.

For installer/storage changes:
- start with read-only inspection;
- use loop devices or a VM before physical media;
- do not bypass confirmation tokens or destructive-operation guards;
- record the test target and whether any real disk was touched.

Record exact commands, exit codes and meaningful results. If a test is not possible, state why and mark it `Not tested`.

## 6. Prepare for review and merge

1. Run `git diff --check`, inspect `git status --short` and review the complete diff.
2. Complete `checklists/review.md`.
3. Confirm branch docs and commit records are included.
4. Update central docs only for current supported behavior; do not copy the branch worklog into the architecture guide.
5. Update `current-state.md` only when the current implementation or evidence state changed.
6. Add/update an ADR for a durable architecture decision.
7. Add a milestone only for a meaningful project stage, not for every branch or patch.
8. Complete `checklists/merge.md` and decide whether branch history should be retained.

## 7. After merge or rejection

- Retain merged branch records as historical development context when useful.
- Do not treat branch records as current operator instructions.
- For rejected experiments, preserve concise findings when they prevent repeated work; otherwise the branch record may remain only in the branch or patch archive.
- If a branch is rebased or renamed, update its branch metadata and slug references.
- Never delete historical records simply to make the current docs look shorter.

## 8. Agent patch handoff

The preferred deliverable is a ZIP containing a root-level `PATCH-README.md`, `changes.patch` and `validation-report.md`. The patch itself must include all intended repository changes, including branch documentation at its canonical path. Generate paths from the repository root and verify applicability against a clean copy of the stated base with `patch --dry-run -p1`.
