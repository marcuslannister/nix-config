{
  description = "Multi-platform Nix system flake";

  inputs = {
    # Use consistent nixpkgs for all platforms
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    nixpkgs-darwin.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    # Only for tdlib (see tdlibModule): the 26.05 pin has 1.8.63, and telega needs 1.8.66.
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
      inputs.nixpkgs.follows = "nixpkgs-darwin";
    };

    home-manager = { url = "github:nix-community/home-manager/release-26.05"; inputs.nixpkgs.follows = "nixpkgs";
    };

    deploy-rs = {
      url = "github:serokell/deploy-rs";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    dotfiles = {
      url = "github:marcuslannister/dotfiles";
      flake = false;
    };
  };

  outputs = inputs@{ self, nixpkgs, nixpkgs-darwin, nixpkgs-unstable, nix-darwin, home-manager, deploy-rs, dotfiles }:
  let
    # System definitions
    systems = {
      darwin = "aarch64-darwin";
      darwin-intel = "x86_64-darwin";
      linux = "x86_64-linux";
    };

    # Dynamic account username (requires --impure; see devShell aliases below).
    # Prefer SUDO_USER: darwin-rebuild/nixos-rebuild run under sudo, which resets
    # USER/LOGNAME to "root" even with `sudo -E`, so plain $USER would misidentify
    # the account when switching via sudo.
    username =
      let sudoUser = builtins.getEnv "SUDO_USER";
          plainUser = builtins.getEnv "USER";
      in if sudoUser != "" then sudoUser else plainUser;

    # Helper function to create pkgs for each system
    mkPkgs = system: nixpkgsInput: import nixpkgsInput {
      inherit system;
      config.allowUnfree = true;
    };

    # scmpuff took SCM Breeze's place on the three ARM Macs on 2026-08-12.  The
    # pin to upstream v0.7.0 is what nixpkgs lacks (it ships 0.6.0), and its
    # go.mod wants Go 1.26.  The Intel Mac Declares nixpkgs' scmpuff in its own
    # entry below; the Debian hosts take nixpkgs' 0.6.0 in home/home-debian*.nix.
    scmpuffModule = { pkgs, ... }: {
      environment.systemPackages = [ (pkgs.callPackage ./pkgs/scmpuff.nix { }) ];
    };

    # Lets an agent in a Herdr pane run the refresh-mac skill, which has no TTY
    # for a sudo password.  Any flake can be switched this way, so it is root
    # for this account, the same as the hand-made NOPASSWD ALL on macbook-pro-m1.
    rebuildSudoModule = { username, ... }: {
      security.sudo.extraConfig = ''
        ${username} ALL=(root) NOPASSWD: /run/current-system/sw/bin/darwin-rebuild
      '';
    };

    # TDLib for telega-server (the Emacs Telegram client).  Telega needs 1.8.66 or newer;
    # nixpkgs-darwin has 1.8.63 and Homebrew 1.8.0, so tdlib comes from nixpkgs-unstable
    # (1.8.68, in the binary cache).  Unstable dropped x86_64-darwin, so only the Apple
    # silicon Macs take it (see mkDarwinConfig).  The link gives telega one prefix with
    # include/ and lib/: nix-darwin's system profile links neither.  telega-server keeps
    # the store path of the library it was built against, so rebuild it after a TDLib update.
    tdlibModule = { pkgs, username, ... }: {
      nixpkgs.overlays = [
        (_: prev: { tdlib = nixpkgs-unstable.legacyPackages.${prev.stdenv.hostPlatform.system}.tdlib; })
      ];
      home-manager.users.${username}.home.file.".local/share/tdlib".source = pkgs.tdlib;
    };

    # Shared configuration modules
    sharedModules = {
      common-darwin = import ./common-darwin.nix;  # For Darwin
      home = import ./home/home.nix;
      homebrew = import ./darwin/homebrew.nix;  # For Darwin
      docker-desktop = import ./darwin/docker-desktop.nix;  # For Darwin
    };

    # Darwin configuration factory
    mkDarwinConfig = { system ? systems.darwin, modules ? [] }:
      nix-darwin.lib.darwinSystem {
        inherit system;

        specialArgs = {
          inherit dotfiles username;
        };

        modules = [
          # Base Darwin configuration
          sharedModules.common-darwin
          sharedModules.homebrew
          sharedModules.docker-desktop
          {
            nixpkgs.hostPlatform = system;
          }
          # Native macOS tap to click and double-tap-drag. BetterTouchTool's
          # "1 Finger Tap -> Left Click" sends every tap as a single click, so a
          # double tap never opened a Finder folder; that trigger stays disabled.
          {
            system.defaults.trackpad.Clicking = true;
            system.defaults.trackpad.Dragging = true;
            system.defaults.trackpad.DragLock = false;
            system.defaults.trackpad.TrackpadRightClick = true;
            system.defaults.NSGlobalDomain."com.apple.mouse.tapBehavior" = 1;
            system.defaults.CustomUserPreferences.NSGlobalDomain."com.apple.mouse.doubleClickThreshold" = 0.3;
          }

          # Home Manager integration
          home-manager.darwinModules.home-manager
          {
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              users.${username} = sharedModules.home;
              extraSpecialArgs = inputs // { inherit dotfiles username; };
              backupFileExtension = "backup";
            };
          }
        ] ++ nixpkgs.lib.optionals (system == systems.darwin) [ tdlibModule ] ++ modules;
      };

      macMiniConfig = mkDarwinConfig {
        system = systems.darwin;
        modules = [
          # `default` is what a Mac whose hostname does not match lands on, and
          # every host Declares scmpuff now, so the fallback does too.
          scmpuffModule

          # Mac specific settings
          {
            # system.defaults.dock.autohide = false;
          }
        ];
      };

    # Home Manager configuration factory
    mkHomeConfig = { system, modules ? [], extraSpecialArgs ? {} }:
      home-manager.lib.homeManagerConfiguration {
        pkgs = mkPkgs system (if (builtins.match ".*darwin.*" system != null) then nixpkgs-darwin else nixpkgs);
        modules = [ sharedModules.home ] ++ modules;
        extraSpecialArgs = inputs // { inherit username; } // extraSpecialArgs;
      };

  in
  {
    # === Darwin Configurations ===
    darwinConfigurations = {
      # TODO: mac-mini-m1, macbook-pro-m1, macbook-pro-2015 still need their
      # physical hostnames renamed to match (System Settings > General > Sharing >
      # Local hostname / Computer Name, or `sudo scutil --set ComputerName/HostName/
      # LocalHostName <name>`). Until then, the implicit hostname lookup used by
      # `darwin-rebuild switch --flake .` (no explicit target) won't find these
      # entries on those machines -- use an explicit `--flake .#mac-mini-m1` (etc.)
      # instead, or fall back to `default`.
      # Its own entry rather than macMiniConfig, which `default` also uses: the
      # fallback any Mac lands on must not carry one machine's cask list.
      "mac-mini-m4" = mkDarwinConfig {
        system = systems.darwin;
        modules = [ ./darwin/homebrew-arm.nix ./darwin/homebrew-mac-mini-m4.nix scmpuffModule rebuildSudoModule ];
      };

      # The only host whose Homebrew state is fully written down: the two Mac
      # minis have their casks declared but not yet their brews.
      "macbook-pro-m1" = mkDarwinConfig {
        system = systems.darwin;
        modules = [
          ./darwin/homebrew-arm.nix ./darwin/homebrew-macbook-pro-m1.nix scmpuffModule
        ];
      };

      default = macMiniConfig;  # This enables "darwin-rebuild build --flake ."

      "mac-mini-m1" = mkDarwinConfig {
        system = systems.darwin;
        modules = [
          ./darwin/homebrew-arm.nix
          ./darwin/homebrew-mac-mini-m1.nix
          scmpuffModule
          rebuildSudoModule
        ];
      };

      # Intel Mac (if you have one)
      "macbook-pro-2015" = mkDarwinConfig {
        system = systems.darwin-intel;
        modules = [
          ./darwin/homebrew-common.nix

          # nixpkgs' scmpuff (0.6.0), where the other Macs run the v0.7.0 pin.
          # The pin needs Go 1.26, which 25.05 lacked; 26.05 has it, but the pin
          # is not yet tried on this host.  0.6.0 answers to the same `scmpuff
          # exec --relative` and its `init -s` names the same subcommands, which
          # is all ~/.config/zsh/.zshrc.personal asks of it.
          ({ pkgs, ... }: {
            environment.systemPackages = [ pkgs.scmpuff ];
          })

          # Intel Mac specific settings
          {
            # sensei is not in homebrew-common.nix, because mac-mini-m1 does not carry it.
            homebrew.casks = [ "sensei" ];
            # system.defaults.dock.autohide = false;
          }
        ];
      };
    };

    # === Home Manager Configurations ===
    homeConfigurations = {
      # Standalone home-manager for non-NixOS systems
      linux = mkHomeConfig {
        system = systems.linux;
        extraSpecialArgs = { inherit dotfiles; };
      };

      debian = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-debian.nix ];
        extraSpecialArgs = { inherit dotfiles; };
      };

      debian-server = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-debian-server.nix ];
        extraSpecialArgs = { inherit dotfiles; };
      };

      # vm14: the lean profile plus Syncthing (moved off Docker 2026-10-28).
      debian-server-syncthing = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-debian-server.nix ./home/syncthing.nix ];
        extraSpecialArgs = { inherit dotfiles; };
      };

      # vm16: the lean profile plus the croc relay (moved off Docker 2026-10-28)
      # and the SSH forward to CPA on oraus1 (2026-11-13).
      debian-server-croc-relay = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-debian-server.nix ./home/croc-relay.nix ./home/cpa-tunnel.nix ];
        extraSpecialArgs = { inherit dotfiles; };
      };

      debian-ai = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-debian-ai.nix ];
        extraSpecialArgs = { inherit dotfiles; };
      };

      # Omarchy tablet: live links into ~/dotfiles, like the Macs.
      surface-pro7 = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-omarchy.nix ];
        extraSpecialArgs = { inherit dotfiles; liveDotfiles = true; };
      };

      # Omarchy laptop: same profile as the tablet.
      thinkpad-x230 = mkHomeConfig {
        system = systems.linux;
        modules = [ ./home/home-omarchy.nix ];
        extraSpecialArgs = { inherit dotfiles; liveDotfiles = true; };
      };

      # Darwin home-manager (if not using darwinModules)
      darwin = mkHomeConfig {
        system = systems.darwin;
        extraSpecialArgs = { inherit dotfiles; };
      };

      # Intel Darwin home-manager
      darwin-intel = mkHomeConfig {
        system = systems.darwin-intel;
        modules = [ sharedModules.home ];
        extraSpecialArgs = { inherit dotfiles; };
      };
    };

    # === Deploy-rs Configuration ===
    deploy = {
      # home.nix runs `npm install -g` on every activation, which can outlast
      # the default 30s and trigger a rollback of a working generation.
      confirmTimeout = 300;

      nodes = {
        # Debian node (home-manager only)
        vm98 = {
          hostname = "vm98";
          sshUser = username;
          remoteBuild = true;
          # modules = [
          #   {
          #     home-manager.users.${username} = import ./home-debian.nix;
          #   }
          # ];

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.debian;
          };
         };

        # Docker hosts (home-manager only, lean profile).  Docker and the
        # compose projects stay outside Nix.
        vm14 = {
          hostname = "vm14";
          sshUser = username;
          remoteBuild = true;

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.debian-server-syncthing;
          };
        };

        vm16 = {
          hostname = "vm16";
          sshUser = username;
          remoteBuild = true;

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.debian-server-croc-relay;
          };
        };

        # Debian AI node (home-manager only)
        vm97 = {
          hostname = "vm97";
          sshUser = username;
          remoteBuild = true;
          # modules = [
          #   {
          #     home-manager.users.${username} = import ./home-debian.nix;
          #   }
          # ];

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.debian-ai;
          };
         };

        # Omarchy tablet (home-manager only).  `hostname` is the SSH alias.
        # The account name differs from the Mac's, so deploy with
        # `USER=<remote user> deploy .#surface-pro7 -- --impure`.
        surface-pro7 = {
          hostname = "sp";
          sshUser = username;
          remoteBuild = true;

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.surface-pro7;
          };
        };

        # Omarchy laptop (home-manager only), deployed like surface-pro7.
        thinkpad-x230 = {
          hostname = "x230";
          sshUser = username;
          # One shared connection: the X230 refused new SSH connections during
          # activation, after the burst of them deploy-rs opens.
          sshOpts = [ "-o" "ControlMaster=auto" "-o" "ControlPath=/tmp/ssh-%C" "-o" "ControlPersist=120" ];
          remoteBuild = true;

          profiles.home = {
            user = username;
            path = deploy-rs.lib.${systems.linux}.activate.home-manager
              self.homeConfigurations.thinkpad-x230;
          };
        };
      };
    };

    # === Development Shells ===
    devShells = nixpkgs.lib.genAttrs [ systems.darwin systems.linux ] (system:
      let pkgs = mkPkgs system nixpkgs; in
      { default = pkgs.mkShell {
        name = "nix-config-dev";

        buildInputs = with pkgs; [
          # Essential tools
          vim
          git

          # Nix tools
          nixpkgs-fmt
          nil # Nix LSP

          # Deploy tools
          deploy-rs.packages.${system}.default
        ];

        shellHook = ''
          echo "🚀 Welcome to the Nix development environment!!"
          echo ""
          echo "Available commands:"
          echo "  dd            - deploy --dry-run"
          echo "  hm-switch     - home-manager switch --flake . --impure"
          echo "  darwin-switch - sudo darwin-rebuild switch --flake . --impure"
          echo "  nixos-switch  - sudo nixos-rebuild switch --flake . --impure"
          echo ""

          # Useful aliases
          alias dd="deploy --dry-run"
          alias hm-switch="home-manager switch --flake . --impure"
          alias darwin-switch="sudo darwin-rebuild switch --flake . --impure"
          alias nixos-switch="sudo nixos-rebuild switch --flake . --impure"
          alias nix-fmt="nixpkgs-fmt ."

          # Set up development environment
          export EDITOR="vim"
        '';
      }; }
    );

    # === Checks ===
    # Linux only: every deploy node is x86_64-linux, and darwin checks would
    # need a Linux builder, which fails `deploy` from the Macs.
    checks.${systems.linux} = deploy-rs.lib.${systems.linux}.deployChecks self.deploy;

    # === Formatters ===
    formatter = nixpkgs.lib.genAttrs [ systems.darwin systems.linux ] (system:
      (mkPkgs system nixpkgs).nixpkgs-fmt
    );

    # === Packages (optional - for custom packages) ===
    packages = nixpkgs.lib.genAttrs [ systems.darwin systems.linux ] (system:
      let pkgs = mkPkgs system nixpkgs; in
      {
        # Add custom packages here if needed
        # my-script = pkgs.writeShellScriptBin "my-script" ''
        #   echo "Hello from custom package!"
        # '';
      }
    );
  };
}
