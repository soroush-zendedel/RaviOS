# Patch Review Checklist

- [ ] Patch scope matches the change record.
- [ ] Source changes preserve unrelated behavior and existing safety checks.
- [ ] Relevant source-of-truth files and callers reviewed.
- [ ] All changed paths are relative to repository root.
- [ ] Branch-local documentation is included in the patch.
- [ ] Required module and central docs are included.
- [ ] Markdown links and referenced paths checked.
- [ ] Shell syntax/config/manifest checks run where applicable.
- [ ] Validation report distinguishes passed, failed and not-run checks.
- [ ] No secrets, local machine state, caches or unnecessary image archives.
- [ ] Patch applies with `patch --dry-run -p1` to a clean copy of the stated base.
- [ ] Limitations and rollback concerns are explicit.
