# Assemble the read-only MediaWiki `w/` tree.
#
# Mutable and secret paths are symlinks to locations outside the store. Their
# targets are arguments, so a deployment can change them with `.override`:
#
#   nycr-wiki.packages.x86_64-linux.mediawiki.override {
#     localSettings = "/run/secrets/nycr-wiki/LocalSettings.php";
#   }
{
  lib,
  stdenvNoCC,
  php,
  composerDeps,
  core,
  extraExtensions,
  extraSkins,
  releaseBranch,
  revisions ? { },
  # composer.json files whose content differs from what composer.lock was
  # resolved against (composer-inputs.nix). Non-empty fails the build.
  staleComposerFiles ? [ ],

  # --- deployment paths (outside the store) --------------------------------
  # The site configuration. Contains secrets; never put it in the store.
  localSettings ? "/var/lib/nycr-wiki/LocalSettings.php",
  # Uploads ($wgUploadDirectory defaults to "$IP/images", i.e. this link).
  # Must be writable by the PHP-FPM user.
  imagesDir ? "/var/lib/nycr-wiki/images",
  # "$IP/cache". Used when LocalSettings sets $wgCacheDirectory to "$IP/cache"
  # or to a relative "./cache/" (the live site does the latter). Must be
  # writable by the PHP-FPM user.
  cacheDir ? "/var/cache/nycr-wiki",
}:
let
  # Extensions and skins bundled with core, read from core's .gitmodules.
  gitmodulePaths =
    prefix:
    lib.pipe (builtins.readFile "${core}/.gitmodules") [
      (lib.splitString "\n")
      (map (builtins.match "[[:space:]]*path = ${prefix}/([^/]+)[[:space:]]*"))
      (lib.filter (m: m != null))
      (map builtins.head)
    ];

  # Extensions and skins installed by Composer, read from composer.lock.
  # composer/installers names the directory after extra.installer-name, or
  # else CamelCases the package name ("semantic-media-wiki" -> SemanticMediaWiki).
  camel =
    s:
    lib.concatMapStrings (w: lib.toUpper (lib.substring 0 1 w) + lib.substring 1 (-1) w) (
      lib.splitString "-" s
    );
  lockPackages = (lib.importJSON ../composer/composer.lock).packages;
  composerInstalled =
    type:
    map (p: p.extra.installer-name or (camel (lib.last (lib.splitString "/" p.name)))) (
      lib.filter (p: (p.type or "") == type) lockPackages
    );

  expectedExtensions = lib.unique (
    gitmodulePaths "extensions"
    ++ lib.attrNames extraExtensions
    ++ composerInstalled "mediawiki-extension"
  );
  expectedSkins = lib.unique (
    gitmodulePaths "skins" ++ lib.attrNames extraSkins ++ composerInstalled "mediawiki-skin"
  );

  version =
    let
      m = builtins.match ".*define\\( 'MW_VERSION', '([^']+)' \\);.*" (
        builtins.readFile "${core}/includes/Defines.php"
      );
    in
    if m == null then "unknown" else builtins.head m;

  copyInto = dir: srcs: ''
    ${lib.concatStrings (
      lib.mapAttrsToList (name: src: ''
        if [ -e "$out/${dir}/${name}" ]; then
          echo "${dir}/${name} is provided twice" >&2; exit 1
        fi
        cp -r "${src}" "$out/${dir}/${name}"
        chmod -R u+w "$out/${dir}/${name}"
      '') srcs
    )}
  '';

  sourcesJson = builtins.toJSON {
    inherit releaseBranch version;
    inherit revisions;
  };
in
stdenvNoCC.mkDerivation {
  pname = "nycr-mediawiki";
  inherit version;

  dontUnpack = true;
  dontConfigure = true;
  dontFixup = true;

  nativeBuildInputs = [
    php
    php.packages.composer
  ];

  buildPhase = ''
    runHook preBuild
    ${lib.optionalString (staleComposerFiles != [ ]) ''
      echo "composer.lock is out of date: these composer.json files changed since it was generated:" >&2
      printf '  %s\n' ${lib.escapeShellArgs staleComposerFiles} >&2
      echo "Run 'nix run .#update' in the nycr-wiki flake (see its README)." >&2
      exit 1
    ''}
    export HOME=$TMPDIR/home COMPOSER_HOME=$TMPDIR/composer-home
    export COMPOSER_NO_INTERACTION=1 COMPOSER_DISABLE_NETWORK=1

    # 1. Core with bundled extensions and skins, minus VCS metadata and the
    #    vendor submodule (Composer provides vendor/).
    cp -r ${core} $out
    chmod -R u+w $out
    rm -rf $out/vendor
    find $out \( -name .git -o -name .gitmodules -o -name .gitreview \) -prune -exec rm -rf {} +

    # 2. Independent git extensions and skins.
    ${copyInto "extensions" extraExtensions}
    ${copyInto "skins" extraSkins}
    find $out/extensions $out/skins -name .git -prune -exec rm -rf {} +

    # 3. Composer downloads: vendor/ and Composer-installed extensions/skins.
    cp -r ${composerDeps}/vendor $out/vendor
    chmod -R u+w $out/vendor
    # Left out of the FOD because it depends on the Composer version.
    cp ${php.packages.composer}/share/php/composer/src/Composer/InstalledVersions.php \
      $out/vendor/composer/InstalledVersions.php
    for d in ${composerDeps}/extensions/* ${composerDeps}/skins/*; do
      [ -e "$d" ] || continue
      rel=''${d#${composerDeps}/}
      if [ -e "$out/$rel" ]; then echo "$rel is provided twice" >&2; exit 1; fi
      cp -r "$d" "$out/$rel"
      chmod -R u+w "$out/$rel"
    done

    # 4. Composer configuration, then the optimized autoloader (offline).
    cp ${../composer/composer.local.json} $out/composer.local.json
    cp ${../composer/composer.lock} $out/composer.lock
    (cd $out && composer dump-autoload --no-dev --optimize --no-scripts 2>&1) | tee $TMPDIR/dump.log
    if grep -Eqi "warning|not present in the lock file" $TMPDIR/dump.log; then
      echo "composer dump-autoload reported problems (see above)" >&2
      exit 1
    fi

    # 5. Mutable and secret paths point outside the store.
    rm -rf $out/images $out/cache $out/LocalSettings.php
    ln -s ${lib.escapeShellArg imagesDir} $out/images
    ln -s ${lib.escapeShellArg cacheDir} $out/cache
    ln -s ${lib.escapeShellArg localSettings} $out/LocalSettings.php

    # 6. Provenance. Not web-reachable with the nycr6 nginx rules.
    cat > $out/.nix-sources.json <<'EOF'
    ${sourcesJson}
    EOF
    runHook postBuild
  '';

  installPhase = "true";

  passthru = {
    inherit
      php
      composerDeps
      expectedExtensions
      expectedSkins
      releaseBranch
      revisions
      ;
    phpVersion = php.version;
    phpExtensions = [
      "imagick"
      "opcache"
      "apcu"
      "wikidiff2"
      "luasandbox"
    ];
    # Paths the deployment must provide.
    mutablePaths = {
      inherit localSettings imagesDir cacheDir;
    };
  };

  meta = {
    description = "MediaWiki ${version} (${releaseBranch}) tree for wiki.nycresistor.com";
    license = lib.licenses.gpl2Plus;
    platforms = lib.platforms.linux;
  };
}
