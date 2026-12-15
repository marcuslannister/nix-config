# home-omarchy.nix
# Omarchy (Arch + Hyprland) owns the system, the desktop configs and the CLI
# tools it ships (eza, ripgrep, fd, fzf, zoxide, git, docker, herdr).  Nix adds only
# what Omarchy lacks.  zsh itself comes from pacman so /etc/shells lists it;
# programs.zsh stays off so it does not write a ~/.zshrc over the dotfiles one.
{ config, pkgs, nixpkgs-unstable, dotfiles, ... }:

let
  # nixpkgs' scmpuff, not the v0.7.0 pin: see home-debian.nix.
  scmpuffPkg = pkgs.scmpuff;
  # The 26.05 pin is Emacs 30.2.  The init and the Macs are 31.1, so this
  # comes from unstable.  pgtk: Hyprland has no X11.  The binary is still
  # `emacs`, which git-ediff-tui execs.
  emacs31 = (import nixpkgs-unstable {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true;
  }).emacs-pgtk;
  # home.nix's mkDotfileSource for a live checkout, which both Omarchy hosts use.
  mkDotfileSource = file:
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/dotfiles/${file}";
in

{
  imports = [ ./home.nix ];

  # GPU drivers for Nix GUI apps (kitty), plus XDG_DATA_DIRS in the systemd
  # user session so xdg-terminal-exec finds Nix's kitty.desktop.  The first
  # switch prints a one-time `sudo .../non-nixos-gpu-setup` to run.
  targets.genericLinux.enable = true;
  fonts.fontconfig.enable = true;

  # ssh'ing in from kitty leaves TERM=xterm-kitty, which Arch's ncurses lacks.
  # Beside home.nix's xterm-ghostty in ~/.terminfo, which ncurses searches first.
  home.file.".terminfo/x/xterm-kitty".source = "${pkgs.kitty.terminfo}/share/terminfo/x/xterm-kitty";

  # ~/.nix-profile/bin is not on PATH.  ~/.zshenv only adds the Nix installer
  # profile, so binaries that hooks or scripts exec directly link into
  # ~/.local/bin, which is already on PATH.
  home.file.".local/bin/emacs".source = "${emacs31}/bin/emacs";
  home.file.".local/bin/sd".source = "${pkgs.sd}/bin/sd";
  home.file.".local/bin/trash".source = "${pkgs.trash-cli}/bin/trash";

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
  };

  home.packages = with pkgs; [
    # kitty from Nix, not pacman, so it matches the Macs' config.
    kitty
    (callPackage ../pkgs/fluent-emoji-flat { })

    scmpuffPkg
    zellij
    nodejs_24

    ncdu
    duf
    dust
    delta
    sd
    trash-cli

    iperf3
    (callPackage ../pkgs/croc.nix { })
    axel
    speedtest-cli

    pandoc
    tectonic
    (aspellWithDicts (dicts: with dicts; [en en-computers en-science]))

    emacs31
  ];
}
