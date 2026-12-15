# tetron-nixos.desktop: the Debian collections as options. Each collection of
# the tetron-appstore (essentials, recommended, extras, tetron-wm-tools) is a
# list of packages; a host turns the ones it wants on and `nixos-rebuild switch`
# installs and upgrades them. Off by default: a host evaluates and builds only
# the collections it enables.
flake:
{ config, lib, pkgs, ... }:
let
  cfg = config.tetron-nixos.desktop;
  collections = lib.importJSON ../lib/collections.json;
  resolve = import ../lib/collection-packages.nix { inherit lib pkgs; };
  # option name -> collection name
  names = { essentials = "essentials"; recommended = "recommended"; extras = "extras"; wmTools = "tetron-wm-tools"; };
in {
  options.tetron-nixos.desktop = lib.mapAttrs (opt: coll: {
    enable = lib.mkEnableOption "the ${coll} collection (${toString (builtins.length collections.${coll})} apps of the Debian TetronOS)";
  }) names // {
    anyEnabled = lib.mkOption {
      type = lib.types.bool;
      readOnly = true;
      description = "True when any collection is on; the console overlay (no X11 libraries) and the no-GUI check then step aside.";
    };
    packages = lib.mkOption {
      type = lib.types.attrsOf (lib.types.listOf lib.types.package);
      readOnly = true;
      description = "Packages of each collection, enabled or not (for the Add apps dialog and size checks).";
    };
  };
  config = {
    tetron-nixos.desktop.anyEnabled = lib.any (opt: cfg.${opt}.enable) (builtins.attrNames names);
    tetron-nixos.desktop.packages = lib.mapAttrs (opt: coll: resolve collections.${coll}) names;
    environment.systemPackages = lib.concatLists (lib.mapAttrsToList (opt: coll: lib.optionals cfg.${opt}.enable cfg.packages.${opt}) names);
  };
}
