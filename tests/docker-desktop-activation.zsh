#!/usr/bin/env zsh

set -eu

flake_ref=${0:A:h:h}

activation_of() {
  nix eval --impure --raw "$flake_ref#darwinConfigurations.$1.config.system.activationScripts.homebrew.text"
}

# Every host repairs Docker's privileged helpers: they need root, which only
# activation has.  No host Declares docker-desktop, because Docker is upgraded
# by hand, so no host stops Docker or upgrades it around `brew bundle`.
for config_name in default macbook-pro-2015 mac-mini-m4 mac-mini-m1; do
  activation=$(activation_of $config_name)

  if ! print -r -- "$activation" | rg -q 'Contents/MacOS/install" config --user'; then
    print -u2 -- "$config_name never installs Docker's privileged helpers"
    exit 1
  fi
  print -- "$config_name reinstalls Docker's privileged helpers"

  if print -r -- "$activation" | rg -q 'desktop stop|docker-desktop|^\s*trap '; then
    print -u2 -- "$config_name stops or upgrades Docker Desktop during a switch"
    exit 1
  fi
  print -- "$config_name leaves Docker Desktop alone"
done
