#!/usr/bin/env bash
set -Eeuo pipefail

# Preparación interactiva de GitHub y OneDrive tras el bootstrap.
# Uso: bash post-bootstrap.sh (como usuario normal)

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

log()  { printf '[*] %s\n' "$*"; }
warn() { printf '[!] %s\n' "$*" >&2; }

if [[ $EUID -eq 0 ]]; then
	warn "Ejecuta este script como tu usuario normal, NO con sudo."
	exit 1
fi

# GitHub publica esta clave Ed25519 y su huella SHA-256.
# https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints
GITHUB_HOST_KEY='github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl'

set_ssh_remote() {
	local dir=$1 repo=$2 origin target="git@github.com:$2.git"
	[[ -e "$dir/.git" ]] || return 0
	origin=$(git -C "$dir" config --get-all remote.origin.url || true)
	[[ "$origin" != "$target" ]] || return 0
	if [[ "$origin" != "https://github.com/$repo.git" && "$origin" != "https://github.com/$repo" ]] ||
		git -C "$dir" config --get-all remote.origin.pushurl >/dev/null; then
		warn "Se conserva el origen personalizado de $dir"
		return 0
	fi
	git -C "$dir" remote set-url origin "$target"
	log "Origen SSH guardado en $dir"
}

setup_github() {
	local dir="$HOME/.ssh" key="$HOME/.ssh/id_ed25519" file host_key pub answer
	[[ -t 0 ]] || { warn "Para configurar GitHub por SSH, ejecuta este script en una terminal."; return; }
	[[ ! -L "$dir" ]] || { warn "Revisa el enlace $dir antes de configurar SSH."; return; }
	(umask 077; mkdir -p "$dir")
	chmod 0700 "$dir"
	for file in "$key" "$key.pub" "$dir/known_hosts"; do
		if [[ -L "$file" || ( -e "$file" && ( ! -f "$file" || ! -O "$file" || $(stat -c %h "$file") != 1 ) ) ]]; then
			warn "Revisa el archivo $file antes de configurar SSH."
			return
		fi
	done

	if [[ ! -s "$key" ]]; then
		if [[ -e "$key" || -e "$key.pub" ]]; then
			warn "Par de claves incompleto. Se conservan los archivos existentes."
			return
		fi
		log "Elige una frase de paso para tu clave SSH."
		ssh-keygen -t ed25519 -C "$(id -un)@$(hostname 2>/dev/null || uname -n)" -f "$key" ||
			{ warn "No se creó la clave."; return; }
	fi
	chmod 0600 "$key"
	if ssh-keygen -y -P '' -f "$key" >/dev/null 2>&1; then
		log "Protege la clave con una frase de paso. La actual está vacía."
		ssh-keygen -p -f "$key" || { warn "No se cambió la frase de paso."; return; }
		if ssh-keygen -y -P '' -f "$key" >/dev/null 2>&1; then
			warn "La clave sigue sin frase de paso. Se conservan los remotos HTTPS."
			return
		fi
	fi
	if [[ ! -s "$key.pub" ]]; then
		pub=$(ssh-keygen -y -f "$key") || { warn "No se pudo recuperar la clave pública."; return; }
		printf '%s\n' "$pub" > "$key.pub"
	fi

	host_key=$(ssh-keygen -F github.com -f "$dir/known_hosts" 2>/dev/null |
		awk '$2=="ssh-ed25519" {print $3}' | sort -u || true)
	if [[ -n "$host_key" && "$host_key" != "${GITHUB_HOST_KEY##* }" ]]; then
		warn "La clave Ed25519 de GitHub almacenada difiere de la publicada. Revisa known_hosts."
		return
	fi
	if [[ -z "$host_key" ]]; then
		(umask 077; printf '\n%s\n' "$GITHUB_HOST_KEY" >> "$dir/known_hosts")
	fi

	log "Agrega esta clave pública a https://github.com/settings/keys si aún no está registrada."
	cat "$key.pub"
	read -r -p "¿Comprobar ahora el acceso SSH y actualizar los remotos? [s/N] " answer || return 0
	[[ "${answer,,}" =~ ^(s|si|sí)$ ]] || return 0
	if ! env -u GIT_SSH_COMMAND -u GIT_SSH git \
		-c core.sshCommand='ssh -F /dev/null -o ConnectTimeout=10 -o StrictHostKeyChecking=yes -o HostKeyAlgorithms=ssh-ed25519 -o GlobalKnownHostsFile=/dev/null -o UserKnownHostsFile=~/.ssh/known_hosts -o IdentitiesOnly=yes -i ~/.ssh/id_ed25519' \
		ls-remote --exit-code git@github.com:TommyBermu/linux.git HEAD >/dev/null; then
		warn "No se pudo verificar el acceso por SSH. Se conservan los remotos."
		return
	fi
	set_ssh_remote "$HOME/.config/nvim" TommyBermu/nvim
	set_ssh_remote "$HOME/.config/tmux" TommyBermu/tmux
	set_ssh_remote "$REPO_DIR" TommyBermu/linux
}

