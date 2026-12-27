# tetron-wm: the console window manager, from its release .deb. Its source is
# not published. The .deb is the one file that holds the program, the start
# page script and the license texts.
#
# autoPatchelfHook points the program at Nix's loader and at libgcc_s; it needs
# nothing else besides glibc.
{ lib, stdenv, fetchurl, dpkg, autoPatchelfHook, makeWrapper, fontconfig, chafa, curl, openssh, version, hashes }:

let
  system = stdenv.hostPlatform.system;
  arch = { x86_64-linux = "amd64"; aarch64-linux = "arm64"; }.${system} or (throw "tetron-wm: no release for ${system}");
in
stdenv.mkDerivation {
  pname = "tetron-wm";
  inherit version;
  src = fetchurl {
    url = "https://github.com/tetronos/tetron-wm/releases/download/v${version}/tetron-wm_${version}-1_${arch}.deb";
    sha256 = hashes.${arch};
  };
  nativeBuildInputs = [ dpkg autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib ];
  unpackPhase = ''
    runHook preUnpack
    dpkg-deb -x $src .
    runHook postUnpack
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 -t $out/bin usr/bin/tetron-wm usr/bin/tetron-wm-startpage
    mkdir -p $out/share/doc
    cp -r usr/share/doc/tetron-wm $out/share/doc/
    wrapProgram $out/bin/tetron-wm --prefix PATH : ${lib.makeBinPath [ fontconfig.bin chafa curl openssh ]}
    runHook postInstall
  '';
  # A program that does not load, or another version than the label, fails here.
  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/tetron-wm --version | grep -qx "tetron-wm ${version}"
  '';
  meta = {
    description = "Window manager and desktop for the terminal";
    homepage = "https://tetronos.github.io/tetron-wm/";
    mainProgram = "tetron-wm";
    # Up to 0.15.59 MIT; later versions are free for noncommercial use and may
    # be passed on unmodified (LICENSE and NOTICE.md in share/doc/tetron-wm).
    license = if lib.versionAtLeast "0.15.59" version then lib.licenses.mit else {
      shortName = "PolyForm-Strict-1.0.0";
      fullName = "PolyForm Strict License 1.0.0, with permission to pass on unmodified packages";
      url = "https://github.com/tetronos/tetron-wm/blob/main/NOTICE.md";
      free = false;
      redistributable = true;
    };
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" "aarch64-linux" ];
  };
}
