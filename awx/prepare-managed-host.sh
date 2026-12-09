#!/usr/bin/env bash
# Prépare un hôte Debian/Ubuntu pour être piloté par AWX :
# utilisateur ansible, sudo sans mot de passe, clé publique d'AWX, SSH par clé seule.
#
# Repris du dépôt du projet. Changements pour la publication : la clé
# publique est passée en argument (elle était écrite en dur) et le compte
# n'a plus de mot de passe (il n'en a pas besoin : SSH par clé, sudo NOPASSWD).
#
# Usage : sudo ./prepare-managed-host.sh "ssh-ed25519 <cle-publique-awx> awx@ansible"
set -euo pipefail

ANSIBLE_USER="${ANSIBLE_USER:-ansible}"
SSH_PUBLIC_KEY="${1:?usage: $0 \"<cle publique AWX>\"}"
SSHD_CONFIG=/etc/ssh/sshd_config

if [[ $EUID -ne 0 ]]; then
  echo "Ce script doit être lancé en root (sudo)." >&2
  exit 1
fi

echo "[1/5] Utilisateur ${ANSIBLE_USER}"
if ! id "$ANSIBLE_USER" &>/dev/null; then
  useradd -m -s /bin/bash "$ANSIBLE_USER"
  passwd -l "$ANSIBLE_USER" >/dev/null
fi
usermod -aG sudo "$ANSIBLE_USER"

echo "[2/5] sudo sans mot de passe"
install -d -m 0755 /etc/sudoers.d
echo "${ANSIBLE_USER} ALL=(ALL) NOPASSWD: ALL" > "/etc/sudoers.d/${ANSIBLE_USER}"
chmod 0440 "/etc/sudoers.d/${ANSIBLE_USER}"
visudo -cf "/etc/sudoers.d/${ANSIBLE_USER}" >/dev/null

echo "[3/5] Clé publique d'AWX"
ANSIBLE_HOME=$(getent passwd "$ANSIBLE_USER" | cut -d: -f6)
install -d -m 0700 -o "$ANSIBLE_USER" -g "$ANSIBLE_USER" "${ANSIBLE_HOME}/.ssh"
AUTH_KEYS="${ANSIBLE_HOME}/.ssh/authorized_keys"
touch "$AUTH_KEYS"
grep -qxF "$SSH_PUBLIC_KEY" "$AUTH_KEYS" || echo "$SSH_PUBLIC_KEY" >> "$AUTH_KEYS"
chmod 0600 "$AUTH_KEYS"
chown "$ANSIBLE_USER:$ANSIBLE_USER" "$AUTH_KEYS"

echo "[4/5] sshd : authentification par clé uniquement"
cp "$SSHD_CONFIG" "${SSHD_CONFIG}.bak.$(date +%Y%m%d_%H%M%S)"
set_sshd() {
  if grep -qE "^#?${1}\b" "$SSHD_CONFIG"; then
    sed -i -E "s|^#?${1}\b.*|${1} ${2}|" "$SSHD_CONFIG"
  else
    echo "${1} ${2}" >> "$SSHD_CONFIG"
  fi
}
set_sshd PubkeyAuthentication yes
set_sshd AuthorizedKeysFile .ssh/authorized_keys
set_sshd PasswordAuthentication no
sshd -t

echo "[5/5] Redémarrage de SSH"
systemctl restart ssh 2>/dev/null || systemctl restart sshd

echo "Terminé : depuis AWX, tester « ssh ${ANSIBLE_USER}@<ip-de-cet-hote> sudo whoami »."
