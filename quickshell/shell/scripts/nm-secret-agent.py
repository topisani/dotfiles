#!/usr/bin/env python3
"""NetworkManager secret agent for the shell (modules/network/SecretAgent.qml).

Registers with NetworkManager's AgentManager and answers GetSecrets. Requests that need
the user go to stdout as JSON lines:
  {"id", "type": "wifi"|"8021x"|"vpn"|"other", "connection", "title", "message",
   "fields": [{"key", "label", "secret", "value"}]}
and are answered on stdin: {"id": n, "accept": bool, "values": {key: value}}.
{"type": "cancel", "id": n} drops a request NetworkManager gave up on.

VPN secrets come from the plugin's auth-dialog, as nm-applet does it: plugins that support
--external-ui-mode (openvpn) only describe their fields, which the shell asks for; others
(openconnect, ssh) show their own window.

Agent-owned secrets (flag 0x1) are kept in the Secret Service under nm-applet's schema, so
secrets nm-applet saved keep working. NetworkManager stores system-owned ones itself.

Exits when stdin closes. NM_AGENT_BUS=session talks to a mock NetworkManager on the session
bus and NM_AGENT_KEYRING=0 disables the Secret Service (for tests).
"""
import json
import os
import subprocess
import sys
import threading
import warnings

import gi
from gi.repository import Gio, GLib

warnings.filterwarnings("ignore", category=DeprecationWarning)

try:
    if os.environ.get("NM_AGENT_KEYRING") == "0":
        raise ImportError
    gi.require_version("Secret", "1")
    from gi.repository import Secret

    SCHEMA = Secret.Schema.new("org.freedesktop.NetworkManager.Connection", Secret.SchemaFlags.DONT_MATCH_NAME, {
        "connection-uuid": Secret.SchemaAttributeType.STRING,
        "setting-name": Secret.SchemaAttributeType.STRING,
        "setting-key": Secret.SchemaAttributeType.STRING,
    })
except (ImportError, ValueError):
    Secret = None

NM = "org.freedesktop.NetworkManager"
PATH = "/org/freedesktop/NetworkManager/SecretAgent"
ERROR = "org.freedesktop.NetworkManager.SecretAgent."
XML = """<node><interface name="org.freedesktop.NetworkManager.SecretAgent">
<method name="GetSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/>
  <arg type="s" direction="in"/><arg type="as" direction="in"/><arg type="u" direction="in"/>
  <arg type="a{sa{sv}}" direction="out"/></method>
<method name="CancelGetSecrets"><arg type="o" direction="in"/><arg type="s" direction="in"/></method>
<method name="SaveSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/></method>
<method name="DeleteSecrets"><arg type="a{sa{sv}}" direction="in"/><arg type="o" direction="in"/></method>
</interface></node>"""

# GetSecrets flags
ALLOW_INTERACTION, REQUEST_NEW = 0x1, 0x2
# Secret flags
AGENT_OWNED, NOT_SAVED, NOT_REQUIRED = 0x1, 0x2, 0x4
VPN_DIRS = os.environ.get("NM_AGENT_VPN_DIRS", "/usr/lib/NetworkManager/VPN:/etc/NetworkManager/VPN").split(":")

bus = Gio.bus_get_sync(Gio.BusType.SESSION if os.environ.get("NM_AGENT_BUS") == "session" else Gio.BusType.SYSTEM)
loop = GLib.MainLoop()
pending = {}  # id -> Request
next_id = 0


def emit(**msg):
    print(json.dumps(msg), flush=True)


def log(*args):
    print(*args, file=sys.stderr, flush=True)


# Secret Service, keyed like nm-applet: connection uuid, setting name, setting key

def keyring_get(uuid, setting):
    if not Secret:
        return {}
    try:
        items = Secret.password_search_sync(SCHEMA, {"connection-uuid": uuid, "setting-name": setting},
                                            Secret.SearchFlags.ALL | Secret.SearchFlags.UNLOCK | Secret.SearchFlags.LOAD_SECRETS, None)
        return {i.get_attributes()["setting-key"]: i.get_secret().get_text() for i in items if i.get_secret()}
    except GLib.Error as e:
        log("keyring lookup failed:", e.message)
        return {}


