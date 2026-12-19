#!/usr/bin/env python3
"""Password prompter for the Secret Service and friends (modules/keyring/KeyringPrompt.qml).

Replaces gcr-prompter: owns org.gnome.keyring.SystemPrompter and PrivatePrompter, which
oo7-daemon (and gnome-keyring, gcr-ssh-askpass, ...) call to ask for a keyring password.
Prompts go to stdout as JSON lines:
  {"type": "prompt", "id", "kind": "password"|"confirm", "title", "message", "description",
   "warning", "passwordNew", "choiceLabel", "choiceChosen", "continueLabel", "cancelLabel", "caller"}
and are answered on stdin: {"id": n, "accept": bool, "password": str, "choice": bool}.
{"type": "cancel", "id": n} drops a prompt whose client went away.

The protocol is gcr's internal one (org.gnome.keyring.internal.Prompter): a client calls
BeginPrompting, is told PromptReady, then calls PerformPrompt with the prompt's properties and
is answered with PromptReady again. Passwords travel encrypted with gcr's "sx-aes-1" secret
exchange: DH over the 1536 bit IKE group, HKDF-SHA256 to a 128 bit key, AES-128-CBC with
PKCS#7 padding.

Exits when stdin closes, which frees the bus names so gcr-prompter can be activated as a fallback.
"""
import base64
import json
import secrets
import sys
import warnings

import gi
from cryptography.hazmat.primitives import hashes, padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.kdf.hkdf import HKDF
from gi.repository import Gio, GLib

warnings.filterwarnings("ignore", category=DeprecationWarning)

NAMES = ["org.gnome.keyring.SystemPrompter", "org.gnome.keyring.PrivatePrompter"]
PATH = "/org/gnome/keyring/Prompter"
CALLBACK_IFACE = "org.gnome.keyring.internal.Prompter.Callback"
XML = """<node><interface name="org.gnome.keyring.internal.Prompter">
<method name="BeginPrompting"><arg type="o" direction="in"/></method>
<method name="PerformPrompt"><arg type="o" direction="in"/><arg type="s" direction="in"/>
  <arg type="a{sv}" direction="in"/><arg type="s" direction="in"/></method>
<method name="StopPrompting"><arg type="o" direction="in"/></method>
</interface></node>"""

# RFC 3526 group 5 (ietf-ike-grp-modp-1536), generator 2
PRIME = int(
    "FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD"
    "EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED"
    "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F"
    "83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA237327FFFFFFFFFFFFFFFF", 16)
N_PRIME = (PRIME.bit_length() + 7) // 8
PROTOCOL = "sx-aes-1"

bus = Gio.bus_get_sync(Gio.BusType.SESSION)
loop = GLib.MainLoop()
prompts = {}  # (sender, callback path) -> Prompt
by_id = {}  # ui request id -> Prompt
next_id = 0


def emit(**msg):
    print(json.dumps(msg), flush=True)


def log(*args):
    print(*args, file=sys.stderr, flush=True)


def b64(data):
    return base64.b64encode(data).decode()


