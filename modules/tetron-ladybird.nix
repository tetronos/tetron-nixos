# programs.tetron-ladybird: the terminal web browser on the Ladybird engine.
# Standalone; x86_64 only (the package is the release build).
flake:
{ config, lib, pkgs, ... }:
let cfg = config.programs.tetron-ladybird; in {
  options.programs.tetron-ladybird = {
    enable = lib.mkEnableOption "tetron-ladybird, a web browser for the terminal on the Ladybird engine";
    package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.tetron-ladybird or flake.packages.${pkgs.stdenv.hostPlatform.system}.tetron-ladybird;
      defaultText = lib.literalExpression "pkgs.tetron-ladybird or tetron-nixos.packages.\${system}.tetron-ladybird";
      description = "The tetron-ladybird package.";
    };
  };
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ cfg.package ];
    # Ladybird reads system fonts through fontconfig: Liberation is what
    # Ladybird documents, DejaVu gives the monospace face of the cell font
    # stylesheet (the .deb depends on the same two).
    fonts.fontconfig.enable = lib.mkDefault true;
    fonts.packages = [ pkgs.liberation_ttf pkgs.dejavu_fonts ];
  };
}
