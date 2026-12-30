{
  description = "Doctor cluster Xilinx site facts for FPGA/Coyote projects";

  inputs = {
    # Host kernels and NixOS configurations for driver builds.
    doctor-cluster-config.url = "github:TUM-DSE/doctor-cluster-config";
    # Builds the Xilinx shell, which every FPGA image build takes as an input. It is pinned on
    # its own so that updating doctor-cluster-config does not rebuild images. Bump it on purpose.
    # This is the nixpkgs of doctor-cluster-config a6f9e29.
    nixpkgs.url = "git+https://github.com/TUM-DSE/nixpkgs.git?ref=nixos-26.05-backports&rev=9cbe23d8b165b1ad0294d83ef2fa5fa2bc610923&shallow=1";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      nixpkgs,
      flake-utils,
      doctor-cluster-config,
      ...
    }:
    let
      doctorXilinxLib = import ./lib { inherit doctor-cluster-config nixpkgs; };
      systems = [ "x86_64-linux" ];
    in
    flake-utils.lib.eachSystem systems (
      system:
      let
        pkgs = import nixpkgs { inherit system; };
        inherit (nixpkgs) lib;
        doctorContext = doctorXilinxLib.mkXilinxContext { inherit system; };
      in
      {
        checks = {
          eval-context = pkgs.runCommand "doctor-cluster-xilinx-eval-context" { } ''
            test "${doctorContext.xilinxShareRoot}" = "/share/xilinx"
            test "${builtins.concatStringsSep " " doctorContext.targetPlatforms}" = "ultrascale_plus versal"
            test "${doctorContext.boards.u280.xilinxVersion}" = "2023.2"
            test "${doctorContext.boards.u280.simXilinxVersion}" = "2022.2"
            test "${doctorContext.boards.v80.xilinxVersion}" = "2025.1"
            test "${doctorContext.boards.u280.vendor}" = xilinx
            test "${doctorContext.boards.v80.vendor}" = xilinx
            test "${doctorContext.boards.agilex7.vendor}" = intel
            test "${doctorContext.boards.agilex7.quartusVersion}" = "24.1"
            test "${doctorContext.quartusShareRoot}" = "/share/intel-fpga/tools"
            test "${doctorContext.hosts.rose.fpgas.u280.bdf}" = "0000:e1:00.0"
            test "${doctorContext.hosts.rose.fpgas.v80.bdf}" = "0000:81:00.0"
            test "${doctorContext.hosts.amy.fpgas.v80.bdf}" = "0000:81:00.0"
            test "${builtins.toString (doctorContext.hosts.clara.fpgas ? v80)}" = ""
            stale_hardware_facts() {
              export FPGA_VENDOR=stale-vendor
              export FPGA_BDF=stale-bdf FPGA_PART_HINT=stale-part TARGET_PLATFORM=stale-target
              export COYOTE_NIX_TARGET_PLATFORM=stale-coyote-target COYOTE_NIX_PLATFORM=stale-platform
              export FPGA_JTAG_TARGET=stale-jtag
              export COYOTE_NIX_HW_SERVER_PORT=9991 COYOTE_NIX_CS_SERVER_PORT=9992 HW_SERVER_PORT=9993
              export FPGA_ROOT_PORT=stale-port FPGA_NIX_HOT_RESET_RESCAN_METHOD=stale-method
            }
            assert_hardware_facts_cleared() {
              test -z "''${FPGA_VENDOR:-}"
              test -z "''${FPGA_BDF:-}" && test -z "''${FPGA_PART_HINT:-}"
              test -z "''${TARGET_PLATFORM:-}" && test -z "''${COYOTE_NIX_TARGET_PLATFORM:-}"
              test -z "''${COYOTE_NIX_PLATFORM:-}"
              test -z "''${FPGA_JTAG_TARGET:-}" && test -z "''${COYOTE_NIX_HW_SERVER_PORT:-}"
              test -z "''${COYOTE_NIX_CS_SERVER_PORT:-}" && test -z "''${HW_SERVER_PORT:-}"
              test -z "''${FPGA_ROOT_PORT:-}" && test -z "''${FPGA_NIX_HOT_RESET_RESCAN_METHOD:-}"
            }
            (
              export DOCTOR_CLUSTER_XILINX_HOST=amy FDEV_NAME=v80
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              test "$FDEV_NAME" = v80
              test "$FPGA_VENDOR" = xilinx
              test "$FPGA_BDF" = "0000:81:00.0"
              test "$FPGA_PART_HINT" = "xcv80"
              test "$TARGET_PLATFORM" = "versal"
              test "$FPGA_ROOT_PORT" = "0000:80:01.1"
              test -z "''${FPGA_NIX_HOT_RESET_RESCAN_METHOD:-}"
              test -z "''${FPGA_JTAG_TARGET:-}"
              test -z "''${COYOTE_NIX_HW_SERVER_PORT:-}"
              test -z "''${COYOTE_NIX_CS_SERVER_PORT:-}"
              test -z "''${HW_SERVER_PORT:-}"
              test -z "''${COYOTE_NIX_TARGET_PLATFORM:-}"
              test -z "''${COYOTE_NIX_PLATFORM:-}"
            )
            (
              export DOCTOR_CLUSTER_XILINX_HOST=clara FDEV_NAME=v80
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              assert_hardware_facts_cleared
              test "$FDEV_NAME" = v80
            )
            (
              export DOCTOR_CLUSTER_XILINX_HOST=unknown-host FDEV_NAME=u280
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              assert_hardware_facts_cleared
              test "$FDEV_NAME" = u280
            )
            (
              export DOCTOR_CLUSTER_XILINX_HOST=amy FDEV_NAME=unknown-board
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              assert_hardware_facts_cleared
              test "$FDEV_NAME" = unknown-board
            )
            (
              export DOCTOR_CLUSTER_XILINX_HOST=xavier FDEV_NAME=agilex7
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              test "$FPGA_VENDOR" = intel
              test "$FPGA_PART_HINT" = AGIB027
              test "$FPGA_JTAG_TARGET" = "AGI FPGA Development Kit"
              test -z "''${FPGA_BDF:-}" && test -z "''${TARGET_PLATFORM:-}"
              test -z "''${COYOTE_NIX_HW_SERVER_PORT:-}"
              test -z "''${COYOTE_NIX_CS_SERVER_PORT:-}"
            )
            (
              export DOCTOR_CLUSTER_XILINX_HOST=rose FDEV_NAME=u280
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              test "$FPGA_BDF" = "0000:e1:00.0"
              test "$FPGA_PART_HINT" = "xcu280"
              test "$TARGET_PLATFORM" = "ultrascale_plus"
              test "$FPGA_JTAG_TARGET" = "217702174005A"
              test "$COYOTE_NIX_HW_SERVER_PORT" = 3121
              test -z "''${COYOTE_NIX_CS_SERVER_PORT:-}"
              test -z "''${COYOTE_NIX_TARGET_PLATFORM:-}"
              test -z "''${COYOTE_NIX_PLATFORM:-}"
              test -z "''${HW_SERVER_PORT:-}"
            )
            test "${doctorContext.hosts.rose.fpgas.u280.jtagTarget}" = "217702174005A"
            test "${doctorContext.hosts.rose.fpgas.u280.hwServerPort}" = "3121"
            test "${doctorContext.hosts.rose.fpgas.u280.simXilinxVersion}" = "2022.2"
            test "${doctorContext.hosts.rose.fpgas.v80.jtagTarget}" = "XFL1EZVSAG4SA"
            test "${doctorContext.hosts.rose.fpgas.v80.hwServerPort}" = "3122"
            (
              export DOCTOR_CLUSTER_XILINX_HOST=rose FDEV_NAME=v80
              stale_hardware_facts
              ${doctorContext.hostFpgaEnvShellFragment}
              test "$FPGA_BDF" = "0000:81:00.0"
              test "$FPGA_ROOT_PORT" = "0000:80:01.1"
              test "$FPGA_NIX_HOT_RESET_RESCAN_METHOD" = root-port
            )
            grep -q 'rose:v80)' <<'EOF'
            ${doctorContext.hostFpgaEnvShellFragment}
            EOF
            grep -q 'FPGA_JTAG_TARGET' <<'EOF'
            ${doctorContext.hostFpgaEnvShellFragment}
            EOF
            touch $out
          '';

          # Every FPGA fact has the expected form, so tools can rely on it.
          board-facts =
            let
              bdfRe = "[[:xdigit:]]{4}:[[:xdigit:]]{2}:[[:xdigit:]]{2}\\.[0-7]";
              isBdf = value: builtins.match bdfRe value != null;
              checkFpga =
                hostName: fpgaName: fpga:
                let
                  where = "${hostName}.${fpgaName}";
                in
                assert lib.assertMsg (fpga ? bdf -> isBdf fpga.bdf) "${where}: bad bdf";
                assert lib.assertMsg (fpga ? rootPort -> isBdf fpga.rootPort) "${where}: bad rootPort";
                assert lib.assertMsg (
                  fpga ? rootPort -> fpga ? bdf && fpga.rootPort != fpga.bdf
                ) "${where}: rootPort without a distinct bdf";
                assert lib.assertMsg (lib.all (uart: lib.hasPrefix "/dev/" uart.device) (
                  fpga.uarts or [ ]
                )) "${where}: UART device outside /dev";
                assert lib.assertMsg (lib.all (
                  other: isBdf other.bdf && other.bdf != fpga.bdf or null
                ) fpga.otherFpgas) "${where}: bad otherFpgas";
                true;
              checked = lib.all lib.id (
                lib.flatten (
                  lib.mapAttrsToList (
                    hostName: host: lib.mapAttrsToList (checkFpga hostName) host.fpgas
                  ) doctorContext.hosts
                )
              );
            in
            assert checked;
            pkgs.runCommand "doctor-cluster-xilinx-board-facts" { } "touch $out";

          # The Xilinx shell must not depend on doctor-cluster-config, so that updating it does not
          # rebuild FPGA images. The driver kernels must still come from it.
          xilinx-shell-independent-of-cluster-config =
            let
              stubKernel = "doctor-cluster-config-rose-kernel";
              stubClusterConfig = {
                nixosConfigurations.rose = {
                  pkgs.stdenv.hostPlatform.system = system;
                  config.boot.kernelPackages.kernel = stubKernel;
                };
              };
              stubContext =
                (import ./lib {
                  inherit nixpkgs;
                  doctor-cluster-config = stubClusterConfig;
                }).mkXilinxContext
                  { inherit system; };
              drvPathOf = drv: builtins.unsafeDiscardStringContext drv.drvPath;
            in
            assert lib.assertMsg (
              drvPathOf stubContext.xilinxShell == drvPathOf doctorContext.xilinxShell
            ) "xilinx-shell changes with doctor-cluster-config";
            assert lib.assertMsg (
              stubContext.driverKernels == { rose = stubKernel; }
            ) "driver kernels do not come from doctor-cluster-config";
            pkgs.runCommand "doctor-cluster-xilinx-shell-independent-of-cluster-config" { } ''
              touch $out
            '';

          xilinx-shell-lscpu = pkgs.runCommand "doctor-cluster-xilinx-shell-lscpu" { } ''
            ${doctorContext.xilinxShell}/bin/xilinx-shell -c '
              test -x /usr/bin/lscpu
              test "$(command -v lscpu)" = /usr/bin/lscpu
              /usr/bin/lscpu > /tmp/lscpu.txt
              grep -q "^Architecture:" /tmp/lscpu.txt
              grep -q "^CPU(s):" /tmp/lscpu.txt
              /usr/bin/lscpu --help >/dev/null
            '
            touch $out
          '';
        };

        devShells.default = pkgs.mkShell {
          packages = with pkgs; [
            nixfmt
          ];
        };

        formatter = pkgs.nixfmt;
      }
    )
    // {
      lib = doctorXilinxLib;
    };
}
