# srvl (CTF & Pentest File Server)

A collection of specialized utility scripts designed for penetration testing and Capture The Flag (CTF) environments. `srvl` simplifies the process of serving local files to a target machine or fetching files from a remote host via multiple protocols.

## 🚀 Overview

This repository contains three main tools:
1. **`serve_local.sh`**: The original Bash script for serving local files.
2. **`serve_local.py`**: A feature-rich Python port with "ADHD-friendly" UX, expanded protocol support, and better error handling.
3. **`remote_fetch.py` / `remote_fetch.sh`**: Companion tools for the reverse flow (fetching files from a remote target to your local machine). The Shell version is an independent Bash implementation and does not call or require Python locally.

---

## 🛠️ Features

- **Multi-Protocol Support**: HTTP, HTTPS, SMB, FTP, TFTP, WebDAV, DNS (dnscat2), Netcat, and SCP.
- **Smart Command Generation**: Automatically generates ready-to-use download commands for both **Linux** (`curl`, `wget`) and **Windows** (`certutil`, `PowerShell`, `curl.exe`).
- **Interactive Selection**: Easily select interfaces, files, and target operating systems through a clean CLI interface.
- **Privilege Awareness**: Automatically handles port fallbacks if running as a non-root user (e.g., port 80 → 8000).
- **URL Encoding**: Handles special characters in filenames safely.

---

## 📦 Prerequisites

### Linux (Recommended)
Most features work out-of-the-box with standard tools. For expanded protocol support, consider installing:
- **goshs**: High-performance HTTP/HTTPS server (preferred over Python's built-in server).
- **Impacket**: For SMB server support (`impacket-smbserver`).
- **pyftpdlib**: For FTP server support.
- **rclone**: For WebDAV support.
- **atftpd**: For TFTP support.

```bash
# Example install for goshs
go install github.com/patrickhener/goshs@latest
```

---

## 📖 Usage

### 1. Serving Local Files (`serve_local.sh` / `serve_local.py`)
Use this when you have a tool on your machine (e.g., `linpeas.sh`, `winPEAS.exe`) and need to get it onto a target.

```bash
# Using Bash
./serve_local.sh

# Using Python (recommended for better UX)
python3 serve_local.py
```

**Workflow:**
1. Select your network interface (e.g., `tun0` for VPN, `eth0`).
2. Select the file(s) you want to serve.
3. Select the target OS (Linux or Windows).
4. Select the protocol (HTTP is usually the easiest).
5. For HTTP, HTTPS, FTP, WebDAV, or Netcat, first review the displayed `nmap` command, then enter a listening port (Enter keeps the default). Step 2 displays a platform-specific connection check using your chosen port. These checks are printed for you to run on the target against your srvl server; srvl does not run them automatically.
6. Start the server and run the displayed `Test-NetConnection` (Windows) or `nc -vz` (Linux) check using the final port. A closed port before startup does not establish that the network blocks it; an open port may belong to another service. Occupied ports are not automatically freed by terminating processes.
7. **Copy the generated download command** and paste it into your shell on the target machine. Execution commands are displayed separately.

### 2. Fetching Remote Files (`remote_fetch.py` / `remote_fetch.sh`)
Use this when you find "loot" on a target machine and want to download it to your local machine.

```bash
# Using Python
python3 remote_fetch.py

# Using standalone Bash (Bash 4+; no local Python required)
bash remote_fetch.sh

# Both implementations offer --ip, --port, --file, --os, and --help
bash remote_fetch.sh --help
bash remote_fetch.sh --ip 192.0.2.10 --port 8080 --file /tmp/report.txt --os linux
```

`remote_fetch.sh` can be copied and run on its own, from any directory. It supports the same Linux/Windows command-generation workflow: HTTP, Netcat, and SMB for both platforms, plus FTP for Linux. It uses only Bash built-ins to generate commands and does not start services or transfer files automatically. Python remains one optional remote server method in the displayed commands; PHP, Ruby, BusyBox, Netcat, and native Windows options are also listed where applicable. SMB uses port 445 independently of the chosen HTTP/FTP/Netcat port.

**Workflow:**
1. Enter the Remote IP and the port you want to use.
2. Enter the full path of the file on the remote machine (e.g., `/etc/shadow` or `C:\Users\Admin\Desktop\flag.txt`).
3. Select the Remote OS.
4. **Step 1**: Run the generated "Serve" command on the **target machine**.
5. **Step 2**: Run the generated "Download" command on **your machine**.

---

## 🔧 Installation / Setup

From the repository directory, make the scripts executable and create symlinks in `/usr/local/bin` to run them from anywhere:

```bash
chmod +x serve_local.sh serve_local.py probe_port.sh remote_fetch.sh
sudo ln -s "$(pwd)/serve_local.sh" /usr/local/bin/srvl
sudo ln -s "$(pwd)/serve_local.py" /usr/local/bin/srvlpy
sudo ln -sfn "$(pwd)/probe_port.sh" /usr/local/bin/srvp
sudo ln -s "$(pwd)/remote_fetch.sh" /usr/local/bin/srvf
```

The `srvp` command replaces the previous `srvp` symlink to `serve_local.py`; the Python local server now uses `srvlpy`.

| Command | Script | Purpose |
| --- | --- | --- |
| `srvl` | `serve_local.sh` | Bash local file server |
| `srvlpy` | `serve_local.py` | Python local file server |
| `srvp` | `probe_port.sh` | Port connectivity checks |
| `srvf` | `remote_fetch.sh` | Standalone Bash remote-fetch helper |

---

## ⚠️ Disclaimer

These tools are intended for authorized security testing and educational purposes only. Always ensure you have permission before using them on any network or system.
