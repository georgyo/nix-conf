# Fixed-output derivation: everything Composer downloads.
#
# Runs `composer install --no-dev --no-autoloader` from the committed
# composer.lock. The output contains
#   vendor/                       third-party PHP libraries (+ Composer metadata)
#   extensions/<Name>/            extensions installed by Composer (SMW, Maps, ...)
# The autoloader is generated later, offline, in mediawiki.nix, because an
# optimized autoloader scans core and extension sources; keeping it out of
# the FOD means this hash depends only on composer.lock.
#
# The derivation name embeds a hash of composer.lock and composer.local.json,
# so editing either without refreshing composer/vendor-hash.txt produces a
# hash mismatch instead of silently reusing an old output.
{
  lib,
  stdenvNoCC,
  cacert,
  git,
  unzip,
  php,
  composerSource,
  hash,
}:
let
  inputsHash = builtins.substring 0 12 (
    builtins.hashString "sha256" (
      builtins.readFile ../composer/composer.lock + builtins.readFile ../composer/composer.local.json
    )
  );
in
stdenvNoCC.mkDerivation {
  pname = "nycr-wiki-composer-deps";
  version = inputsHash;

  src = composerSource;

  nativeBuildInputs = [
    php
    php.packages.composer
    git
    unzip
  ];

  dontConfigure = true;
  dontFixup = true;

  env = {
    SSL_CERT_FILE = "${cacert}/etc/ssl/certs/ca-bundle.crt";
    COMPOSER_NO_INTERACTION = "1";
    COMPOSER_DISABLE_XDEBUG_WARN = "1";
    COMPOSER_MIRROR_PATH_REPOS = "1";
  };

  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR/home COMPOSER_HOME=$TMPDIR/composer-home COMPOSER_CACHE_DIR=$TMPDIR/composer-cache
    mkdir -p "$HOME"

    # Remember which extension directories exist before installing, so we
    # can tell the Composer-installed ones apart afterwards.
    mkdir -p extensions skins
    ls extensions > $TMPDIR/ext-before

    composer install \
      --no-dev \
      --no-autoloader \
      --no-progress \
      --prefer-dist \
      --no-scripts \
      2>&1 | tee $TMPDIR/composer.log

    # composer.lock must cover everything the merged composer.json requires.
    if grep -Eq "not present in the lock file|lock file is not up to date|Required package .* is not" $TMPDIR/composer.log; then
      echo "composer.lock is stale; run 'nix run .#update'" >&2
      exit 1
    fi
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    mkdir -p $out/extensions
    mv vendor $out/vendor
    ls extensions > $TMPDIR/ext-after
    for e in $(comm -13 $TMPDIR/ext-before $TMPDIR/ext-after); do
      mv "extensions/$e" "$out/extensions/$e"
    done
    if [ -d skins ] && [ -n "$(ls skins)" ]; then
      mkdir -p $out/skins
      for s in skins/*; do
        # only Composer-installed skins (anything with more than composer.json)
        if [ "$(ls "$s")" != composer.json ]; then mv "$s" $out/skins/; fi
      done
    fi
    # Strip VCS metadata in case anything was installed from source.
    find $out -name .git -prune -exec rm -rf {} +
    # A verbatim copy of a file from the Composer that ran the install, so it
    # would tie this fixed hash to the nixpkgs revision. mediawiki.nix puts
    # it back.
    rm $out/vendor/composer/InstalledVersions.php
    runHook postInstall
  '';

  outputHashMode = "recursive";
  outputHashAlgo = "sha256";
  outputHash = hash;
}
