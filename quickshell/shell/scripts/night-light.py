#!/usr/bin/env python3
"""Screen color temperature for the shell (services/NightLight.qml).

A minimal Wayland client for wlr-gamma-control. Each line on stdin is a JSON object:
  {"temperature": kelvin, "fade": ms, "excluded": [output names]}
Outputs fade to the temperature, excluded ones to neutral (6500 K). Neutral outputs are
released, so other programs can control their gamma. Outputs plugged in later are tinted
right away. Exits when stdin closes; the compositor then restores the original colors.
"""
import array
import json
import math
import os
import select
import socket
import struct
import sys
import time

NEUTRAL = 6500
FRAME = 1 / 60
RETRY = 2  # seconds until asking again for an output another program controls


def whitepoint(temp):
    """RGB factors of a color temperature, as wlsunset computes them: daylight above
    4000 K, blending into black body radiation at 2500 K."""
    if temp >= NEUTRAL:
        return 1, 1, 1
    t = temp / 1000
    x = 0.244063 + 0.09911 / t + 2.9678 / t**2 - 4.6070 / t**3
    y = -3 * x**2 + 2.870 * x - 0.275
    if t < 4:
        bx = 0.179910 + 0.8776956 / t - 0.2343589 / t**2 - 0.2661239 / t**3
        by = -0.9549476 * bx**3 - 1.37418593 * bx**2 + 2.09137015 * bx - 0.16748867
        daylight = (math.cos(math.pi * min(1, (4 - t) / 1.5)) + 1) / 2
        x = x * daylight + bx * (1 - daylight)
        y = y * daylight + by * (1 - daylight)
    z = 1 - x - y
    rgb = [3.2404542 * x - 1.5371385 * y - 0.4985314 * z,
           -0.9692660 * x + 1.8760108 * y + 0.0415560 * z,
           0.0556434 * x - 0.2040259 * y + 1.0572252 * z]
    rgb = [max(0, min(1, c)) for c in rgb]
    rgb = [12.92 * c if c <= 0.0031308 else (1.055 * c)**(1 / 2.2) - 0.055 for c in rgb]
    return [c / max(rgb) for c in rgb]


class Output:
    def __init__(self, global_name, id):
        self.global_name = global_name
        self.id = id
        self.name = None
        self.control = None
        self.size = 0
        self.retry_at = 0
        # Mireds (1e6 / K), in which equal steps look about equal
        self.current = self.start = self.target = 1e6 / NEUTRAL
        self.fade_from = self.fade = 0
        self.dirty = False


