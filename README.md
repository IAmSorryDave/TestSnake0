# SnakeOil
Your Production Grade Python Pipeline. Humans Optional.

## Issue-driven feature branches

Opening an issue creates its feature branch; newly created sub-issue branches include their parent issue number so deleting an issue can remove its entire branch subtree and closing it can roll it up even if GitHub's parent link is unavailable. Existing branches created before this naming convention are not migrated automatically. Closing an issue merges its descendants' branches upward, closes each descendant issue after its branch is merged, and deletes each rolled-up branch. Closing the root feature issue rolls up the full subtree and merges the root branch into `development`, regardless of header status, then deletes the root branch. When the root feature's `specification/features/<root-branch>/header.yaml` has `feature.status: closed`, closing any issue in that feature also rolls up the full subtree, merges the root branch into `development`, and deletes it. Branches are deleted only after required merges succeed; conflicting or unavailable merges fail the workflow without deleting the branch whose merge failed.
