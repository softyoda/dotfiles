"""Receive only fixed brightness requests on a systemd-owned Unix socket."""
import fcntl
import hashlib
import os
from pathlib import Path
import socket
import struct
import time

# HID report layout of the tested controller. The VID/PID alone is shared.
DIGEST = "5ec167a47c4773884a1b057c16f1a1067f30fcd96f83a0e7f3fa3593f521ca3e"


def device():
    matches = []
    for node in Path("/sys/class/hidraw").glob("hidraw*"):
        try:
            dev = node / "device"
            fields = (dev / "uevent").read_text().splitlines()
            if "HID_ID=0003:00000712:0000000A" not in fields:
                continue
            if "HID_NAME=Waveshare  Waveshare -079-HD" not in fields:
                continue
            if hashlib.sha256((dev / "report_descriptor").read_bytes()).hexdigest() == DIGEST:
                matches.append(Path("/dev") / node.name)
        except OSError:
            continue
    if len(matches) != 1:
        raise OSError("Expected one compatible Waveshare HID")
    return matches[0]


def send(raw):
    # Waveshare HID_brightness.py protocol, without detaching hid-multitouch.
    with device().open("r+b", buffering=0) as hid:
        identity = fcntl.ioctl(hid, 0x80084803, bytes(8))
        if struct.unpack("IHH", identity) != (3, 0x0712, 0x000A):
            raise OSError("Unexpected HID identity")
        for value in (0, raw, raw):
            if hid.write(bytes((9, 8, 247, value, 255 - value))) != 5:
                raise OSError("Incomplete HID write")


def serve(listener):
    deadline = None
    listener.settimeout(1)
    try:
        while True:
            if deadline and time.monotonic() >= deadline:
                send(204)
                deadline = None
            try:
                conn, _ = listener.accept()
            except TimeoutError:
                continue
            with conn:
                conn.settimeout(1)
                try:
                    cmd = conn.recv(32)
                    if cmd == b"zero":
                        if not deadline:
                            try:
                                send(0)
                            except OSError:
                                send(204)
                                raise
                        deadline = time.monotonic() + 70
                    elif cmd == b"restore":
                        send(204)
                        deadline = None
                    elif cmd == b"ping":
                        device()
                    else:
                        continue
                    conn.sendall(b"ok")
                except OSError as exc:
                    print(exc, flush=True)
    finally:
        if deadline:
            send(204)


if __name__ == "__main__":
    if os.environ.get("LISTEN_PID") != str(os.getpid()) or os.environ.get("LISTEN_FDS") != "1":
        raise SystemExit("Use socket activation")
    serve(socket.socket(fileno=3))
