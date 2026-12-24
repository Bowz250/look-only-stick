#!/bin/bash
# Runs the program against made-up drives. The commands that touch real hardware are replaced
# with stand-ins, so this is safe to run on any Linux computer. It needs no root.
# Each case gets its own new folder in the system's temporary folder.
cd "$(dirname "$0")/.." || exit 1
HOOK=${1:-stick/live/config-hooks/9999-look.sh}; fails=0

stub() { { echo '#!/bin/bash'; cat; } > "$T/bin/$1"; chmod +x "$T/bin/$1"; }
health() { # smartctl exit code, report text
  printf '%s\n' "$2" > "$T/health"; stub smartctl <<< "cat '$T/health'; exit $1"
}
ata() { printf '%s\n' "ID# ATTRIBUTE_NAME          FLAGS    VALUE WORST THRESH FAIL RAW_VALUE" \
  "  5 Reallocated_Sector_Ct   PO--CK   100   100   010    -    $1" \
  "197 Current_Pending_Sector  -O--C-   100   100   000    -    $2" \
  "198 Offline_Uncorrectable   ----C-   100   100   000    -    $3"; }
nvme() { printf '%s\n' "SMART/Health Information (NVMe Log 0x02)" \
  "Critical Warning:                   $1" "Media and Data Integrity Errors:    $2"; }

setup() { # a PC with one drive (sda) and the stick (sdb)
  T=$(mktemp -d) || exit 1
  mkdir -p "$T/bin" "$T/med" "$T/mnt/docs"; touch "$T/med/look-only.txt" "$T/calls"
  echo hi > "$T/mnt/docs/a.txt"; touch "$T/mnt/line"$'\n'"break"
  stub lsblk <<< 'case "$*" in
    "-no PKNAME /dev/sdb1") echo sdb;;
    "-dno NAME,TYPE") printf "sda disk\nsdb disk\n";;
    "-lnpo NAME /dev/sda") printf "/dev/sda\n/dev/sda1\n";;
    "-lnpo NAME,TYPE,PKNAME /dev/sda") printf "/dev/sda disk\n/dev/sda1 part /dev/sda\n/dev/md1p1 part /dev/md1\n";;
  esac'
  stub findmnt <<< 'echo /dev/sdb1'
  stub blockdev <<< "echo \"blockdev \$*\" >> '$T/calls'; f='$T/ro'\$(tr / _ <<< \"\$2\")
    case \$1 in --setro) [ -e '$T/nolock' ] || touch \$f;; --getro) [ -e \$f ] && echo 1 || echo 0;; esac"
  stub mount <<< "echo \"mount \$*\" >> '$T/calls'"
  stub systemctl <<< "echo \"systemctl \$*\" >> '$T/calls'"
  stub umount <<< ':'; stub sync <<< ':'; stub dmesg <<< ':'
  stub blkid <<< 'echo ntfs'
  health 0 "$(ata 0 0 0)"
}
run() { PATH="$T/bin:$PATH" LOOK_TTY="$T/screen" LOOK_MED="$T/med" LOOK_MNT="$T/mnt" LOOK_WAIT=0 bash "$HOOK" 2>/dev/null; }

result() { if [ "$2" = 0 ]; then echo "ok    $1"; else echo "FAIL  $1"; fails=$((fails + 1)); fi; }
check() { # name, how the last screen message starts, whether the PC's drive gets mounted (yes/no)
  local end m=no
  end=$(grep -oE '(DONE|STOPPED).*' "$T/run.txt" | tail -1)
  grep -q '^mount .*/dev/sda' "$T/calls" && m=yes
  [[ $end == "$2"* && $m == "$3" ]]; result "$1" $?
}
# the program opens the screen anew for each message, so collect them all through a pipe
go() { mkfifo "$T/screen"; cat "$T/screen" > "$T/run.txt" & exec 9> "$T/screen"; run; exec 9>&-; wait; }
line() { grep -nE "$1" "$T/calls" | head -1 | cut -d: -f1; }

setup; go; check "a healthy drive gets listed" DONE yes
F=$(echo "$T"/med/LOOK/*/files-sda1.tsv)
grep -q 'docs/a.txt$' "$F" && [ "$(wc -l < "$F")" = 4 ]; result "the list has the file, and one line for each item" $?
[ "$(line 'setro /dev/sda1$')" -lt "$(line 'setrw|^mount')" ]; result "the drive is locked before the stick is unlocked or anything is mounted" $?
[ "$(grep setrw "$T/calls")" = "blockdev --setrw /dev/sdb /dev/sdb1" ]; result "only the stick is unlocked" $?
! grep '^mount .*/dev/sda' "$T/calls" | grep -qv -- '-o ro,'; result "the drive is only mounted read-only" $?
! grep -q /dev/md "$T/calls"; result "partitions inside a RAID set are left alone" $?

setup; mv "$T/med/look-only.txt" "$T/"; go; check "no marker file" "STOPPED: this did not" no
[ -z "$(ls "$T/med")" ] && ! grep -q 'remount,rw' "$T/calls"; result "nothing is written without the marker file" $?
setup; touch "$T/nolock"; go; check "a drive that can't be locked is left alone" "STOPPED: found no drive" no
setup; stub blkid <<< 'echo BitLocker'; go; check "nothing it can read" "STOPPED: nothing" no
setup; stub tr <<< 'exit 1'; go; check "the list can't be saved" "STOPPED: could not save" yes

H="STOPPED: a drive looks"
setup; health 0 "$(ata 50 0 0)"; go; check "50 reallocated sectors: carries on" DONE yes
setup; health 0 "$(ata 51 0 0)"; go; check "51 reallocated sectors: stops" "$H" no
setup; health 0 "$(ata 0 1 0)"; go; check "a pending sector: stops" "$H" no
setup; health 0 "$(ata 0 0 1)"; go; check "an uncorrectable sector: stops" "$H" no
for c in 8 16 128; do setup; health $c "$(ata 0 0 0)"; go; check "smartctl result $c: stops" "$H" no; done
for c in 2 4 64; do setup; health $c "$(ata 0 0 0)"; go; check "smartctl result $c: carries on" DONE yes; done
setup; health 0 "$(nvme 0x00 0)"; go; check "a healthy NVMe drive: carries on" DONE yes
setup; health 0 "$(nvme 0x04 0)"; go; check "an NVMe warning: stops" "$H" no
setup; health 0 "$(nvme 0x00 1,532)"; go; check "NVMe media errors: stops" "$H" no

echo
if [ "$fails" = 0 ]; then echo "All passed."; else echo "$fails failed."; exit 1; fi
