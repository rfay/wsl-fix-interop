#!/bin/bash
# install.sh — install wsl-fix-interop and a scoped sudoers fragment.
#
# Installs:
#   /usr/local/sbin/wsl-fix-interop  — idempotent re-registration of WSLInterop
#   /etc/sudoers.d/fix-binfmt        — passwordless sudo for that one script
#
# Inspect before running. Re-runnable; safe to invoke under sudo.
#
# Usage: sudo bash install.sh [username]
#   username defaults to $SUDO_USER, then the invoking user.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT_SRC="$REPO_DIR/wsl-fix-interop"
SCRIPT_PATH=/usr/local/sbin/wsl-fix-interop
SUDOERS_PATH=/etc/sudoers.d/fix-binfmt

if [ "$(id -u)" -ne 0 ]; then
    echo "ERROR: must run as root (try: sudo bash $0)" >&2
    exit 1
fi

if [ ! -f "$SCRIPT_SRC" ]; then
    echo "ERROR: source script not found at $SCRIPT_SRC" >&2
    exit 1
fi

TARGET_USER="${1:-${SUDO_USER:-$(logname 2>/dev/null || true)}}"
if [ -z "${TARGET_USER:-}" ] || ! id "$TARGET_USER" >/dev/null 2>&1; then
    echo "ERROR: could not determine target user (got: '${TARGET_USER:-}'). Pass it as arg 1." >&2
    exit 1
fi

echo "Installing for user: $TARGET_USER"

# --- 1. Install the repair script ----------------------------------------
install -d -m 0755 /usr/local/sbin
install -m 0755 -o root -g root "$SCRIPT_SRC" "$SCRIPT_PATH"
echo "Wrote $SCRIPT_PATH"

# --- 2. Write the sudoers fragment, validated before install -------------
install -d -m 0750 -o root -g root /etc/sudoers.d
tmp_sudo=$(mktemp)
chmod 0440 "$tmp_sudo"
cat > "$tmp_sudo" <<EOF
# Allow $TARGET_USER to re-register WSLInterop binfmt_misc entry without password.
# This is scoped to exactly one script with a fixed path; the script itself is
# root-owned and root-writable only, so the privilege is not transitive.
$TARGET_USER ALL=(root) NOPASSWD: $SCRIPT_PATH
EOF

if ! visudo -cf "$tmp_sudo" >/dev/null; then
    echo "ERROR: generated sudoers file failed visudo validation. Aborting." >&2
    rm -f "$tmp_sudo"
    exit 1
fi

install -m 0440 -o root -g root "$tmp_sudo" "$SUDOERS_PATH"
rm -f "$tmp_sudo"
echo "Wrote $SUDOERS_PATH"

# --- 3. Quick smoke test (won't change state if already registered) -----
echo
echo "Verifying as $TARGET_USER..."
if sudo -n -u "$TARGET_USER" sudo -n "$SCRIPT_PATH"; then
    echo "OK — '$TARGET_USER' can run '$SCRIPT_PATH' via sudo without a password."
else
    echo "WARNING: smoke test did not succeed cleanly. Try manually: sudo $SCRIPT_PATH" >&2
fi