setup_github

# --- 2. Carpetas bloat de XDG y user-dirs ----------------------------------
# xdg-user-dirs crea carpetas que no uso (Music, Templates, Public, Desktop).
# Se eliminan SOLO si estan vacias, para no borrar datos por error,
# y se apunta su entrada XDG a $HOME para que no se regeneren.
log "Limpiando carpetas bloat de XDG"
mkdir -p -- "$HOME/Projects"
BLOAT=(Music Templates Public Desktop Proyects)
for d in "${BLOAT[@]}"; do
	target="${HOME}/${d}"
	if [[ -d "$target" ]]; then
		if [[ -z "$(find "$target" -mindepth 1 -print -quit 2>/dev/null)" ]]; then
			rmdir "$target" && log "  eliminada carpeta vacia: ${d}"
		else
			warn "  ${d} NO esta vacia; se deja intacta (revisar a mano)"
		fi
	fi
done

# Reapunta las entradas XDG de esas carpetas a $HOME para que
# xdg-user-dirs-update no las vuelva a crear en el siguiente arranque.
if command -v xdg-user-dirs-update >/dev/null 2>&1; then
	xdg-user-dirs-update --set DESKTOP     "$HOME" 2>/dev/null || true
	xdg-user-dirs-update --set TEMPLATES   "$HOME" 2>/dev/null || true
	xdg-user-dirs-update --set PUBLICSHARE "$HOME" 2>/dev/null || true
	xdg-user-dirs-update --set MUSIC       "$HOME" 2>/dev/null || true
	log "Entradas XDG de carpetas bloat apuntadas a \$HOME"
fi

# --- 3. OneDrive (abraunegg) -----------------------------------------------
link_onedrive_folder() {
	local name=$1 dir="$HOME/$1" target="OneDrive/$1"
	if [[ ! -d "$HOME/$target" || -L "$HOME/$target" || -L "$HOME/OneDrive" ]]; then
		warn "Falta el directorio sincronizado $target. Se conserva $dir."
		return
	fi
	if [[ -L "$dir" && $(readlink "$dir") == "$target" ]]; then return; fi
	if [[ -L "$dir" || -e "$dir" ]] && ! rmdir -- "$dir" 2>/dev/null; then
		warn "Se conserva $dir. Revisa su contenido antes de moverlo a OneDrive."
		return
	fi
	ln -sT -- "$target" "$dir" || warn "No se pudo enlazar $dir con $target"
}

setup_onedrive() {
	if ! command -v onedrive >/dev/null; then
		warn "OneDrive no instalado; se omite."
		return
	fi
	local token="${XDG_CONFIG_HOME:-$HOME/.config}/onedrive/refresh_token"
	if [[ ! -s "$token" ]]; then
		log "Completa la autenticación de Microsoft."
		onedrive || { warn "La autenticación no se completó."; return; }
	fi
	if [[ ! -s "$token" ]] || ! onedrive --display-quota >/dev/null; then
		warn "No se pudo comprobar el acceso a OneDrive. Se omite la activación y los enlaces."
		return
	fi
	if ! systemctl --user is-active --quiet onedrive.service && ! onedrive --sync; then
		warn "La primera sincronización falló. Se omite la activación y los enlaces."
		return
	fi
	if ! systemctl --user enable --now onedrive.service || ! systemctl --user is-active --quiet onedrive.service; then
		warn "OneDrive no quedó activo. Revisa journalctl --user -u onedrive."
		return
	fi
	link_onedrive_folder Documents
	link_onedrive_folder Pictures
}

setup_onedrive
log "post-bootstrap terminado"
