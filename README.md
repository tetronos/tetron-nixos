# tetron-nixos

NixOS flavour of [TetronOS](https://github.com/tetronos/tetron-os): VTium console (kmscon as fallback), tetron-wm, tetron mesh. Everything is declarative, built from one flake. Status: beta; the live ISO and its installer are released (https://github.com/tetronos/tetron-nixos/releases).

tetron-wm comes from its release package, not from source: its source is not published. Versions after 0.15.59 are free for noncommercial use only (https://github.com/tetronos/tetron-wm#license); the flake allows that one package by name.

The live ISO and an installed system have the console desktop, the tetron mesh, ssh, sound, screen brightness, Wi-Fi firmware, drive mounting and the TetronOS app suite: [tetron-ladybird](https://github.com/tetronos/tetron-ladybird) (web browser), [casttui](https://github.com/tetronos/casttui) (Chromecast), [tetron-bmctui](https://github.com/tetronos/tetron-bmctui) (server BMCs) and [tetron-amttui](https://github.com/tetronos/tetron-amttui) (Intel AMT). `tetron-nixos.suite.enable = false;` leaves the suite out. The app collections of the Debian Desktop edition can be added after the installation (Settings > App Collections). Dictation and Bluetooth are not included yet.

The ISO carries a complete installed system, so an installation copies packages instead of compiling them. It still needs an internet connection.

**The tetron-wm Store does not install apps on NixOS yet:** its install recipes use apt (and dnf, pacman, brew), none of them Nix. Add apps to `environment.systemPackages` in the host flake (`/etc/tetronos-config`) and run `nixos-rebuild switch`, or for one user `nix profile install nixpkgs#NAME`.

- Spec (libspec): `spec/`. Spec first, code second.
- Planning docs live in `DO-NOT-COMMIT/` (not published).

## Default logins

Every TetronOS flavor starts with the same login: user `tetronos`, password `tetronos`. Change it on any machine others can reach.

| Flavor | User | Password | Host name | Note |
|---|---|---|---|---|
| TetronOS live ISO (Debian: Server and Desktop) | `tetronos` | `tetronos` | `tetronos` | ssh takes passwords only after the default password is changed |
| TetronOS installed (Debian) | the user you make in the installer | the one you set | `tetronos-XXXX` (four random hex digits), or the one you set | no default user or password |
| TetronOS NixOS live ISO | `tetronos` | `tetronos` | `tetronos` | ssh takes passwords only after the default password is changed |
| TetronOS NixOS installed | `user.name` in install.json | `user.hashedPassword` in install.json | `hostname` in install.json | no default user or password |
| TetronOS for Raspberry Pi | `tetronos`, unless `tetron-setup.txt` or the setup screen set another | `tetronos`, a new one is required at the first login | `tetronos-XXXX`, from the serial number | ssh is on (the only way in without a screen) |

## Install parts of the suite

Each part of the tetron suite installs on its own, as `apt install tetron-tui` does on Debian. Packages build on stock nixpkgs (x86_64-linux and aarch64-linux): every dependency comes from cache.nixos.org, only the suite's own code compiles. macOS users: use the release binaries of each project.

| Part | Package | NixOS module |
|---|---|---|
| [tetron](https://github.com/tetronos/tetron), the mesh daemon and CLI | `tetron` | `services.tetron` |
| [tetron-tui](https://github.com/tetronos/tetron-tui) | `tetron-tui` | `programs.tetron-tui` |
| [tetron-wm](https://github.com/tetronos/tetron-wm), the desktop for your terminal | `tetron-wm` | `programs.tetron-wm` (`desktop.enable` adds its fonts and tools) |
| The Debian TetronOS console layout: VTium on tty3 (Kitty and sixel pictures, touchpad tap; x86_64) with kmscon as its fallback, shown at boot; a plain login on tty1 for rescue; VTium logins on tty4 and tty5; kmscon on the other VTs; tetron-wm on the console logins | `vtium`, `kmscon` | `services.tetron-console` (`console = "kmscon"` for kmscon only) |
| [casttui](https://github.com/tetronos/casttui), cast to a Chromecast | `casttui` | `programs.casttui` |
| [tetron-bmctui](https://github.com/tetronos/tetron-bmctui), server BMCs over IPMI | `tetron-bmctui` | in `tetron-nixos.suite` |
| [tetron-amttui](https://github.com/tetronos/tetron-amttui), Intel AMT machines | `tetron-amttui` | in `tetron-nixos.suite` |
| [tetron-ladybird](https://github.com/tetronos/tetron-ladybird), a web browser for the terminal on the Ladybird engine (x86_64 only: the release build, patched for Nix) | `tetron-ladybird` | `programs.tetron-ladybird` (adds the fonts it needs) |

### Any Linux with Nix

```sh
nix profile install github:tetronos/tetron-nixos#tetron-tui
nix run github:tetronos/tetron-nixos#casttui        # try without installing
nix profile install github:tetronos/tetron-nixos#tetron-ladybird   # outside NixOS, also have a monospace font such as DejaVu Sans Mono
```

The tetron daemon needs a system service: on NixOS use the module below; elsewhere `sudo $(command -v tetron) install`. From tetron v0.15.7 the unit names your profile link (`~/.nix-profile/bin/tetron`), so it survives `nix profile upgrade`.

### NixOS

Add the flake and enable only what you want; nothing else on the machine changes (a check in this repo proves the module set leaves nixpkgs packages as they are).

```nix
{
  inputs.tetron-nixos.url = "github:tetronos/tetron-nixos";
  outputs = { nixpkgs, tetron-nixos, ... }: {
    nixosConfigurations.myhost = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./configuration.nix
        tetron-nixos.nixosModules.tetron
        tetron-nixos.nixosModules.tetron-tui
        {
          services.tetron = { enable = true; operator = "alice"; };
          programs.tetron-tui.enable = true;
        }
      ];
    };
  };
}
```

`services.tetron-console` replaces the login on the virtual consoles: use it on a machine without a display manager.

### The whole TetronOS

`tetron-nixos.nixosModules.default` is the complete system (all parts plus the no-GUI console base, sound, wifi firmware, branding), as the live ISO (`nix build .#iso`) and its installer set up.
