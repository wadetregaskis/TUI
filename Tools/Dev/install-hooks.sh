#!/usr/bin/env bash
# Configures git's repo-relative core.hooksPath to Tools/Dev/hooks so pre-push
# checks stay version-controlled and survive moving or renaming the checkout.

set -euo pipefail

REPO="$(git rev-parse --show-toplevel)"
cd "$REPO"

chmod +x Tools/Dev/preflight.py Tools/Dev/hooks/pre-push Tools/Dev/install-hooks.sh
git config --local core.hooksPath Tools/Dev/hooks

echo "Installed repo-relative git hooks: core.hooksPath = $(git config --local core.hooksPath)"
echo "Bypass a single push when necessary with: TUI_SKIP_PREPUSH=1 git push"
