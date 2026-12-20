{ config, pkgs, lib, inputs, dotfiles, username, specialArgs, ... }:

let
  # Global npm CLIs that aren't packaged in nixpkgs (or move too fast to pin
  # via buildNpmPackage).  Declared here so the list lives in git; the actual
  # install still hits the npm registry on every activation, so this trades
  # reproducibility for "always current" -- fine for fast-moving agent tools.
  # Pi is not listed: its managed installer (https://pi.dev/install.sh) pins the
  # dependencies, and `pi update` updates it.
  npmGlobalTools = [
    "agent-browser"
    "@colbymchenry/codegraph"
    "@openai/codex"
    "@playwright/mcp"
  ];
  # Platform-aware dotfiles path
  dotfilesPath = if pkgs.stdenv.isDarwin
    then "/Users/${username}/dotfiles"
    else "/home/${username}/dotfiles";

  # Helper function
  mkDotfileLink = file: config.lib.file.mkOutOfStoreSymlink "${dotfilesPath}/${file}";
  # A Linux host passes liveDotfiles = true (via extraSpecialArgs) to get the
  # macOS behavior: links into a ~/dotfiles checkout instead of store copies.
  mkDotfileSource = file:
    if pkgs.stdenv.isDarwin || (specialArgs.liveDotfiles or false)
    then mkDotfileLink file
    else "${dotfiles}/${file}";

  # ssh'ing into a host from Ghostty leaves TERM=xterm-ghostty, which no stock
  # ncurses database knows about; without this every remote shell greets you
  # with "can't find terminal definition for xterm-ghostty".
  ghosttyTerminfo = pkgs.callPackage ../pkgs/ghostty-terminfo.nix { };
in

