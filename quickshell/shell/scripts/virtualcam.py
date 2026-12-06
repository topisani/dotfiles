#!/usr/bin/env python3
"""PipeWire virtual camera with a live-switchable videoflip method.

usage: virtualcam.py CAMERA_NODE VIRTUAL_NODE INTERNAL_NODE [METHOD]
stdin: one videoflip method per line (none, horizontal-flip, vertical-flip, rotate-180, ...)
"""
import json
import os
import re
import subprocess
import sys

import gi

gi.require_version("Gst", "1.0")
from gi.repository import GLib, Gst

camera, virtual, internal = sys.argv[1:4]
method = sys.argv[4] if len(sys.argv) > 4 else "none"

Gst.init(None)


def current_format_caps():
    """If another client already configured the camera, pipewiresrc can only
    negotiate that exact format (otherwise it hangs), so match it."""
    try:
        dump = json.loads(subprocess.run(["pw-dump"], capture_output=True, text=True, timeout=5).stdout)
        node = next(o["id"] for o in dump
                    if o["type"] == "PipeWire:Interface:Node" and o["info"]["props"].get("node.name") == camera
                    and o["info"]["state"] == "running")
        out = subprocess.run(["pw-cli", "enum-params", str(node), "Format"], capture_output=True, text=True, timeout=5).stdout
        sub = re.search(r"MediaSubtype:(\w+)", out).group(1)
        w, h = re.search(r"Rectangle (\d+)x(\d+)", out).groups()
        n, d = re.search(r"Fraction (\d+)/(\d+)", out).groups()
        if sub == "mjpg":
            return f"! image/jpeg,width={w},height={h},framerate={n}/{d} ! jpegdec"
    except Exception:
        pass
    return ""


pipe = Gst.parse_launch(
    f"pipewiresrc target-object={camera} stream-properties=props,node.name={internal} {current_format_caps()} "
    "! videoconvert ! videoflip name=flip "
    f"! pipewiresink mode=provide stream-properties=props,media.class=Video/Source,media.role=Camera,node.name={virtual},node.description=Flipped-Webcam"
)
flip = pipe.get_by_name("flip")
loop = GLib.MainLoop()


def set_method(m):
    try:
        flip.set_property("method", m)
    except Exception as e:
        print("bad method", m, e, file=sys.stderr)


buf = b""


def on_stdin(fd, cond):
    global buf
    data = os.read(fd, 4096)
    if not data:
        loop.quit()
        return False
    buf += data
    while b"\n" in buf:
        line, buf = buf.split(b"\n", 1)
        set_method(line.decode().strip())
    return True


def on_message(bus, msg):
    if msg.type in (Gst.MessageType.ERROR, Gst.MessageType.EOS):
        if msg.type == Gst.MessageType.ERROR:
            print(msg.parse_error(), file=sys.stderr)
        loop.quit()


set_method(method)
bus = pipe.get_bus()
bus.add_signal_watch()
bus.connect("message", on_message)
GLib.io_add_watch(sys.stdin.fileno(), GLib.PRIORITY_DEFAULT, GLib.IOCondition.IN | GLib.IOCondition.HUP, on_stdin)
GLib.idle_add(lambda: (pipe.set_state(Gst.State.PLAYING), False)[1])
try:
    loop.run()
finally:
    pipe.set_state(Gst.State.NULL)
