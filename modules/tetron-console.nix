# services.tetron-console: VTium on tty1 (as on the Debian TetronOS: Kitty and
# sixel pictures, touchpad tap) with kmscon as its fallback and on the other
# VTs, or kmscon everywhere (console = "kmscon"). tetron-wm is started by
# tetron-session on the primary console login (never over ssh, never nested),
# login shell fallback. Standalone; for a machine without a display manager.
# Turns on programs.tetron-wm.
flake:
{ config, lib, pkgs, ... }:
let
  cfg = config.services.tetron-console;
  vtium = cfg.vtiumPackage;
  autologin = config.services.getty.autologinUser;
  # The login vtium runs on its pts: agetty as on Debian, so /etc/issue shows and autologin
  # works the same way on both consoles.
  vtiumLogin = lib.concatStringsSep " " ([ "${pkgs.util-linux}/bin/agetty" "--login-program" "${pkgs.shadow}/bin/login" "--noclear" ]
    ++ lib.optionals (autologin != null) [ "--autologin" autologin ] ++ [ "-" "xterm-vtium" ]);
  dejavu = "${pkgs.dejavu_fonts}/share/fonts/truetype";
  # vtium renders only the fonts /etc/vtium/batch.conf lists: its fresh-install list (its
  # own fonts, palettes, pointers) plus DejaVu Sans Mono, which vtium.conf names.
  batchConf = pkgs.runCommand "vtium-batch.conf" { } ''
    { echo "# tetron-nixos: vtium's fresh-install list and DejaVu Sans Mono"
      ls -d ${vtium}/share/vtium/fonts/* ${vtium}/share/vtium/palettes/* ${vtium}/share/vtium/pointers.svg
      echo ${dejavu}/DejaVuSansMono.ttf
      echo ${dejavu}/DejaVuSansMono-Bold.ttf
    } > $out
  '';
  # When vtium fails for good, its OnFailure= starts vtium-getty@VT: start kmscon there
  # instead of a getty (as tetronos-console's console-fallback on Debian).
  consoleFallback = pkgs.writeShellScript "tetron-console-fallback" ''
    vt=$1
    [ -n "$vt" ] || exit 1
    echo "vtium@$vt failed: starting kmsconvt@$vt"
    exec ${config.systemd.package}/bin/systemctl --no-block start "kmsconvt@$vt.service"
  '';
  tetron-session = pkgs.writeShellScriptBin "tetron-session" ''
    command -v tetron-wm >/dev/null 2>&1 || exec "''${SHELL:-/bin/sh}" -l
    export TETRON_WM_ACTIVE=1
    if tetron-wm ls 2>/dev/null | grep -qE ' (attached|detached) '; then
      tetron-wm attach -d
    else
      tetron-wm
    fi
    exec "''${SHELL:-/bin/sh}" -l
  '';
in {
  options.services.tetron-console = {
    enable = lib.mkEnableOption "the TetronOS console: VTium on tty1 (kmscon as fallback and on the other VTs) and tetron-wm on tty1";
    console = lib.mkOption {
      type = lib.types.enum [ "vtium" "kmscon" ];
      default = "vtium";
      description = "The console on tty1: vtium (kmscon takes over when it fails), or kmscon.";
    };
    vtiumPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.vtium or flake.packages.${pkgs.stdenv.hostPlatform.system}.vtium;
      defaultText = lib.literalExpression "tetron-nixos.packages.\${system}.vtium";
      description = "VTium with the touchpad tap patch.";
    };
    hwaccel = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Let vtium draw with the GPU (hwaccel = on; turns on hardware.graphics, which adds mesa).";
    };
    kmsconPackage = lib.mkOption {
      type = lib.types.package;
      default = pkgs.kmscon-tetron or flake.packages.${pkgs.stdenv.hostPlatform.system}.kmscon;
      defaultText = lib.literalExpression "tetron-nixos.packages.\${system}.kmscon";
      description = "kmscon with the touchpad tap patch.";
    };
  };

  config = lib.mkIf cfg.enable {
  programs.tetron-wm.enable = true;
  services.kmscon = {
    enable = true;
    package = cfg.kmsconPackage;
    hwRender = false;
    fonts = [ { name = "DejaVu Sans Mono"; package = pkgs.dejavu_fonts; } ];
    term = "xterm-256color";
    extraConfig = ''
      mouse
      touchpad-tap
      xkb-layout=us
      font-size=14
    '';
  };
  console.packages = [ pkgs.terminus_font ];

  # VTium on tty1. NixOS pulls autovt@tty1 into getty.target, and kmscon's module makes
  # autovt@ an alias of kmsconvt@; with vtium, getty.target wants vtium@tty1 instead, so
  # kmscon runs on tty1 only as vtium's fallback (vtium@ conflicts with kmsconvt@ on the same
  # VT). The other VTs keep kmscon through autovt@, which logind starts on a VT switch.
  systemd.targets.getty.wants = lib.mkIf (cfg.console == "vtium") (lib.mkForce [ "vtium@tty1.service" ]);
  systemd.packages = lib.mkIf (cfg.console == "vtium") [ vtium ];
  systemd.services."vtium@tty1" = lib.mkIf (cfg.console == "vtium") {
    overrideStrategy = "asDropin";
    restartIfChanged = false;
  };
  systemd.services."vtium-getty@" = lib.mkIf (cfg.console == "vtium") {
    overrideStrategy = "asDropin";
    serviceConfig.ExecStart = [ "" "${consoleFallback} %i" ];
  };
  # The accounts of vtium's privilege split and of its image helper (upstream's sysusers files).
  users.users = lib.mkIf (cfg.console == "vtium") (lib.genAttrs [ "vtium" "vtium-session" "vtium-image" ] (n: {
    isSystemUser = true; group = n; description = "vtium (${n})";
  }));
  users.groups = lib.mkIf (cfg.console == "vtium") (lib.genAttrs [ "vtium" "vtium-session" "vtium-image" ] (_: { }));
  hardware.graphics.enable = lib.mkIf (cfg.console == "vtium" && cfg.hwaccel) true;
  environment.etc = lib.mkIf (cfg.console == "vtium") {
    "vtium/fonts".source = "${vtium}/etc/vtium/fonts";
    "vtium/vtium.conf.example".source = "${vtium}/etc/vtium/vtium.conf.example";
    "vtium/batch.conf".source = batchConf;
    # As the Debian tetronos-console vtium.conf: text the size of kmscon's (DejaVu Sans Mono
    # 14 at 72 DPI, 7x14 cells), touchpad tap, us keyboard; tetron-wm sets the text size per
    # user with CSI 8 t (allow-window-ops).
    "vtium/vtium.conf".text = ''
      login=${vtiumLogin}
      touchpad-tap
      xkb-layout=us
      font-name=${dejavu}/DejaVuSansMono.ttf
      font-size=14
      display-dpi=72
      allow-window-ops
    '' + lib.optionalString cfg.hwaccel "hwaccel=on\n";
  };
  # Terminus in the system profile too: tetron-wm reads console fonts from
  # XDG_DATA_DIRS (/run/current-system/sw/share/consolefonts) for screenshots.
  environment.systemPackages = [ tetron-session pkgs.terminus_font ] ++ lib.optional (cfg.console == "vtium") vtium;
  environment.pathsToLink = [ "/share/consolefonts" ];

  # Start the desktop on a vtium or kmscon (or tty1) login only.
  environment.loginShellInit = ''
    if [ -z "$TETRON_WM_ACTIVE" ] && [ -z "$SSH_CONNECTION" ]; then
      _tw=0
      [ "$(tty)" = /dev/tty1 ] && _tw=1
      _p=$PPID
      while [ "$_tw" = 0 ] && [ "''${_p:-0}" -gt 1 ]; do
        case "$(cat /proc/$_p/comm 2>/dev/null)" in vtium*|kmscon) _tw=1 ;; esac
        _p=$(awk '/^PPid:/{print $2}' /proc/$_p/status 2>/dev/null)
      done
      [ "$_tw" = 1 ] && { unset _tw _p; exec ${tetron-session}/bin/tetron-session; }
      unset _tw _p
    fi
  '';
  };
}
