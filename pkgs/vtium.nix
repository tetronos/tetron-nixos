# VTium, the console the Debian TetronOS runs on its VTs (https://github.com/vtium/vtium, MIT):
# the same upstream v0.1.0-alpha.12 release tarball and vendor archive (pinned by SHA-256 as in
# tetron-os packaging/vtium/build-in-container.sh), the same touchpad tap patch, the same
# features (images logind split gpu) and HWACCEL=off. Upstream's make install builds with the
# host toolchain (only its minspec and install-tree targets use a Debian sysroot), so it runs
# here as on Debian, with PREFIX in the store. The build downloads three font sources once;
# here they are fixed fetches put where its tools look for them ($XDG_CACHE_HOME/vtium).
# The gpu feature opens libEGL.so.1 and libgbm.so.1 at run time only when hwaccel is on; the
# binary finds them in /run/opengl-driver/lib (hardware.graphics), so mesa is not in the
# closure unless the system turns GPU drawing on.
{ lib, stdenv, fetchurl, rustc, cargo, pkg-config, clang, lld, python3, fontforge, ncurses,
  zstd, which, systemd, libxkbcommon, addDriverRunpath, patchelf }:

let
  upstream = "0.1.0-alpha.12";
  base = "https://github.com/vtium/vtium/releases/download/v${upstream}";
  vendor = fetchurl {
    url = "${base}/vtium-${upstream}-vendor.tar.zst";
    sha256 = "17d9d668c00da6b233181696989808363daedd0e8036d19b6444ab55fd116cf9";
  };
  # tools/fonts/pins.tsv and tools/cullet-mono/pins.tsv
  terminus = fetchurl {
    url = "https://downloads.sourceforge.net/project/terminus-font/terminus-font-4.49/terminus-font-4.49.1.tar.gz";
    sha256 = "d961c1b781627bf417f9b340693d64fc219e0113ad3a3af1a3424c7aa373ef79";
  };
  terminusTtf = fetchurl {
    url = "https://files.ax86.net/terminus-ttf/files/4.49.3/terminus-ttf-4.49.3.zip";
    sha256 = "0ead921d98d99a4590ffe6cd66dc037fc0a2ceea1c735d866ba73fe058257577";
  };
  fontPatcher = fetchurl {
    url = "https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/FontPatcher.zip";
    sha256 = "a8f11e511ed7c69e96680858c06b50a643ea7752e26d5cd13dd5e5cc53ab1760";
  };
in
stdenv.mkDerivation {
  pname = "vtium";
  version = "0.1.0-alpha.12";
  src = fetchurl {
    url = "${base}/vtium-${upstream}.tar.gz";
    sha256 = "b0b0c3ae43fa001a1285e7aa898fe02a0ef3c2b1b7416bb4863c8dfd45fbd2c1";
  };
  # Touchpad tap (as on Debian); trust the Nix store directory (root's, sticky, mode 1775).
  patches = [ ./patches/vtium-touchpad-tap.patch ./patches/vtium-trust-nix-store.patch ];
  # tools/vt/units.sh and friends start with #!/bin/bash.
  postPatch = ''
    patchShebangs tools
  '';

  nativeBuildInputs = [ rustc cargo pkg-config clang lld python3 fontforge ncurses zstd which patchelf ];
  buildInputs = [ systemd libxkbcommon ];

  postUnpack = ''
    tar --zstd -xf ${vendor} -C $sourceRoot
  '';

  # make install refuses an empty DESTDIR or /, so it stages under $TMPDIR/stage and the
  # store path is the PREFIX; its /etc files go to $out/etc for the NixOS module.
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR/home XDG_CACHE_HOME=$TMPDIR/cache
    mkdir -p $HOME $XDG_CACHE_HOME/vtium/fonts $XDG_CACHE_HOME/vtium/cullet-mono
    cp ${terminus} $XDG_CACHE_HOME/vtium/fonts/terminus-font-4.49.1.tar.gz
    cp ${terminusTtf} $XDG_CACHE_HOME/vtium/cullet-mono/terminus-ttf-4.49.3.zip
    cp ${fontPatcher} $XDG_CACHE_HOME/vtium/cullet-mono/FontPatcher.zip
    export CARGO_NET_OFFLINE=true
    # The Cullet Mono build reads FontForge's version from a stdout line "fontforge VERSION"
    # (its face pins name fontforge ${fontforge.version}); nixpkgs' FontForge prints its
    # version only in the banner on stderr. A wrapper answers --version, else runs FontForge.
    mkdir -p $TMPDIR/bin
    cat > $TMPDIR/bin/fontforge <<EOF
    #!${stdenv.shell}
    for a in "\$@"; do [ "\$a" = --version ] && { echo "fontforge ${fontforge.version}"; exit 0; }; done
    exec ${fontforge}/bin/fontforge "\$@"
    EOF
    chmod +x $TMPDIR/bin/fontforge
    export PATH=$TMPDIR/bin:$PATH
    make font-files
    make cullet-mono
    make install DESTDIR=$TMPDIR/stage PREFIX=$out PKGNAME=vtium \
      FEATURES="images logind split gpu" HWACCEL=off CARGO_BUILD_FLAGS=--frozen
    make install-terminfo DESTDIR=$TMPDIR/stage PREFIX=$out PKGNAME=vtium
    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall
    cp -a $TMPDIR/stage$out $out
    cp -a $TMPDIR/stage/etc $out/etc
    runHook postInstall
  '';

  # libEGL.so.1 and libgbm.so.1 (dlopen, hwaccel only) from /run/opengl-driver/lib.
  postFixup = ''
    patchelf --add-rpath ${addDriverRunpath.driverLink}/lib $out/bin/vtium
  '';

  doCheck = false;
  dontStrip = false;

  meta = {
    description = "Linux console that draws on DRM, with Kitty and sixel pictures (TetronOS build: touchpad tap)";
    homepage = "https://github.com/vtium/vtium";
    license = lib.licenses.mit;
    platforms = [ "x86_64-linux" ];
    mainProgram = "vtium";
  };
}