{
  # === Basic Configuration ===
  home = {
    username = username;
    homeDirectory = if pkgs.stdenv.isDarwin then "/Users/${username}" else "/home/${username}";
    stateVersion = "25.05";
  };

  # === Packages ===
  home.packages = with pkgs; [
    # networking tools

    # development tools
    gitleaks # secret scan for the global privacy guard (agent-scripts ADR-0011)
  ] ++ lib.optionals pkgs.stdenv.isLinux [ pkgs.jq ];

  # === Dotfiles ===
  home.file = {
    # Shell Configuration
    # Don't forget to run zompile after change these files
    ".zlogin".source = mkDotfileSource ".zlogin";
    ".zshenv".source = mkDotfileSource ".zshenv";
    ".zshrc".source = mkDotfileSource ".zshrc";

    ".zimrc".source = "${dotfiles}/.zimrc";

    # Version Control
    ".gitconfig".source = mkDotfileSource ".gitconfig";

    # git reads its own CA bundle, not the macOS keychain, so https://git.lan (a Home LAN CA
    # certificate) fails with "unable to get local issuer certificate".  Git also reads
    # ~/.config/git/config next to ~/.gitconfig, so the setting stays out of the public dotfiles repo.
    # The CA file is not in this public repo: fetch it once from http://npm.lan/ca.crt and check its SHA-256.
    ".config/git/config" = lib.mkIf pkgs.stdenv.isDarwin {
      text = ''
        [http "https://git.lan/"]
        	sslCAInfo = ${config.home.homeDirectory}/.config/git/home-lan-ca.crt
      '';
    };

    # Harper user dictionary.  A live link on macOS, so words added in Emacs
    # land in ~/dotfiles; a store copy on other hosts is read-only.
    ".config/harper-ls/dictionary.txt".source = mkDotfileSource ".config/harper-ls/dictionary.txt";

    # Package managers
    ".npmrc".source = mkDotfileSource ".npmrc";

    ".local/bin/git-ediff-tui" = {
      # A live link on macOS, so script edits apply without a rebuild.  The repo file is 755.
      source = mkDotfileSource "local/bin/git-ediff-tui";
      executable = false;
    };

    # Starts Claude Code with the Calends MCP server for one run; the settings live in a Vaultwarden item.
    ".local/bin/claude-calends" = {
      source = mkDotfileSource "local/bin/claude-calends";
      executable = false;
    };

    # Vim
    ".vimrc".source = "${dotfiles}/.vimrc";
    ".vim" = {
      source = "${dotfiles}/.vim";
      recursive = true;
    };

    # Tmux
    ".tmux.conf".source = "${dotfiles}/.tmux.conf";

    # Scripts with fixed shebangs for NixOS
    ".local/bin/cuip" = {
      source = "${dotfiles}/local/bin/cuip";
      executable = true;
    };

    ".local/bin/yank" = {
      source = "${dotfiles}/local/bin/yank";
      executable = true;
    };

    ".local/bin/writebackup.sh" = {
      source = "${dotfiles}/local/bin/writebackup.sh";
      executable = true;
    };

    # Writes the live BetterTouchTool preset back to dotfiles; BTT Sync does the syncing.
    # No `executable`: setting it makes home-manager copy the out-of-store link, which the builder cannot read.
    ".local/bin/btt-export" = lib.mkIf pkgs.stdenv.isDarwin {
      source = mkDotfileSource "local/bin/btt-export";
    };

    # Pink noise on and off, for a Tinycast custom command.  No `executable`, as for btt-export.
    ".local/bin/toggle-noise.sh" = lib.mkIf pkgs.stdenv.isDarwin {
      source = mkDotfileSource "local/bin/toggle-noise.sh";
    };

    # Adds a note to today's Denote journal through emacsclient, for a Tinycast command.
    # No `executable`, as for btt-export.
    ".local/bin/journal-add.sh" = lib.mkIf pkgs.stdenv.isDarwin {
      source = mkDotfileSource "local/bin/journal-add.sh";
    };

    ".local/bin/ns.sh" = {
      source = mkDotfileSource "local/bin/ns.sh";
      executable = false;
    };

    # ~/.terminfo is on ncurses' built-in search path, so this resolves even
    # before TERMINFO_DIRS is exported by the profile scripts.
    ".terminfo" = {
      source = "${ghosttyTerminfo}/share/terminfo";
      recursive = true;
    };

    # Create directories by placing empty .keep files
    ".local/share/vim/backup/.keep".text = "";
    ".local/share/vim/swap/.keep".text = "";
    ".local/share/vim/undo/.keep".text = "";
  } // pkgs.lib.optionalAttrs pkgs.stdenv.isDarwin {
    # common-darwin.nix's gcc15 owns `cc` on PATH and cannot link against the
    # macOS SDK; this points Cargo at Apple clang.  Darwin-only: it names
    # /usr/bin/clang.
    ".cargo/config.toml".source = mkDotfileSource ".cargo/config.toml";

    # Hammerspoon selects English (ABC) whenever an app becomes active.
    ".hammerspoon/init.lua".source = mkDotfileSource ".hammerspoon/init.lua";

    # CoreText/Kitty do not see fonts nested under /Library/Fonts/Nix Fonts.
    # Link the TTF where they look.
    "Library/Fonts/FluentEmojiFlat.ttf".source =
      "${pkgs.callPackage ../pkgs/fluent-emoji-flat { }}/share/fonts/truetype/FluentEmojiFlat.ttf";
  };

  # Install/update the npm-global CLIs declared above.  Runs after the
  # ".npmrc" symlink (writeBoundary) is in place so `npm install -g` honors
  # its `prefix=~/.local/npm-global`.  Idempotent: npm just re-checks/updates
  # versions already at prefix on every activation.
  home.activation.npmGlobalTools = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    export PATH="${pkgs.nodejs_24}/bin:$PATH"
    run ${pkgs.nodejs_24}/bin/npm install -g --dangerously-allow-all-scripts ${lib.concatStringsSep " " npmGlobalTools}
  '';

  # ~/.homebrew/trust.json and ~/.config/homebrew/trust.json are created by
  # darwin/homebrew.nix's preActivation script, not here: nix-darwin runs the
  # `homebrew` activation step (where `brew bundle` writes to trust.json)
  # before home-manager's own activation ever gets a turn, so a fix living
  # here could not repair a Mac whose links were still broken when that step
  # ran.  See the comment in darwin/homebrew.nix for the full story.

  # === XDG Configuration ===
  xdg.configFile = {
    # Don't forget to run zompile after change these files
    "zsh/.zshrc.personal".source = mkDotfileSource ".config/zsh/.zshrc.personal";
    "zsh/.zshrc.fzf".source = mkDotfileSource ".config/zsh/.zshrc.fzf";
    "kitty/kitty.conf".source = mkDotfileSource ".config/kitty/kitty.conf";
    "kitty/current-theme.conf".source = mkDotfileSource ".config/kitty/current-theme.conf";
    "kitty/smart_paste.py".source = mkDotfileSource ".config/kitty/smart_paste.py";

    "herdr/config.toml".source = mkDotfileSource ".config/herdr/config.toml";
    "herdr/plugins/config/herdr-bar/config.json".source = mkDotfileSource ".config/herdr/plugins/config/herdr-bar/config.json";
    "herdr-auto-title/config.env".source = mkDotfileSource ".config/herdr-auto-title/config.env";

    "helix/config.toml".source = mkDotfileSource ".config/helix/config.toml";

    "zellij/config.kdl".source = mkDotfileSource "/.config/zellij/config.kdl";
    "zellij/themes/modus_operandi_tinted.kdl".source = "${dotfiles}/.config/zellij/themes/modus_operandi_tinted.kdl";
    "zellij/layouts/default.kdl".source = mkDotfileSource ".config/zellij/layouts/default.kdl";
  }
  # The emacs-plus-app cask (ARM, see darwin/homebrew.nix) reads its icon from
  # this file when it installs.  Homebrew activation runs before home-manager,
  # so a first-ever install picks up the default icon;
  # `brew reinstall --cask emacs-plus-app` applies this one.
  // pkgs.lib.optionalAttrs pkgs.stdenv.isDarwin {
    "emacs-plus/build.yml".text = "icon: dragon-plus\n";

    # Herdr app (the window, not the TUI), whose keys use cmd.  The app writes
    # settings.json through the link.  It rejects a mod file that links outside
    # its folder, so the mod links as a whole folder.
    "herdr-app/keys.json".source = mkDotfileSource ".config/herdr-app/keys.json";
    "herdr-app/settings.json".source = mkDotfileSource ".config/herdr-app/settings.json";
    "herdr-app/themes/catppuccin-latte.json".source = mkDotfileSource ".config/herdr-app/themes/catppuccin-latte.json";
    "herdr-app/mods/prefix".source = mkDotfileSource ".config/herdr-app/mods/prefix";

    # Recursive so Karabiner-Elements' automatic_backups/ (not tracked in the
    # dotfiles repo) can keep living alongside the managed files as a real
    # directory, instead of the whole karabiner/ dir becoming one symlink.
    "karabiner" = {
      source = mkDotfileSource ".config/karabiner";
      recursive = true;
    };
  };
}
