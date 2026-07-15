#!/usr/bin/env bash
# install-into-repo.sh — vendor shared Sonar CE scripts into a project.
#
# Usage (from any machine with ai-standards installed):
#   ~/.config/ai-standards/scripts/sonar/install-into-repo.sh /path/to/repo
#   ~/.config/ai-standards/scripts/sonar/install-into-repo.sh   # current dir
#
# Copies:
#   scripts/sonar/sonar-ephemeral.sh
#   scripts/sonar/publish-sonar-pr-artifacts.sh
#   scripts/sonar/VERSION
# and prints the workflow snippet path.
set -euo pipefail

SRC="$(cd "$(dirname "$0")" && pwd)"
DEST_ROOT="${1:-$PWD}"
DEST="$DEST_ROOT/scripts/sonar"

if [ ! -f "$SRC/sonar-ephemeral.sh" ]; then
  echo "✘ source scripts not found in $SRC" >&2
  exit 1
fi
if [ ! -d "$DEST_ROOT" ]; then
  echo "✘ destination repo not found: $DEST_ROOT" >&2
  exit 1
fi

mkdir -p "$DEST"
cp -f "$SRC/sonar-ephemeral.sh" "$DEST/"
cp -f "$SRC/publish-sonar-pr-artifacts.sh" "$DEST/"
chmod +x "$DEST/sonar-ephemeral.sh" "$DEST/publish-sonar-pr-artifacts.sh"

# Track provenance so agents know not to hand-edit forever.
VERSION="$(git -C "$(cd "$SRC/../.." && pwd)" rev-parse --short HEAD 2>/dev/null || echo unknown)"
DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
cat >"$DEST/VERSION" <<EOF
source=ai-standards
path=scripts/sonar
commit=$VERSION
installed_at=$DATE
# Re-sync: ~/.config/ai-standards/scripts/sonar/install-into-repo.sh $DEST_ROOT
EOF

# Compatibility wrappers (old names used by early md-converter drafts)
if [ -d "$DEST_ROOT/scripts" ]; then
  cat >"$DEST_ROOT/scripts/sonar-ephemeral.sh" <<'EOF'
#!/usr/bin/env bash
# Compatibility wrapper — prefer scripts/sonar/sonar-ephemeral.sh
exec "$(cd "$(dirname "$0")" && pwd)/sonar/sonar-ephemeral.sh" "$@"
EOF
  cat >"$DEST_ROOT/scripts/post-sonar-pr-comment.sh" <<'EOF'
#!/usr/bin/env bash
# Compatibility wrapper — prefer scripts/sonar/publish-sonar-pr-artifacts.sh
exec "$(cd "$(dirname "$0")" && pwd)/sonar/publish-sonar-pr-artifacts.sh" "$@"
EOF
  chmod +x "$DEST_ROOT/scripts/sonar-ephemeral.sh" "$DEST_ROOT/scripts/post-sonar-pr-comment.sh"
fi

echo "✓ installed Sonar CE scripts into $DEST (ai-standards@$VERSION)"
echo "  snippet: $(cd "$SRC/../.." && pwd)/templates/gitea/ci-sonar-job.yml.snippet"
echo "  docs:    $(cd "$SRC/../.." && pwd)/ref/80-sonar-ce-ci.md"
