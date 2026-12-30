# `nixpkgs` builds the Xilinx shell. `doctor-cluster-config` provides the host kernels and
# NixOS configurations.
{ doctor-cluster-config, nixpkgs }:

let
  lib = nixpkgs.lib;

  xilinxShareRoot = "/share/xilinx";

  # Intel Quartus Prime Pro installations, one directory per version.
  quartusShareRoot = "/share/intel-fpga/tools";
  # No valid Quartus license is installed yet. Set this when it is.
  quartusLicenseFile = null;

  normalizeMac = mac: lib.toUpper (builtins.replaceStrings [ ":" ] [ "" ] mac);

  targetPlatforms = [
    "ultrascale_plus"
    "versal"
  ];

  boards = {
    u280 = {
      board = "u280";
      vendor = "xilinx";
      family = "ultrascale";
      coyotePlatform = "ultrascale";
      targetPlatform = "ultrascale_plus";
      partHint = "xcu280";
      xilinxVersion = "2023.2";
      simXilinxVersion = "2022.2";
    };

    v80 = {
      board = "v80";
      vendor = "xilinx";
      family = "versal";
      coyotePlatform = "versal";
      targetPlatform = "versal";
      partHint = "xcv80";
      xilinxVersion = "2025.1";
      simXilinxVersion = "2025.1";
    };

    # Agilex 7 I-Series development kit. Coyote does not support Intel FPGAs,
    # so there are no Coyote platforms. Quartus 23.4 fails to start and 25.1
    # is not installed.
    agilex7 = {
      board = "agilex7";
      vendor = "intel";
      family = "agilex7";
      partHint = "AGIB027";
      quartusVersion = "24.1";
    };
  };

  # PCIe and console facts of one FPGA. Unset facts are unknown.
  # - rootPort: the PCIe port directly above the FPGA.
  # - rescanMethod: how hot-reset rediscovers the FPGA after programming.
  #   "endpoint" removes the endpoint and rescans the port's bus. "root-port"
  #   removes the port and rescans its parent bus, which also resizes the port's
  #   windows for new BARs. Only set "root-port" when nothing else sits behind the port.
  # - uarts: the board's USB UARTs, `{ device; role; }`. `role` is set where known.
  # - expectedDriver: the kernel driver the FPGA is normally bound to, for checking
  #   that its binding did not change.
  pcieFacts =
    {
      rootPort ? null,
      rescanMethod ? null,
      uarts ? null,
      expectedDriver ? null,
    }:
    assert lib.assertMsg (lib.elem rescanMethod [
      null
      "endpoint"
      "root-port"
    ]) "doctor-cluster-xilinx: unknown rescanMethod ${toString rescanMethod}";
    assert lib.assertMsg (
      rescanMethod != "root-port" || rootPort != null
    ) "doctor-cluster-xilinx: rescanMethod root-port needs rootPort";
    lib.optionalAttrs (rootPort != null) { inherit rootPort; }
    // lib.optionalAttrs (rescanMethod != null) { inherit rescanMethod; }
    // lib.optionalAttrs (uarts != null) { inherit uarts; }
    // lib.optionalAttrs (expectedDriver != null) { inherit expectedDriver; };

  # The USB UARTs of a Xilinx board's FTDI cable, by serial. Interface 0 is JTAG.
  usbUarts =
    serial: roles:
    map
      (
        interface:
        {
          device = "/dev/serial/by-id/usb-Xilinx_${serial}-if0${toString interface}-port0";
        }
        // lib.optionalAttrs (roles ? ${toString interface}) { role = roles.${toString interface}; }
      )
      [
        1
        2
        3
      ];

  mkU280 =
    {
      bdf,
      mac,
      ipAddr,
      ipAddrHex,
      jtagTarget ? null,
      hwServerPort ? null,
      ...
    }@args:
    boards.u280
    // {
      inherit bdf;
      coyoteNetwork = {
        inherit ipAddr ipAddrHex mac;
        macAddr = normalizeMac mac;
        driverArgs = "ip_addr=${ipAddrHex} mac_addr=${normalizeMac mac}";
      };
    }
    // lib.optionalAttrs (jtagTarget != null) { inherit jtagTarget; }
    // lib.optionalAttrs (hwServerPort != null) { inherit hwServerPort; }
    // pcieFacts (
      removeAttrs args [
        "bdf"
        "mac"
        "ipAddr"
        "ipAddrHex"
        "jtagTarget"
        "hwServerPort"
      ]
    );

  mkV80 =
    {
      bdf,
      jtagTarget ? null,
      hwServerPort ? null,
      csServerPort ? null,
      ...
    }@args:
    boards.v80
    // {
      inherit bdf;
    }
    // lib.optionalAttrs (jtagTarget != null) { inherit jtagTarget; }
    // lib.optionalAttrs (hwServerPort != null) { inherit hwServerPort; }
    // lib.optionalAttrs (csServerPort != null) { inherit csServerPort; }
    // pcieFacts (
      removeAttrs args [
        "bdf"
        "jtagTarget"
        "hwServerPort"
        "csServerPort"
      ]
    );

  mkAgilex7 =
    {
      bdf ? null,
      jtagTarget ? null,
    }:
    boards.agilex7
    // lib.optionalAttrs (bdf != null) { inherit bdf; }
    // lib.optionalAttrs (jtagTarget != null) { inherit jtagTarget; };

  # Every FPGA also gets `otherFpgas`: the host's other FPGAs with a BDF, as
  # `{ name; bdf; expectedDriver; }` (`expectedDriver` where known).
  withOtherFpgas =
    host:
    host
    // {
      fpgas = lib.mapAttrs (
        fpgaName: fpga:
        fpga
        // {
          otherFpgas = lib.mapAttrsToList (
            otherName: other:
            {
              name = otherName;
              inherit (other) bdf;
            }
            // lib.optionalAttrs (other ? expectedDriver) { inherit (other) expectedDriver; }
          ) (lib.filterAttrs (otherName: other: otherName != fpgaName && other ? bdf) host.fpgas);
        }
      ) host.fpgas;
    };

  # PCIe topology and UARTs of amy and rose were checked read-only on 2026-12-30.
  hosts = lib.mapAttrs (_: withOtherFpgas) {
    amy = {
      defaultFpga = "u280";
      fpgas.u280 = mkU280 {
        bdf = "0000:e1:00.0";
        ipAddr = "10.0.0.1";
        ipAddrHex = "0x0A000001";
        mac = "00:0A:35:0E:24:D6";
        rootPort = "0000:e0:03.1";
        uarts = usbUarts "A-U280-P32G_21770327N005" { };
        # Another user's driver.
        expectedDriver = "loom_coyote";
      };
      fpgas.v80 = mkV80 {
        bdf = "0000:81:00.0";
        rootPort = "0000:80:01.1";
        uarts = usbUarts "A-V80_XFL1A3A2MN3U" { "2" = "uart0"; };
      };
    };

    clara = {
      defaultFpga = "u280";
      fpgas.u280 = mkU280 {
        bdf = "0000:e1:00.0";
        ipAddr = "10.0.0.2";
        ipAddrHex = "0x0A000002";
        mac = "00:0A:35:0E:24:F2";
      };
    };

    rose = {
      defaultFpga = "u280";
      fpgas = {
        u280 = mkU280 {
          bdf = "0000:e1:00.0";
          ipAddr = "10.0.0.3";
          ipAddrHex = "0x0A000003";
          mac = "00:0A:35:0E:24:E6";
          jtagTarget = "217702174005A";
          hwServerPort = "3121";
          rootPort = "0000:e0:03.1";
          uarts = usbUarts "A-U280-P32G_217702174005" { };
          # Bound to another user's loom_coyote before, unbound on 2026-12-30.
        };
        v80 = mkV80 {
          bdf = "0000:81:00.0";
          jtagTarget = "XFL1EZVSAG4SA";
          hwServerPort = "3122";
          csServerPort = "3042";
          rootPort = "0000:80:01.1";
          # Images with other BARs leave a BAR unassigned after an endpoint rescan.
          rescanMethod = "root-port";
          uarts = usbUarts "A-V80_XFL1EZVSAG4S" { "2" = "uart0"; };
        };
      };
    };

    xavier = {
      defaultFpga = "agilex7";
      # Only connected over JTAG so far; there is no PCIe endpoint. The target
      # is the dev kit's on-board cable as jtagconfig names it, without the
      # USB port, which changes when the cable is plugged in elsewhere.
      fpgas.agilex7 = mkAgilex7 {
        jtagTarget = "AGI FPGA Development Kit";
      };
    };
  };

  # `pkgs` only gives the system. The Xilinx shell is built from this flake's own nixpkgs and the
  # driver kernels come from doctor-cluster-config.
  resolveSystem =
    fn:
    {
      pkgs ? null,
      system ? null,
      ...
    }:
    if system != null then
      system
    else if pkgs != null then
      pkgs.stdenv.hostPlatform.system
    else
      throw "doctor-cluster-xilinx: ${fn} needs a `system` argument";

  # Built only from this flake's nixpkgs, so updating doctor-cluster-config does not change it
  # and does not rebuild the FPGA images that take it as an input.
  mkXilinxShell =
    {
      pkgs ? null,
      system ? null,
      xilinxName ? "xilinx-shell",
      runScript ? "bash",
    }@args:
    let
      system = resolveSystem "mkXilinxShell" args;
      shellPkgs = nixpkgs.legacyPackages.${system};
      sandboxLscpu = shellPkgs.writeShellScriptBin "lscpu" ''
        if [ -r /sys/devices/system/cpu/possible ]; then
          exec ${shellPkgs.util-linux}/bin/lscpu "$@"
        fi

        if [ "$#" -ne 0 ]; then
          exec ${shellPkgs.util-linux}/bin/lscpu "$@"
        fi

        cpu_count="$(${shellPkgs.coreutils}/bin/nproc 2>/dev/null || printf '1')"
        if [ "$cpu_count" -lt 1 ]; then
          cpu_count=1
        fi
        printf 'Architecture:                    x86_64\n'
        printf 'CPU(s):                          %s\n' "$cpu_count"
        printf 'On-line CPU(s) list:             0-%s\n' "$((cpu_count - 1))"
      '';
      buildXilinxFHSEnv =
        args:
        let
          upstreamTargetPkgs = args.targetPkgs or (_: [ ]);
        in
        shellPkgs.buildFHSEnv (
          args
          // {
            targetPkgs =
              fhsPkgs:
              upstreamTargetPkgs fhsPkgs
              ++ [
                fhsPkgs.util-linux
                (shellPkgs.lib.hiPrio sandboxLscpu)
              ];
          }
        );
    in
    shellPkgs.callPackage ./xilinx-env.nix {
      inherit xilinxName runScript;
      buildFHSEnv = buildXilinxFHSEnv;
    };

  mkDriverKernels =
    {
      pkgs ? null,
      system ? null,
    }@args:
    let
      system = resolveSystem "mkDriverKernels" args;
    in
    lib.mapAttrs (_hostName: hostCfg: hostCfg.config.boot.kernelPackages.kernel) (
      lib.filterAttrs (
        hostName: hostCfg:
        hostCfg.pkgs.stdenv.hostPlatform.system == system && !(lib.hasPrefix "install-iso-" hostName)
      ) doctor-cluster-config.nixosConfigurations
    );

  licenseFileFor = hostName: "${xilinxShareRoot}/licenses/Xilinx_${hostName}.lic";

  licenseEnvFor =
    hostName:
    let
      licenseFile = licenseFileFor hostName;
    in
    {
      XILINXD_LICENSE_FILE = licenseFile;
      XILINX_LICENSE_FILE = licenseFile;
      LM_LICENSE_FILE = licenseFile;
    };

  getHost =
    hostName:
    hosts.${hostName} or (throw "doctor-cluster-xilinx: no Xilinx host facts for ${hostName}");

  getFpga =
    hostName: fpgaName:
    let
      host = getHost hostName;
    in
    host.fpgas.${fpgaName}
      or (throw "doctor-cluster-xilinx: host ${hostName} has no FPGA named ${fpgaName}");

  getDefaultFpga =
    hostName:
    let
      host = getHost hostName;
    in
    getFpga hostName host.defaultFpga;

  hostFpgaEnvShellFragment =
    let
      hostCases = lib.concatStringsSep "\n" (
        lib.flatten (
          lib.mapAttrsToList (
            hostName: host:
            lib.mapAttrsToList (fpgaName: fpga: ''
              ${hostName}:${fpgaName})
                export FPGA_VENDOR=${lib.escapeShellArg fpga.vendor}
                ${lib.optionalString (fpga ? bdf) "export FPGA_BDF=${lib.escapeShellArg fpga.bdf}"}
                ${lib.optionalString (
                  fpga ? partHint
                ) "export FPGA_PART_HINT=${lib.escapeShellArg fpga.partHint}"}
                ${lib.optionalString (
                  fpga ? targetPlatform
                ) "export TARGET_PLATFORM=${lib.escapeShellArg fpga.targetPlatform}"}
                ${lib.optionalString (
                  fpga ? jtagTarget
                ) "export FPGA_JTAG_TARGET=${lib.escapeShellArg fpga.jtagTarget}"}
                ${lib.optionalString (
                  fpga ? hwServerPort
                ) "export COYOTE_NIX_HW_SERVER_PORT=${lib.escapeShellArg fpga.hwServerPort}"}
                ${lib.optionalString (
                  fpga ? csServerPort
                ) "export COYOTE_NIX_CS_SERVER_PORT=${lib.escapeShellArg fpga.csServerPort}"}
                ${lib.optionalString (
                  fpga ? rootPort
                ) "export FPGA_ROOT_PORT=${lib.escapeShellArg fpga.rootPort}"}
                ${lib.optionalString (
                  fpga ? rescanMethod
                ) "export FPGA_NIX_HOT_RESET_RESCAN_METHOD=${lib.escapeShellArg fpga.rescanMethod}"}
                ;;
            '') host.fpgas
          ) hosts
        )
      );
    in
    ''
      # Shells may be nested or inherited from a prior project/board devshell.
      # Clear inventory-derived hardware facts before applying this host's match;
      # keep FDEV_NAME intact because generic Coyote builds use it for target selection.
      unset FPGA_VENDOR FPGA_BDF FPGA_PART_HINT TARGET_PLATFORM
      unset COYOTE_NIX_TARGET_PLATFORM COYOTE_NIX_PLATFORM
      unset FPGA_JTAG_TARGET COYOTE_NIX_HW_SERVER_PORT COYOTE_NIX_CS_SERVER_PORT HW_SERVER_PORT
      unset FPGA_ROOT_PORT FPGA_NIX_HOT_RESET_RESCAN_METHOD
      doctor_cluster_xilinx_host="''${DOCTOR_CLUSTER_XILINX_HOST:-$(hostname -s 2>/dev/null || hostname 2>/dev/null || true)}"
      doctor_cluster_xilinx_fpga="''${FDEV_NAME:-}"
      case "$doctor_cluster_xilinx_host:$doctor_cluster_xilinx_fpga" in
      ${hostCases}
      esac
      unset doctor_cluster_xilinx_host doctor_cluster_xilinx_fpga
    '';

  mkXilinxContext =
    {
      pkgs ? null,
      system ? null,
      xilinxName ? "xilinx-shell",
      runScript ? "bash",
    }@args:
    let
      system = resolveSystem "mkXilinxContext" args;
      doctorPackages = doctor-cluster-config.packages.${system} or { };
    in
    {
      inherit
        xilinxShareRoot
        quartusShareRoot
        quartusLicenseFile
        targetPlatforms
        boards
        hosts
        licenseFileFor
        licenseEnvFor
        getHost
        getFpga
        getDefaultFpga
        hostFpgaEnvShellFragment
        ;

      xilinxShell = mkXilinxShell {
        inherit
          system
          xilinxName
          runScript
          ;
      };

      driverKernels = mkDriverKernels { inherit system; };
      packages = doctorPackages;
      nixosConfigurations = doctor-cluster-config.nixosConfigurations;
    };
in
{
  inherit
    xilinxShareRoot
    quartusShareRoot
    quartusLicenseFile
    targetPlatforms
    boards
    hosts
    mkXilinxShell
    mkDriverKernels
    licenseFileFor
    licenseEnvFor
    getHost
    getFpga
    getDefaultFpga
    hostFpgaEnvShellFragment
    mkXilinxContext
    ;
}
