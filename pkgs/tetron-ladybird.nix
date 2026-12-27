# tetron-ladybird: the terminal web browser on the Ladybird engine, from its
# release zip (x86_64 only), not built from source: Ladybird needs vcpkg and a
# pinned clang-22, a large build that the release already did.
#
# autoPatchelfHook points every program and library at Nix's loader and at
# the store paths of the system libraries the .deb takes from apt (PulseAudio, PipeWire,
# Vulkan, X11-xcb, libdrm, libatomic in gcc's lib). The bundled Ladybird
# libraries resolve inside the package. The FFmpeg libraries are opened with
# dlopen by name, which only searches RUNPATH, so lib/ is appended to every
# RUNPATH.
#
# The tree keeps its layout under lib/tetron-ladybird because Ladybird finds
# its helper processes (libexec) and resources (share/Lagom) relative to the
# real program path; the bin/ wrapper execs that path.
{ lib, stdenv, fetchurl, unzip, autoPatchelfHook, makeWrapper, libpulseaudio, pipewire, vulkan-loader, libx11, libxcb, libdrm, version, sha256 }:

stdenv.mkDerivation {
  pname = "tetron-ladybird";
  inherit version;
  src = fetchurl {
    url = "https://github.com/tetronos/tetron-ladybird/releases/download/v${version}/tetron-ladybird.linux-amd64.zip";
    inherit sha256;
  };
  sourceRoot = "tetron-ladybird";
  nativeBuildInputs = [ unzip autoPatchelfHook makeWrapper ];
  buildInputs = [ stdenv.cc.cc.lib libpulseaudio pipewire vulkan-loader libx11 libxcb libdrm ];
  # Optional: Ladybird opens libgbm only for GPU buffers, which the terminal
  # browser does not use (it paints on the CPU).
  autoPatchelfIgnoreMissingDeps = [ "libgbm.so.1" ];
  appendRunpaths = [ "${placeholder "out"}/lib/tetron-ladybird/lib" ];
  dontStrip = true; # stripped by the release script already
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib/tetron-ladybird $out/bin $out/share/doc/tetron-ladybird
    cp -r bin lib libexec share $out/lib/tetron-ladybird/
    cp -r share/doc/licenses $out/share/doc/tetron-ladybird/
    makeWrapper $out/lib/tetron-ladybird/bin/tetron-ladybird $out/bin/tetron-ladybird
    runHook postInstall
  '';
  # libicudata is one large table that patchelf moves without moving the symbol
  # that names it: ICU then has no data, and pages crash on text segmentation and
  # time zones. It needs no other library, so it stays as released.
  dontAutoPatchelf = true;
  postFixup = ''
    icu=$(echo $out/lib/tetron-ladybird/lib/libicudata.so.*)
    cp "$icu" "$TMPDIR/icudata"
    autoPatchelf -- $out
    cp -f "$TMPDIR/icudata" "$icu"
  '';
  # The version option loads every linked library: a missing one fails here.
  doInstallCheck = true;
  installCheckPhase = ''
    $out/bin/tetron-ladybird --version | grep -qx "tetron-ladybird ${version}"
    ( cd "$NIX_BUILD_TOP/$sourceRoot/lib" && cmp libicudata.so.* $out/lib/tetron-ladybird/lib/libicudata.so.* )
  '';
  meta = {
    description = "Web browser for the terminal built on the Ladybird engine";
    homepage = "https://github.com/tetronos/tetron-ladybird";
    mainProgram = "tetron-ladybird";
    license = with lib.licenses; [ bsd3 bsd2 ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
}
