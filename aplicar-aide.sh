#!/usr/bin/env bash
# Actualiza solo los componentes de AIDE en una instalación existente.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
hook=/etc/pacman.d/hooks/aide.hook
units=/etc/systemd/system
for f in overlays/bin/aide-{init,check-run}; do bash -n "$f"; done
sudo -v
before=$(sudo sha256sum /var/lib/aide/aide.db.gz)
if sudo test -e "$hook"; then
    hash=$(sudo sha256sum "$hook")
    if [[ ${hash%% *} != 671eeced671f07833e88a986905bbb0fbcfe23a9add6cac9f881b21eccf9a860 ]]; then
        echo "Hook desconocido, revisa $hook antes de continuar." >&2
        exit 1
    fi
    sudo mv --backup=numbered "$hook" "$hook.disabled"
fi
sudo install -m755 overlays/bin/aide-{init,check-run} /usr/local/bin/
sudo install -m644 overlays/etc/systemd/system/aide-check.{service,timer} "$units/"
sudo systemctl daemon-reload
sudo systemctl enable --now aide-check.timer
for f in overlays/bin/aide-{init,check-run}; do cmp "$f" "/usr/local/bin/${f##*/}"; done
for f in overlays/etc/systemd/system/aide-check.{service,timer}; do cmp "$f" "$units/${f##*/}"; done
sudo test ! -e "$hook"
systemctl is-active --quiet aide-check.timer
after=$(sudo sha256sum /var/lib/aide/aide.db.gz)
[[ "$before" == "$after" ]] || { echo 'La base cambió durante la operación. Revisa los registros.' >&2; exit 1; }
echo 'AIDE verificado. Archivos idénticos, hook desactivado, timer activo y base intacta.'
./sync.py overlays --dry-run
