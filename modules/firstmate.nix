{ pkgs, lib, ... }:

# Helper tools for firstmate (github.com/kunchenguid/firstmate), which checks
# for them at every session start. Its two Go tools, treehouse and
# no-mistakes, publish flakes and are added in flake.nix. The five below are
# npm packages with no Nix packaging; upstream builds them with pnpm, and
# firstmate expects each to track its latest release, so five hand-written
# derivations would mean five hashes to bump every few days. They are
# installed the way gitingest and sigma-cli are (modules/services.nix): by an
# activation step, pinned, and only when missing or at a different version.
let
  # To upgrade: change a version here, then `make hm`. `npm view <name>
  # version` gives the latest; firstmate reports the ones it finds too old.
  axiTools = [
    "gh-axi@0.1.55"
    "tasks-axi@0.2.6"
    "quota-axi@0.1.75"
    "lavish-axi@0.1.103"
    "chrome-devtools-axi@0.1.46"
  ];
in
{
  # npm's default global prefix is the Node package in the Nix store, which
  # is read-only, so `npm install -g` fails. ~/.local/bin is already on PATH
  # (modules/shell.nix). Set session-wide so the upgrade command firstmate
  # prints lands in the same place as the step below.
  home.sessionVariables.NPM_CONFIG_PREFIX = "$HOME/.local";

  # A failed install warns and carries on: these tools are not worth
  # aborting a switch for, and an offline switch must still finish.
  home.activation.axiTools =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      for spec in ${lib.concatStringsSep " " axiTools}; do
        name=''${spec%@*}
        want=''${spec#*@}
        manifest="$HOME/.local/lib/node_modules/$name/package.json"
        have=""
        if [ -f "$manifest" ]; then
          have="$(${pkgs.jq}/bin/jq -r .version "$manifest" 2>/dev/null || true)"
        fi
        if [ "$have" != "$want" ]; then
          # node on PATH because npm and package install scripts call it by name
          if ! run ${pkgs.coreutils}/bin/env "PATH=${pkgs.nodejs}/bin:$PATH" \
            ${pkgs.nodejs}/bin/npm install -g --prefix "$HOME/.local" "$spec"; then
            echo "firstmate: could not install $spec, skipping" >&2
          fi
        fi
      done
    '';
}
