#!/bin/sh
# Installs the latest PYN release on Linux (x86_64):
#
#   curl -fsSL https://getpyn.github.io/install.sh | sh
#
# Debian/Ubuntu get the .deb (apt installs /usr/bin/pyn and starts pyn.service). Other distributions get the
# static binary in /usr/bin and the systemd unit. Every download is checked against the release's SHA256SUMS.
# Everything runs inside main(), so a download cut off halfway runs nothing.
set -eu

REPO="getpyn/pyn"
BASE="https://github.com/$REPO/releases/latest/download"

say() { printf '\033[1mpyn:\033[0m %s\n' "$*"; }
die() { printf '\033[31mpyn: %s\033[0m\n' "$*" >&2; exit 1; }

fetch() { # url dest
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 -o "$2" "$1"
    elif command -v wget >/dev/null 2>&1; then
        wget -q -O "$2" "$1"
    else
        die "needs curl or wget"
    fi
}

verify() { # file (name as listed in SHA256SUMS)
    line=$(grep " \*\{0,1\}$1\$" "$TMP/SHA256SUMS" || true)
    [ -n "$line" ] || die "$1 is not listed in SHA256SUMS"
    (cd "$TMP" && printf '%s\n' "$line" | sha256sum -c --quiet -) || die "checksum mismatch for $1"
}

main() {
    [ "$(uname -s)" = Linux ] || die "this script is for Linux; on Windows download pyn-setup.exe from https://getpyn.github.io"
    case "$(uname -m)" in
    x86_64 | amd64) ;;
    *) die "only x86_64 is built for now (this machine is $(uname -m))" ;;
    esac
    command -v sha256sum >/dev/null 2>&1 || die "needs sha256sum (coreutils)"

    if [ "$(id -u)" -eq 0 ]; then
        SUDO=""
    elif command -v sudo >/dev/null 2>&1; then
        SUDO="sudo"
        say "installing system-wide: sudo will ask for your password"
    else
        die "run as root, or install sudo"
    fi

    TMP=$(mktemp -d)
    trap 'rm -rf "$TMP"' EXIT INT TERM
    chmod 755 "$TMP" # apt reads the .deb as its own _apt user

    say "downloading the latest release from github.com/$REPO"
    fetch "$BASE/SHA256SUMS" "$TMP/SHA256SUMS"

    if command -v apt-get >/dev/null 2>&1 && command -v dpkg >/dev/null 2>&1; then
        fetch "$BASE/pyn_amd64.deb" "$TMP/pyn_amd64.deb"
        verify pyn_amd64.deb
        chmod 644 "$TMP/pyn_amd64.deb"
        $SUDO apt-get install -y "$TMP/pyn_amd64.deb"
    else
        fetch "$BASE/pyn-linux-x86_64.tar.gz" "$TMP/pyn-linux-x86_64.tar.gz"
        fetch "$BASE/pyn.service" "$TMP/pyn.service"
        verify pyn-linux-x86_64.tar.gz
        verify pyn.service
        tar -xzf "$TMP/pyn-linux-x86_64.tar.gz" -C "$TMP"
        $SUDO install -m 0755 "$TMP/pyn" /usr/bin/pyn
        # The .deb creates this group; members use pyn without sudo (see the README's security note).
        getent group pyn >/dev/null 2>&1 || $SUDO groupadd --system pyn 2>/dev/null || true
        if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
            $SUDO install -m 0644 "$TMP/pyn.service" /etc/systemd/system/pyn.service
            $SUDO systemctl daemon-reload
            $SUDO systemctl enable --now pyn
        else
            say "no systemd here: start the daemon yourself with 'sudo pyn daemon'"
        fi
    fi

    say "installed $(/usr/bin/pyn --version 2>/dev/null || echo pyn)"

    # Let the person installing use pyn without sudo. Members of the pyn group can make PYN run any program as
    # root, so this is only done for the account that ran this installer (and already has sudo).
    user="${SUDO_USER:-}"
    [ -n "$user" ] || { [ "$(id -u)" -ne 0 ] && user=$(id -un); } || true
    if [ -n "$user" ] && [ "$user" != root ] && getent group pyn >/dev/null 2>&1; then
        if id -nG "$user" 2>/dev/null | tr ' ' '\n' | grep -qx pyn; then
            say "$user is already in the pyn group"
        else
            $SUDO usermod -aG pyn "$user"
            say "added $user to the pyn group (it grants root-level control of PYN): sign out and back in, then use pyn without sudo"
        fi
    else
        say "next: sudo pyn list"
    fi
}

main "$@"
