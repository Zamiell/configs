#!/usr/bin/env python3

"""Create a bootable USB drive that automatically installs Ubuntu Server.

This erases the selected USB drive. The drive can only be booted with UEFI.
"""

import argparse
import contextlib
import ctypes
import json
import os
import platform
import plistlib
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, Iterator, List, NamedTuple

SCRIPT_DIR = Path(__file__).resolve().parent
VOLUME_LABEL = "UBUNTU"
GRUB_CONFIG = "boot/grub/grub.cfg"
REQUIRED_ISO_FILES = ("casper/vmlinuz", "casper/initrd", "efi/boot/bootx64.efi")
FAT32_MAX_FILE_SIZE = 2**32 - 1


class Disk(NamedTuple):
    id: str
    name: str
    size: int


class IsoContents(NamedTuple):
    files: Dict[str, int]
    hard_links: Dict[str, str]
    symlinks: List[str]


def run(*command: str) -> None:
    subprocess.run(command, check=True)


def read(*command: str) -> bytes:
    return subprocess.run(command, check=True, stdout=subprocess.PIPE).stdout


class MacOS:
    required_commands = ("tar", "diskutil", "dot_clean")
    tar = "tar"

    def list_usb_disks(self) -> List[Disk]:
        output = read("diskutil", "list", "-plist", "external", "physical")
        disks = []
        for disk_id in plistlib.loads(output)["WholeDisks"]:
            info = plistlib.loads(read("diskutil", "info", "-plist", disk_id))
            if info["BusProtocol"] == "USB":
                disks.append(Disk(disk_id, info["MediaName"], info["Size"]))
        return disks

    @contextlib.contextmanager
    def formatted(self, disk: Disk) -> Iterator[Path]:
        run("diskutil", "eraseDisk", "FAT32", VOLUME_LABEL, "MBR", disk.id)
        info = plistlib.loads(read("diskutil", "info", "-plist", f"{disk.id}s1"))
        yield Path(info["MountPoint"])
        # macOS stores metadata in "._" files, which the installer could mistake for real files.
        run("dot_clean", "-m", info["MountPoint"])
        run("diskutil", "eject", disk.id)


class Linux:
    required_commands = ("bsdtar", "lsblk", "mkfs.vfat", "sfdisk", "sudo", "udevadm")
    tar = "bsdtar"

    def list_usb_disks(self) -> List[Disk]:
        output = read(
            "lsblk", "--json", "--bytes", "--nodeps", "--output", "PATH,MODEL,SIZE,TRAN"
        )
        return [
            Disk(device["path"], device["model"] or "Unknown", int(device["size"]))
            for device in json.loads(output)["blockdevices"]
            if device["tran"] == "usb"
        ]

    @contextlib.contextmanager
    def formatted(self, disk: Disk) -> Iterator[Path]:
        mount_points = read(
            "lsblk", "--noheadings", "--raw", "--output", "MOUNTPOINT", disk.id
        )
        if mount_points.strip():
            sys.exit(f"{disk.id} is mounted. Unmount it and try again.")

        subprocess.run(
            ["sudo", "sfdisk", "--wipe", "always", disk.id],
            input=b"label: dos\ntype=c, bootable\n",
            check=True,
        )
        run("sudo", "udevadm", "settle")
        partition = f"{disk.id}1"
        run("sudo", "mkfs.vfat", "-F", "32", "-n", VOLUME_LABEL, partition)

        with tempfile.TemporaryDirectory() as mount_point:
            # Without "quiet", extraction fails because FAT32 cannot store Unix permissions.
            options = f"uid={os.getuid()},gid={os.getgid()},quiet"
            run("sudo", "mount", "-t", "vfat", "-o", options, partition, mount_point)
            try:
                yield Path(mount_point)
            finally:
                run("sudo", "umount", mount_point)


class Windows:
    required_commands = ("tar", "powershell")
    # Git Bash puts GNU tar first in the PATH, but only the tar in Windows can read ISO files.
    tar = str(Path(os.environ.get("SYSTEMROOT", "C:/Windows"), "System32", "tar.exe"))

    def powershell(self, script: str) -> str:
        script = f"$ErrorActionPreference = 'Stop'; {script}"
        return read("powershell", "-NoProfile", "-Command", script).decode().strip()

    def list_usb_disks(self) -> List[Disk]:
        if not ctypes.windll.shell32.IsUserAnAdmin():
            sys.exit("Run this script from an administrator terminal.")

        output = self.powershell(
            "ConvertTo-Json @(Get-Disk | Where-Object BusType -eq 'USB' "
            "| Select-Object Number, FriendlyName, Size)"
        )
        return [
            Disk(str(disk["Number"]), disk["FriendlyName"], disk["Size"])
            for disk in json.loads(output)
        ]

    @contextlib.contextmanager
    def formatted(self, disk: Disk) -> Iterator[Path]:
        # Windows refuses to format FAT32 partitions that are larger than 32 GB.
        drive_letter = self.powershell(
            f"""
            Clear-Disk -Number {disk.id} -RemoveData -RemoveOEM -Confirm:$false
            if ((Get-Disk -Number {disk.id}).PartitionStyle -eq 'RAW') {{
                Initialize-Disk -Number {disk.id} -PartitionStyle MBR
            }} else {{
                Set-Disk -Number {disk.id} -PartitionStyle MBR
            }}
            $free = (Get-Disk -Number {disk.id}).LargestFreeExtent
            $size = @{{ UseMaximumSize = $true }}
            if ($free -gt 30GB) {{ $size = @{{ Size = 30GB }} }}
            $partition = New-Partition -DiskNumber {disk.id} -IsActive -AssignDriveLetter @size
            $partition | Format-Volume -FileSystem FAT32 -NewFileSystemLabel {VOLUME_LABEL} | Out-Null
            $partition.DriveLetter
            """
        )
        yield Path(f"{drive_letter}:/")
        self.powershell(f"Write-VolumeCache -DriveLetter {drive_letter}")


