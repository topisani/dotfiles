#!/usr/bin/env python3
"""External monitor brightness for the shell (services/Brightness.qml).

Talks DDC/CI (VCP 0x10) straight to the I2C buses: ~20 ms a set, against ~300 ms for ddcutil.
Commands on stdin, one a line, and the JSON lines they print:
  detect             {"displays": [{"device": bus, "name": connector, "label": model}]}
  read <bus>         {"device": bus, "value": raw, "max": raw}, or nothing if it fails
  set <bus> <raw>
Commands that arrive while one runs are coalesced to the last of each kind per bus. Exits
when stdin closes.
"""
import fcntl
import functools
import json
import operator
import os
import sys
import time
from pathlib import Path

I2C_SLAVE = 0x0703
EDID_ADDR = 0x50
DDC_ADDR = 0x37
BRIGHTNESS = 0x10
GAP = 0.02  # seconds a monitor gets to process a command
REPLY_DELAY = 0.05
RETRIES = 4


def xor(data, start):
    return functools.reduce(operator.xor, data, start)


def transfer(bus, addr, data, size=0, delay=0):
    """Writes data, then reads a reply of `size` bytes."""
    fd = os.open(f"/dev/i2c-{bus}", os.O_RDWR)
    try:
        fcntl.ioctl(fd, I2C_SLAVE, addr)
        os.write(fd, bytes(data))
        time.sleep(delay)
        return os.read(fd, size) if size else b""
    finally:
        os.close(fd)


def ddc(bus, payload, size=0):
    data = [0x51, 0x80 | len(payload), *payload]
    data.append(xor(data, DDC_ADDR << 1))
    for attempt in range(RETRIES):
        try:
            reply = transfer(bus, DDC_ADDR, data, size, REPLY_DELAY if size else 0)
            if size and xor(reply, 0x50):
                raise OSError("bad checksum")
            return reply
        except OSError:
            if attempt == RETRIES - 1:
                raise
            time.sleep(REPLY_DELAY)


def set_brightness(bus, value):
    ddc(bus, [0x03, BRIGHTNESS, value >> 8, value & 0xFF])


def read_brightness(bus):
    # source, length, opcode, result, vcp, type, max (2), current (2), checksum
    r = ddc(bus, [0x01, BRIGHTNESS], 11)
    if r[2:5] != bytes([0x02, 0, BRIGHTNESS]):
        raise OSError(f"no brightness in reply {r.hex()}")
    emit({"device": bus, "value": r[8] << 8 | r[9], "max": r[6] << 8 | r[7]})


def gpu_buses():
    """I2C buses on a display controller; others (SMBus) must not be probed."""
    for dev in Path("/sys/bus/i2c/devices").glob("i2c-*"):
        for parent in dev.resolve().parents:
            if (parent / "class").is_file():
                if (parent / "class").read_text().startswith("0x03"):
                    yield dev.name.removeprefix("i2c-")
                break


def model(edid):
    for i in range(54, 126, 18):
        if edid[i:i + 4] == b"\0\0\0\xfc":
            return edid[i + 5:i + 18].decode("ascii", "replace").strip()
    return ""


def detect():
    """Pairs buses with connectors by EDID, since not every driver links them in sysfs."""
    connectors = {}
    for path in sorted(Path("/sys/class/drm").glob("card*-*/edid")):
        name = path.parent.name.split("-", 1)[1]
        edid = path.read_bytes()[:128]
        if edid and not name.startswith(("eDP-", "LVDS-", "DSI-")):
            connectors[name] = edid
    displays = []
    for bus in sorted(gpu_buses(), key=int):
        if not connectors:
            break
        try:
            edid = transfer(bus, EDID_ADDR, [0], 128)
        except OSError:
            continue  # nothing connected
        name = next((n for n, e in connectors.items() if e == edid), None)
        if name:
            del connectors[name]
            displays.append({"device": bus, "name": name, "label": model(edid) or name})
    emit({"displays": displays})


def emit(message):
    print(json.dumps(message), flush=True)


COMMANDS = {"detect": detect, "read": read_brightness, "set": set_brightness}

buffer = b""
while chunk := os.read(0, 4096):
    *lines, buffer = (buffer + chunk).split(b"\n")
    pending = {}
    for line in lines:
        command, *args = line.decode().split()
        key = (command, *args[:1])
        pending.pop(key, None)  # reinsert, to keep the order of the last ones
        pending[key] = map(int, args[1:])
    for (command, *bus), args in pending.items():
        try:
            COMMANDS[command](*bus, *args)
        except OSError as e:
            print(command, *bus, e, file=sys.stderr, flush=True)
        time.sleep(GAP)
