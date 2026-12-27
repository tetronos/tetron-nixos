# The app suite of TetronOS, on by default so that a live session and a fresh
# installation show it: tetron-ladybird (web), casttui (Chromecast),
# tetron-bmctui (server BMCs) and tetron-amttui (Intel AMT).
flake:
{ config, lib, pkgs, ... }:
let packages = flake.packages.${pkgs.stdenv.hostPlatform.system}; in {
  options.tetron-nixos.suite.enable = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = "The TetronOS app suite: tetron-ladybird, casttui, tetron-bmctui, tetron-amttui.";
  };
  config = lib.mkIf config.tetron-nixos.suite.enable {
    programs.tetron-ladybird.enable = true;
    # From stock nixpkgs: with the console overlay its dependencies would compile.
    programs.casttui = { enable = true; package = packages.casttui; openFirewall = true; };
    environment.systemPackages = [ packages.tetron-bmctui packages.tetron-amttui ];
  };
}
