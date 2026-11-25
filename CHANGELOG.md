# Changelog

All notable changes to this project will be documented in this file.

## [0.0.8] - 2026-11-25

### Fixed
- `git_rsync:update_local_cache` now skips `git fetch` when the remote branch tip
  (`git ls-remote`) already matches the working copy's `HEAD`. Re-fetching a tip the
  shallow cache already has could take a dozen or more HTTP requests in a burst, and
  AWS CodeCommit rejected it with HTTP 429, so deploying with no new commits failed every time.

## [0.0.7] - 2026-03-31

### Changed
- Removed redundant `git reset --hard` after `git checkout -B`.
- Replaced `git rev-list --max-count=1` with `git rev-parse HEAD` for revision detection.
- Extracted repeated `fetch` calls into local variables for readability.
- Simplified `git fetch` + `git checkout -B` to `git fetch` + `git reset --hard FETCH_HEAD`.
- Cleaned up rsync options concatenation using splat expansion.
