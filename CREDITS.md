# Credits

- **AMDRadeonRDNA4.kext** (<https://github.com/RX4Darwin/AMDRadeonRDNA4.kext>), Copyright (c) 2026 Sunneva N. Mariu, BSD-3-Clause.
  The macOS driver this tool is made for. From `tools/vm/proxmox/rdna4-passthrough.sh` and `docs/passthrough-proxmox.md`
  (release 0.5.11): the order of the card steps (small memory window, reset of the switch port, cold check), the code that reads
  the security processor's state (adapted), the PCI layout that macOS accepts, and the finding that Linux's driver must run the
  card before every start. Modified by Eugene Flanagin, 2026: rewritten for a desktop PC whose only card changes hands.
- **saileri** wrote the shutdown patch in issue 130, and **b4rightnow** the VM fixes in pull request 54 of that project. Both are
  linked from the README; nothing of them is copied here.
- **Proxmox VE** (<https://www.proxmox.com/>): the pair of PCI bridges follows the layout of its q35 machines (facts only).
- **OSX-KVM** (<https://github.com/kholia/OSX-KVM>): the usual way to a macOS VM under QEMU (linked, nothing copied).

macos-gpu-handover is Copyright (C) 2026 by Eugene Flanagin. Licensed under BSD-3-Clause.
