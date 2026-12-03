# Smoke test: install a throwaway SQLite wiki against the built tree, load the
# same extensions and skins as production, and exercise maintenance scripts,
# the parser and the web entry points.
#
# Usage: nix run .#smoke-test [-- [--all] [--keep] [TREE]]
#   TREE    a built tree (default: `nix build .#mediawiki`)
#   --all   additionally try loading every other extension/skin in the tree,
#           one at a time, and report which ones fail to load
#   --keep  keep the temporary directory
#
# The LocalSettings.php used here is generated from scratch by install.php.
# It is NOT the production file and contains only throwaway values.

all=0
keep=0
tree=""
for arg in "$@"; do
  case "$arg" in
    --all) all=1 ;;
    --keep) keep=1 ;;
    *) tree="$arg" ;;
  esac
done

if [[ -z "$tree" ]]; then
  tree="$(nix --extra-experimental-features 'nix-command flakes' build --no-link --print-out-paths .#mediawiki)"
fi
echo "tree: $tree"

t="$(mktemp -d /tmp/nycr-wiki-smoke.XXXXXX)"
if [[ "$keep" == 0 ]]; then
  trap 'kill "${server_pid:-}" 2>/dev/null || true; rm -rf "$t"' EXIT
else
  trap 'kill "${server_pid:-}" 2>/dev/null || true; echo "kept $t"' EXIT
fi
mkdir -p "$t/db" "$t/images" "$t/cache" "$t/tmp"

# Production extension and skin set (wfLoadExtension/wfLoadSkin lines in the
# live LocalSettings.php, in the same order).
prod_extensions=(
  WikiEditor VisualEditor CodeEditor CodeMirror
  SemanticMediaWiki SemanticResultFormats PageForms Maps Mermaid
  SyntaxHighlight_GeSHi IPInfo CheckUser PluggableAuth EmailAuthorization
  SpamBlacklist ConfirmEdit ConfirmEdit/Turnstile Nuke AntiSpoof
  TitleBlacklist TemplateStyles Scribunto UserMerge MobileApp MobileFrontend
)
prod_skins=(Vector MinervaNeue)

export MW_CONFIG_FILE="$t/LocalSettings.php"
run() { php "$tree/maintenance/run.php" "$@"; }

fail=0
step() { printf '\n\033[1;34m== %s ==\033[0m\n' "$*"; }
check() {
  local name="$1"
  shift
  if "$@" >"$t/out" 2>&1; then
    echo "PASS $name"
  else
    echo "FAIL $name"
    sed 's/^/    /' "$t/out" | tail -40
    fail=1
  fi
}

step "install.php (sqlite)"
pass="$(head -c 18 /dev/urandom | base64 | tr -d '/+=')Aa1!"
run install \
  --dbtype=sqlite --dbpath="$t/db" --dbname=smoke \
  --server=http://127.0.0.1:8089 --scriptpath=/w \
  --confpath="$t" --pass="$pass" \
  --skins=Vector \
  "NYCR Smoke Test" "Admin" | tail -5

step "configure production extensions and skins"
{
  echo
  echo '# --- smoke test additions ---'
  echo "\$wgUploadDirectory = '$t/images';"
  echo "\$wgCacheDirectory = '$t/cache';"
  echo "\$wgTmpDirectory = '$t/tmp';"
  echo '$wgMainCacheType = CACHE_ACCEL;'
  echo '$wgEnableUploads = true;'
  echo '$wgArticlePath = "/wiki/$1";'
  echo '$wgScribuntoDefaultEngine = "luasandbox";'
  echo '$wgPluggableAuth_Config = [];'
  echo '$wgTurnstileSiteKey = "1x00000000000000000000AA";'
  echo '$wgTurnstileSecretKey = "1x0000000000000000000000000000000AA";'
  echo '$wgIPInfoGeoLite2Prefix = false;'
  for sk in "${prod_skins[@]}"; do
    # install.php --skins=Vector already loaded Vector.
    [[ "$sk" == Vector ]] || echo "wfLoadSkin( '$sk' );"
  done
  for e in "${prod_extensions[@]}"; do echo "wfLoadExtension( '$e' );"; done
  echo "\$wgDefaultSkin = 'vector';"
} >>"$t/LocalSettings.php"

step "update.php"
check update run update --quick

step "maintenance checks"
check version run Version
check showSiteStats run showSiteStats
check rebuildLocalisationCache run rebuildLocalisationCache --lang=en --force
run Version

step "loaded extensions (Special:Version via API)"
php "$tree/maintenance/run.php" eval <<'PHP' | tee "$t/loaded"
$r = MediaWiki\Registration\ExtensionRegistry::getInstance()->getAllThings();
ksort( $r );
foreach ( $r as $name => $info ) { echo $info['type'] . "\t" . $name . "\t" . ( $info['version'] ?? '' ) . "\n"; }
PHP

