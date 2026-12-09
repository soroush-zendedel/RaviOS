# Agent Development Protocol

## 1. Task intake

An agent may begin implementation only after receiving a task specification with:

- a unique task ID and concise title;
- the repository and exact base commit (full SHA preferred);
- objective, context, and observable acceptance criteria;
- included and excluded scope;
- constraints, interfaces, security requirements, and compatibility expectations;
- required validation and expected evidence;
- documentation expectations and delivery destination.

If a missing detail could change architecture, security, data compatibility, or the scope of the work, stop and ask the task owner. For minor ambiguity, state a conservative assumption in the branch record before proceeding.

## 2. Context and planning

1. Confirm repository root, current branch, and clean working tree.
2. Read root agent instructions and only the documentation relevant to the task.
3. Inspect current implementation before proposing changes; prefer existing project patterns.
4. Record the problem, intended change, affected components, risks, rollback, and validation plan in the branch documentation.
5. Do not silently broaden the task or perform unrelated cleanup.

## 3. Implementation rules

- Work on a dedicated branch created from the specified base commit.
- Preserve existing architecture and public interfaces unless the task explicitly authorizes a change.
- Keep changes minimal, cohesive, reviewable, and reversible.
- Do not modify generated artifacts, build outputs, images, caches, or local state unless explicitly required.
- Do not add host or target dependencies without documenting their purpose, footprint, license, and impact.
- Do not place development-only tools in the RaviOS root filesystem or runtime.
- Do not commit secrets, credentials, tokens, private keys, or user-specific local configuration.
- Do not rewrite unrelated history or force-push unless explicitly authorized.
- For architecture/security/interface changes, document the decision and identify whether an ADR is required.

## 4. Validation and evidence

Validation is proportional to the change. Use the narrowest meaningful checks first, then broader checks required by the task.

Record exact commands/procedures and actual outcomes separately for:

- syntax/static checks;
- unit or component tests;
- Buildroot/build validation;
- runtime validation;
- hardware validation;
- security or compatibility checks, when applicable.

Use only these outcome labels: `Passed`, `Failed`, `Blocked`, `Not run`, or `Not applicable`. Include concise evidence (log path, output excerpt, test report, or reproduction steps). A successful syntax check is not evidence of a successful build or runtime test.

If a test cannot be run, explain why and identify the residual risk. Never change a failed or unrun result to Passed for presentation purposes.

## 5. Documentation and commits

- Keep the branch README, change record, and worklog current.
- Update module README files when behavior, configuration, interfaces, dependencies, or operations change.
- Update canonical documentation only for verified facts; distinguish intended behavior from implemented behavior.
- Update `docs/status/current-state.md` only when the current project state materially changes and the claim is verified.
- Use `scripts/development/create-commit-record.sh` for each meaningful commit. Complete the record before committing it with the change.
- Keep commits coherent and use descriptive commit messages.

## 6. Completion gate

Before packaging, confirm:

- all acceptance criteria have an explicit status;
- no out-of-scope changes remain;
- all intended changes are committed and the working tree is clean;
- branch documentation and meaningful commit records are complete;
- validation results and limitations are truthful;
- no secrets or unrelated generated files are included;
- the patch archive can be validated against the declared base commit.

If any item is not satisfied, report it as incomplete instead of presenting the task as finished.