def keyring_save(uuid, name, setting, secrets):
    if not Secret:
        return
    try:
        for key, value in secrets.items():
            Secret.password_store_sync(SCHEMA, {"connection-uuid": uuid, "setting-name": setting, "setting-key": key},
                                       Secret.COLLECTION_DEFAULT, f"Network secret for {name}/{setting}/{key}", value, None)
    except GLib.Error as e:
        log("keyring store failed:", e.message)


def keyring_clear(uuid, setting=None, key=None):
    if not Secret:
        return
    attrs = {"connection-uuid": uuid}
    if setting:
        attrs["setting-name"] = setting
    if key:
        attrs["setting-key"] = key
    try:
        Secret.password_clear_sync(SCHEMA, attrs, None)
    except GLib.Error as e:
        log("keyring clear failed:", e.message)


def secret_flags(conn, setting, key):
    s = conn.get(setting, {})
    flags = s.get("data", {}).get(f"{key}-flags") if setting == "vpn" else s.get(f"{key}-flags")
    try:
        return int(flags or 0)
    except ValueError:
        return 0


def save_agent_owned(conn, setting, values):
    """Keeps the agent-owned secrets among values; forgets those now marked not saved."""
    c = conn["connection"]
    keep = {k: v for k, v in values.items() if secret_flags(conn, setting, k) & AGENT_OWNED and v}
    keyring_save(c["uuid"], c["id"], setting, keep)
    for k in values:
        if secret_flags(conn, setting, k) & NOT_SAVED:
            keyring_clear(c["uuid"], setting, k)


class Request:
    def __init__(self, invocation, conn, path, setting, flags):
        global next_id
        next_id += 1
        self.id = next_id
        self.invocation, self.conn, self.path, self.setting, self.flags = invocation, conn, path, setting, flags
        self.known = {}  # secrets already known, returned with what the user enters
        self.proc = None
        self.fields = []
        pending[self.id] = self

    @property
    def name(self):
        return self.conn["connection"]["id"]

    def finish(self, secrets=None, error=None, message=""):
        if not pending.pop(self.id, None):
            return  # already canceled
        if error:
            self.invocation.return_dbus_error(ERROR + error, message or error)
        elif self.setting == "vpn":
            data = {"vpn": {"secrets": GLib.Variant("a{ss}", secrets)}}
            self.invocation.return_value(GLib.Variant("(a{sa{sv}})", (data,)))
        else:
            data = {self.setting: {k: GLib.Variant("s", v) for k, v in secrets.items()}}
            self.invocation.return_value(GLib.Variant("(a{sa{sv}})", (data,)))

    def ask(self, kind, title, message, fields):
        if not self.flags & ALLOW_INTERACTION:
            return self.finish(error="NoSecrets", message="Interaction not allowed")
        self.fields = fields
        emit(id=self.id, type=kind, connection=self.name, title=title, message=message, fields=fields)

    def answer(self, accept, values):
        if not accept:
            return self.finish(error="UserCanceled")
        values = {f["key"]: str(values.get(f["key"], "")) for f in self.fields}
        save_agent_owned(self.conn, self.setting, values)
        self.finish({**self.known, **values})

    def cancel(self):
        if self.proc and self.proc.poll() is None:
            self.proc.kill()
        if self.id in pending:
            self.finish(error="AgentCanceled")
            emit(type="cancel", id=self.id)


def field(key, label, secret=True, value=""):
    return {"key": key, "label": label, "secret": secret, "value": value or ""}


def wanted_keys(conn, setting, hints):
    """The secrets a connection's setting needs, as (key, label)."""
    s = conn.get(setting, {})
    if setting == "802-11-wireless-security":
        mgmt = s.get("key-mgmt")
        if mgmt in ("wpa-psk", "sae"):
            return [("psk", "Password")]
        if mgmt == "none":
            return [(f"wep-key{s.get('wep-tx-keyidx', 0)}", "WEP key")]
        if s.get("auth-alg") == "leap":
            return [("leap-password", "Password")]
    if setting == "802-1x":
        if "tls" in s.get("eap", []):
            return [("private-key-password", "Private key password")]
        return [("password", "Password")]
    keys = [h for h in hints if h and "." not in h and ":" not in h]
    if not keys and setting in ("pppoe", "gsm", "cdma", "adsl"):
        keys = ["password"]
    return [(k, k.replace("-", " ").capitalize()) for k in keys]