class Client:
    def __init__(self):
        path = os.path.join(os.environ.get("XDG_RUNTIME_DIR", ""), os.environ.get("WAYLAND_DISPLAY", "wayland-0"))
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.connect(path)
        self.buffer = b""
        self.last_id = 1
        self.free_ids = []
        self.outputs = {}  # by object id
        self.manager = None
        self.syncing = None  # wl_callback while the compositor works on the last update
        self.settings = None
        self.registry = self.new_id()
        self.send(1, 1, struct.pack("=I", self.registry))  # wl_display.get_registry

    def new_id(self):
        if self.free_ids:
            return self.free_ids.pop()
        self.last_id += 1
        return self.last_id

    def send(self, obj, opcode, args=b"", fds=()):
        message = struct.pack("=II", obj, (8 + len(args)) << 16 | opcode) + args
        if fds:
            socket.send_fds(self.sock, [message], fds)
        else:
            self.sock.sendall(message)

    def bind(self, name, interface, version):
        id = self.new_id()
        raw = interface.encode() + b"\0"
        self.send(self.registry, 0, struct.pack("=II", name, len(raw)) + raw + b"\0" * (-len(raw) % 4) + struct.pack("=II", version, id))
        return id

    def receive(self):
        data = self.sock.recv(65536)
        if not data:
            sys.exit("compositor closed the connection")
        self.buffer += data
        while len(self.buffer) >= 8:
            obj, head = struct.unpack_from("=II", self.buffer)
            if len(self.buffer) < head >> 16:
                break
            args, self.buffer = self.buffer[8:head >> 16], self.buffer[head >> 16:]
            self.event(obj, head & 0xFFFF, args)

    def event(self, obj, opcode, args):
        uint = lambda at: struct.unpack_from("=I", args, at)[0]
        string = lambda at: args[at + 4:at + 3 + uint(at)].decode()
        if obj == 1 and opcode == 0:
            sys.exit(f"Wayland error: {string(8)}")
        elif obj == 1:  # delete_id
            self.free_ids.append(uint(0))
        elif obj == self.registry and opcode == 0:
            interface = string(4)
            if interface == "wl_output" and uint(len(args) - 4) >= 4:
                id = self.bind(uint(0), interface, 4)
                self.outputs[id] = Output(uint(0), id)
            elif interface == "zwlr_gamma_control_manager_v1":
                self.manager = self.bind(uint(0), interface, 1)
        elif obj == self.registry:  # global_remove
            for o in [o for o in self.outputs.values() if o.global_name == uint(0)]:
                self.release(o)
                self.send(o.id, 0)  # wl_output.release
                del self.outputs[o.id]
        elif obj == self.syncing:
            self.syncing = None
        elif obj in self.outputs:
            if opcode == 4:
                o = self.outputs[obj]
                o.name = string(0)
                self.retarget(o, 0)
        else:
            for o in self.outputs.values():
                if o.control != obj:
                    continue
                if opcode == 0:
                    o.size = uint(0)
                    o.dirty = True
                else:  # failed: controlled by another program, or not supported
                    self.release(o)
                    o.retry_at = time.monotonic() + RETRY

    def release(self, o):
        if o.control:
            self.send(o.control, 1)  # zwlr_gamma_control_v1.destroy
        o.control = None
        o.size = 0

    def apply(self, settings):
        self.settings = settings
        for o in self.outputs.values():
            self.retarget(o, settings["fade"] / 1000)

    def retarget(self, o, fade):
        if not self.settings or o.name is None:
            return
        target = 1e6 / (NEUTRAL if o.name in self.settings["excluded"] else self.settings["temperature"])
        if target == o.target:
            return
        o.start, o.target = o.current, target
        o.fade, o.fade_from = fade, time.monotonic()
        o.dirty = True

    def update(self):
        """Advances fades; returns the seconds until the next call is needed, or None."""
        # One update at a time: a slow compositor gets fewer steps instead of a backlog
        if self.syncing or not self.manager:
            return None
        now = time.monotonic()
        wait = []
        sent = False
        for o in self.outputs.values():
            neutral = 1e6 / NEUTRAL
            if not o.control:
                if o.target == neutral:
                    o.current = neutral
                elif now >= o.retry_at:
                    o.control = self.new_id()
                    self.send(self.manager, 0, struct.pack("=II", o.control, o.id))
                    o.fade_from = now
                else:
                    wait.append(o.retry_at - now)
            elif o.size and o.dirty:
                t = min(1, (now - o.fade_from) / o.fade) if o.fade else 1
                o.current = o.target if t == 1 else o.start + (o.target - o.start) * t * t * (3 - 2 * t)
                o.dirty = t < 1
                if o.current == neutral and t == 1:
                    self.release(o)
                else:
                    self.set_gamma(o)
                    sent = True
                if o.dirty:
                    wait.append(FRAME)
        if sent:
            self.syncing = self.new_id()
            self.send(1, 0, struct.pack("=I", self.syncing))  # wl_display.sync
        return min(wait, default=None)

    def set_gamma(self, o):
        table = array.array("H")
        for factor in whitepoint(1e6 / o.current):
            step = 65535 * factor / (o.size - 1)
            table.extend([int(i * step) for i in range(o.size)])
        fd = os.memfd_create("gamma")
        try:
            os.write(fd, table.tobytes())
            os.lseek(fd, 0, os.SEEK_SET)
            self.send(o.control, 0, fds=[fd])
        finally:
            os.close(fd)


def main():
    client = Client()
    stdin = b""
    next_update = 0
    while True:
        timeout = None if next_update is None else max(0, next_update - time.monotonic())
        readable = select.select([client.sock, 0], [], [], timeout)[0]
        if client.sock in readable:
            client.receive()
        if 0 in readable:
            data = os.read(0, 4096)
            if not data:
                return
            *lines, stdin = (stdin + data).split(b"\n")
            if lines:
                client.apply(json.loads(lines[-1]))
        # During a fade, events must not bring the next step forward
        if not readable or next_update is None or time.monotonic() >= next_update:
            wait = client.update()
            next_update = None if wait is None else time.monotonic() + wait
        elif 0 in readable:
            next_update = time.monotonic()


if __name__ == "__main__":
    main()
