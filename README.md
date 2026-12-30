# doctor-cluster-xilinx

Doctor-cluster Xilinx environment metadata for FPGA development workflows.

This flake describes site-specific infrastructure needed by Xilinx FPGA projects on the Doctor cluster. It is a configuration/data layer: it does not build project artifacts and does not provide generic Coyote tooling.

## Scope

This repository provides:

- the Doctor Xilinx installation root,
- the Doctor `xilinx-shell` package, including `lscpu` inside its nested FHS `/usr`,
- host kernels from `doctor-cluster-config` for out-of-tree driver builds,
- FPGA inventory metadata for Doctor hosts,
- board-level Doctor Xilinx version policy,
- Doctor-supported Coyote target platforms,
- Doctor Xilinx license-file environment conventions.

This repository does not provide:

- Coyote build functions,
- Vivado/Vitis wrapper implementations,
- project-specific hardware or software packages,
- project-specific bitstream names,
- project-specific synthesis/routing/bitgen graphs.

Those concerns belong in the consuming project and/or in a generic tooling flake.

## Intended composition model

A project flake is expected to compose three kinds of inputs:

1. generic tooling, such as `coyote-nix`,
2. site metadata, such as this flake,
3. project-specific source layout and build graph.

This keeps site policy separate from both generic tooling and project-specific builds. Another deployment site can provide a flake with the same shape and be substituted by the project flake.

The exported Xilinx shell extends the cluster's upstream FHS composition with `util-linux`. This is intentionally done inside the FHS root so Xilinx subprocesses can resolve `/usr/bin/lscpu`; an outer sandbox bind is insufficient because the nested shell replaces `/usr`. The wrapper delegates to the real utility when Linux sysfs is available and emits the basic architecture and CPU-count fields from the sandbox-visible process environment when a hermetic Nix build has no `/sys` mount.

## Flake interface

Main entry point:

```nix
doctor-cluster-xilinx.lib.mkXilinxContext {
  inherit system;
}
```

The driver kernels come from doctor-cluster-config, so drivers match the kernels the hosts run.
The Xilinx shell is built from this flake's own `nixpkgs` input, pinned in `flake.nix`. Every
FPGA image build takes the shell as an input, so updating doctor-cluster-config only rebuilds
drivers and host tools, not images. Bumping the shell's nixpkgs is a separate, deliberate step
that rebuilds images. The `xilinx-shell-independent-of-cluster-config` check enforces this.
Consumers should not make this flake's `nixpkgs` follow another input, or the shell changes with
it.

Your own `pkgs` changes neither the shell nor the kernels, which is why the functions only take
`system`. `mkXilinxContext`, `mkXilinxShell` and `mkDriverKernels` still accept `pkgs` so older
callers keep working, but it is only used to find the system.

Only `x86_64-linux` is supported.

The returned context contains:

```nix
{
  xilinxShareRoot = "/share/xilinx";
  xilinxShell = ...;
  targetPlatforms = [ "ultrascale_plus" "versal" ];
  driverKernels = { ... };
  packages = { ... };
  nixosConfigurations = { ... };

  boards = { ... };
  hosts = { ... };
  getHost = hostName: ...;
  getFpga = hostName: fpgaName: ...;
  getDefaultFpga = hostName: ...;
  hostFpgaEnvShellFragment = ''...'';

  licenseFileFor = hostName: ...;
  licenseEnvFor = hostName: ...;
}
```

Lower-level helpers are also exported:

```nix
doctor-cluster-xilinx.lib.xilinxShareRoot
doctor-cluster-xilinx.lib.targetPlatforms
doctor-cluster-xilinx.lib.boards
doctor-cluster-xilinx.lib.hosts
doctor-cluster-xilinx.lib.mkXilinxShell
doctor-cluster-xilinx.lib.mkDriverKernels
doctor-cluster-xilinx.lib.licenseFileFor
doctor-cluster-xilinx.lib.licenseEnvFor
doctor-cluster-xilinx.lib.getHost
doctor-cluster-xilinx.lib.getFpga
doctor-cluster-xilinx.lib.getDefaultFpga
doctor-cluster-xilinx.lib.hostFpgaEnvShellFragment
```

