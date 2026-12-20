# darwin/homebrew.nix
#
# What every Darwin host gets from Homebrew.  The rule (see GLOSSARY.md): an
# `.app` bundle belongs to Homebrew, everything else belongs to Nix.  A
# command-line tool with no nixpkgs package is an Exception and carries a
# comment saying why.
#
# On ARM, Emacs is the prebuilt `emacs-plus-app` cask from the
# d12frosted/emacs-plus tap.  It carries its own libraries and needs no pin.
# Do not go back to the source formula: it links Homebrew libraries, so a
# `brew upgrade` of tree-sitter left the pinned build unable to start.
#
# Intel uses the `emacs-app` cask, because emacs-plus ships no Intel binary.
# It has native-comp but no xwidgets.
#
# cleanup = "none" is deliberate and not a placeholder.  Homebrew 6 refuses
# `brew bundle --cleanup` without `--force-cleanup`, and that flag also resets
# the global trust store to the Brewfile's values.  This module cannot declare
# trust, so a cleanup run would empty the store and every third-party tap below
# would stop loading.  Completeness is enforced by tests/homebrew-drift.zsh
# instead, so removal stays a deliberate act rather than a side effect of
# activation.
#
# Every tap here must be trusted or `brew bundle` refuses to load its formulae
# and the switch fails.  Trust lives in two files, and which one Homebrew reads
# depends on the environment: an interactive shell has XDG_CONFIG_HOME set and
# uses ~/.config/homebrew/trust.json, while activation runs without it and uses
# ~/.homebrew/trust.json -- the symlink into ~/dotfiles.  Trusting a tap for
# activation therefore needs `env -u XDG_CONFIG_HOME brew trust --taps ...`.
#
# Both trust.json links are (re)created below, in preActivation, rather than
# by home-manager: nix-darwin's generated activation script runs `homebrew`
# (which is where `brew bundle` and its trust-store write live) long before
# home-manager's own user activation gets a turn.  A Mac whose links still
# pointed into the old, home-manager-managed /nix/store path -- see the
# CHANGELOG entry for the trust-store fix -- would fail `homebrew` before
# home-manager could ever repair it.  preActivation runs first of all, as
# root, so every path it touches is chowned back to the account explicitly.
#
# homebrew.prefix follows the platform on its own: /opt/homebrew on ARM,
# /usr/local on Intel.  A Mac with no Homebrew logs an error and skips.
{ config, lib, username, ... }:

let
  homebrewTrustHome = "/Users/${username}";
  isArm = config.nixpkgs.hostPlatform.system == "aarch64-darwin";
in
{
  system.activationScripts.preActivation.text = lib.mkAfter ''
    mkdir -p "${homebrewTrustHome}/.homebrew" "${homebrewTrustHome}/.config/homebrew"
    chown ${username} "${homebrewTrustHome}/.homebrew" "${homebrewTrustHome}/.config/homebrew"
    for trustLink in "${homebrewTrustHome}/.homebrew/trust.json" "${homebrewTrustHome}/.config/homebrew/trust.json"; do
      if [ -e "$trustLink" ] && [ ! -L "$trustLink" ]; then
        echo >&2 "warning: $trustLink is a real file, not a symlink -- leaving it alone rather than overwriting whatever trust data it holds"
      else
        ln -sfn "${homebrewTrustHome}/dotfiles/.homebrew/trust.json" "$trustLink"
        chown -h ${username} "$trustLink"
      fi
    done
  '';

  homebrew = {
    enable = true;

    taps = [
      "d12frosted/emacs-plus"
      "eryouhao/tap"
    ];

    brews = lib.optionals isArm [
      # herdr: absent from nixpkgs (checked 2026-08-15), no tap needed.
      # Homebrew currently has an ARM bottle but no x86_64 bottle; keep it on
      # ARM rather than compiling its LLVM dependencies on the Intel Mac.
      "herdr"
    ];

    # emacs-plus-app reads its dragon-plus icon from
    # ~/.config/emacs-plus/build.yml (see home/home.nix).
    casks = [
      "graker"
      (if isArm then "emacs-plus-app" else "emacs-app")
    ];

    onActivation = {
      autoUpdate = true;
      upgrade = true;
      cleanup = "none";

      # `brew bundle` otherwise captures each formula/cask's own install
      # output and only prints it on failure, so a Leaf's download sits
      # silent behind the last "Using X" line for as long as it takes --
      # several minutes for the likes of google-chrome or spotify.
      # --verbose streams that output live instead.
      extraFlags = [ "--verbose" ];
    };
  };
}