def get_secrets(req, hints):
    conn, setting = req.conn, req.setting
    uuid = conn["connection"]["uuid"]
    if setting == "vpn":
        return vpn_secrets(req, hints)
    keys = [(k, label) for k, label in wanted_keys(conn, setting, hints)
            if not secret_flags(conn, setting, k) & NOT_REQUIRED]
    if not keys:
        return req.finish(error="NoSecrets", message=f"No secrets known for {setting}")

    current = conn.get(setting, {})
    stored = keyring_get(uuid, setting)
    retry = bool(req.flags & REQUEST_NEW)
    if not retry:
        saved = {k: stored[k] for k, _ in keys if k in stored and not secret_flags(conn, setting, k) & NOT_SAVED}
        if len(saved) == len(keys):
            return req.finish(saved)

    fields = [field(k, label, value=current.get(k) or stored.get(k)) for k, label in keys]
    wifi = conn.get("802-11-wireless", {})
    ssid = bytes(wifi.get("ssid", b"")).decode(errors="replace") or req.name
    if setting == "802-1x":
        identity = current.get("identity", "")
        kind, title = "8021x", "Sign in to " + (ssid if wifi else req.name)
        message = f"Enter the {keys[0][1].lower()}" + (f" for {identity}." if identity else ".")
    elif setting == "802-11-wireless-security":
        kind, title = "wifi", "Wi-Fi password"
        message = f"Enter the password for “{ssid}”."
    else:
        kind, title = "other", "Network authentication"
        message = f"“{req.name}” needs secrets to connect."
    if retry:
        message = "The previous attempt failed. " + message
    req.ask(kind, title, message, fields)


# VPN: run the plugin's auth dialog

def vpn_plugin(service):
    for d in VPN_DIRS:
        try:
            names = sorted(os.listdir(d))
        except OSError:
            continue
        for n in names:
            if not n.endswith(".name"):
                continue
            kf = GLib.KeyFile()
            try:
                kf.load_from_file(os.path.join(d, n), GLib.KeyFileFlags.NONE)
                if kf.get_string("VPN Connection", "service") != service:
                    continue
                dialog = kf.get_string("GNOME", "auth-dialog")
            except GLib.Error:
                continue

            def flag(key):
                try:
                    return kf.get_boolean("GNOME", key)
                except GLib.Error:
                    return False
            return dialog, flag("supports-external-ui-mode"), flag("supports-hints")
    return None


def vpn_secrets(req, hints):
    vpn = req.conn.get("vpn", {})
    service = vpn.get("service-type", "")
    plugin = vpn_plugin(service)
    if not plugin:
        return req.finish(error="Failed", message=f"No auth dialog for {service}")
    dialog, external, supports_hints = plugin
    uuid = req.conn["connection"]["uuid"]

    argv = [dialog, "-u", uuid, "-n", req.name, "-s", service]
    if req.flags & ALLOW_INTERACTION:
        argv.append("-i")
    if req.flags & REQUEST_NEW:
        argv.append("-r")
    if supports_hints:
        for h in hints:
            argv += ["-t", h]
    if external:
        argv.append("--external-ui-mode")

    secrets = {**keyring_get(uuid, "vpn"), **vpn.get("secrets", {})}
    stdin = "".join(f"DATA_KEY={k}\nDATA_VAL={v}\n\n" for k, v in vpn.get("data", {}).items())
    stdin += "".join(f"SECRET_KEY={k}\nSECRET_VAL={v}\n\n" for k, v in secrets.items())
    stdin += "DONE\n\n"
    threading.Thread(target=run_auth_dialog, args=(req, argv, stdin, external), daemon=True).start()


