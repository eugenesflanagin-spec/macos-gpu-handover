#!/bin/bash
# tests/run.sh: macos-gpu against a pretend /sys and pretend programs. Runs as an ordinary user and touches nothing real.
# macos-gpu-handover is Copyright (C) 2026 by Eugene Flanagin. Licensed under BSD-3-Clause.
[ "$EUID" != 0 ] || { echo "not as root"; exit 2; }
CMD=${CMD:-$(dirname "$(readlink -f "$0")")/../macos-gpu}
T=$(mktemp -d "${TMPDIR:-/tmp}/macos-gpu-test.XXXX"); trap 'rm -rf "$T"' EXIT; pass=0; fail=0; umask 022
G=0000:03:00.0; A=0000:03:00.1; P=0000:02:00.0

mk() { # a fresh pretend PC
  local d dp g a
  rm -rf "$T/r"; R=$T/r
  mkdir -p "$R"/{bin,vm,run,proc,var/lib/pacman,dev/{dri,snd,vfio,input/by-id},sys/kernel/security} "$R"/sys/bus/pci/{devices,drivers/{amdgpu,snd_hda_intel,vfio-pci}} \
    "$R"/sys/class/{sound/card0,vtconsole/vtcon0,vtconsole/vtcon1,watchdog/watchdog0} "$R"/sys/iog/{16,17}/devices
  dp=$R/sys/devices/pci0000:00/0000:00:01.1/0000:01:00.0/$P; g=$dp/$G; a=$dp/$A; mkdir -p "$g/power" "$a"; : > "$dp/reset_subordinate"
  for d in "$dp" "$g" "$a"; do ln -s "$d" "$R/sys/bus/pci/devices/$(basename "$d")"; done
  echo 0x1002 > "$g/vendor"; echo 0x7550 > "$g/device"; echo 0x030000 > "$g/class"; echo 0x1002 > "$a/vendor"; echo 0xab40 > "$a/device"; echo 0x040300 > "$a/class"
  echo 7f00 > "$g/resource0_resize"; echo 7f00 > "$T/mask"; : > "$g/driver_override"; : > "$a/driver_override"; echo auto > "$g/power/control"
  ln -s "$R/sys/iog/16" "$g/iommu_group"; ln -s "$R/sys/iog/17" "$a/iommu_group"; mkdir "$R/sys/iog/16/devices/$G" "$R/sys/iog/17/devices/$A"
  for d in amdgpu snd_hda_intel vfio-pci; do : > "$R/sys/bus/pci/drivers/$d/bind"; : > "$R/sys/bus/pci/drivers/$d/unbind"; done; : > "$R/sys/bus/pci/drivers_probe"
  ln -s "$R/sys/bus/pci/drivers/amdgpu" "$g/driver"; ln -s "$R/sys/bus/pci/drivers/snd_hda_intel" "$a/driver"; ln -s "$a" "$R/sys/class/sound/card0/device"
  echo '(S) dummy device' > "$R/sys/class/vtconsole/vtcon0/name"; echo '(M) frame buffer device' > "$R/sys/class/vtconsole/vtcon1/name"
  echo 0 > "$R/sys/class/vtconsole/vtcon0/bind"; echo 1 > "$R/sys/class/vtconsole/vtcon1/bind"; echo active > "$R/sys/class/watchdog/watchdog0/state"
  for d in kvm dri/card1 dri/renderD128 kfd fb0 snd/controlC0 vfio/16 vfio/17 input/by-id/usb-Test-event-kbd input/by-id/usb-Test-event-mouse; do : > "$R/dev/$d"; done
  echo "MemAvailable: 26000000 kB" > "$R/proc/meminfo"; echo off > "$R/psp"; echo "[none] integrity confidentiality" > "$R/sys/kernel/security/lockdown"; echo running > "$R/pcstate"; : > "$R/calls"; echo 16GB > "$R/bar"; : > "$R/vm/disk"
  printf '# settings\n\nOWNER="%s"\nVM_ARGS=%s\n' "$(id -un)" "$R/args" > "$R/conf"
  printf '%s\n' '# a comment' -name 'macOS test' -machine q35,accel=kvm -m 16G -drive "id=HD,if=none,file=$R/vm/disk,format=qcow2" > "$R/args"
  cat > "$R/hook" <<'X'
#!/bin/bash
# the pretend kernel: what a write does
v=$1; f=$2; echo "W $v ${f#"$R"}" >> "$R/calls"; pd=$R/sys/bus/pci
case $f in
*/driver/unbind) rm -f "$pd/devices/$v/driver" ;;
*/drivers_probe) o=$(cat "$pd/devices/$v/driver_override"); [ -e "$R/novfio" ] || ln -sfn "$pd/drivers/$o" "$pd/devices/$v/driver" ;;
*/drivers/amdgpu/bind) [ -e "$R/slow" ] && { touch "$R/binding"; /usr/bin/sleep 1; }; n=$(cat "$R/refuse" 2>/dev/null || echo 0); if [ "$n" -gt 0 ]; then echo $((n-1)) > "$R/refuse"; else ln -sfn "$pd/drivers/amdgpu" "$pd/devices/$v/driver"; [ -e "$R/keepsmall" ] || echo 16GB > "$R/bar"; fi ;;
*/drivers/snd_hda_intel/bind) ln -sfn "$pd/drivers/snd_hda_intel" "$pd/devices/$v/driver" ;;
*/resource0_resize) echo 256MB > "$R/bar" ;;
esac
X
  cat > "$R/bin/stub" <<'X'
