# JODU51741 SSH Enable Guide (Dropbear over ADB)

Enable persistent SSH access (`root@192.168.225.1`, port `22`) on a **JODU51741 (Sub6)** (`sdxlemur` / `armv7l`) ODU that already has **root ADB access**.

---

## Why SSH Fails by Default

On tested JODU51741 units:

- `dropbear.service` (`/etc/systemd/system/dropbear.service`) is already **enabled** and tries to execute:
  ```text
  /foxusr/dropbear/dropbear -F -p 22 -r /foxusr/dropbear/dropbear_ed25519_host_key
  ```
- Firewall rules (`iptables` / `ip6tables`) already allow incoming TCP port `22`.
- **However, `/foxusr/dropbear/` is empty** — neither the `dropbear` binary nor the `ed25519` host key exists, so systemd stays stuck in a crash/restart loop (`status=203/EXEC`) and nothing listens on port `22`.

Because the device uses an embedded `armv7l` (`glibc 2.31`) rootfs without a package manager, this repo installs a **completely isolated Dropbear v2024.86 + musl bundle** (~1.0 MB uncompressed) inside `/foxusr/dropbear/` without modifying `/lib` or `/usr/lib`.

---

## Repository Contents

```text
jodu51741-ssh-enable/
├── README.md                    # This guide
├── LICENSE                      # MIT License (for scripts & docs in this repo)
├── THIRD_PARTY_NOTICES.md       # Upstream licenses for Alpine/Dropbear/musl binaries
├── .gitignore
├── bundle/
│   ├── dropbear_armhf.tar.gz    # Prebuilt isolated Alpine v3.21 armv7 Dropbear bundle
│   └── SHA256SUMS               # SHA-256 checksum for verification
├── systemd/
│   └── dropbear.service         # Reference systemd unit file (created if missing)
└── scripts/
    ├── build_bundle.sh          # Rebuild bundle/dropbear_armhf.tar.gz from official Alpine v3.21 APKs
    ├── device_setup.sh          # Runs on the ODU to extract bundle, generate host key, set password, enable service
    ├── install_ssh.ps1          # One-command installer for Windows PowerShell
    ├── install_ssh.sh           # One-command installer for Linux / macOS / WSL
    └── verify_ssh.py            # Optional password-login verification helper (Linux / macOS / WSL)
```

---

## Prerequisites

- A JODU51741 ODU connected via USB with **root ADB access** (`adb devices` lists it as `device`, and `adb shell id` reports `uid=0(root)`).
- `adb` installed and available in your `PATH`.
- PC connected to the ODU network where `192.168.225.1` is reachable (optional if you only want to install via ADB).
- **Windows:** PowerShell 5.1+
- **Linux / macOS / WSL:** `bash`/`sh`, `sha256sum` (or `shasum`), and optionally `curl` + `tar` if rebuilding the bundle.

> **Disclaimer:** Only run this on hardware you own or are explicitly authorized to administer. Setting a weak root password exposes full root shell access on the LAN.

---

## Quick Start

### Option A: Windows (PowerShell)

```powershell
# Run from inside the repository folder
.\scripts\install_ssh.ps1
```

You will be prompted to enter a new `root` password (press Enter to leave the existing password untouched if you use SSH keys).

Optional flags:

```powershell
# Specify a specific ADB serial if multiple devices are attached
.\scripts\install_ssh.ps1 -Serial <DEVICE_SERIAL>

# Skip changing the root password
.\scripts\install_ssh.ps1 -SkipPassword

# Pass password non-interactively
.\scripts\install_ssh.ps1 -Password "<YOUR_STRONG_PASSWORD>"
```

### Option B: Linux / macOS / WSL

```bash
chmod +x scripts/install_ssh.sh scripts/build_bundle.sh
./scripts/install_ssh.sh
```

Optional flags:

```bash
# Specify device serial
./scripts/install_ssh.sh --serial <DEVICE_SERIAL>

# Skip changing the root password
./scripts/install_ssh.sh --skip-password
```

---

## Connect via SSH

```bash
ssh root@192.168.225.1
```

Enter the `root` password you set during installation.

### If You See `WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!`

This happens if your PC previously connected to `192.168.225.1` and still has an old host key saved in `~/.ssh/known_hosts`. Since `device_setup.sh` generates a brand-new `ed25519` host key, compare the printed fingerprint with the one shown at the end of installation, then clear the old entry:

```bash
ssh-keygen -R 192.168.225.1
ssh root@192.168.225.1
```

Type `yes` to trust the new host key, then log in.

### Optional: Verify Password Login Automatically (Linux / macOS / WSL)

```bash
python3 scripts/verify_ssh.py --host 192.168.225.1 --user root
```

It prompts for the password securely and forces password authentication (`PubkeyAuthentication=no`).

---

## Manual Step-by-Step Installation

If you prefer not to run the wrapper scripts:

1. **Verify ADB root access and free space:**
   ```bash
   adb devices
   adb shell "id; df -h /foxusr; systemctl status dropbear --no-pager"
   ```
   Confirm `uid=0(root)` and at least ~2 MB free on `/foxusr`.

2. **Push and extract the Dropbear bundle:**
   ```bash
   adb push bundle/dropbear_armhf.tar.gz /tmp/dropbear_armhf.tar.gz
   adb shell "mkdir -p /foxusr/dropbear && tar -xzf /tmp/dropbear_armhf.tar.gz -C /foxusr/dropbear && rm -f /tmp/dropbear_armhf.tar.gz && chown -R root:root /foxusr/dropbear && chmod 0755 /foxusr/dropbear/dropbear /foxusr/dropbear/dropbearkey /foxusr/dropbear/dropbear.bin /foxusr/dropbear/dropbearkey.bin"
   ```

