{ ... }:

{
  # home.username and home.homeDirectory are injected per-host by flake.nix
  # (see mkHome). This keeps home.nix machine-agnostic.
  #
  # This file is just the entry point: topic-focused modules live under
  # ./modules and are merged together by the module system via imports.

  imports = [
    ./modules/packages.nix # home.packages
    ./modules/shell.nix # bash/zsh, fzf, session vars & PATH
    ./modules/tmux.nix # programs.tmux
    ./modules/dotfiles.nix # home.file symlinks
    ./modules/firstmate.nix # npm helper tools for firstmate

    # services.nix (systemd user units) and gnome.nix (dconf) are imported by
    # flake.nix on Linux hosts only — systemd.user.* options don't exist in
    # Home Manager on Darwin, so they cannot be imported unconditionally here.

    # YubiKey-backed SSH auth + git commit signing. After the first
    # switch, run ~/bin/yubikey-ssh-bootstrap with the YubiKey plugged
    # in to export the resident key handle (PIN + touch).
    ./modules/ssh.nix
  ];

  home.stateVersion = "23.11";

  # Let Home Manager manage itself
  programs.home-manager.enable = true;
}
