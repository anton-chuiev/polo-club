# Complete Action

There is no CI yet — "green" means the local checks below pass.

1. Run local checks and stop if anything fails:
   - `xcodebuild test -scheme PoloKit`, run from `Packages/PoloKit` (the project-level PoloKit scheme has no test action)
   - `xcodebuild test` for the `PoloMember` and `PoloGuard` schemes with `-skip-testing:<App>UITests` until feature 14 adds real UI tests (iPhone 17 Pro Max, iOS 26.2 simulator; iPhone SE iOS 18.6 for the no-glass fallback)
2. Stage and commit remaining changes on the feature branch. Split into several commits if needed. Ask before committing.
3. Reset current-feature.md on the feature branch:
   - Change H1 back to `# Current Feature`
   - Clear Goals and Notes sections (keep placeholder comments)
   - Add feature summary to the END of History
4. Commit the reset: `chore: reset current-feature.md after completing [feature]`
5. Push the branch and open a PR into main (`gh pr create`)
6. Merge the PR on GitHub (`gh pr merge --merge --delete-branch`), which also deletes the remote branch
7. Switch to main, pull, and delete the local feature branch