#!/bin/bash
n=$(basename "$0")
case "$n $*" in
"systemctl is-active -q macos-gpu") exit 1 ;; "systemctl is-active"*) [ ! -e "$R/off-$3" ]; exit ;; "systemctl is-enabled"*) exit 0 ;; "systemctl cat "*) [ ! -e "$R/nodm" ]; exit ;; "systemctl is-system-running") cat "$R/pcstate"; exit ;;
"loginctl list-sessions"*) echo "2 1000 user - 1 manager - no -"; echo "3 1000 user seat0 2 user tty1 no -"; exit ;;
"pgrep"*) [ -e "$R/vmruns" ]; exit ;; "modinfo"*) exit 0 ;; "lspci"*) echo "  BAR 0: current size: $(cat "$R/bar"), supported: 256MB"; exit ;;
"fuser"*) [ -e "$R/held" ] && echo " $PPID"; exit 0 ;; "sleep "*) exec /usr/bin/sleep 0.03 ;; "systemd-inhibit"*) exec /usr/bin/sleep 60 ;;
"timeout "*) read -r l; echo "HMP $l" >> "$R/calls"; case "$l" in *ret) [ -e "$R/deaf" ] || touch "$R/macoff" ;; quit) touch "$R/macoff" ;; esac; exit ;;
"sync"*|"chown"*|"install"*|"socat"*|"setpriv"*|"systemd-run"*) exit 0 ;;
"date +%s") c=$(( $(cat "$R/clock" 2>/dev/null || echo 1000) + 20 )); echo $c > "$R/clock"; echo $c; exit ;; "date"*) exec /usr/bin/date "$@" ;;
"qemu-system-x86_64 "*) echo "VM on" >> "$R/calls"; printf '%s\n' "$@" > "$R/qargs"; for _ in $(seq "${LIFE:-20}"); do [ -e "$R/macoff" ] && break; /usr/bin/sleep 0.05; done; echo "VM off" >> "$R/calls"; [ ! -e "$R/vmcrash" ]; exit ;;
esac
echo "C $n $*" >> "$R/calls"
X
  chmod +x "$R/hook" "$R/bin/stub"
  for d in systemctl loginctl pgrep modinfo modprobe lspci setpci fuser sleep systemd-inhibit systemd-run timeout sync chown install date socat setpriv qemu-system-x86_64; do ln -s stub "$R/bin/$d"; done
}
go() { MACOS_GPU_TESTROOT=$R LIFE=${LIFE:-20} timeout 60 "$CMD" "$@" > "$R/out" 2>&1 < /dev/null; RC=$?; }
bg_turn() { MACOS_GPU_TESTROOT=$R LIFE=900 "$CMD" _turn 0 > "$R/out" 2>&1 & BG=$!; for _ in $(seq 100); do grep -q 'VM on' "$R/calls" && return; /usr/bin/sleep 0.1; done; }
drv() { basename "$(readlink "$R/sys/bus/pci/devices/$1/driver")" 2>/dev/null; }
t() { if eval "$2"; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL [$CASE] $1"; tail -30 "$R/calls" | sed 's/^/      /'; tail -8 "$R/out"; fi; }
line() { grep -n -m1 -- "$1" "$R/calls" | cut -d: -f1; }
before() { local x y; x=$(line "$1"); y=$(line "$2"); [ -n "$x" ] && [ -n "$y" ] && [ "$x" -lt "$y" ]; }
called() { grep -qE -- "$1" "$R/calls"; }
says() { grep -qF -- "$1" "$R/out"; }
untouched() { ! called '^W'; }
linux_has_it() { [ "$(drv $G)" = amdgpu ] && [ "$(drv $A)" = snd_hda_intel ] && [ -z "$(cat "$R/sys/bus/pci/devices/$G/driver_override")" ] && [ "$(cat "$R/sys/class/vtconsole/vtcon1/bind")" = 1 ] && called 'start display-manager'; }
conf() { echo "$1" >> "$R/conf"; }
arg() { printf '%s\n' "$@" >> "$R/args"; }

CASE="normal turn"; mk; go _turn 0
t "ends well" '[ $RC = 0 ]'; t "Linux has the card and the desktop" linux_has_it
while IFS='|' read -r a b; do t "order: $a before $b" "before '$a' '$b'"; done <<X
C systemctl stop display-manager|/driver/unbind
C loginctl terminate-session 3|/driver/unbind
C systemctl stop user@1000|/driver/unbind
C systemctl stop lactd|/driver/unbind
W 0 /sys/class/vtconsole/vtcon1/bind|W $A .*/driver/unbind
W $A .*/driver/unbind|W $G .*/driver/unbind
W $G .*/driver/unbind|W 8 .*resource0_resize
W 8 .*resource0_resize|W $G .*drivers_probe
W $G .*drivers_probe|W 1 .*reset_subordinate
W 1 .*reset_subordinate|VM on
VM off|W $G .*amdgpu/bind
W $G .*amdgpu/bind|C systemctl restart lactd
W $G .*amdgpu/bind|C systemctl start display-manager
X
t "background session left alone" '! called "terminate-session 2"'
t "a restart of the Mac ends the turn" 'grep -qx -- -no-reboot "$R/qargs"'
t "the VM gets the user's arguments and the card" 'grep -qx "macOS test" "$R/qargs" && grep -q "vfio-pci,host=$G," "$R/qargs" && ! grep -q comment "$R/qargs"'
CASE="a program keeps the card"; mk; touch "$R/held"; go _turn 0
t "gives up, card untouched, desktop back" '[ $RC != 0 ] && untouched && ! called "VM on" && called "start display-manager"'
CASE="too little memory"; mk; echo "MemAvailable: 9000000 kB" > "$R/proc/meminfo"; go _turn 0
t "gives up, card untouched, desktop back" '[ $RC != 0 ] && untouched && called "start display-manager"'
for x in running unreadable; do CASE="security processor $x"; mk; echo $x > "$R/psp"; go _turn 0; t "Mac never started, Linux has the card" '[ $RC != 0 ] && ! called "VM on" && linux_has_it'; done
CASE="vfio does not take the card"; mk; touch "$R/novfio"; go _turn 0; t "Mac never started, Linux has the card" '[ $RC != 0 ] && ! called "VM on" && linux_has_it'
CASE="amdgpu refuses once"; mk; echo 1 > "$R/refuse"; go _turn 0; t "second try after a cold reset" 'linux_has_it && [ $(grep -c reset_subordinate "$R/calls") = 2 ]'
CASE="amdgpu refuses twice"; mk; echo 2 > "$R/refuse"; go _turn 0; t "says so, no login screen on a dead card" '[ $RC != 0 ] && says "PICTURE DID NOT COME BACK" && ! called "start display-manager"'
CASE="letting go of the card hangs"; mk; rm "$R/sys/bus/pci/drivers/amdgpu/unbind"; mkfifo "$R/sys/bus/pci/drivers/amdgpu/unbind"; go _turn 0
t "gives up in time, touches the card no more" '[ $RC != 0 ] && [ $RC != 124 ] && says STUCK && says "PICTURE DID NOT COME BACK" && ! called "resize|reset_sub|amdgpu/bind|VM on|start display-manager"'
CASE="VM crashes at once"; mk; touch "$R/vmcrash"; LIFE=1 go _turn 0; t "Linux has the card" linux_has_it
CASE="trial time is over"; mk; LIFE=900 go _turn 2; t "Mac asked to shut down, Linux has the card" 'called "HMP sendkey ctrl-alt-meta_l-power" && ! called "HMP quit" && linux_has_it'
CASE="trial over, Mac does not react"; mk; touch "$R/deaf"; LIFE=900 go _turn 2; t "VM switched off, Linux has the card" 'called "HMP quit" && linux_has_it'
CASE="asked back while the Mac runs"; mk; bg_turn; kill -TERM $BG; wait $BG; t "Mac shut down, Linux has the card" 'called "HMP sendkey" && linux_has_it'
CASE="PC shuts down while the Mac runs"; mk; bg_turn; echo stopping > "$R/pcstate"; kill -TERM $BG; wait $BG; t "Mac shut down, card left alone" 'called "HMP sendkey" && ! called "amdgpu/bind|start display-manager"'
CASE="back after the script was killed"; mk; for d in $G $A; do ln -sfn "$R/sys/bus/pci/drivers/vfio-pci" "$R/sys/bus/pci/devices/$d/driver"; done
touch "$R/vmruns"; go back; t "refuses while the VM runs" '[ $RC != 0 ] && untouched'; rm "$R/vmruns"; go back; t "Linux has the card" linux_has_it
CASE="back when only the login screen is missing"; mk; touch "$R/off-display-manager.service"; go back; t "starts it, card left where it is" '[ $RC = 0 ] && called "start display-manager" && ! called "unbind|drivers/.*/bind|reset_sub"'
CASE="back when all is well"; mk; go back; t "does nothing" '[ $RC = 0 ] && [ ! -s "$R/calls" ] && says "already has the card"'
CASE="connection drops during back"; mk; touch "$R/slow"; for d in $G $A; do ln -sfn "$R/sys/bus/pci/drivers/vfio-pci" "$R/sys/bus/pci/devices/$d/driver"; done
MACOS_GPU_TESTROOT=$R "$CMD" back > "$R/out" 2>&1 & BG=$!; for _ in $(seq 100); do [ -e "$R/binding" ] && break; /usr/bin/sleep 0.05; done; kill -HUP $BG; wait $BG; t "finishes all the same" linux_has_it
CASE="power setting of the card"; mk; echo on > "$R/sys/bus/pci/devices/$G/power/control"; go _turn 0; t "put back as it was" '[ "$(cat "$R/sys/bus/pci/devices/$G/power/control")" = on ]'; mk; go _turn 0; t "put back to auto" '[ "$(cat "$R/sys/bus/pci/devices/$G/power/control")" = auto ]'
CASE="window stays small"; mk; touch "$R/keepsmall"; go _turn 0; t "says so" 'says "stayed at 256 MB" && linux_has_it'
CASE="plan"; mk; sum() { (cd "$R" && find sys vm dev -type f -exec sha256sum {} + | sort | sha256sum); }; s1=$(sum); go plan; t "changes nothing" '[ "$s1" = "$(sum)" ] && [ ! -s "$R/calls" ] && [ $RC = 0 ] && [ ! -e "$R/log" ]'
t "shows the way back too" 'says "/sys/bus/pci/drivers/amdgpu/bind"'
CASE="start without a yes"; mk; go start; t "changes nothing" '[ $RC != 0 ] && [ ! -s "$R/calls" ] && says "Nothing was changed"'

CASE="check"; ready() { mk; eval "${1:-:}"; go check; }
ready; t "ready" '[ $RC = 0 ] && says Ready.'
no() { ready "$2"; t "refuses: $1" '[ $RC != 0 ] && says "Not ready" && says "'"$3"'"'; }
no "another device on the reset line" 'mkdir "$R/sys/bus/pci/devices/$P/0000:03:00.2"' "reset together"
no "a stranger in the IOMMU group" 'mkdir "$R/sys/iog/16/devices/0000:05:00.0"' "shares its IOMMU group"
no "IOMMU off" 'rm "$R/sys/bus/pci/devices/$G/iommu_group"' "IOMMU is off"
no "no 256 MB window" 'echo 7e00 > "$R/sys/bus/pci/devices/$G/resource0_resize"' "cannot be resized"
no "an unknown card" 'echo 0x73bf > "$R/sys/bus/pci/devices/$G/device"' "no RX 9070-series card"
no "a wrong address" 'conf GPU=0000:09:00.0' "not a card this script knows"
no "two keyboards" ': > "$R/dev/input/by-id/usb-Other-event-kbd"' "set KEYBOARD="
no "the VM runs" 'touch "$R/vmruns"' "the VM is running"
no "root as owner" 'conf OWNER=root' "not root"
no "no arguments file" 'rm "$R/args"' "no VM arguments"
no "a screen in the arguments" 'arg -device vmware-svga -display sdl' "-device vmware-svga -display"
no "a missing disk" 'rm "$R/vm/disk"' "missing file"
no "a keyboard the user may not open" 'chmod 400 "$R/dev/input/by-id/usb-Test-event-kbd"' "usermod -aG input"
no "a disk the user may not write" 'chmod 400 "$R/vm/disk"' "may not open"
no "no use of KVM" 'chmod 000 "$R/dev/kvm"' "cannot use /dev/kvm"
no "arguments others can change" 'chmod 666 "$R/args"' "nobody else may be able"
no "no login screen service" 'touch "$R/nodm"' "set DISPLAY_MANAGER="
no "kernel lockdown" 'echo "none [integrity] confidentiality" > "$R/sys/kernel/security/lockdown"' "lockdown"
no "no SSH" 'for x in sshd.service ssh.service sshd.socket ssh.socket; do touch "$R/off-$x"; done' "SSH is off"
ready 'for x in sshd.service ssh.service sshd.socket; do touch "$R/off-$x"; done'; t "SSH by socket is fine" '[ $RC = 0 ]'
ready 'arg -drive "if=pflash,readonly=on,file=$R/vm/code"; : > "$R/vm/code"; chmod 400 "$R/vm/code"'; t "a read-only file may be read-only" '[ $RC = 0 ]'
no "not q35" 'sed -i s/q35/pc/ "$R/args"' "q35"
no "unreadable memory size" 'sed -i s/16G/lots/ "$R/args"' "no readable -m"
ready 'mv "$R/sys/iog/17/devices/$A" "$R/sys/iog/16/devices/"; ln -sfn "$R/sys/iog/16" "$R/sys/devices/pci0000:00/0000:00:01.1/0000:01:00.0/$P/$A/iommu_group"'; t "sound part in the card's group is fine" '[ $RC = 0 ]'
ready 'conf "KEYBOARD=\"$R/dev/input/by-id/usb-Test-event-kbd\""; : > "$R/dev/input/by-id/usb-Other-event-kbd"'; t "chosen keyboard among two" '[ $RC = 0 ]'
for x in 16384 16384M 16G size=16G,slots=2; do ready 'sed -i "s/^16G$/'$x'/" "$R/args"'; t "memory written as $x" 'says "16384 MB of memory"'; done
CASE="settings file"; mk; conf 'GPUS=1'; go check; t "unknown name refused" '[ $RC = 2 ] && says "unknown setting GPUS"'
mk; chmod 666 "$R/conf"; go check; t "writable by others: refused" '[ $RC = 2 ] && says "writable by root only"'
CASE="test mode without a pretend PC"; mk; rm "$R/hook"; go check; t "refused" '[ $RC = 2 ]'
CASE="settings file"; mk; conf 'rm -rf /'; go check; t "not run as a script" '[ $RC = 2 ] && says "is not NAME=value"'
mk; conf "GPU=\$(touch $R/pwned)"; go check; t "commands in values stay text" '[ ! -e "$R/pwned" ]'
echo "passed $pass, failed $fail"; [ $fail = 0 ]
