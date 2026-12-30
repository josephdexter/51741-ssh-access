#!/usr/bin/env python3
"""Verify SSH password login against the JODU51741 ODU (Linux / macOS / WSL)."""
import argparse
import getpass
import os
import pty
import select
import sys
import time


def main() -> int:
    parser = argparse.ArgumentParser(description="Test SSH password login on JODU51741.")
    parser.add_argument("--host", default="192.168.225.1", help="ODU IP address (default: 192.168.225.1)")
    parser.add_argument("--user", default="root", help="SSH username (default: root)")
    parser.add_argument("--port", default="22", help="SSH port (default: 22)")
    args = parser.parse_args()

    password = getpass.getpass(f"Password for {args.user}@{args.host}: ")

    cmd = [
        "ssh",
        "-p", str(args.port),
        "-o", "StrictHostKeyChecking=no",
        "-o", "UserKnownHostsFile=/dev/null",
        "-o", "PubkeyAuthentication=no",
        "-o", "PreferredAuthentications=password",
        "-o", "ConnectTimeout=10",
        f"{args.user}@{args.host}",
        "id; uname -a; echo SSH_PASSWORD_LOGIN_OK",
    ]

    pid, fd = pty.fork()
    if pid == 0:
        os.execvp(cmd[0], cmd)

    buf = b""
    sent_pw = False
    deadline = time.time() + 15
    while time.time() < deadline:
        r, _, _ = select.select([fd], [], [], 0.5)
        if fd in r:
            try:
                data = os.read(fd, 4096)
            except OSError:
                break
            if not data:
                break
            buf += data
            if not sent_pw and b"password:" in buf.lower():
                os.write(fd, (password + "\n").encode("utf-8"))
                sent_pw = True
        else:
            wpid, _ = os.waitpid(pid, os.WNOHANG)
            if wpid == pid:
                break

    try:
        os.close(fd)
    except OSError:
        pass
    try:
        _, status = os.waitpid(pid, 0)
        rc = os.waitstatus_to_exitcode(status)
    except ChildProcessError:
        rc = 0

    print(buf.decode("utf-8", "replace"))
    return rc


if __name__ == "__main__":
    sys.exit(main())