step "parser: SMW, Scribunto, SyntaxHighlight, TemplateStyles"
cat >"$t/page.wiki" <<'WIKI'
[[Has number::42]] {{#ask: [[Has number::42]] |format=count}}
{{#invoke:Smoke|hello}}
<syntaxhighlight lang="php">echo 1;</syntaxhighlight>
WIKI
printf 'local p = {}\nfunction p.hello() return "lua-ok" end\nreturn p\n' >"$t/mod.lua"
check edit-module run edit --summary smoke Module:Smoke <"$t/mod.lua"
check edit-page run edit --summary smoke Smoke <"$t/page.wiki"
run runJobs --quiet >/dev/null 2>&1 || true
run parse --title Smoke <"$t/page.wiki" >"$t/parsed.html" 2>&1 || true
for needle in lua-ok mw-highlight; do
  if grep -q "$needle" "$t/parsed.html"; then echo "PASS parse:$needle"; else
    echo "FAIL parse:$needle"
    fail=1
  fi
done
# Parser functions must be expanded, not echoed back as wikitext.
for fn in '#ask' '#invoke'; do
  if grep -q "{{$fn" "$t/parsed.html"; then
    echo "FAIL parse:$fn not expanded"
    fail=1
  else echo "PASS parse:$fn expanded"; fi
done

step "web entry points (php -S)"
mkdir -p "$t/docroot"
ln -s "$tree" "$t/docroot/w"
cat >"$t/router.php" <<'PHP'
<?php
$uri = parse_url( $_SERVER['REQUEST_URI'], PHP_URL_PATH );
if ( preg_match( '#^/wiki/#', $uri ) ) {
	$_SERVER['SCRIPT_NAME'] = '/w/index.php';
	chdir( $_SERVER['DOCUMENT_ROOT'] . '/w' );
	require 'index.php';
	return true;
}
return false;
PHP
php -S 127.0.0.1:8089 -t "$t/docroot" "$t/router.php" >"$t/server.log" 2>&1 &
server_pid=$!
sleep 2
for url in \
  "/wiki/Smoke" \
  "/wiki/Special:Version" \
  "/w/api.php?action=query&meta=siteinfo&format=json" \
  "/w/load.php?modules=startup&only=scripts" \
  "/w/rest.php/v1/page/Smoke" \
  "/wiki/Smoke?useskin=minerva"; do
  code="$(php -r '
    $c = stream_context_create(["http" => ["ignore_errors" => true, "timeout" => 60]]);
    $b = @file_get_contents($argv[1], false, $c);
    preg_match("#HTTP/\S+ (\d+)#", $http_response_header[0] ?? "", $m);
    echo ($m[1] ?? "000"), " ", strlen((string)$b), "\n";' "http://127.0.0.1:8089$url")"
  if [[ "$code" == 200* ]]; then echo "PASS GET $url ($code)"; else
    echo "FAIL GET $url ($code)"
    fail=1
  fi
done
kill "$server_pid" 2>/dev/null || true
if grep -Eiq "fatal|exception" "$t/server.log"; then
  echo "server log mentions errors:"
  grep -Ei "fatal|exception" "$t/server.log" | head -20
fi

if [[ "$all" == 1 ]]; then
  step "loading every other extension/skin individually"
  cp "$t/LocalSettings.php" "$t/LocalSettings.base.php"
  for dir in "$tree"/extensions/*/ "$tree"/skins/*/; do
    name="$(basename "$dir")"
    kind="$(basename "$(dirname "$dir")")"
    if [[ "$kind" == extensions ]]; then
      [[ -f "$dir/extension.json" ]] || {
        echo "SKIP $kind/$name (no extension.json)"
        continue
      }
      grep -qx "wfLoadExtension( '$name' );" "$t/LocalSettings.base.php" && continue
      line="wfLoadExtension( '$name' );"
    else
      [[ -f "$dir/skin.json" ]] || {
        echo "SKIP $kind/$name (no skin.json)"
        continue
      }
      line="wfLoadSkin( '$name' );"
    fi
    cp "$t/LocalSettings.base.php" "$t/LocalSettings.php"
    echo "$line" >>"$t/LocalSettings.php"
    if run Version >"$t/out" 2>&1; then echo "LOADS $kind/$name"; else
      echo "BROKEN $kind/$name: $(grep -m1 -Ei 'error|exception|fatal' "$t/out" | cut -c1-200)"
    fi
  done
  cp "$t/LocalSettings.base.php" "$t/LocalSettings.php"
fi

echo
if [[ "$fail" == 0 ]]; then echo "SMOKE TEST PASSED"; else
  echo "SMOKE TEST FAILED"
  exit 1
fi