3. **Generate the `ed25519` host key:**
   ```bash
   adb shell "/foxusr/dropbear/dropbearkey -t ed25519 -f /foxusr/dropbear/dropbear_ed25519_host_key && chmod 0600 /foxusr/dropbear/dropbear_ed25519_host_key"
   ```

4. **Ensure `dropbear.service` exists and start it:**
   If `/etc/systemd/system/dropbear.service` is missing on your firmware, push `systemd/dropbear.service` there first:
   ```bash
   adb push systemd/dropbear.service /etc/systemd/system/dropbear.service
   ```
   Then reload and start:
   ```bash
   adb shell "systemctl daemon-reload && systemctl enable dropbear.service && systemctl restart dropbear.service && systemctl status dropbear.service --no-pager"
   ```

5. **Set the `root` password (optional):**
   Back up `/etc/shadow` first, generate a SHA-512 hash using BusyBox `cryptpw`, and update only the `root:` entry:
   ```bash
   adb shell "cp -p /etc/shadow /etc/shadow.bak"
   adb shell "busybox cryptpw -m sha512 '<YOUR_STRONG_PASSWORD>'"
   ```
   Replace the second colon-separated field of the `root:` line in `/etc/shadow` with the generated `$6$...` hash (or simply use `scripts/device_setup.sh`, which handles this safely while preserving permissions and verifying line count).

6. **Verify port `22` is listening:**
   ```bash
   adb shell "netstat -tln | grep ':22 '"
   ```
   Expected output includes `0.0.0.0:22` and `:::22`.

---

## Rebuilding the Bundle Yourself (Recommended for Auditing)

You do **not** have to trust the prebuilt `bundle/dropbear_armhf.tar.gz`. You can rebuild it cleanly from official Alpine Linux v3.21 `armv7` packages:

```bash
./scripts/build_bundle.sh
```

Packages pulled from `https://dl-cdn.alpinelinux.org/alpine/v3.21/main/armv7`:

- `dropbear` (`dropbear`, `dropbearkey`)
- `musl` (`ld-musl-armhf.so.1`, `libc.musl-armv7.so.1`)
- `utmps-libs` (`libutmps.so.0.1*`)
- `skalibs-libs` (`libskarnet.so.2.14*`)
- `zlib` (`libz.so.1*`)

The script also creates tiny wrapper scripts (`dropbear` and `dropbearkey`) that invoke the bundled dynamic loader directly:

```sh
#!/bin/sh
exec /foxusr/dropbear/lib/ld-musl-armhf.so.1 --library-path /foxusr/dropbear/lib /foxusr/dropbear/dropbear.bin "$@"
```

This keeps the installation completely self-contained inside `/foxusr/dropbear/` with zero changes to system libraries.

---

## Does SSH Survive a Reboot?

**Yes.** Normal reboots keep SSH enabled and working:

- `/foxusr/dropbear/` lives on the persistent UBI volume `/dev/ubi2_0` (`/foxusr`).
- `/etc/broker/brokerinit` only creates `/foxusr/dropbear` if the directory does not exist — it does **not** erase its contents.
- `/etc/systemd/system/multi-user.target.wants/dropbear.service` and `/etc/shadow` live on persistent `ubi0:rootfs`.
- `dropbear.service` uses `Restart=always` and `RestartSec=3`, so even if it starts slightly before `/foxusr` finishes mounting during boot, systemd automatically retries and brings it up.

**What CAN remove it:**

- A **factory reset** or **firmware reflash / OTA update** that wipes `/foxusr` or overwrites `rootfs`.
- If that happens, simply re-run `install_ssh.ps1` / `install_ssh.sh` over ADB.

---

## Troubleshooting

| Symptom | Cause / Fix |
|---|---|
| `adb: no devices/emulators found` | Check USB cable, drivers, and confirm `adb devices` shows your ODU. |
| `Permission denied` or `uid!=0` | This guide requires root ADB shell access. |
| `status=203/EXEC` | `/foxusr/dropbear/dropbear` is missing or not executable (`chmod 0755`). |
| `Connection refused` on port `22` | Check `adb shell "systemctl status dropbear --no-pager"` and `adb shell "netstat -tln | grep :22"`. |
| `Permission denied (publickey,password)` | Password didn't match or `/etc/shadow` hash wasn't updated. Re-run setup with your desired password. |
| `REMOTE HOST IDENTIFICATION HAS CHANGED!` | Run `ssh-keygen -R 192.168.225.1` on your PC and reconnect. |
| SSH works via IPv4 but not firewall-blocked | Check `adb shell "iptables -L INPUT -n | grep dpt:22"` (the service unit inserts an `ACCEPT` rule automatically). |

---

## Uninstall / Rollback

To completely undo the changes over ADB:

```bash
adb shell "systemctl stop dropbear.service && systemctl disable dropbear.service && rm -rf /foxusr/dropbear/*"
```

If you want to restore your previous `root` password hash:

```bash
adb shell "[ -f /etc/shadow.bak ] && mv /etc/shadow.bak /etc/shadow"
```

---

## Security Recommendations

- Use a **strong, unique password** — never leave trivial passwords enabled long-term.
- Consider adding your SSH public key to `/home/root/.ssh/authorized_keys` (chmod `600`, directory `700`) and keeping SSH reachable only on trusted LAN interfaces.
- Verify `bundle/SHA256SUMS` or rebuild the bundle with `./scripts/build_bundle.sh` before deploying.
