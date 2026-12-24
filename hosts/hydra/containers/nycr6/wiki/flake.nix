{
  description = "Reproducible MediaWiki tree for wiki.nycresistor.com";

  # ---------------------------------------------------------------------------
  # RELEASE BRANCH
  #
  # Every MediaWiki source below tracks the release branch REL1_45. Flake
  # inputs must be literal strings, so the branch is spelled out in each URL.
  # To switch branches, run
  #
  #     nix run .#set-branch -- REL1_46
  #
  # which rewrites every `ref=REL1_45` in this file and then runs the full
  # update (see README.md). `nix flake check` fails if the URLs disagree.
  #
  # Inputs named `ext-<Name>` become extensions/<Name> and inputs named
  # `skin-<Name>` become skins/<Name>. To add an extension, add an input;
  # nothing else needs to change (unless it has Composer dependencies, see
  # README.md).
  # ---------------------------------------------------------------------------
  inputs = {
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    # Core, with its bundled extensions and skins (git submodules, recursive).
    # The `vendor` submodule is fetched but discarded; Composer builds vendor/.
    mediawiki = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/core?ref=REL1_45&submodules=1&shallow=1";
      flake = false;
    };

    # Extensions that are not bundled with core, on the release branch.
    ext-AntiSpoof = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/AntiSpoof?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-CodeMirror = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/CodeMirror?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-EmailAuthorization = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/EmailAuthorization?ref=REL1_45&submodules=1&shallow=1";
      flake = false;
    };
    ext-IPInfo = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/IPInfo?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-Interwiki = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/Interwiki?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-MobileApp = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/MobileApp?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-MobileFrontend = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/MobileFrontend?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-PluggableAuth = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/PluggableAuth?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-SmiteSpam = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/SmiteSpam?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-StopForumSpam = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/StopForumSpam?ref=REL1_45&shallow=1";
      flake = false;
    };
    ext-UserMerge = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/extensions/UserMerge?ref=REL1_45&shallow=1";
      flake = false;
    };

    # Off-branch extensions (pinned to something other than the release
    # branch) go here and must be listed in `offBranchInputs` below; they are
    # not rewritten by `set-branch`. There are currently none.

    # Skins that are not bundled with core.
    skin-CologneBlue = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/skins/CologneBlue?ref=REL1_45&shallow=1";
      flake = false;
    };
    skin-Modern = {
      url = "git+https://gerrit.wikimedia.org/r/mediawiki/skins/Modern?ref=REL1_45&shallow=1";
      flake = false;
    };
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      inherit (nixpkgs) lib;
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];
      forAllSystems = f: lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});

      # The release branch, as recorded for the core input in flake.lock.
      lock = builtins.fromJSON (builtins.readFile ./flake.lock);
      lockNode = name: lock.nodes.${lock.nodes.root.inputs.${name}};
      lockedRef = name: (lockNode name).original.ref or null;
      releaseBranch = lockedRef "mediawiki";
      # Inputs that deliberately do not follow the release branch.
      offBranchInputs = [ ];

      pickPrefixed =
        prefix:
        lib.mapAttrs' (n: v: lib.nameValuePair (lib.removePrefix prefix n) v) (
          lib.filterAttrs (n: _: lib.hasPrefix prefix n) inputs
        );
      extraExtensions = pickPrefixed "ext-";
      extraSkins = pickPrefixed "skin-";

      composerInputs = import ./nix/composer-inputs.nix {
        inherit lib extraExtensions extraSkins;
        core = inputs.mediawiki;
      };

      # MediaWiki sources whose revision differs from this directory's
      # flake.lock. Always empty when this flake is the root. When it is an
      # input of another flake (nix-conf), that flake's lock file decides the
      # revisions, and they can lag behind or move past ours.
      sourceInputs = lib.filter (n: n != "nixpkgs") (lib.attrNames lock.nodes.root.inputs);
      outOfSync = lib.filter (
        n: (inputs.${n}.rev or null) != ((lockNode n).locked.rev or null)
      ) sourceInputs;

      mkPackages =
        pkgs:
        let
          php = import ./nix/php.nix { inherit pkgs; };
          composerDeps = pkgs.callPackage ./nix/composer-deps.nix {
            inherit php composerSource;
            hash = lib.fileContents ./composer/vendor-hash.txt;
          };
          composerSource = pkgs.callPackage ./nix/composer-source.nix { inherit composerInputs; };
          # What composer/sources.sha256 should contain; `nix run .#update`
          # writes it after regenerating composer.lock.
          composerFingerprint = pkgs.writeText "nycr-wiki-composer-sources.sha256" composerInputs.fingerprint;
          mediawiki = pkgs.callPackage ./nix/mediawiki.nix {
            inherit
              php
              composerDeps
              extraExtensions
              extraSkins
              ;
            core = inputs.mediawiki;
            inherit releaseBranch;
            revisions = lib.mapAttrs (_: v: v.rev or "dirty") (removeAttrs inputs [ "self" ]);
            staleComposerFiles = composerInputs.stale;
          };
        in
        {
          inherit
            php
            composerDeps
            composerSource
            composerFingerprint
            mediawiki
            ;
          default = mediawiki;
        };
    in
    {
      packages = forAllSystems mkPackages;

      # nixpkgs-style overlay, for consumers that prefer pkgs.nycr-mediawiki.
      overlays.default = final: _prev: {
        nycr-mediawiki = (mkPackages final).mediawiki;
      };

      apps = forAllSystems (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
          mkApp = name: description: script: {
            type = "app";
            meta.description = description;
            program = lib.getExe (
              pkgs.writeShellApplication {
                inherit name;
                runtimeInputs = [
                  p.php
                  p.php.packages.composer
                  pkgs.nix
                  pkgs.git
                  pkgs.gnused
                  pkgs.gnugrep
                  pkgs.coreutils
                  pkgs.findutils
                  pkgs.jq
                ];
                text = builtins.readFile script;
                # Literal PHP ($wg...) in single quotes is intentional.
                excludeShellChecks = [ "SC2016" ];
              }
            );
          };
        in
        {
          update =
            mkApp "nycr-wiki-update" "Update all sources, composer.lock and the vendor hash"
              ./scripts/update.sh;
          set-branch =
            mkApp "nycr-wiki-set-branch" "Switch to another MediaWiki release branch"
              ./scripts/set-branch.sh;
          smoke-test =
            mkApp "nycr-wiki-smoke-test" "Install a throwaway SQLite wiki and exercise the tree"
              ./scripts/smoke-test.sh;
        }
      );

      checks = forAllSystems (
        pkgs:
        let
          p = self.packages.${pkgs.stdenv.hostPlatform.system};
          branchInputs = lib.filter (
            n: (lib.hasPrefix "ext-" n || lib.hasPrefix "skin-" n) && !(lib.elem n offBranchInputs)
          ) (lib.attrNames inputs);
          mismatched = lib.filter (n: lockedRef n != releaseBranch) branchInputs;
        in
        {
          inherit (p) mediawiki;
          release-branch-consistent =
            assert lib.assertMsg (
              mismatched == [ ]
            ) "inputs not on release branch ${releaseBranch}: ${toString mismatched}";
            pkgs.runCommand "release-branch-consistent" { } "touch $out";
          # composer.lock was resolved against the composer.json files in the
          # sources being built. The tree also refuses to build otherwise;
          # this check says why without building it.
          composer-lock-fresh = pkgs.runCommand "composer-lock-fresh" { } ''
            ${lib.optionalString (composerInputs.stale != [ ]) ''
              echo "composer.lock is out of date: these composer.json files changed since it was generated:" >&2
              printf '  %s\n' ${lib.escapeShellArgs composerInputs.stale} >&2
              echo "Run 'nix run .#update' in the nycr-wiki flake (see its README)." >&2
              exit 1
            ''}
            touch $out
          '';
          # The revisions being built are the ones in this directory's
          # flake.lock (the ones composer.lock and the smoke test saw).
          flake-lock-in-sync = pkgs.runCommand "flake-lock-in-sync" { } ''
            ${lib.optionalString (outOfSync != [ ]) ''
              echo "These inputs are locked to other revisions than in nycr-wiki's flake.lock:" >&2
              printf '  %s\n' ${lib.escapeShellArgs outOfSync} >&2
              echo "In the parent flake, run: nix flake update nycr-wiki" >&2
              exit 1
            ''}
            touch $out
          '';
          # Offline: PHP lints a sample of entry points and checks that the
          # Composer autoloader and the expected extensions are present.
          tree = pkgs.runCommand "nycr-wiki-tree-check" { nativeBuildInputs = [ p.php ]; } ''
            w=${p.mediawiki}
            for f in index.php api.php load.php rest.php thumb.php img_auth.php vendor/autoload.php; do
              php -l "$w/$f" >/dev/null
            done
            for e in ${toString (p.mediawiki.passthru.expectedExtensions)}; do
              # Legacy layout without extension.json: Validator (Composer
              # library, Validator.php).
              test -f "$w/extensions/$e/extension.json" || test -f "$w/extensions/$e/$e.php" \
                || test -f "$w/extensions/$e/$e/$e.php" \
                || { echo "missing extension $e"; exit 1; }
            done
            for s in ${toString (p.mediawiki.passthru.expectedSkins)}; do
              test -f "$w/skins/$s/skin.json" || { echo "missing skin $s"; exit 1; }
            done
            touch $out
          '';
        }
      );

      formatter = forAllSystems (pkgs: pkgs.nixfmt);
    };
}
