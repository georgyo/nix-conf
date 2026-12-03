# Update every source to the newest commit of its branch, regenerate
# composer.lock against the new trees, and refresh the Composer FOD hash.
#
# Usage: nix run .#update [-- [--no-flake-update] [--keep-lock] [input ...]]
#   input ...           only update these flake inputs (default: all)
#   --no-flake-update   skip `nix flake update` (e.g. after editing inputs)
#   --keep-lock         don't run `composer update`; only re-pin the FOD hash
#
# Environment: ALLOW_ADVISORIES=1 turns Composer security advisories into a
# warning instead of a failure.

flake_update=1
composer_update=1
inputs=()
for arg in "$@"; do
  case "$arg" in
    --no-flake-update) flake_update=0 ;;
    --keep-lock) composer_update=0 ;;
    -h | --help)
      echo "usage: nix run .#update [-- [--no-flake-update] [--keep-lock] [input ...]]"
      exit 0
      ;;
    *) inputs+=("$arg") ;;
  esac
done

# The flake directory: the nearest ancestor of $PWD with flake.nix and
# composer/. Not the git toplevel, since this flake may live in a
# subdirectory of another repository (nix-conf).
root="$(pwd -P)"
while [[ "$root" != / && ! (-f "$root/flake.nix" && -f "$root/composer/composer.local.json") ]]; do
  root="$(dirname "$root")"
done
if [[ "$root" == / ]]; then
  echo "Run this from inside the nycr-wiki flake directory." >&2
  exit 1
fi
cd "$root"

nixf=(nix --extra-experimental-features 'nix-command flakes')
log() { printf '\n\033[1;34m== %s ==\033[0m\n' "$*"; }

if [[ "$flake_update" == 1 ]]; then
  log "Updating flake inputs"
  "${nixf[@]}" flake update "${inputs[@]}"
fi

if [[ "$composer_update" == 1 ]]; then
  log "Regenerating composer.lock"
  src="$("${nixf[@]}" build --no-link --print-out-paths .#composerSource)"
  work="$(mktemp -d)"
  trap 'chmod -R u+w "$work" 2>/dev/null; rm -rf "$work"' EXIT
  cp -r "$src/." "$work/"
  chmod -R u+w "$work"
  # Start from the committed lock so unrelated packages only move if needed.
  cp composer/composer.lock "$work/composer.lock"
  if [[ "$(tr -d '[:space:]' < "$work/composer.lock")" == '{"packages":[],"packages-dev":[]}' ]]; then
    rm "$work/composer.lock"
  fi
  export COMPOSER_HOME="$work/.composer-home" COMPOSER_NO_INTERACTION=1
  (
    cd "$work"
    # wikimedia/composer-merge-plugin only merges composer.local.json (and
    # the composer.json files it includes) once the plugin is installed and
    # active. Pass 1 installs it; pass 2 resolves the full merged graph.
    # Pass 1 prefers installing from the committed lock, so the merged
    # packages stay in the graph; it falls back to an update if the lock
    # no longer fits the new core.
    if [[ -f composer.lock ]]; then
      composer install --no-dev --no-autoloader --no-scripts --no-progress ||
        composer update --no-dev --no-autoloader --no-scripts --no-progress --with-all-dependencies
    else
      composer update --no-dev --no-autoloader --no-scripts --no-progress --with-all-dependencies
    fi
    composer update --no-dev --no-autoloader --no-scripts --no-progress --with-all-dependencies
    if ! grep -q '"name": "mediawiki/semantic-media-wiki"' composer.lock; then
      echo "composer.lock does not contain composer.local.json requirements; merge plugin inactive?" >&2
      exit 1
    fi
  )
  cp "$work/composer.lock" composer/composer.lock
  log "Composer security audit"
  if ! (cd "$work" && composer audit --locked --no-dev --abandoned=report --format=table); then
    audit_failed=1
  fi
fi

log "Computing Composer FOD hash"
fake='sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA='
old="$(cat composer/vendor-hash.txt)"
echo "$fake" > composer/vendor-hash.txt
set +e
out="$("${nixf[@]}" build --no-link .#composerDeps 2>&1)"
set -e
new="$(printf '%s\n' "$out" | sed -nE 's/^[[:space:]]*got:[[:space:]]*(sha256-[A-Za-z0-9+/=]+).*/\1/p' | tail -1)"
if [[ -z "$new" ]]; then
  echo "$old" > composer/vendor-hash.txt
  printf '%s\n' "$out" >&2
  echo "Could not determine the Composer FOD hash (output above)." >&2
  exit 1
fi
echo "$new" > composer/vendor-hash.txt
echo "vendor hash: $old -> $new"

if [[ "$composer_update" == 1 ]]; then
  # Record the composer.json contents composer.lock was resolved against.
  # The tree refuses to build when the sources no longer match this.
  log "Recording composer.json fingerprints"
  cat "$("${nixf[@]}" build --no-link --print-out-paths .#composerFingerprint)" > composer/sources.sha256
fi

log "Building the MediaWiki tree"
"${nixf[@]}" build --print-out-paths .#mediawiki

# If this flake is an input of a flake further up the same repository
# (nix-conf), that flake's flake.lock pins our inputs too. Re-lock it so it
# picks up the revisions just written to our flake.lock.
parent_lock=""
top="$(git rev-parse --show-toplevel 2>/dev/null || true)"
dir="$root"
while [[ -n "$top" && "$dir" != "$top" && "$dir" != / ]]; do
  dir="$(dirname "$dir")"
  [[ -f "$dir/flake.lock" ]] || continue
  rel="./${root#"$dir"/}"
  name="$(jq -r --arg p "$rel" '.nodes as $n | .nodes.root.inputs | to_entries[]
    | select((.value | type) == "string" and $n[.value].original.path == $p) | .key' "$dir/flake.lock" | head -1)"
  if [[ -n "$name" ]]; then
    log "Re-locking input '$name' of $dir"
    (cd "$dir" && "${nixf[@]}" flake update "$name")
    parent_lock="$dir/flake.lock"
    break
  fi
done

log "Summary"
git --no-pager diff --stat -- flake.lock composer/ ${parent_lock:+"$parent_lock"} || true
grep -o "'MW_VERSION', '[^']*'" "$("${nixf[@]}" build --no-link --print-out-paths .#mediawiki)/includes/Defines.php" || true

if [[ "${audit_failed:-0}" == 1 ]]; then
  if [[ "${ALLOW_ADVISORIES:-0}" == 1 ]]; then
    echo "WARNING: Composer reported security advisories (ALLOW_ADVISORIES=1)." >&2
  else
    echo "Composer reported security advisories; the update is staged but review before committing." >&2
    exit 2
  fi
fi

cat <<'EOF'

Next steps: review `git diff`, run `nix flake check` and `nix run .#smoke-test`,
commit, and then deploy. Remember to run `php maintenance/run.php update`
on the live wiki after deploying.
EOF
