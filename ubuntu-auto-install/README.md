# Ubuntu Installation Automation

1. Download an [Ubuntu Server](https://ubuntu.com/download/server) installation ISO.

2. Insert a USB drive and run the following script, which works on Windows, macOS, and Linux. (On Windows, use `python` instead of `python3` and run it from an administrator terminal. On Linux, the `libarchive-tools` and `dosfstools` packages are required.)

   ```sh
   python3 create-usb.py /path/to/ubuntu-live-server-amd64.iso
   ```

   This erases the USB drive that you select. It also copies your "~/.ssh/id_ed25519" private key and your decrypted "~/.age/key.txt" identity to the drive. (Use `--ssh-key` and `--age-key` to specify different paths.) **Anyone with the drive can read your secrets, so wipe it after the installation is finished.**

3. Boot from the USB drive in UEFI mode. **This automatically erases the computer's hard drive without asking for confirmation.**