PLATFORMS = {"Darwin": MacOS, "Linux": Linux, "Windows": Windows}


def read_iso(tar: str, iso: Path) -> IsoContents:
    contents = IsoContents({}, {}, [])
    for line in read(tar, "-tvf", str(iso)).decode().splitlines():
        fields = line.split(maxsplit=8)
        entry_type, size, name = line[0], int(fields[4]), fields[8]
        if entry_type == "l":
            contents.symlinks.append(name.split(" -> ")[0])
        elif " link to " in name:
            link, target = name.split(" link to ")
            contents.hard_links[link] = target
        elif entry_type == "-":
            contents.files[name] = size
    return contents


def validate_iso(contents: IsoContents) -> None:
    names = {name.lower() for name in (*contents.files, *contents.hard_links)}
    missing = [name for name in REQUIRED_ISO_FILES if name not in names]
    if missing:
        sys.exit(f"This is not an amd64 Ubuntu Server ISO. Missing: {', '.join(missing)}")

    too_large = [n for n, size in contents.files.items() if size > FAT32_MAX_FILE_SIZE]
    if too_large:
        sys.exit(f"These files are too large for FAT32: {', '.join(too_large)}")


def extract_iso(tar: str, iso: Path, contents: IsoContents, target: Path) -> None:
    # FAT32 does not support links. The symlinks in the ISO are only used for APT mirrors.
    excluded = [*contents.symlinks, *contents.hard_links, GRUB_CONFIG]
    exclusions = [f"--exclude=^{name}" for name in excluded]
    run(
        tar,
        "-xf",
        str(iso),
        "-C",
        str(target),
        "--no-same-owner",
        "--no-same-permissions",
        *exclusions,
    )
    for link, link_target in contents.hard_links.items():
        if link != GRUB_CONFIG:
            shutil.copyfile(target / link_target, target / link)


def copy_config(ssh_key: Path, age_key: Path, target: Path) -> None:
    shutil.copyfile(SCRIPT_DIR / "autoinstall.yaml", target / "autoinstall.yaml")
    shutil.copyfile(SCRIPT_DIR / GRUB_CONFIG, target / GRUB_CONFIG)
    shutil.copytree(
        SCRIPT_DIR / "post-install",
        target / "post-install",
        copy_function=shutil.copyfile,
        dirs_exist_ok=True,
    )
    shutil.copyfile(ssh_key, target / "post-install" / ".ssh" / "id_ed25519")
    age_directory = target / "post-install" / ".age"
    age_directory.mkdir(exist_ok=True)
    shutil.copyfile(age_key, age_directory / "key.txt")


def select_disk(disks: List[Disk], required_size: int) -> Disk:
    if not disks:
        sys.exit("No USB drives were found.")

    print("USB drives:")
    for disk in disks:
        print(f"  {disk.id}: {disk.name} ({disk.size / 1e9:.1f} GB)")

    answer = input("Type the ID of the drive to ERASE (or nothing to cancel): ").strip()
    selected = next((disk for disk in disks if disk.id == answer), None)
    if selected is None:
        sys.exit("Canceled.")
    if selected.size < required_size:
        sys.exit(f"{selected.id} is too small.")
    return selected


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path, help="path to the Ubuntu Server ISO")
    parser.add_argument(
        "--ssh-key",
        type=Path,
        default=Path.home() / ".ssh" / "id_ed25519",
        help="SSH private key to install (default: %(default)s)",
    )
    parser.add_argument(
        "--age-key",
        type=Path,
        default=Path.home() / ".age" / "key.txt",
        help="decrypted age identity to install (default: %(default)s)",
    )
    return parser.parse_args()


def main() -> None:
    args = parse_args()
    for path in (args.iso, args.ssh_key, args.age_key):
        if not path.is_file():
            sys.exit(f"File not found: {path}")

    system = PLATFORMS[platform.system()]()
    for command in system.required_commands:
        if shutil.which(command) is None:
            sys.exit(f"Missing required command: {command}")

    contents = read_iso(system.tar, args.iso)
    validate_iso(contents)

    disk = select_disk(system.list_usb_disks(), int(args.iso.stat().st_size * 1.1))
    with system.formatted(disk) as target:
        print("Copying files. This can take several minutes.")
        extract_iso(system.tar, args.iso, contents, target)
        copy_config(args.ssh_key, args.age_key, target)

    print("Finished. The USB drive is ready to boot.")


if __name__ == "__main__":
    main()
