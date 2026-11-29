# darwin/docker-desktop.nix
#
# Keep Docker Desktop working across `darwin-rebuild switch` on a headless Mac.
#
# Docker Desktop keeps two privileged helpers, com.docker.vmnetd and
# com.docker.socket, in /Library/LaunchDaemons.  Only root can install them.  An
# upgrade replaces Docker.app and can delete both helpers.  Docker then asks for
# an admin password in a dialog.  Nobody answers that dialog on a headless Mac.
# Activation runs as root, so it does the install itself.
#
# `install config` runs on every switch, after `brew bundle`.  It is the step
# that Docker runs itself.  It is idempotent, so it also repairs a stale pair.
# A Mac with no Docker.app skips it.
#
# No host Declares the docker-desktop cask: Docker is upgraded by hand, so a
# switch never stops or upgrades it.  The repair still runs after a hand
# upgrade.  It does not abort the switch: a failure only warns.
{ lib, username, ... }:

{
  system.activationScripts.homebrew.text = lib.mkAfter ''
    dockerApp=/Applications/Docker.app
    if [ -x "$dockerApp/Contents/MacOS/install" ]; then
      "$dockerApp/Contents/MacOS/install" config --user ${username} >/dev/null ||
        echo >&2 "warning: could not install Docker's privileged helpers -- Docker Desktop will ask for an admin password on its next start"
    fi
  '';
}
