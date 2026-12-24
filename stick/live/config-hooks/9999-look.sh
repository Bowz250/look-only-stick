#!/bin/bash
# Look-only pass over a PC's own drives, run as root from a Debian live stick.
# Every drive except the stick is set read-only in the kernel before it is mounted.
# Writes only to the stick, folder LOOK/. Records names, sizes and dates, never contents.
set -u -o pipefail
export LC_ALL=C.UTF-8
# The LOOK_ settings are only for test/test.sh.
TTY=${LOOK_TTY:-/dev/tty1}
MED=${LOOK_MED:-/run/live/medium}
MNT=${LOOK_MNT:-/mnt/look}
OUT=$(mktemp -d)
say() { echo "$*" | tee -a "$OUT/run.log" > "$TTY" 2>/dev/null; }

finish() {
  echo "$1" >> "$OUT/run.log"
  sync; umount "$MNT" 2>/dev/null
  mount -o remount,ro "$MED" 2>/dev/null; sync
  { echo; echo "   $1"; echo; echo "   This PC turns itself off in 60 seconds."
    echo "   When it is off, pull the stick and plug it into another computer."; } > "$TTY" 2>/dev/null
  sleep "${LOOK_WAIT:-60}"; systemctl poweroff
  exit 0
}

# This PC could have a Debian live system of its own. Only ever write to a drive with our marker file.
[ -f "$MED/look-only.txt" ] || finish "STOPPED: this did not start from a look-only stick. Nothing was read."
STICKPART=$(findmnt -no SOURCE "$MED" | head -1)
STICK=$(lsblk -no PKNAME "$STICKPART" 2>/dev/null | head -1)
# a stick formatted without a partition table is its own "partition"
[ -n "$STICK" ] || STICK=$(lsblk -dno KNAME,TYPE "$STICKPART" 2>/dev/null | awk '$2=="disk"{print $1}')
[ -n "$STICK" ] || finish "STOPPED: could not tell which drive is the stick. Nothing was read."

# Lock every other disk before anything else happens.
DISKS=(); NOLOCK=()
while read -r n t; do
  [ "$t" = disk ] || continue
  case "$n" in "$STICK"|loop*|ram*|zram*|sr*) continue;; esac
  ok=1
  while read -r d; do
    blockdev --setro "$d"
    [ "$(blockdev --getro "$d")" = 1 ] || ok=0
  done < <(lsblk -lnpo NAME "/dev/$n")
  if [ "$ok" = 1 ]; then DISKS+=("$n"); else NOLOCK+=("$n"); fi
done < <(lsblk -dno NAME,TYPE)

# The start menu locked the stick too, so unlock the stick and nothing else.
blockdev --setrw "/dev/$STICK" "$STICKPART"
NEW="$MED/LOOK/$(date -u +%Y%m%d-%H%M%S)"
if mount -o remount,rw "$MED" && mkdir -p "$NEW"; then OUT=$NEW
else finish "STOPPED: could not write to the stick. Nothing was read."; fi

say "Looking only. Nothing on this PC gets changed."
lsblk -o NAME,SIZE,TYPE,RO,FSTYPE,LABEL,MODEL,TRAN > "$OUT/drives.txt" 2>&1
for n in "${NOLOCK[@]}"; do say "Skipped drive $n (could not lock it)"; done
[ ${#DISKS[@]} -gt 0 ] || finish "STOPPED: found no drive inside this PC that could be looked at safely."

BAD=0
for n in "${DISKS[@]}"; do
  say "Checking the health of drive $n ..."
  smartctl -x "/dev/$n" > "$OUT/health-$n.txt" 2>&1; rc=$?
  # bits 0 and 1 = smartctl could not talk to the drive
  (( rc & 3 )) && say "  No health information from this drive. Carrying on."
  # bit 3 = failing now, bit 4 = prefail attribute under its limit, bit 7 = failed a self-test
  (( rc & 152 )) && BAD=1
  # raw counts: 5 reallocated, 197 pending, 198 uncorrectable (-x prints: ID NAME FLAGS VALUE WORST THRESH FAIL RAW)
  awk '($1==197||$1==198) && $8+0>0 {b=1} $1==5 && $8+0>50 {b=1} END{exit !b}' "$OUT/health-$n.txt" && BAD=1
  # NVMe drives say it in words. The numbers have commas in them.
  awk -F: '/^Critical Warning:/ && $2 !~ /^ *0x00 *$/ {b=1}
           /^Media and Data Integrity Errors:/ && $2 ~ /[1-9]/ {b=1} END{exit !b}' "$OUT/health-$n.txt" && BAD=1
done
sync
if [ "$BAD" = 1 ]; then
  finish "STOPPED: a drive looks like it is failing. No files were read. Leave this PC off."
fi

mkdir -p "$MNT"
LISTED=0
for n in "${DISKS[@]}"; do
  parts=0
  while read -r p t parent; do
    # only partitions sitting right on this drive, not ones inside a RAID set
    [ "$t" = part ] && [ "$parent" = "/dev/$n" ] || continue
    parts=1
    fs=$(blkid -p -s TYPE -o value "$p"); b=$(basename "$p")
    opt=ro,nosuid,nodev,noexec
    case "$fs" in
      ntfs) ty=ntfs3;;
      vfat|exfat) ty=$fs;;
      ext4) ty=$fs; opt=$opt,noload;;
      *) say "Skipped $b (${fs:-no file system})"; continue;;
    esac
    if ! mount -t "$ty" -o "$opt" "$p" "$MNT" 2>> "$OUT/run.log"; then
      say "Could not open $b ($fs)"; continue; fi
    say "Listing $b ... this can take a while, leave it alone."
    df -B1 "$MNT" > "$OUT/space-$b.txt"
    # Tab-separated, one item a line, opens in a spreadsheet. A line break inside a name becomes "?".
    { printf '\xEF\xBB\xBFtype\tsize\tmodified\tpath\n'
      find "$MNT" -xdev -mindepth 1 -printf '%y\t%s\t%TY-%Tm-%Td\t%P\0' 2> "$OUT/errors-$b.txt" | tr '\n\r\0' '??\n'
      [ "${PIPESTATUS[1]}" = 0 ]
    } > "$OUT/files-$b.tsv" || finish "STOPPED: could not save the whole list. The stick is probably full."
    LISTED=$((LISTED + 1))
    say "  $(( $(wc -l < "$OUT/files-$b.tsv") - 1 )) items, $(wc -l < "$OUT/errors-$b.txt") could not be read"
    umount "$MNT"; sync
  done < <(lsblk -lnpo NAME,TYPE,PKNAME "/dev/$n")
  [ "$parts" = 1 ] || say "Skipped drive $n (no partitions)"
done
dmesg | grep -iE 'I/O error|ata[0-9].*(error|failed)|medium error|ntfs' > "$OUT/kernel-errors.txt"
[ "$LISTED" -gt 0 ] || finish "STOPPED: nothing in this PC could be listed. The lines above say why."
finish "DONE. The list is saved on the stick."
