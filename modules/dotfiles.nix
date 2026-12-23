{ config, lib, pkgs, dotfilesDir, ... }:

let
  # The personal agent skills, in the local-config private repo. Every agent
  # is pointed at this one folder, each by the route it reads user-level
  # skills from, so none of them can be given a different set.
  personalSkills = "${config.home.homeDirectory}/Documents/workarea/local-config/skills";
in
{
  home.file = {
    # Neovim (LazyVim) - Out-of-store symlink so it can write to lazy-lock.json
    ".config/nvim".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/nvim";
    ".config/ranger/rc.conf".source = ../ranger/rc.conf;
    ".config/lazygit/config.yml".source = ../lazygit/config.yml;
    ".config/ghostty/config".source = ../ghostty/config;
    ".newsboat/config".source = ../newsboat/config;
    ".newsboat/urls".source = ../newsboat/urls;

    # Sourced from the local-config private repo (sibling of dotfiles).
    # Run `make local-sync` to clone or update it before `make hm`.
    ".claude/settings.json".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/settings.json";
    ".claude/hooks".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/hooks";
    ".claude/skills".source = config.lib.file.mkOutOfStoreSymlink personalSkills;
    ".claude/agents".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/agents";
    # Standing rules for every agent on the machine: commits, pull requests,
    # issues, and what I count as good work. One file, linked to the place
    # each agent reads its global rules from. In ~/.codex and ~/.gemini only
    # this file and the skills further down are put there from here; the
    # rest is the tool's own state (login, session records).
    ".claude/CLAUDE.md".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/AGENTS.md";
    ".codex/AGENTS.md".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/AGENTS.md";
    ".gemini/GEMINI.md".source = config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/Documents/workarea/local-config/AGENTS.md";

    # The same skills for Antigravity (`agy`). A discovery manifest rather
    # than a link: it is the route agy documents for skills kept in a folder
    # of their own, and agy 1.5.29 skipped skill folders that were links out
    # of a workspace. agy scans the folder one level deep, so the skills
    # Claude syncs down from claude.ai (skills/synced/, two levels further
    # in) are not picked up. ~/.agents/skills, which agy also reads, is left
    # to the tools that install their own skills there.
    ".gemini/config/skills.json".text = builtins.toJSON {
      entries = [{ path = personalSkills; }];
    };

    # Custom scripts
    "bin/connection-checker.py".source = ../bin/connection-checker/connection-checker.py;
    "bin/view.py".source = ../bin/wakatime-view/view.py;
    "bin/yubikey-ssh-bootstrap" = {
      source = ../bin/yubikey-ssh-bootstrap/yubikey-ssh-bootstrap;
      executable = true;
    };

    # Proton Drive CLI wrapper (friendly verbs over the `proton-drive` binary)
    "bin/pdrive" = {
      source = ../bin/pdrive/pdrive;
      executable = true;
    };

    # Ends the hidden lazygit sessions left by tmux's prefix + g
    "bin/lazygit-sweep" = {
      source = ../bin/tmux-lazygit/lazygit-sweep;
      executable = true;
    };

    # Commit-subject drafts for lazygit's <c-e> (see lazygit/config.yml)
    "bin/commit-suggest" = {
      source = ../bin/commit-suggest/commit-suggest;
      executable = true;
    };

    # Codex review of a commit, branch or the working tree, for lazygit's
    # <c-x> (see lazygit/config.yml)
    "bin/second-opinion" = {
      source = ../bin/second-opinion/second-opinion;
      executable = true;
    };

    # tmux copy-mode helpers for working beside an agent (see tmux/tmux.conf):
    # `a` sends the selection to the agent's pane, `p` then `O` opens a cited
    # file at its line
    "bin/tmux-to-agent" = {
      source = ../bin/tmux-agent/tmux-to-agent;
      executable = true;
    };
    "bin/tmux-edit-at" = {
      source = ../bin/tmux-agent/tmux-edit-at;
      executable = true;
    };

    # Searchable cheatsheet of live tmux keybindings for prefix + ? (see tmux/tmux.conf)
    "bin/tmux-cheatsheet" = {
      source = ../bin/tmux-cheatsheet/tmux-cheatsheet;
      executable = true;
    };
  } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
    ".config/sway/config".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/sway/config";
    ".config/sway/cheatsheet.sh".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/sway/cheatsheet.sh";
    ".config/sway/powermenu.sh".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/sway/powermenu.sh";
    ".config/sway/sleep.sh".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/sway/sleep.sh";
    ".config/gnome/cheatsheet.sh".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/gnome/cheatsheet.sh";

    # GNOME Shell only loads extensions from this directory, so the source
    # tree is linked into place rather than copied. Out-of-store because an
    # edit to extension.js should need a shell restart, not a `make hm`.
    # modules/gnome.nix names the same uuid in enabled-extensions.
    ".local/share/gnome-shell/extensions/top-consumer@jsond".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/gnome/top-consumer@jsond";

    ".config/swaylock/config".source = ../swaylock/config;
    ".config/wofi/config".source = ../wofi/config;
    ".config/wofi/style".source = ../wofi/style.css;
    ".config/mako/config".source = ../mako/config;
    ".config/waybar/config".source = ../waybar/config;
    ".config/waybar/style.css".source = ../waybar/style.css;
    ".config/waybar/launch.sh".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/waybar/launch.sh";

    "bin/diagnosis.sh".source = ../bin/debug/fedora_diagnosis.sh;

    # Stands in for tmux-battery's #{battery_remain}, which is broken on all
    # Linux hosts — see the header of the script for the two upstream bugs.
    # tmux/tmux.conf calls it from status-right.
    "bin/battery-remain.sh" = {
      source = ../bin/tmux-battery/battery-remain.sh;
      executable = true;
    };

    # Backs the camera-relay user service (modules/services.nix), which starts
    # it by path. Linked on both distros — it is inert without an Intel IPU7
    # camera, and the service that calls it only exists on Ubuntu.
    "bin/camera-relay.sh" = {
      source = ../bin/camera/camera-relay.sh;
      executable = true;
    };

    # Mozilla Corporate VPN wrapper over nmcli; profiles are imported by
    # `make vpn` (ubuntu/setup-vpn.sh). Linked on both distros for the same
    # reason as camera-relay.sh above — it is inert with no profiles imported,
    # and `mozvpn list` says so rather than failing. Out-of-store so `mozvpn
    # import` can find the repo by resolving its own symlink. No `executable`
    # attribute for the same reason as the other out-of-store entries: the mode
    # comes from the file in the repo, which pre-commit's
    # check-shebang-scripts-are-executable already enforces.
    "bin/mozvpn".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/bin/mozvpn/mozvpn";

    # Suricata scripts
    "bin/suricata-alerts.sh".source = ../bin/suricata/suricata-alerts.sh;
    "bin/suricata-watcher.sh".source = ../bin/suricata/suricata-watcher.sh;
    "bin/suricata-notify.sh".source = ../bin/suricata/suricata-notify.sh;

    ".config/xremap/config.yml".source = ../xremap/config.yml;

    # lnav format for the raw audit log; pairs with the auditd tamper watches
    # (auditd/) and log_group (wheel on Fedora, adm on Ubuntu), which makes
    # the log user-readable
    ".config/lnav/formats/dotfiles/auditd_log.json".source = ../lnav/formats/auditd_log.json;

    # Force GTK4's GL renderer for Fractal — Vulkan-on-Nvidia produces a blank window.
    ".local/share/flatpak/overrides/org.gnome.Fractal".source =
      ../flatpak/overrides/org.gnome.Fractal;
  } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
    # AeroSpace is the Mac's stand-in for sway (the app is a cask in
    # mac/Brewfile). Out-of-store for the same reason as sway/config: an edit
    # needs a reload (ctrl-alt-shift-r), not a `make hm`.
    ".config/aerospace/aerospace.toml".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/aerospace/aerospace.toml";

    # Rex, the terminal multiplexer (the app is a cask in mac/Brewfile).
    # Out-of-store like aerospace.toml: an edit needs `rex config reload`,
    # not a `make hm`.
    ".config/rex/init.lua".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/rex/init.lua";

    # Hammerspoon raises scripted notifications (the app is a cask in
    # mac/Brewfile). The whole directory is linked, as for nvim, so a new
    # file under notifiers/ is picked up without a `make hm`.
    ".hammerspoon".source = config.lib.file.mkOutOfStoreSymlink "${dotfilesDir}/hammerspoon";
  };

  # The same skills for Codex, one link per skill inside ~/.codex/skills. Not
  # a home.file entry: that folder is Codex's own (it keeps .system there),
  # the names are only known once local-config is on disk, and one link to
  # the whole folder would hand Codex the claude.ai skills as well, since it
  # scans to any depth. See the header of the script. A skill added to
  # local-config reaches Claude and agy at once, and Codex at the next
  # `make hm`.
  home.activation.linkCodexSkills =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      run ${../bin/agent-skills/link-agent-skills} "${personalSkills}" "${config.home.homeDirectory}/.codex/skills"
    '';

  # Keeps every Rex tab named "<position>.<directory>" (rex/tab-names.lua).
  # Rex's init.lua is never sent events, so the script has to run on its own,
  # for as long as the Rex server does. It is run from the store, not from
  # the repo: a launchd agent reading under ~/Documents trips macOS's privacy
  # prompt. So an edit to the script needs a `make hm`, which restarts it.
  # --autostart=false: with Rex not running, fail and let launchd try again
  # rather than start a server nobody asked for.
  launchd.agents.rex-tab-names = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [
        "/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex"
        "--autostart=false"
        "do"
        "${../rex/tab-names.lua}"
        "--all"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      ThrottleInterval = 30;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/rex-tab-names.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/rex-tab-names.log";
    };
  };
}
