# tetron-amttui: terminal UI for Intel AMT machines. The connections are made by
# meshcmd (MeshCentral, Apache-2.0), the file of the tetron-amttui release; only
# its loader path is changed for Nix. tetron-amttui finds it through PATH.
{ lib, stdenv, rustPlatform, makeWrapper, patchelf, fetchurl, curl, openssl, src, version }:

let
  arch = stdenv.hostPlatform.parsed.cpu.name;
  meshcmd = fetchurl {
    url = "https://github.com/tetronos/tetron-amttui/releases/download/v${version}/meshcmd-1.2.5-linux-${arch}";
    sha256 = {
      x86_64 = "e2020878557cd6e6663c1681ac7d1bf7b424c946c664f966da6df2bd78551eed";
      aarch64 = "ae68c693ee1b3c133550bde8a9d2f7abd8a25ea50234a54a362b66e26cbef470";
    }.${arch};
  };
in
rustPlatform.buildRustPackage {
  pname = "tetron-amttui";
  inherit version src;
  postPatch = ''
    grep -qx 'version = "${version}"' Cargo.toml || { echo "version label ${version} does not match Cargo.toml" >&2; exit 1; }
  '';
  cargoLock.lockFile = "${src}/Cargo.lock";
  doCheck = false;
  dontStrip = true; # meshcmd carries its scripts behind the program
  nativeBuildInputs = [ makeWrapper patchelf ];
  postInstall = ''
    install -Dm755 ${meshcmd} $out/lib/tetron-amttui/meshcmd
    patchelf --set-interpreter ${stdenv.cc.bintools.dynamicLinker} $out/lib/tetron-amttui/meshcmd
    install -Dm644 packaging/meshcmd/LICENSES.txt $out/share/doc/tetron-amttui/meshcmd-LICENSES.txt
    wrapProgram $out/bin/tetron-amttui --prefix PATH : $out/lib/tetron-amttui:${lib.makeBinPath [ curl openssl ]}
  '';
  dontPatchELF = true;
  meta = { description = "Terminal UI for Intel AMT (vPro) machines"; homepage = "https://github.com/tetronos/tetron-amttui"; mainProgram = "tetron-amttui"; license = with lib.licenses; [ mpl20 asl20 ]; };
}
