# Switch every release-branch input to a new MediaWiki release branch, then
# run the full update.
#
# Usage: nix run .#set-branch -- REL1_46
#
# Off-branch inputs (listed in offBranchInputs in flake.nix) are left alone.

if [[ $# -lt 1 || ! "$1" =~ ^REL[0-9]+_[0-9]+$ ]]; then
  echo "usage: nix run .#set-branch -- REL1_NN" >&2
  exit 1
fi
new="$1"
shift

# The flake directory, not the git toplevel (see update.sh).
root="$(pwd -P)"
while [[ "$root" != / && ! (-f "$root/flake.nix" && -f "$root/composer/composer.local.json") ]]; do
  root="$(dirname "$root")"
done
if [[ "$root" == / ]]; then
  echo "Run this from inside the nycr-wiki flake directory." >&2
  exit 1
fi
cd "$root"

old="$(sed -nE 's#.*mediawiki/core\?ref=(REL[0-9]+_[0-9]+).*#\1#p' flake.nix | head -1)"
if [[ -z "$old" ]]; then
  echo "Could not find the current release branch in flake.nix." >&2
  exit 1
fi
echo "Release branch: $old -> $new"

# Check that the new branch exists for every input that will be switched.
missing=0
while read -r url; do
  repo="${url%%\?*}"
  repo="${repo#git+}"
  if ! git ls-remote --exit-code --heads "$repo" "$new" >/dev/null; then
    echo "  $repo has no branch $new" >&2
    missing=1
  fi
done < <(grep -oE "git\+https://gerrit\.wikimedia\.org/[^\"]*ref=${old}[^\"]*" flake.nix)
if [[ "$missing" == 1 && "${FORCE:-0}" != 1 ]]; then
  echo "Some inputs lack $new. Pin or drop them first, or re-run with FORCE=1." >&2
  exit 1
fi

# Only gerrit inputs on the old branch are rewritten; off-branch inputs keep
# their refs.
sed -i -E "/gerrit\.wikimedia\.org/ s#ref=$old([&\"])#ref=$new\1#" flake.nix
sed -i -E "s#tracks the release branch $old#tracks the release branch $new#; s#\`ref=$old\`#\`ref=$new\`#" flake.nix

exec nix --extra-experimental-features "nix-command flakes" run .#update -- "$@"
