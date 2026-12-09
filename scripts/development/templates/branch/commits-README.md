# Commit records

Store one record for each meaningful commit in this branch. Generate records with:

```bash
scripts/development/create-commit-record.sh "Concise commit title"
```

Create the record after making the change and before committing. Complete its purpose, implementation summary, validation results, documentation impact, and limitations; then commit the record with the change it describes.

Do not create separate records for trivial formatting, typo-only, or mechanical changes that do not alter behavior or project understanding. Mention such changes in the work log when useful.

The record is created before the commit, so its final commit hash is not known yet. Add the final hash after the commit, or cross-reference it from the work log.
