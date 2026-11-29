# Each suite component alone on a plain NixOS: stock nixpkgs, no tetron-nixos
# overlay, base or no-GUI rule. The node imports only the component modules
# and turns on the daemon, tetron-tui, tetron-wm, casttui and tetron-ladybird (not the console: a test
# VM keeps its serial console).
{ pkgs, componentModules }:
pkgs.testers.runNixOSTest {
  name = "tetron-standalone";
  nodes.plain = { pkgs, ... }: {
    imports = [ componentModules.tetron componentModules.tetron-tui componentModules.tetron-wm componentModules.casttui componentModules.tetron-ladybird ];
    services.tetron = { enable = true; operator = "alice"; };
    programs.tetron-tui.enable = true;
    programs.tetron-wm = { enable = true; desktop.enable = true; };
    programs.casttui = { enable = true; openFirewall = true; };
    programs.tetron-ladybird.enable = true;
    users.users.alice = { isNormalUser = true; extraGroups = [ "tetron" ]; };
    environment.systemPackages = [ pkgs.jq ];
  };
  testScript = ''
    plain.wait_for_unit("tetron.service")
    plain.wait_until_succeeds("tetron status --json | jq -e .daemon_version", timeout=60)
    plain.wait_for_unit("tetron-operator.service")
    plain.succeed("tetron-tui --version >&2")
    plain.succeed("tetron-wm --version >&2")
    plain.succeed("fc-list | grep -q 'Symbols Nerd Font'")
    plain.succeed("command -v mc")
    plain.succeed("casttui --help >&2")
    # tetron-ladybird opens a local page in a pseudo terminal; its text must
    # appear in the output (cursor moves place each character, so escape
    # sequences and spaces are dropped first). This needs the module's
    # monospace font: without one WebContent stops at start.
    plain.succeed("tetron-ladybird --version >&2")
    plain.succeed("su - alice -c 'mkdir -p p && echo \"<p>Release check page: tetron works.</p>\" > p/index.html'")
    plain.succeed("su - alice -c 'TERM=xterm-256color timeout 30 script -qfec \"stty cols 120 rows 40; tetron-ladybird file:///home/alice/p/index.html\" out >/dev/null 2>&1 || true'")
    plain.succeed("sed -e 's/\\x1b\\[[0-9;?<>:]*[a-zA-Z]//g' /home/alice/out | tr -d ' \\r\\n' | grep -q Releasecheckpage:tetronworks")
    plain.fail("grep -i crash /home/alice/.local/state/tetron-ladybird/log")
    plain.succeed("iptables -S | grep -q -- '--dport 45000:47000'")
    # tetron-wm writes the profile path, never the store path (WMNIX-003).
    plain.succeed("su - alice -c 'tetron-wm clip setup-mc' >&2")
    plain.succeed("grep -q 'clipboard_store=/run/current-system/sw/bin/tetron-wm clip' /home/alice/.config/mc/ini")
  '';
}
