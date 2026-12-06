# services.tetron-console: the Debian TetronOS console layout (tetron-os spec
# TetronosConsoleLayout). F3 (tty3) is the tetron console: VTium (Kitty and sixel
# pictures, touchpad tap) with kmscon as its fallback, or kmscon (console =
# "kmscon"); autologin, when set, happens only there. F1 (tty1) is a plain
# agetty login for rescue. F4 and F5 are VTium login prompts logind starts on
# demand; the other VTs get kmscon. The screen shows tty3 at boot unless a
# display manager is enabled. tetron-wm is started by tetron-session on a vtium
# or kmscon login (never over ssh, never nested), login shell fallback.
# Turns on programs.tetron-wm.
flake:
{ config, lib, pkgs, ... }:
let
  cfg = config.services.tetron-console;
  vtium = cfg.vtiumPackage;
  autologin = config.services.getty.autologinUser;
  # The login vtium runs on its pts: agetty as on Debian, so /etc/issue shows. vtium.conf
  # has no autologin (it is read on every VT); tty3 gets it from its ExecStart (--login),
  # the line tetron-wm console autologin writes into a drop-in on Debian.
  agettyLogin = autologinUser: [ "${pkgs.util-linux}/bin/agetty" "--login-program" "${pkgs.shadow}/bin/login" "--noclear" ]
    ++ lib.optionals (autologinUser != null) [ "--autologin" autologinUser ] ++ [ "-" "xterm-vtium" ];
  vtiumLogin = lib.concatStringsSep " " (agettyLogin null);
  vtiumTty3 = lib.concatStringsSep " " ([ "${vtium}/bin/vtium" "--vt=%I" "--no-switchvt" "--login" "--" ] ++ agettyLogin autologin);
  dm = config.services.displayManager.enable || config.services.xserver.enable;
  # The tetron console's unit on tty3.
  tty3Unit = if cfg.console == "vtium" then "vtium@tty3.service" else "kmsconvt@tty3.service";
  # F4 and F5: autovt@ttyN links to vtium@.service, so logind's on-demand autovt@ttyN
  # (kmsconvt@ on the other VTs) is vtium there, as the Debian per-instance links.
  autovtVtium = pkgs.runCommand "tetron-console-autovt-vtium" { } ''
    mkdir -p $out/lib/systemd/system
    for t in tty4 tty5; do ln -s ${vtium}/lib/systemd/system/vtium@.service "$out/lib/systemd/system/autovt@$t.service"; done
  '';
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
    enable = lib.mkEnableOption "the TetronOS console: VTium on tty3 (kmscon as fallback), a plain login on tty1, VTium logins on tty4 and tty5, and tetron-wm on the console logins";
    console = lib.mkOption {
      type = lib.types.enum [ "vtium" "kmscon" ];
      default = "vtium";
      description = "The tetron console on tty3: vtium (kmscon takes over when it fails), or kmscon.";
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

  # getty.target wants the tetron console on tty3 and the rescue login on tty1 (not with a
  # display manager, which owns tty1), instead of NixOS's autovt@tty1 / kmscon's
  # kmsconvt@tty1. logind does not start autovt@tty3 on a switch while vtium holds tty3.
  systemd.targets.getty.wants = lib.mkForce ([ tty3Unit ] ++ lib.optional (!dm) "tetron-rescue-getty.service");
  systemd.packages = lib.mkIf (cfg.console == "vtium") [ vtium autovtVtium ];
  systemd.services."vtium@tty3" = lib.mkIf (cfg.console == "vtium") {
    overrideStrategy = "asDropin";
    restartIfChanged = false;
    serviceConfig.ExecStart = lib.mkIf (autologin != null) [ "" vtiumTty3 ];
  };
  # The rescue login on tty1: agetty with getty@.service's settings (nixpkgs' kmscon module
  # suppresses getty@). No autologin. vtium and kmscon are not involved, so it works when
  # they do not.
  systemd.services.tetron-rescue-getty = lib.mkIf (!dm) {
    description = "Rescue login on tty1";
    after = [ "systemd-user-sessions.service" "plymouth-quit-wait.service" "getty-pre.target" ];
    before = [ "getty.target" ];
    conflicts = [ "rescue.service" ];
    unitConfig = { IgnoreOnIsolate = true; ConditionPathExists = "/dev/tty0"; };
    serviceConfig = {
      ExecStart = "${pkgs.util-linux}/bin/agetty --login-program ${config.services.getty.loginProgram} --noclear tty1 linux";
      Type = "idle";
      Restart = "always";
      RestartSec = 0;
      UtmpIdentifier = "tty1";
      TTYPath = "/dev/tty1";
      TTYReset = true;
      TTYVHangup = true;
      TTYVTDisallocate = true;
      IgnoreSIGPIPE = false;
      SendSIGHUP = true;
      KillMode = "process";
    };
    restartIfChanged = false;
  };
  # Show tty3 at boot when no display manager is enabled (Debian's
  # tetron-console-switch-to-tty3.service): consoles run with --no-switchvt, so this alone
  # decides what the screen shows.
  systemd.services.tetron-console-switch-to-tty3 = lib.mkIf (!dm) {
    description = "Show the tetron console (tty3) at boot";
    after = [ tty3Unit "systemd-logind.service" ];
    wants = [ "systemd-logind.service" ];
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${config.systemd.package}/bin/busctl call org.freedesktop.login1 /org/freedesktop/login1/seat/seat0 org.freedesktop.login1.Seat SwitchTo u 3";
    };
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

  # Start the desktop on a vtium or kmscon login only (tty3, F4, F5, the kmscon VTs); the
  # tty1 rescue login stays a shell.
  environment.loginShellInit = ''
    if [ -z "$TETRON_WM_ACTIVE" ] && [ -z "$SSH_CONNECTION" ]; then
      _tw=0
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
