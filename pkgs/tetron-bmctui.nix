# tetron-bmctui: terminal UI for server BMCs. It runs ipmitool for all it does.
{ lib, rustPlatform, makeWrapper, ipmitool, src, version }:

rustPlatform.buildRustPackage {
  pname = "tetron-bmctui";
  inherit version src;
  postPatch = ''
    grep -qx 'version = "${version}"' Cargo.toml || { echo "version label ${version} does not match Cargo.toml" >&2; exit 1; }
  '';
  cargoLock.lockFile = "${src}/Cargo.lock";
  doCheck = false;
  nativeBuildInputs = [ makeWrapper ];
  postInstall = "wrapProgram $out/bin/tetron-bmctui --prefix PATH : ${lib.makeBinPath [ ipmitool ]}";
  meta = { description = "Terminal UI for server BMCs over IPMI"; homepage = "https://github.com/tetronos/tetron-bmctui"; mainProgram = "tetron-bmctui"; license = lib.licenses.mpl20; };
}
