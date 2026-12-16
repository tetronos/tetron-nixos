# In-place upgrade to the desktop collections on an installed machine:
# tetron-nixos-upgrade (the command), the systemd template unit it runs as
# (tetron-nixos-upgrade@add-NAME / remove-NAME), a polkit rule that lets the
# tetron group start that unit without a password, and a world-readable log
# the Add apps dialog tails.
{ config, lib, pkgs, ... }:
{
  environment.systemPackages = [ pkgs.tetron-nixos-upgrade ];
  systemd.services."tetron-nixos-upgrade@" = {
    description = "tetron-nixos: %i desktop collection";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.tetron-nixos-upgrade}/bin/tetron-nixos-upgrade --instance %i";
      StandardOutput = "append:/var/log/tetron-nixos-upgrade.log";
      StandardError = "inherit";
      TimeoutStartSec = "infinity";
    };
    # A rebuild that restarts services must not cut this unit off.
    restartIfChanged = false;
    stopIfChanged = false;
  };
  security.polkit.extraConfig = ''
    polkit.addRule(function (action, subject) {
      if (action.id == "org.freedesktop.systemd1.manage-units" &&
          /^tetron-nixos-upgrade@(add|remove)-[A-Za-z:-]+\.service$/.test(action.lookup("unit")) &&
          subject.isInGroup("tetron")) {
        return polkit.Result.YES;
      }
    });
  '';
}