class Exchange:
    """One side of gcr's secret exchange."""

    def __init__(self):
        self.priv = secrets.randbelow(PRIME - 3) + 2
        self.pub = pow(2, self.priv, PRIME)
        self.key = None

    @staticmethod
    def _text(**fields):
        return f"[{PROTOCOL}]\n" + "".join(f"{k}={v}\n" for k, v in fields.items()) + "\n"

    def begin(self):
        return self._text(public=b64(self._pub_bytes()))

    def _pub_bytes(self):
        return self.pub.to_bytes((self.pub.bit_length() + 7) // 8, "big")

    def receive(self, text):
        """Takes the client's public key; the client's secret, if any, is ignored."""
        lines = text.splitlines()
        if f"[{PROTOCOL}]" not in (l.strip() for l in lines):
            return False
        fields = dict(l.split("=", 1) for l in lines if "=" in l)
        try:
            peer = int.from_bytes(base64.b64decode(fields["public"]), "big")
        except (KeyError, ValueError):
            return False
        if not 1 < peer < PRIME - 1:
            return False
        ikm = pow(peer, self.priv, PRIME).to_bytes(N_PRIME, "big")
        self.key = HKDF(hashes.SHA256(), 16, None, None).derive(ikm)
        return True

    def send(self, secret=None):
        fields = {"public": b64(self._pub_bytes())}
        if secret is not None:
            iv = secrets.token_bytes(16)
            padder = padding.PKCS7(128).padder()
            data = padder.update(secret.encode()) + padder.finalize()
            enc = Cipher(algorithms.AES(self.key), modes.CBC(iv)).encryptor()
            fields["secret"] = b64(enc.update(data) + enc.finalize())
            fields["iv"] = b64(iv)
        return self._text(**fields)


def strength(password):
    """Rough 0-4 score for the new-password dialog."""
    classes = sum(any(f(c) for c in password) for f in (str.islower, str.isupper, str.isdigit, lambda c: not c.isalnum()))
    return min(4, len(password) // 4) if classes < 2 else min(4, len(password) // 3 + classes // 2)


class Prompt:
    def __init__(self, sender, path):
        self.sender, self.path = sender, path
        self.exchange = Exchange()
        self.props = {}
        self.kind = None
        self.id = None  # set while the user is being asked

    def call(self, method, args=None, signature="()"):
        bus.call(self.sender, self.path, CALLBACK_IFACE, method, GLib.Variant(signature, args or ()), None,
                 Gio.DBusCallFlags.NO_AUTO_START, -1, None, self._called)

    @staticmethod
    def _called(conn, result):
        try:
            conn.call_finish(result)
        except GLib.Error as e:
            log("callback failed:", e.message)

    def ready(self, reply, changed, exchange):
        self.call("PromptReady", (reply, changed, exchange), "(sa{sv}s)")

    def ask(self):
        global next_id
        next_id += 1
        self.id = next_id
        by_id[self.id] = self
        p = self.props
        emit(type="prompt", id=self.id, kind=self.kind, title=p.get("title", ""), message=p.get("message", ""),
             description=p.get("description", ""), warning=p.get("warning", ""),
             passwordNew=bool(p.get("password-new")), choiceLabel=p.get("choice-label", ""),
             choiceChosen=bool(p.get("choice-chosen")), continueLabel=p.get("continue-label", ""),
             cancelLabel=p.get("cancel-label", ""), caller=p.get("caller-window", ""))

    def answer(self, accept, password, choice):
        by_id.pop(self.id, None)
        self.id = None
        changed = {}
        if self.props.get("choice-label"):
            changed["choice-chosen"] = GLib.Variant("b", choice)
            self.props["choice-chosen"] = choice
        if self.props.get("password-new"):
            changed["password-strength"] = GLib.Variant("i", strength(password) if accept else 0)
        secret = password if accept and self.kind == "password" else None
        self.ready("yes" if accept else "no", changed, self.exchange.send(secret))

    def drop(self, notify_client):
        if self.id is not None:
            by_id.pop(self.id, None)
            emit(type="cancel", id=self.id)
            self.id = None
        prompts.pop((self.sender, self.path), None)
        if notify_client:
            self.call("PromptDone")


def on_call(_conn, sender, _path, _iface, method, params, invocation):
    args = params.unpack()
    key = (sender, args[0])
    if method == "BeginPrompting":
        prompt = prompts.get(key)
        if prompt:
            prompt.drop(False)
        prompt = prompts[key] = Prompt(sender, args[0])
        invocation.return_value(None)
        # PromptReady only after this call has returned
        GLib.idle_add(lambda: prompt.ready("", {}, prompt.exchange.begin()) and False)
        return
    prompt = prompts.get(key)
    if prompt is None:
        return invocation.return_dbus_error("org.freedesktop.DBus.Error.Failed", "Not begun prompting for this prompt callback")
    if method == "PerformPrompt":
        _, kind, props, exchange = args
        if prompt.id is not None:
            return invocation.return_dbus_error("org.freedesktop.DBus.Error.Failed", "Already performing a prompt for this prompt callback")
        if kind not in ("password", "confirm"):
            return invocation.return_dbus_error("org.freedesktop.DBus.Error.InvalidArgs", "Invalid type argument")
        if not prompt.exchange.receive(exchange):
            return invocation.return_dbus_error("org.freedesktop.DBus.Error.InvalidArgs", "Invalid secret exchange received")
        prompt.props.update(props)
        prompt.kind = kind
        invocation.return_value(None)
        prompt.ask()
    elif method == "StopPrompting":
        invocation.return_value(None)
        prompt.drop(True)


def on_name_owner_changed(_conn, _sender, _path, _iface, _signal, params):
    name, _old, new = params.unpack()
    if new == "":
        for prompt in [p for p in prompts.values() if p.sender == name]:
            prompt.drop(False)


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
        prompt = by_id[msg["id"]]
    except (ValueError, KeyError):
        return True
    prompt.answer(bool(msg.get("accept")), str(msg.get("password") or ""), bool(msg.get("choice")))
    return True


if __name__ == "__main__":
    bus.register_object(PATH, Gio.DBusNodeInfo.new_for_xml(XML).interfaces[0], on_call, None, None)
    bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged", "/org/freedesktop/DBus",
                         None, Gio.DBusSignalFlags.NONE, on_name_owner_changed)
    for name in NAMES:
        # Queued behind a running gcr-prompter, which quits after ten idle seconds
        Gio.bus_own_name_on_connection(bus, name, Gio.BusNameOwnerFlags.NONE,
                                       lambda _c, n: emit(type="ready", name=n), lambda _c, n: log("waiting for", n))
    GLib.io_add_watch(GLib.IOChannel.unix_new(sys.stdin.fileno()), GLib.PRIORITY_DEFAULT, GLib.IO_IN | GLib.IO_HUP, on_stdin)
    loop.run()
