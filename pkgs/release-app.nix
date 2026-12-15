# A GitHub-only app from its upstream linux release (x86_64), not built from
# source. Data rows come from pkgs/release-apps.json (scripts/gen-release-apps.py):
# the asset is a tarball with the program inside, or the program itself (raw).
# autoPatchelfHook points a dynamic binary at Nix's loader and libraries; a
# missing library fails the build here, not on the user's machine.
{ lib, stdenv, fetchurl, autoPatchelfHook, openssl, zlib, alsa-lib, systemd, name, repo, tag, version, asset, sha256, bin, raw, description ? "", homepage ? "" }:

stdenv.mkDerivation {
  pname = name;
  inherit version;
  src = fetchurl { url = "https://github.com/${repo}/releases/download/${tag}/${asset}"; inherit sha256; };
  nativeBuildInputs = [ autoPatchelfHook ];
  buildInputs = [ stdenv.cc.cc.lib openssl zlib alsa-lib (lib.getLib systemd) ];
  dontUnpack = raw;
  setSourceRoot = lib.optionalString (!raw) "sourceRoot=$(pwd)";
  dontStrip = true;
  dontConfigure = true;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    ${if raw then ''
      install -Dm755 $src $out/bin/${bin}
    '' else ''
      f=$(find . -type f -name '${bin}' | head -n 1)
      [ -n "$f" ] || { echo "${bin} not in ${asset}" >&2; exit 1; }
      install -Dm755 "$f" $out/bin/${bin}
    ''}
    runHook postInstall
  '';
  meta = {
    inherit description homepage;
    mainProgram = bin;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
}
