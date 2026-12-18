#!/usr/bin/env python3
"""BlueZ pairing agent for the shell (modules/bluetooth/BluetoothAgent.qml).

Registers as the default org.bluez.Agent1 and asks through desktop notifications: action
buttons for confirmations, an inline reply for PINs and passkeys. Dismissing a prompt
rejects it. Exits when stdin closes (the shell stopped); BlueZ then drops the agent.
BT_AGENT_BUS=session talks to a mock BlueZ on the session bus (for tests).
"""
import os
import sys
import warnings
from html import escape

from gi.repository import Gio, GLib

warnings.filterwarnings("ignore", category=DeprecationWarning)

PATH = "/org/quickshell/BluetoothAgent"
XML = """<node><interface name="org.bluez.Agent1">
<method name="Release"/>
<method name="RequestPinCode"><arg type="o" direction="in"/><arg type="s" direction="out"/></method>
<method name="DisplayPinCode"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="RequestPasskey"><arg type="o" direction="in"/><arg type="u" direction="out"/></method>
<method name="DisplayPasskey"><arg type="o" direction="in"/><arg type="u" direction="in"/><arg type="q" direction="in"/></method>
<method name="RequestConfirmation"><arg type="o" direction="in"/><arg type="u" direction="in"/></method>
<method name="RequestAuthorization"><arg type="o" direction="in"/></method>
<method name="AuthorizeService"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="Cancel"/>
</interface></node>"""
NOTIFY = ("org.freedesktop.Notifications", "/org/freedesktop/Notifications", "org.freedesktop.Notifications")

bluez = Gio.bus_get_sync(Gio.BusType.SESSION if os.environ.get("BT_AGENT_BUS") == "session" else Gio.BusType.SYSTEM)
session = Gio.bus_get_sync(Gio.BusType.SESSION)
loop = GLib.MainLoop()
pending = {}  # notification id -> (invocation, kind); BlueZ asks one thing at a time
shown = set()  # notifications to close on Cancel


def device_prop(path, name):
    try:
        reply = bluez.call_sync("org.bluez", path, "org.freedesktop.DBus.Properties", "Get",
                                GLib.Variant("(ss)", ("org.bluez.Device1", name)),
                                GLib.VariantType("(v)"), 0, -1, None)
        return reply.unpack()[0]
    except GLib.Error:
        return None


def device_name(path):
    return escape(device_prop(path, "Alias") or "the device")


def notify(summary, body, actions, timeout=0):
    """Shows a notification and returns its id (0 if there's no notification server)."""
    try:
        reply = session.call_sync(*NOTIFY, "Notify", GLib.Variant("(susssasa{sv}i)", (
            "Bluetooth", 0, "bluetooth-symbolic", summary, body, actions,
            {"urgency": GLib.Variant("y", 2)}, timeout)), GLib.VariantType("(u)"), 0, 5000, None)
    except GLib.Error as e:
        print(f"notify failed: {e.message}", file=sys.stderr, flush=True)
        return 0
    nid = reply.unpack()[0]
    shown.add(nid)
    return nid


def ask(invocation, kind, summary, body, actions):
    nid = notify(summary, body, actions)
    if nid:
        pending[nid] = (invocation, kind)
    else:
        invocation.return_dbus_error("org.bluez.Error.Rejected", "No notification server")


CONFIRM = ["pair", "Pair", "reject", "Cancel"]
ALLOW = ["pair", "Allow", "reject", "Deny"]


def on_call(_conn, _sender, _path, _iface, method, params, invocation):
    args = params.unpack()
    if method == "Cancel":
        for inv, _ in pending.values():
            inv.return_dbus_error("org.bluez.Error.Canceled", "Canceled")
        pending.clear()
        for nid in shown:
            session.call(*NOTIFY, "CloseNotification", GLib.Variant("(u)", (nid,)), None, 0, -1, None)
        shown.clear()
        return invocation.return_value(None)
    if method == "Release":
        return invocation.return_value(None)

    name = device_name(args[0])
    if method == "RequestConfirmation":
        ask(invocation, "confirm", f"Pair with {name}?",
            f"Check that <b>{args[1]:06d}</b> is shown on the device.", CONFIRM)
    elif method == "RequestPinCode":
        ask(invocation, "pin", f"Pairing {name}",
            "Enter the PIN for the device (often 0000 or 1234).", ["inline-reply", "PIN", "reject", "Cancel"])
    elif method == "RequestPasskey":
        ask(invocation, "passkey", f"Pairing {name}",
            "Enter the code shown on the device.", ["inline-reply", "6-digit code", "reject", "Cancel"])
    elif method == "RequestAuthorization":
        ask(invocation, "authorize", f"{name} wants to pair", "", ALLOW)
    elif method == "AuthorizeService":
        # Only asked for untrusted devices; one we paired with may use its services.
        if device_prop(args[0], "Paired"):
            invocation.return_value(None)
        else:
            ask(invocation, "service", f"{name} wants to connect", f"Service {args[1]}", ALLOW)
    else:  # DisplayPinCode, DisplayPasskey
        code = args[1] if method == "DisplayPinCode" else f"{args[1]:06d}"
        notify(f"Pairing {name}", f"Type <b>{code}</b> on the device, then press Enter.", [], 60000)
        invocation.return_value(None)


def answer(nid, accept, value=""):
    invocation, kind = pending.pop(nid, (None, None))
    if not invocation:
        return
    if accept and kind == "passkey":
        accept = value.isdigit()
    if not accept:
        invocation.return_dbus_error("org.bluez.Error.Rejected", "Rejected")
    elif kind == "pin":
        invocation.return_value(GLib.Variant("(s)", (value,)))
    elif kind == "passkey":
        invocation.return_value(GLib.Variant("(u)", (int(value),)))
    else:
        invocation.return_value(None)


def on_signal(_conn, _sender, _path, _iface, signal, params):
    args = params.unpack()
    if signal == "ActionInvoked":
        answer(args[0], args[1] == "pair")
    elif signal == "NotificationReplied":
        answer(args[0], True, args[1].strip())
    elif signal == "NotificationClosed":
        shown.discard(args[0])
        answer(args[0], False)


def on_stdin(channel, _cond):
    status, _, _, _ = channel.read_line()
    if status == GLib.IOStatus.EOF:
        loop.quit()
        return False
    return True


def register(*_):
    """Called whenever bluetoothd (re)appears on the bus."""
    try:
        for method, args in (("RegisterAgent", GLib.Variant("(os)", (PATH, "KeyboardDisplay"))),
                             ("RequestDefaultAgent", GLib.Variant("(o)", (PATH,)))):
            bluez.call_sync("org.bluez", "/org/bluez", "org.bluez.AgentManager1", method,
                            args, None, 0, -1, None)
        print("registered", flush=True)
    except GLib.Error as e:
        print(f"registering failed: {e.message}", file=sys.stderr, flush=True)


bluez.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], on_call, None, None)
session.signal_subscribe(None, NOTIFY[2], None, NOTIFY[1], None, Gio.DBusSignalFlags.NONE, on_signal)
Gio.bus_watch_name_on_connection(bluez, "org.bluez", Gio.BusNameWatcherFlags.NONE, register, None)
GLib.io_add_watch(GLib.IOChannel.unix_new(sys.stdin.fileno()), GLib.PRIORITY_DEFAULT,
                  GLib.IO_IN | GLib.IO_HUP, on_stdin)
loop.run()