## Example use from a project flake

```nix
let
  doctor = doctor-cluster-xilinx.lib.mkXilinxContext {
    inherit system;
  };

  tools = coyote-nix.lib.mkTools {
    inherit pkgs coyoteRoot;
    inherit (doctor) xilinxShareRoot;
  };
in
coyote-nix.lib.mkCoyoteBoardPackages {
  inherit pkgs tools coyoteRoot;
  inherit (doctor) xilinxShareRoot xilinxShell;
  hwSource = ./hw;
  pnamePrefix = "my-project";
  projectName = "my-project";
  boards = {
    u280 = {
      inherit (doctor.boards.u280) xilinxVersion simXilinxVersion;
    };
    v80 = {
      inherit (doctor.boards.v80) xilinxVersion simXilinxVersion;
    };
  };
}
```

## Board and target-platform policy

Currently encoded Coyote target platforms:

- `ultrascale_plus`
- `versal`

Currently encoded board-level Xilinx policy:

- `u280.xilinxVersion = "2023.2"`
- `u280.simXilinxVersion = "2022.2"`
- `v80.xilinxVersion = "2025.1"`
- `v80.simXilinxVersion = "2025.1"`

Every board has a `vendor` field (`"xilinx"` or `"intel"`), so projects can choose the matching
fpga-nix tool set.

Currently encoded Intel policy:

- `agilex7.quartusVersion = "24.1"`. Quartus 23.4 fails to start on the cluster and 25.1 is
  not installed.
- `quartusShareRoot = "/share/intel-fpga/tools"`, with one directory per version.
- `quartusLicenseFile = null` until a valid Quartus license is installed.

Coyote does not support Intel FPGAs, so `agilex7` has no Coyote platform fields.

## Host facts

`hostFpgaEnvShellFragment` is a shell fragment for dev shells. At shell-entry time it detects the short hostname and current `FDEV_NAME`, clears inherited inventory-derived hardware facts, and then exports the matching Doctor host facts such as `FPGA_VENDOR`, `FPGA_BDF`, `FPGA_PART_HINT`, `TARGET_PLATFORM`, `FPGA_JTAG_TARGET`, `COYOTE_NIX_HW_SERVER_PORT`, `FPGA_ROOT_PORT` and `FPGA_NIX_HOT_RESET_RESCAN_METHOD`. It deliberately preserves `FDEV_NAME` for build target selection. Set `DOCTOR_CLUSTER_XILINX_HOST` to override hostname detection.

Each FPGA in `hosts.<host>.fpgas.<fpga>` (also returned by `getFpga`) can carry these PCIe and
console facts. A fact that is not set is unknown; tools should not assume a default for it.

| Fact | Meaning |
| --- | --- |
| `rootPort` | BDF of the PCIe port directly above the FPGA |
| `rescanMethod` | How fpga-nix `hot-reset` rediscovers the FPGA: `endpoint` (remove the endpoint, rescan the port's bus) or `root-port` (remove the port, rescan its parent bus, which also resizes the port's windows). `root-port` is only set where nothing else sits behind the port. |
| `uarts` | The board's USB UARTs as `{ device; role; }`, with stable `/dev/serial/by-id` paths. `role` is set where known; `uart0` is the Versal PS UART0 (PLM, U-Boot and Linux console). |
| `expectedDriver` | The driver the FPGA is normally bound to, for checking that a rescan did not change its binding |
| `otherFpgas` | The host's other FPGAs with a BDF, as `{ name; bdf; expectedDriver; }` |

### Generic Xilinx build and simulation environment

