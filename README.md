# macos-gpu-handover

One graphics card, two systems: your Linux desktop and a macOS virtual machine take turns with a Radeon RX 9070-series card. No second card and no built-in graphics needed.

> **Status: experimental, and not yet run on a real card.** Every step has been tested against a pretend PC, and macOS has been started and shut down this way on an emulated RX 9070 XT. The first run on real hardware is still to come. In the worst case the whole PC can freeze, so save your work and stay next to the PC. This note will change when there are real results.

## What it does

You type `macos-gpu trial`. Your Linux desktop closes, the graphics card moves to the virtual machine, and macOS appears on your monitor. When macOS shuts down, or after 10 minutes, Linux takes the card back and shows its login screen.

It is one shell script. It changes no boot options, blacklists no drivers and leaves no program running.

## Why not share the card?

Radeon cards for home use cannot be split between two systems in hardware (SR-IOV), and there is no macOS driver for the virtual graphics cards that Linux guests use. With only one card, taking turns is what is left. If your processor has built-in graphics, using those for Linux is simpler and safer.

## What you need

- A **Navi 48** card: RX 9070 XT, RX 9070, RX 9070 GRE or Radeon AI PRO R9700. The script refuses other cards.
- Linux with systemd and a recent kernel (it needs `reset_subordinate` in sysfs; `macos-gpu check` tells you).
- In the BIOS: the IOMMU and Resizable BAR turned on.
- QEMU, `socat`, `fuser` (psmisc), `lspci` and `setpci` (pciutils), and Python 3.
- SSH turned on, so you have a way in when the screen is black.
- Your user in the group `input`, so that the VM may use your keyboard and mouse: `sudo usermod -aG input yourname`, then log in again. (Any program you run can then read the keyboard; take yourself out of the group again if you stop using this.)
- About 2 GB more free memory than the VM uses.
- A macOS VM that already works in a window, with the driver **[AMDRadeonRDNA4.kext](https://github.com/RX4Darwin/AMDRadeonRDNA4.kext)** installed. That driver is a separate project by other people.

### About the driver

Follow the driver project's own instructions. For a VM, two fixes that were still open on 2026-12-25 matter:

- [Issue 130](https://github.com/RX4Darwin/AMDRadeonRDNA4.kext/issues/130): shutting macOS down can freeze the whole PC, because parts of the card stay on. The issue contains a patch.
- [Pull request 54](https://github.com/RX4Darwin/AMDRadeonRDNA4.kext/pull/54): keeps the card out of a deep sleep state it does not wake from in a VM.

The driver needs two macOS protections turned off: part of System Integrity Protection, and AMFI. **Do not use that macOS for anything private.** A second OpenCore image with its own copy of the UEFI variables (`OVMF_VARS`) lets your everyday start keep them on.

## Install

```
git clone https://github.com/eugenesflanagin-spec/macos-gpu-handover
cd macos-gpu-handover
make check          # tests, as an ordinary user; touches nothing real
sudo make install
```

Then tell it about your VM:

1. Edit `/etc/macos-gpu.args`: your VM's QEMU arguments, one per line. Copy them from the script you start the VM with, and **leave out the virtual screen** (`-vga`, `-display`, `-device vmware-svga` and the like). The script adds the card, a keyboard, a mouse and `-no-reboot` itself.
2. Edit `/etc/macos-gpu.conf` if you have more than one keyboard or mouse. Everything else is found by itself.
3. Run `macos-gpu check` until it says `Ready.`

To remove it: `sudo make uninstall`. Your two settings files stay; delete them by hand if you want.

## Use

| Command | What it does |
|---|---|
| `macos-gpu check` | Looks whether everything is ready. Changes nothing. |
| `macos-gpu plan` | Prints every step of a hand-over without doing any. |
| `macos-gpu trial [MIN]` | Hands the card over for 10 (or MIN) minutes, then takes it back. **Use this first.** |
| `macos-gpu start` | Hands the card over until macOS shuts down. |
| `macos-gpu back` | Takes the card back now. For SSH, from a phone or another PC. |
| `macos-gpu status`, `macos-gpu log` | What is happening, and the last run's log (`/var/log/macos-gpu.log`). |

**Every open Linux program closes.** Save your work first. Linux itself keeps running, so system services such as SSH or a file server carry on. Services of your own user (`systemctl --user`) stop with the desktop.

While macOS has the card, it also has your keyboard and mouse. Press both Ctrl keys together to switch them between macOS and Linux.

## If something goes wrong

- **The screen stays black:** press the PC's power button briefly. On most systems that shuts Linux down cleanly. `macos-gpu back` over SSH returns the card, also after a hand-over that was cut off half-way.
- **The whole PC is frozen:** use the reset button. Afterwards, the last line of `/var/log/macos-gpu.log` shows how far it got.
- **It gives up and the desktop comes back:** a program still had the card open. The log names it. Add the service to `STOP_SERVICES` in `/etc/macos-gpu.conf`, or close the program first.

### Watchdog

Many mainboards have a hardware watchdog that restarts a frozen PC. To use it, put `RuntimeWatchdogSec=30s` in a file under `/etc/systemd/system.conf.d/` (below a `[Manager]` line) and restart. `macos-gpu check` shows whether it is armed.

## How it works

1. A system service takes over, because anything started from the desktop would close together with the desktop.
2. The desktop closes. If any program still has the card open after 40 seconds, the script stops there and opens the desktop again.
3. Linux's drivers let go of the card. Its memory window shrinks to 256 MB, because macOS stopped during its PCI setup with a larger one.
4. `vfio-pci` takes the card, and a reset of the card's own PCIe link leaves it cold. The script reads whether the card's security processor is really off, and does not start macOS otherwise.
5. macOS starts, with the card as a plain PCI device behind two bridges. As a PCIe device macOS did not get through its PCI setup.
6. Afterwards the same steps run backwards, whatever happened before. If Linux's driver refuses the card, it gets one more cold reset and a second try.

**Restarting inside macOS ends the turn on purpose.** The driver project found that starting the card a second time, without Linux's driver running it in between, froze the whole PC. When you take turns, Linux's driver has always just run the card. A restart inside the VM would skip that.

Every write to a kernel file has a time limit, so a driver that hangs there does not hang the script.

## Known limits

- Not run on a real card yet (see the top of this page).
- Not for systems that log in by themselves on a text console and start the desktop from there: the desktop would come straight back. Use a login screen (SDDM, GDM, LightDM ...).
- Kernel lockdown, which many distributions turn on together with Secure Boot, keeps the script from checking the card. `macos-gpu check` tells you.
- No sound from macOS, unless your VM arguments send it somewhere that works without a desktop.
- Undervolting and fan settings made in Linux do not apply while macOS has the card.
- macOS updates that restart several times need `macos-gpu start` again after each restart, or do them in your VM's normal window.
- Written and tested on one PC: an Arch-based system with a Ryzen 7 7800X3D and an RX 9070 XT, KDE Plasma and SDDM. Other distributions, desktops and mainboards should work, but I cannot try what I do not own. If something fails, please open an issue with the output of `macos-gpu check` and `macos-gpu log`. Both can contain your user name and folder names, so read them before you post.

### A tip for macOS 26 in QEMU

If your VM freezes at the very end of a shutdown, look for `VirtualSMC.kext` in your OpenCore image. QEMU already provides that chip (`isa-applesmc`). On the PC above, version 1.3.3 failed in 5 of 12 runs with macOS 26.7.1, and 18 of 18 were clean without it.

## Credits

The order of the card steps comes from the AMDRadeonRDNA4.kext project's notes and its Proxmox script. See [CREDITS.md](CREDITS.md).

This project is not connected to Apple or AMD. It contains no Apple software and no Apple keys. Check that your use of macOS follows Apple's licence.

macos-gpu-handover is Copyright (C) 2026 by Eugene Flanagin. Licensed under the BSD 3-Clause License (BSD-3-Clause).
