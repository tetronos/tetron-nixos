# Debian collection name -> list of Nix packages, by lib/name-map.json.
# An unmapped name is an error, so the map stays complete when a collection grows.
{ lib, pkgs }:
let
  nm = lib.importJSON ./name-map.json;
  byPath = p: lib.attrByPath (lib.splitString "." p) (throw "tetron-nixos: no nixpkgs attribute ${p}") pkgs;
  one = n:
    if builtins.elem n (nm.drop ++ nm.later) then [ ]
    else if nm.rename ? ${n} then map byPath (lib.toList nm.rename.${n})
    else if builtins.elem n nm.suite then [ pkgs.${n} ]
    else if builtins.elem n nm."nixpkgs-same-name" then [ (byPath n) ]
    else if pkgs.tetronReleaseApps ? ${n} then [ pkgs.tetronReleaseApps.${n} ]
    else throw "tetron-nixos: collection app ${n} is not in lib/name-map.json or pkgs/release-apps.json";
in names: lib.unique (lib.concatMap one names)
