# look-only-stick

See what's on an old PC without starting its Windows and without changing its drive.

You put this on a USB stick and start the old PC from the stick. It checks the drive's health, saves a list of the files to the stick, and turns the PC off. You read the list on another computer and decide what's worth keeping.

**Use it only on a PC that is yours, or where the owner said yes.**

## What it does

1. Locks every drive in the PC as read-only, first when Debian starts and again before it opens anything. The stick is the only thing it writes to.
2. Checks the health of each drive. If one looks like it's failing, it stops before it reads any files.
3. Saves the name, size and last-changed date of every file and folder to the stick. It doesn't open files and doesn't copy them.
4. Shuts the PC down.

It doesn't go online, look for passwords, get past encryption or bring back deleted files.

## What you need

- A normal USB stick, 4 to 32 GB. **Everything on it gets erased.** Windows often won't format a bigger one the way this needs, and an external hard drive or SSD won't start.
- A Windows 10 or 11 computer to set the stick up.
- An old PC that can start in UEFI mode. Most made since about 2012 can. Older ones can't use this.

## Make the stick

1. Download the Debian live image called **standard** from [Debian's live images page](https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/). The file is about 2 GB. This was tested with `debian-live-13.8.0-amd64-standard.iso`, and a different version may act differently.
2. Check the download. In PowerShell, run `Get-FileHash` on the file and compare the result with the line for it in `SHA256SUMS` on the same page. For 13.8.0 it is `fc9822eea307a45ad3ff0ab4649c977658710c681cadbf2ae5efef4347c67394`.
3. On this page, click **Code**, then **Download ZIP**, and unzip it.
4. Plug in the stick. In File Explorer, right-click it, choose **Format**, pick **FAT32**, and click **Start**. Make sure it's the stick and not another drive, because this step erases it.
5. Double-click the Debian file so it opens like a disc. Copy its `EFI`, `boot` and `live` folders to the stick.
6. Open the `stick` folder from the ZIP and copy everything **inside** it to the stick. When Windows asks, choose **Replace the files**.
7. Eject the stick.

The top of the stick should now show `EFI`, `boot`, `live` and `look-only.txt`.

## Use it

1. Shut the old PC down all the way. In Windows, hold **Shift** while you click **Shut down**. Unplug any other USB drives and the network cable.
2. Plug in the stick, turn the PC on and tap the key for its start menu. It's often F12, F9, F11 or Esc.
3. Pick the stick. If it's listed twice, pick the line that says **UEFI**.
4. Leave it alone. The screen can stay black for a few minutes, and a big or slow drive takes a while.
5. It ends with **DONE** or **STOPPED** and a reason, then turns the PC off after 60 seconds.

If the screen stays black for 15 minutes, start again and pick the second line in the menu, "plain graphics".

## What you get

A `LOOK` folder on the stick, with one folder inside for each run:

| File | What's in it |
|---|---|
| `files-*.tsv` | every file and folder: type (`f` file, `d` folder), size in bytes, date changed, path. Opens in a spreadsheet. |
| `drives.txt` | the drives and partitions it saw |
| `health-*.txt` | the full health report of each drive |
| `space-*.txt` | how full each partition is |
| `errors-*.txt` | what couldn't be read |
| `kernel-errors.txt` | drive errors Linux noticed along the way |
| `run.log` | what it said on the screen |

**The list is private.** File names say a lot about a person, the health report has the drive's serial number, and nothing on the stick is encrypted. Delete the `LOOK` folder when you're done with it.

## What it can't do

- It reads NTFS (Windows), FAT, exFAT and ext4 (Linux). It skips everything else, including BitLocker, Mac drives, RAID and LVM, and says so. `run.log` keeps the reasons.
- The health check goes by what the drive reports about itself. If a drive reports nothing, it carries on. A drive can also fail without warning.
- Starting a dying drive at all can make it worse. If the files matter and the drive clicks, grinds or drops out, leave it off and take it to a recovery service.
- Starting a PC from any stick can change small things outside the drive, like the start-up settings kept on the board.
- The lock is done by software. It isn't a forensic write blocker, so don't use it for legal evidence.

## What has been tested

This version, December 2026:

- **Pretend PCs (QEMU, Secure Boot on), from a stick laid out by the steps above.** One had a Windows and a Linux partition, neither shut down cleanly. One had its own Debian live system on the inside drive. Both start menu lines were tried. It listed everything, and each drive's checksum was the same before and after.
- **The stop rules** for failing drives, a full stick and a missing marker file, only with made-up reports and drives (`test/test.sh`). No really failing drive has been tried.
- **Not tried yet:** this version on a real PC, a real NVMe drive, and the Windows steps for making the stick, clicked through one by one.

An earlier version ran on one real old PC, an all-in-one with a Windows hard drive. It finished and listed everything. That drive wasn't checksummed before and after.

## How it works

- [`stick/boot/grub/grub.cfg`](stick/boot/grub/grub.cfg) is the start menu. It starts Debian with its `read-only` option, which locks every drive before Debian looks for its own files. [`stick/EFI/debian/grub.cfg`](stick/EFI/debian/grub.cfg) is the same file, in the second place the start program looks.
- [`stick/live/config-hooks/9999-look.sh`](stick/live/config-hooks/9999-look.sh) is the whole program. Debian runs it on startup.
- [`test/test.sh`](test/test.sh) runs the program against made-up drives, with stand-ins for every command that touches hardware. Run it with `bash test/test.sh` on Linux.
- `stick/look-only.txt` marks the stick. The program refuses to write to any drive without it.

Debian isn't included here. It's made by the [Debian project](https://www.debian.org/) under its own licenses. This project isn't connected to Debian.

## License

[MIT](LICENSE). It comes with no warranty.
