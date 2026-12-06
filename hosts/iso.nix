# Live ISO: server-like, console only, with the installer. Live user tetronos, autologin.
{ config, lib, pkgs, modulesPath, ... }:
let
  # The first run of a boot records the password hashes the accounts boot with; ssh takes
  # passwords once no account still has one of them.
  liveSshPassword = pkgs.writeShellScript "tetronos-live-ssh-password" ''
    set -eu
    PATH=${lib.makeBinPath [ pkgs.coreutils pkgs.gawk config.systemd.package ]}
    d=/run/tetronos
    conf=/etc/ssh/sshd_config.d/30-tetronos-live-password.conf
    mkdir -p "$d" /etc/ssh/sshd_config.d
    [ -e "$d/live-default-hashes" ] || awk -F: '$2 !~ /^[!*]/ && length($2) > 1 { print $2 }' /etc/shadow > "$d/live-default-hashes"
    if awk -F: 'NR == FNR { h[$0]; next } ($2 in h) { f = 1 } END { exit !f }' "$d/live-default-hashes" /etc/shadow; then
      v=no; echo "an account still has its default password; ssh password login stays off (run passwd to enable it)"
    else
      v=yes; echo "no account has its default password; ssh password login is on"
    fi
    printf '# Written by tetronos-live-ssh-password\nPasswordAuthentication %s\n' "$v" > "$conf"
    # --no-block: this unit is ordered before sshd, so a reload job that waits would wait for it.
    if [ "''${1:-}" = --reload ] && systemctl -q is-active sshd.service; then systemctl --no-block reload sshd.service; fi
  '';
in
{
  imports = [ "${modulesPath}/installer/cd-dvd/iso-image.nix" ];

  isoImage.makeEfiBootable = true;
  isoImage.makeUsbBootable = true;
  isoImage.squashfsCompression = "zstd -Xcompression-level 19";
  image.baseName = lib.mkForce "tetronos-nixos-0.15.10-${pkgs.stdenv.hostPlatform.system}";

  # Boot menu as on the Debian TetronOS ISO: the splash with the menu over
  # its lower half, entries "TetronOS live ...". GRUB (UEFI) uses the live
  # theme, syslinux (BIOS) the Debian stdmenu colors.
  system.nixos.label = "live";
  isoImage.appendToMenuLabel = "";
  isoImage.grubTheme = config.tetron-nixos.branding.theme;
  isoImage.efiSplashImage = "${config.tetron-nixos.branding.theme}/splash.png";
  isoImage.splashImage = "${config.tetron-nixos.branding.theme}/splash.png";
  isoImage.syslinuxTheme = ''
    MENU TITLE TetronOS
    MENU RESOLUTION 640 480
    MENU CLEAR
    MENU VSHIFT 12
    MENU ROWS 10
    MENU HELPMSGROW 15
    MENU CMDLINEROW 16
    MENU TIMEOUTROW 16
    MENU TABMSGROW 18
    MENU MARGIN 0
    MENU COLOR TITLE   * #FFFFFFFF *
    MENU COLOR BORDER  * #00000000 #00000000 none
    MENU COLOR SEL     * #ffffffff #c04caf50 *
    MENU COLOR HOTSEL  1;7;37;40 #ffffffff #c04caf50 *
    MENU COLOR TABMSG  * #ffffffff #00000000 *
    MENU COLOR HELP    37;40 #ffdddd00 #00000000 none
  '';

  # The live system is named for itself, as on the Debian live ISO (tetronos@tetronos).
  networking.hostName = "tetronos";
  # sshd runs from boot; it takes passwords only once no account has the password it booted
  # with (tetronos, public: every TetronOS flavor starts with it), as the Debian live ISO's
  # live-ssh-password. The main config leaves PasswordAuthentication out, so the drop-in this
  # writes decides (base.nix includes /etc/ssh/sshd_config.d/*.conf; 30 is read before
  # tetronos-ssh-temp's 39 Match block).
  tetron-nixos.sshAtBoot = true;
  services.openssh.settings.PasswordAuthentication = lib.mkForce null;
  systemd.services.tetronos-live-ssh-password = {
    description = "TetronOS live: ssh password login only after the default password is changed";
    before = [ "sshd.service" ];
    wantedBy = [ "sshd.service" ];
    serviceConfig = { Type = "oneshot"; ExecStart = "${liveSshPassword} --reload"; };
  };
  systemd.paths.tetronos-live-ssh-password = {
    description = "TetronOS live: re-check ssh password login when passwords change";
    wantedBy = [ "multi-user.target" ];
    pathConfig.PathChanged = "/etc/shadow";
  };

  # Spike only: Intel wifi for the ThinkPad P1. The policy (module default) is
  # the full Debian tetronos-firmware-wifi set.
  tetron-nixos.firmware.wifi = [ "iwlwifi-*" "intel/iwlwifi" ];

  users.users.tetronos = { isNormalUser = true; extraGroups = [ "wheel" "tetron" "video" "input" "networkmanager" ]; initialPassword = "tetronos"; };
  security.sudo.wheelNeedsPassword = false;
  services.getty.autologinUser = "tetronos";
  services.tetron.operator = "tetronos";

  documentation.enable = false;
  documentation.man.enable = false;
  documentation.nixos.enable = false;
  environment.defaultPackages = [ ];

  system.stateVersion = "26.05";
}
