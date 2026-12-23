# Zephyr bench for the FRDM-MCXN947 (NXP MCX-N947) car tracker.
#
# The board lives on the host; the sandbox cannot reach it (no USB
# devices in the mysbx sandbox by design). So builds run sandbox-side,
# flashing host-side:
#
#   nix run .#fetch-zephyr-sdk   # one-time: assemble the SDK
#   nix run .#fetch-mcxn-pack    # one-time: CMSIS pack for pyocd flash
#   nix run .#build              # west build (default)
#   nix run .#flash              # host: west flash (pyocd + CMSIS pack)
#
# scripts/build.sh / scripts/fetch-zephyr-sdk.sh / scripts/fetch-mcxn-pack.sh
# / scripts/flash.sh are the same entry points, invoked from a checkout.
{
  description = "FRDM-MCXN947 (NXP MCX-N947) Zephyr bench for the car tracker";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

  outputs =
    { self, nixpkgs, ... }:
    let
      inherit (nixpkgs) lib;
      # the SDK assembly scripts are x86_64-only (upstream ships no
      # aarch64 hosttools for the sandbox's split-artifact approach);
      # aarch64 is kept for evaluation/devShell access only
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      shell =
        pkgs: with pkgs; [
          bash
          coreutils
          findutils
          gnused
          gnugrep
          gawk
          diffutils
          util-linux
          procps
          psmisc
        ];

      # Sandbox-side Zephyr build: west plus every python dependency the
      # Zephyr cmake package needs, so no PYTHONPATH pinning is required
      # once this environment is in PATH.
      pythonEnv =
        pkgs:
        pkgs.python3.withPackages (ps: [
          ps.west
          ps.pyelftools
          ps.pykwalify
          ps.pyyaml
          ps.packaging
          ps.anytree
          ps.psutil
          ps.dtschema
          ps.jsonschema
        ]);

      zephyrTools =
        pkgs:
        shell pkgs
        ++ [
          (pythonEnv pkgs)
          pkgs.cmake
          pkgs.ninja
          pkgs.dtc
          pkgs.gperf
          pkgs.gnumake
          pkgs.git
        ];

      # fetch-zephyr-sdk.sh assembles the SDK with curl/tar and patchelfs
      # the prebuilt binaries onto the nix glibc; `nix` itself is taken
      # from the caller's PATH (it must be the nix that owns the store).
      # fetch-mcxn-pack.sh (same curl+sha256 pattern) is small enough to
      # share the tool list.
      sdkTools =
        pkgs:
        shell pkgs
        ++ [
          pkgs.curl
          pkgs.xz
          pkgs.file
          pkgs.gnutar
          pkgs.patchelf
        ];

      # Host-side flashing: west + pyocd (the runner; the MCXN947 CMSIS
      # pack gives pyocd the target). tio for the console (115200 8N1 on
      # the board's J17 USB-C link, typically /dev/ttyACM0) and
      # coreutils for `timeout` in attach.sh (bounded console capture).
      flashTools =
        pkgs:
        shell pkgs
        ++ [
          (pythonEnv pkgs)
          pkgs.pyocd
          pkgs.tio
        ];

      packagesFor =
        pkgs:
        let
          mkScript =
            {
              name,
              runtimeInputs,
              text,
            }:
            pkgs.writeShellApplication {
              inherit name runtimeInputs;
              bashOptions = [ ];
              text = text;
              excludeShellChecks = [
                "SC1091" # source of a non-constant path
                "SC2012" # ls instead of find
                "SC2034" # variables written for a later reader, not this script
                "SC2144" # -e on a glob: deliberate device-presence test
                "SC2164" # cd without || exit
              ];
            };
        in
        {
          build = mkScript {
            name = "build";
            runtimeInputs = zephyrTools pkgs;
            text = builtins.readFile ./scripts/build.sh;
          };

          flash = mkScript {
            name = "flash";
            runtimeInputs = flashTools pkgs;
            text = builtins.readFile ./scripts/flash.sh;
          };

          fetch-zephyr-sdk = mkScript {
            name = "fetch-zephyr-sdk";
            runtimeInputs = sdkTools pkgs;
            text = builtins.readFile ./scripts/fetch-zephyr-sdk.sh;
          };

          fetch-mcxn-pack = mkScript {
            name = "fetch-mcxn-pack";
            runtimeInputs = sdkTools pkgs;
            text = builtins.readFile ./scripts/fetch-mcxn-pack.sh;
          };

          attach = mkScript {
            name = "attach";
            runtimeInputs = flashTools pkgs;
            text = builtins.readFile ./scripts/attach.sh;
          };
        };
    in
    {
      packages = lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        packagesFor pkgs
        // {
          # the python environment behind the sandbox build (west + the deps
          # Zephyr's cmake needs). zephyr-env.sh reuses it in bare shells.
          python-env = pythonEnv pkgs;
        }
      );

      apps = lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
          p = packagesFor pkgs;
        in
        lib.mapAttrs (_: drv: {
          type = "app";
          program = lib.getExe drv;
        }) p
        // {
          # the one that runs most often
          default = {
            type = "app";
            program = lib.getExe p.build;
          };
        }
      );

      devShells = lib.genAttrs systems (
        system:
        let
          pkgs = import nixpkgs { inherit system; };
        in
        {
          default = pkgs.mkShell {
            packages =
              zephyrTools pkgs
              ++ sdkTools pkgs
              ++ [
                pkgs.shellcheck
                pkgs.shfmt
                pkgs.nixfmt-rfc-style
              ];
            shellHook = ''
              . ${./scripts/zephyr-env.sh}
              echo "zephyr-gps-tracker bench shell: scripts/build.sh / nix run .#build / .#flash"
            '';
          };
        }
      );

      formatter = lib.genAttrs systems (system: (import nixpkgs { inherit system; }).nixfmt-rfc-style);
    };
}
