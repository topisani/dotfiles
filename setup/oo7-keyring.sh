#!/bin/bash
# Secret Service via oo7 (Fedora 45+): enables oo7-daemon, retires gnome-keyring's agents, and
# stores the login password as a systemd credential so the keyring unlocks at login.
# https://github.com/linux-credentials/oo7/tree/main/server#unlocking-the-session-keyring
#
# Run as your user (not root); sudo is asked for once, to create the host key.
# The credential is encrypted with the host key (no TPM needed, but anyone with root can
# decrypt it). Pass --force to replace an existing credential, e.g. after changing your password.

set -euo pipefail

if [ "$(id -u)" -eq 0 ]; then
    echo "run as your own user, not root" >&2
    exit 1
fi

CRED_NAME=oo7.keyring-encryption-password
CRED_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/credstore.encrypted"
CRED="$CRED_DIR/$CRED_NAME"

# oo7 replaces gnome-keyring's secrets service; plain ssh-agent replaces gcr-ssh-agent
systemctl --user enable --now oo7-daemon.service ssh-agent.socket
systemctl --user mask gcr-ssh-agent.socket gcr-ssh-agent.service

# The host key that user credentials are encrypted with
if [ ! -e /var/lib/systemd/credential.secret ]; then
    sudo systemd-creds setup
fi

if [ -e "$CRED" ] && [ "${1:-}" != "--force" ]; then
    echo "$CRED exists; use --force to replace it"
else
    mkdir -p "$CRED_DIR"
    chmod 700 "$CRED_DIR"
    echo "Enter your login password (the keyring's password):"
    systemd-ask-password -n | systemd-creds encrypt --user --with-key=host --name="$CRED_NAME" - "$CRED"
    chmod 600 "$CRED"
fi

systemctl --user restart oo7-daemon.service
sleep 1
echo -n "Login keyring locked: "
busctl --user get-property org.freedesktop.secrets /org/freedesktop/secrets/collection/login \
    org.freedesktop.Secret.Collection Locked