The existing `mkXilinxContext` API exposes `xilinxShell` and `xilinxShareRoot`
independently of FPGA inventory. Consuming projects can use these in their
existing build and simulation environments on any compatible x86_64 Linux host
with `/share/xilinx` mounted. No additional dev shell is required.

Build-target selection remains independent of local hardware. On hosts without
a matching FPGA, `hostFpgaEnvShellFragment` clears deployment selectors while
preserving `FDEV_NAME`. Project-specific build graphs remain the responsibility
of the consuming project.

FPGA locations are explicitly maintained in `lib/default.nix`; they are not
imported from `doctor-cluster-config`. Updating that flake input alone does not
refresh the inventory.

The post-shuffle inventory was checked read-only over SSH using PCI and USB sysfs
on Amy, Clara, and Rose:

| Entry | PCI BDF | Observed USB serial |
| --- | --- | --- |
| `amy.u280` | `0000:e1:00.0` | `21770327N005` |
| `amy.v80` | `0000:81:00.0` | `XFL1A3A2MN3U` |
| `clara.u280` | `0000:e1:00.0` | `21770327N021` |
| `rose.u280` | `0000:e1:00.0` | `217702174005` |
| `rose.v80` | `0000:81:00.0` | `XFL1EZVSAG4S` |
| `xavier.agilex7` | none | `AGIPCIe8020401` |

The PCIe and UART facts of amy and rose were checked read-only on 2026-12-30 with `lspci -D`,
sysfs and `/dev/serial/by-id`:

| Entry | Root port | Rescan method | UARTs (`/dev/serial/by-id`) | Expected driver |
| --- | --- | --- | --- | --- |
| `amy.u280` | `0000:e0:03.1` | unknown | `usb-Xilinx_A-U280-P32G_21770327N005-if0{1,2,3}-port0` | `loom_coyote` (another user's) |
| `amy.v80` | `0000:80:01.1` | unknown | `usb-Xilinx_A-V80_XFL1A3A2MN3U-if0{1,2,3}-port0`, `if02` is UART0 | unknown |
| `rose.u280` | `0000:e0:03.1` | unknown | `usb-Xilinx_A-U280-P32G_217702174005-if0{1,2,3}-port0` | unknown (was `loom_coyote`, unbound now) |
| `rose.v80` | `0000:80:01.1` | `root-port` | `usb-Xilinx_A-V80_XFL1EZVSAG4S-if0{1,2,3}-port0`, `if02` is UART0 | unknown |

Each root port has only its FPGA behind it, and these are the only FPGAs (vendors `10ee` and
`1172`) on both hosts. rose's V80 needs `root-port` after an image with other BARs: the
endpoint rescan leaves a BAR unassigned because the port keeps its old window
(TUM-DSE/coyote-nix#10). UART0 is `if02` on both V80s; the roles of the other UARTs are not
known yet.

Xavier's Agilex 7 development kit is only connected over JTAG so far. `jtagconfig` lists its
on-board cable as `AGI FPGA Development Kit` with an `AGIB027R29A` device, which is what
`FPGA_JTAG_TARGET` and `FPGA_PART_HINT` match. Without a PCIe endpoint there is no `FPGA_BDF`.

There was no V80 PCI/USB device on Clara. The inventory documentation in
`doctor-cluster-config` at `3e0cfb73` still places serial `XFL1A3A2MN3U` on Clara;
the live observations above supersede that location.

Rose retains its existing JTAG targets and configured server ports:
- U280: target `217702174005A`, hw_server port `3121`.
- V80: target `XFL1EZVSAG4SA`, hw_server port `3122`, cs_server port `3042`.

Amy's V80 JTAG target and server ports are deliberately unspecified pending
verification/configuration. A USB serial is not itself a verified Vivado JTAG
target. No hardware servers were running during inventory, and no JTAG sessions,
programming, resets, or driver changes were performed. Existing network settings
were retained, not revalidated. Recheck board identity and ownership before use.
