{
  description = "tetron-nixos: the NixOS flavour of TetronOS (spike 0)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    tetron-src = { url = "github:tetronos/tetron/v0.16.2"; flake = false; };
    # Same kmscon as the Debian TetronOS (10.0.4); nixpkgs 26.05 ships 9.3.5,
    # which the touchpad patch does not fit (src/config.c and friends differ).
    kmscon-src = { url = "github:kmscon/kmscon/v10.0.4"; flake = false; };
    # kmscon 10.0.4 needs libtsm >= 4.8.0 (its wrap file pins v4.8.0); nixpkgs has 4.5.0.
    libtsm-src = { url = "github:kmscon/libtsm/v4.8.0"; flake = false; };
    tetron-tui-src = { url = "github:tetronos/tetron-tui/v0.15.9"; flake = false; };
    casttui-src = { url = "github:tetronos/casttui/v0.16.0"; flake = false; };
    tetron-bmctui-src = { url = "github:tetronos/tetron-bmctui/v0.16.0"; flake = false; };
    tetron-amttui-src = { url = "github:tetronos/tetron-amttui/v0.16.0"; flake = false; };
    # Debian TetronOS sources reused here (tetronos-ssh-temp). tetron-os v0.16.0.
    tetron-os-src = { url = "github:tetronos/tetron-os/4f5647566333f564ffdec097361b9b4d621c648b"; flake = false; };
    # Partitioning for the installer (plan section 12).
    disko = { url = "github:nix-community/disko/latest"; inputs.nixpkgs.follows = "nixpkgs"; };
  };

  outputs = inputs@{ self, nixpkgs, disko, tetron-src, tetron-tui-src, casttui-src, tetron-bmctui-src, tetron-amttui-src, tetron-os-src, kmscon-src, libtsm-src }:
    let
      lib = nixpkgs.lib;
      system = "x86_64-linux";
      # The suite: our own packages only, on stock nixpkgs. Overrides no
      # nixpkgs package, so a desktop NixOS or any distro with Nix can use it
      # and every dependency comes from cache.nixos.org.
      suite = final: prev: {
        tetron = final.callPackage ./pkgs/tetron.nix { src = tetron-src; version = "0.16.2"; };
        # Release .deb, not source: the hashes are the release's .deb.sha256 files.
        tetron-wm = final.callPackage ./pkgs/tetron-wm.nix {
          version = "0.15.59";
          hashes = {
            amd64 = "66e8e6b115718a279de65d49e2613cbc528b477666e2ef0ac6e7e92cb99d27a3";
            arm64 = "76272795ba001847932f639a5ae1b1def5ab634cac107757f3fc18f518ce8dcb";
          };
        };
        tetron-tui = final.callPackage ./pkgs/tetron-tui.nix { src = tetron-tui-src; version = "0.15.9"; };
        casttui = final.callPackage ./pkgs/casttui.nix { src = casttui-src; version = "0.16.0"; };
        tetron-bmctui = final.callPackage ./pkgs/tetron-bmctui.nix { src = tetron-bmctui-src; version = "0.16.0"; };
        tetron-amttui = final.callPackage ./pkgs/tetron-amttui.nix { src = tetron-amttui-src; version = "0.16.0"; };
        # Release zip, not source: the hash is the release's .zip.sha256.
        tetron-ladybird = final.callPackage ./pkgs/tetron-ladybird.nix {
          version = "0.16.9"; sha256 = "82587f51af13a9cdf25a9d861376f3e2e55c5d6cc9abfd36bd4ce08c9e3e4a6b";
        };
        # GitHub-only apps of the collections, from their upstream releases.
        tetronReleaseApps = lib.mapAttrs (n: a: final.callPackage ./pkgs/release-app.nix (a // { name = n; })) (lib.importJSON ./pkgs/release-apps.json);
        tetronos-ssh-temp = final.callPackage ./pkgs/tetronos-ssh-temp.nix { src = tetron-os-src; };
        # The console on the VTs (as on the Debian TetronOS); kmscon is the fallback.
        vtium = final.callPackage ./pkgs/vtium.nix { libxkbcommon = final.libxkbcommon-console; };
        libxkbcommon-console = final.callPackage ./pkgs/libxkbcommon-console.nix { };
        # kmscon 10.0.4 with the touchpad tap patch, under its own name so
        # nixpkgs' kmscon stays; libtsm 4.8 is private to it.
        kmscon-tetron = final.callPackage ./pkgs/kmscon.nix {
          inherit (prev) kmscon;
          src = kmscon-src;
          libtsm = prev.libtsm.overrideAttrs { version = "4.8.0"; src = libtsm-src; };
        };
      };
      # The TetronOS console system: no GUI anywhere (modules/no-gui.nix
      # enforces it). System-wide rebuilds, so only the edition uses this.
      console = final: prev: {
        pipewire = final.callPackage ./pkgs/pipewire-console.nix { inherit (prev) pipewire; };
        # alsa-utils bundles alsa-plugins, whose full ffmpeg pulls SDL, zenity and GTK.
        alsa-plugins = prev.alsa-plugins.override { ffmpeg = final.ffmpeg-headless; };
        # dbus without X11 autolaunch, cairo and pango without Xlib, XCB, Xft,
        # Xrender: kmscon, chafa (tetron-wm) and NixOS's own tools all get these.
        dbus = prev.dbus.override { x11Support = false; };
        cairo = prev.cairo.override { x11Support = false; xcbSupport = false; };
        pango = prev.pango.override { x11Support = false; };
      };
      # Edition tools: boot theme and installer.
      edition = final: prev: {
        # Boot splash and theme (modules/branding.nix). Built date: this flake's commit.
        tetron-boot-theme = args: final.callPackage ./pkgs/tetron-boot-theme.nix ({
          stock = nixpkgs.legacyPackages.${system};
          src = tetron-os-src;
          # "built DATE" from this flake's own date; a copy without one (the
          # installed host's path input) shows the pinned nixpkgs date instead.
          built = let
            day = d: "${builtins.substring 0 4 d}-${builtins.substring 4 2 d}-${builtins.substring 6 2 d}";
            own = self.lastModified or 0;
          in if own > 0 then "built ${day self.lastModifiedDate}" else "nixpkgs ${day nixpkgs.lastModifiedDate}";
        } // args);
        tetron-nixos-upgrade = final.writeShellApplication {
          name = "tetron-nixos-upgrade";
          runtimeInputs = with final; [ jq git util-linux coreutils gawk gnugrep gnused ];
          # The script uses the system's nixos-rebuild and nix (PATH, last).
          text = builtins.readFile ./pkgs/tetron-nixos-upgrade.sh;
        };
        tetron-nixos-install = final.writeShellApplication {
          name = "tetron-nixos-install";
          # disko from nixpkgs (same 1.13.0 as the input): it shares this
          # nixpkgs source and systemd; the flake's package embedded a second
          # copy of each (197 MiB and 179 MiB). The input gives the module only.
          runtimeInputs = with final; [ jq git util-linux coreutils nixos-install-tools final.disko ];
          text = builtins.readFile ./pkgs/tetron-nixos-install.sh;
        };
      };
      overlay = lib.composeManyExtensions [ suite console edition ];
      # Linux platforms the suite packages are built for (no macOS: USER).
      systems = [ "x86_64-linux" "aarch64-linux" ];
      # tetron-wm after 0.15.59 is not under a free license (pkgs/tetron-wm.nix):
      # allowed by name, so every other package still has to be free.
      allowWm = { allowUnfreePredicate = p: lib.getName p == "tetron-wm"; };
      suitePkgs = sys: import nixpkgs { system = sys; overlays = [ suite ]; config = allowWm; };
      pkgs = import nixpkgs { inherit system; overlays = [ overlay ]; config = allowWm; };
      # sharedModules without the overlay, for nixosTests (their pkgs is fixed
      # and already has the overlay); modules adds it for real systems.
      # The console overlay (no X11 in cairo, pango, dbus, pipewire) goes only to
      # a system with no desktop collection on: the collections' apps link those
      # libraries and would otherwise compile from source (and gtk fails to build).
      consoleOverlayModule = { config, lib, ... }: {
        nixpkgs.config = allowWm;
        nixpkgs.overlays = [ (lib.composeManyExtensions [ suite edition ]) ]
          ++ lib.optional (!config.tetron-nixos.desktop.anyEnabled) console;
      };
      modules = [ consoleOverlayModule ] ++ sharedModules;
      # One module per suite component, each usable alone on any NixOS.
      desktopModule = import ./modules/desktop.nix self;
      componentModules = {
        tetron = import ./modules/tetron.nix self;
        tetron-tui = import ./modules/tetron-tui.nix self;
        tetron-wm = import ./modules/tetron-wm.nix self;
        tetron-console = import ./modules/tetron-console.nix self;
        casttui = import ./modules/casttui.nix self;
        tetron-ladybird = import ./modules/tetron-ladybird.nix self;
      };
      sharedModules = lib.attrValues componentModules ++ [ desktopModule (import ./modules/suite.nix self) ./modules/upgrade.nix ./modules/edition.nix ./modules/no-gui.nix ./modules/firmware-wifi.nix ./modules/base.nix ./modules/sound.nix ./modules/branding.nix ./modules/storage.nix ];
      # What an installed machine's host flake gets as its tetron-nixos copy.
      source = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [ ./flake.nix ./flake.lock ./lib ./modules ./pkgs ./hosts ./tests ./vm/ladybird-check.sh ];
      };
      # The live ISO carries the source and every flake input, so the installer
      # evaluates the host flake without fetching sources. It also carries one
      # complete installed system: the live system lacks outputs an installed one
      # has (man pages, GRUB), and Nix compiles a whole package for one missing
      # output. With it the installer copies, and builds only what is the host's own.
      installerModule = { pkgs, ... }: {
        environment.etc."tetron-nixos/source".source = source;
        environment.systemPackages = [ pkgs.tetron-nixos-install ];
        system.extraDependencies = map (i: i.outPath) (lib.attrValues (removeAttrs inputs [ "self" ]))
          ++ [ installTarget.config.system.build.toplevel ];
      };
      installTarget = self.lib.mkHost {
        install = { disk = "/dev/disk/by-id/none"; hostname = "tetronos"; user = { name = "tetronos"; hashedPassword = "!"; }; };
      };
    in {
      overlays = { default = overlay; inherit suite console edition; };
      lib.mkHost = { install, hardware ? null }: nixpkgs.lib.nixosSystem {
        inherit system;
        modules = modules ++ [ disko.nixosModules.disko (import ./lib/host.nix install) ] ++ lib.optional (hardware != null) hardware;
      };
      # Components alone (services.tetron, programs.tetron-tui, programs.tetron-wm,
      # services.tetron-console), or the whole edition as default.
      nixosModules = componentModules // {
        desktop = desktopModule;
        default = { imports = modules; };
      };

      # Suite packages on stock nixpkgs, for every Linux platform; the edition
      # images on x86_64 only.
      packages = lib.genAttrs systems (sys:
        let p = suitePkgs sys; in {
          inherit (p) tetron tetron-wm tetron-tui casttui tetron-bmctui tetron-amttui tetronos-ssh-temp;
          kmscon = p.kmscon-tetron;
        } // lib.optionalAttrs (sys == system) {
          inherit (pkgs) tetron-nixos-install tetron-ladybird vtium;
        } // lib.optionalAttrs (sys == system) (lib.mapAttrs' (n: names: lib.nameValuePair "collection-${n}" ((suitePkgs sys).buildEnv { name = "tetron-collection-${n}"; paths = import ./lib/collection-packages.nix { inherit lib; pkgs = suitePkgs sys; } names; ignoreCollisions = true; })) (lib.importJSON ./lib/collections.json))
        // lib.optionalAttrs (sys == system) {
          iso = self.nixosConfigurations.iso.config.system.build.isoImage;
          iso-baseline = self.nixosConfigurations.iso-baseline.config.system.build.isoImage;
          default = self.packages.${system}.iso;
        });

      nixosConfigurations = {
        iso = nixpkgs.lib.nixosSystem { inherit system; modules = modules ++ [ ./hosts/iso.nix installerModule ]; };
        # Baseline for the size comparison: the stock minimal installer, unchanged.
        iso-baseline = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [ "${nixpkgs}/nixos/modules/installer/cd-dvd/installation-cd-minimal.nix" ];
        };
      };

      checks.${system} = {
        mesh = import ./tests/mesh.nix { inherit pkgs; modules = sharedModules; };
        # Components alone, on stock nixpkgs.
        standalone = import ./tests/standalone.nix { pkgs = nixpkgs.legacyPackages.${system}; inherit componentModules; };
        gui-untouched = import ./tests/gui-untouched.nix { inherit nixpkgs componentModules system; };
      };
    };
}