def run_auth_dialog(req, argv, stdin, external):
    """Runs in a thread; hands the dialog's output to the main loop."""
    out = None
    try:
        req.proc = proc = subprocess.Popen(argv, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
        proc.stdin.write(stdin)
        proc.stdin.flush()
        if external:
            out = proc.stdout.read()
        else:
            # Pairs of key and value lines; two empty lines end them, then the dialog waits for QUIT.
            out, key = {}, None
            for line in proc.stdout:
                line = line.rstrip("\n")
                if key is None:
                    key = line
                elif key == "" and line == "":
                    break
                else:
                    out[key] = line
                    key = None
            proc.stdin.write("QUIT\n\n")
            proc.stdin.close()
        proc.wait()
        if proc.returncode != 0:
            out = None
    except (OSError, ValueError) as e:
        log("auth dialog failed:", e)
        out = None
    GLib.idle_add(vpn_dialog_done, req, out, external)


def vpn_dialog_done(req, out, external):
    if req.id not in pending:
        return False
    if out is None:
        req.finish(error="UserCanceled", message="Auth dialog canceled or failed")
    elif not external:
        secrets = {k: v for k, v in out.items() if k}
        save_agent_owned(req.conn, "vpn", secrets)
        req.finish(secrets)
    else:
        vpn_external_ui(req, out)
    return False


def vpn_external_ui(req, text):
    kf = GLib.KeyFile()
    try:
        kf.load_from_data(text, len(text.encode()), GLib.KeyFileFlags.NONE)
        if kf.get_integer("VPN Plugin UI", "Version") != 2:
            raise GLib.Error("unsupported version")
        title = kf.get_string("VPN Plugin UI", "Title")
        message = kf.get_string("VPN Plugin UI", "Description")
    except GLib.Error as e:
        log("bad auth dialog output:", e.message)
        return req.finish(error="Failed", message="Bad auth dialog output")

    def get(group, key, boolean=False):
        try:
            return kf.get_boolean(group, key) if boolean else kf.get_string(group, key)
        except GLib.Error:
            return False if boolean else ""

    fields = []
    for group in kf.get_groups()[0]:
        if group == "VPN Plugin UI":
            continue
        value = get(group, "Value")
        if get(group, "ShouldAsk", True):
            secret = get(group, "IsSecret", True) and not get(group, "ForceEcho", True)
            fields.append(field(group, get(group, "Label") or group, secret, value))
        elif value:
            req.known[group] = value
    if not fields:
        return req.finish(req.known)
    req.ask("vpn", title, message, fields)


# D-Bus

def on_call(_conn, _sender, _path, _iface, method, params, invocation):
    args = params.unpack()
    if method == "GetSecrets":
        conn, path, setting, hints, flags = args
        get_secrets(Request(invocation, conn, path, setting, flags), hints)
    elif method == "CancelGetSecrets":
        path, setting = args
        for req in list(pending.values()):
            if req.path == path and req.setting == setting:
                req.cancel()
        invocation.return_value(None)
    elif method == "SaveSecrets":
        conn = args[0]
        for setting, values in conn.items():
            if setting == "vpn":
                values = values.get("secrets", {})
            save_agent_owned(conn, setting, {k: v for k, v in values.items() if isinstance(v, str)
                                             and (setting == "vpn" or f"{k}-flags" in conn[setting])})
        invocation.return_value(None)
    elif method == "DeleteSecrets":
        keyring_clear(args[0]["connection"]["uuid"])
        invocation.return_value(None)


def on_stdin(channel, _cond):
    # A GLib channel rather than sys.stdin: its watch also sees lines it has already buffered.
    status, line, _, _ = channel.read_line()
    if status == GLib.IOStatus.EOF:
        loop.quit()
        return False
    if status != GLib.IOStatus.NORMAL:
        return True
    try:
        msg = json.loads(line)
        req = pending[msg["id"]]
    except (ValueError, KeyError):
        return True
    req.answer(bool(msg.get("accept")), msg.get("values") or {})
    return True


def register(*_):
    """Called whenever NetworkManager (re)appears on the bus."""
    try:
        bus.call_sync(NM, "/org/freedesktop/NetworkManager/AgentManager", "org.freedesktop.NetworkManager.AgentManager",
                      "RegisterWithCapabilities", GLib.Variant("(su)", ("org.quickshell.shell", 1)),  # 1: VPN hints
                      None, 0, -1, None)
        emit(type="ready")
    except GLib.Error as e:
        log("registering failed:", e.message)


if __name__ == "__main__":
    bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], on_call, None, None)
    Gio.bus_watch_name_on_connection(bus, NM, Gio.BusNameWatcherFlags.NONE, register, None)
    GLib.io_add_watch(GLib.IOChannel.unix_new(sys.stdin.fileno()), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, on_stdin)
    loop.run()
    for r in list(pending.values()):
        if r.proc and r.proc.poll() is None:
            r.proc.kill()
