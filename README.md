# SnakeOil
Your Production Grade Python Pipeline. Humans Optional.

## Issue-driven feature branches

Opening an issue creates its feature branch; newly created sub-issue branches include their parent issue number so deleting an issue can remove its entire branch subtree. Existing branches created before this naming convention are not migrated automatically. Closing an issue merges its child branches upward. When the root feature's `specification/features/<root-branch>/header.yaml` has `feature.status: closed`, closing any issue in that feature also rolls up the full subtree and merges the root branch into `development`. Conflicting or unavailable merges fail the workflow rather than deleting branches.
