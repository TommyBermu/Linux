#!/usr/bin/env bash
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OVERLAYS_DIR="${REPO_DIR}/overlays"
OFFICIAL_LIST="${REPO_DIR}/paquetes-oficiales.txt"
AUR_LIST="${REPO_DIR}/paquetes-aur.txt"

TARGET_USER="${SUDO_USER:-}"
TARGET_HOME=""
SWAP_SIZE_GB="${SWAP_SIZE_GB:-16}"
SWAP_FILE="${SWAP_FILE:-/swapfile}"
STEP="requisitos"
CHECK_ONLY=no
WARNINGS=()
REQUIRED_OFFICIAL_PACKAGES=(aide apparmor git grub libnotify mkinitcpio hyprland sddm xorg-server xorg-xauth networkmanager iwd zram-generator ufw openssh)
REQUIRED_AUR_PACKAGES=(quickshell-git ftxui caelestia-shell caelestia-cli caelestia-sddm-locklike-git)

log() {
	printf '[*] %s\n' "$*"
}

warn() {
	WARNINGS+=("$STEP: $*")
	printf '[!] %s\n' "$*" >&2
}

die() {
	printf '[x] %s\n' "$*" >&2
	exit 1
}

run_step() {
	STEP="$1"
	"$@"
}

finish() {
	local rc="$1" message
	trap - EXIT
	if (( rc != 0 )); then
		printf '[x] Bootstrap incompleto en %s (codigo %s). Corrige el fallo antes de continuar.\n' "$STEP" "$rc" >&2
	elif [[ "$CHECK_ONLY" == yes ]]; then
		log "Comprobaciones previas completas. No se ejecuto la instalacion."
	elif (( ${#WARNINGS[@]} )); then
		log "Bootstrap finalizado con ${#WARNINGS[@]} aviso(s). Revisalos antes de reiniciar."
	else
		log "Bootstrap completo para ${TARGET_USER} (${TARGET_HOME})"
		log "Reinicia para validar SDDM, GRUB theme y hibernacion"
	fi
	for message in "${WARNINGS[@]}"; do
		printf '  [!] %s\n' "$message" >&2
	done
	exit "$rc"
}

require_root() {
	if [[ $EUID -ne 0 ]]; then
		die "Ejecuta con sudo: sudo ${REPO_DIR}/bootstrap.sh"
	fi
}

require_files() {
	local file pkg
	for file in "$OFFICIAL_LIST" "$AUR_LIST" "$REPO_DIR"/{clst,post-bootstrap}.sh \
		"$OVERLAYS_DIR"/bin/{aide-init,aide-check-run,clamav-scan-run,apparmor-notify-run,security-notify,docker-vm,flash-iso} \
		"$OVERLAYS_DIR"/etc/{aide.conf,resolv.conf,NetworkManager/conf.d/dns.conf,quickshell/Content.qml,quickshell/bongocat.gif,sddm/sddm.conf,sudoers.d/caelestia-sddm-sync,sysctl.d/99-hardening.conf,pacman.d/hooks/block-noctalia-qs.hook,pacman.d/hooks/block-ftxui-git.hook} \
		"$OVERLAYS_DIR"/etc/systemd/system/{aide-check,clamav-scan,lynis-audit,security-notify}.{service,timer} \
		"$OVERLAYS_DIR"/etc/systemd/system/apparmor-notify.service \
		"$OVERLAYS_DIR"/etc/apparmor.d/local/curl-known-hosts.bootstrap \
		"$OVERLAYS_DIR"/boot/grub/themes/yorha/theme.txt \
		"$OVERLAYS_DIR"/home/.config/{oh-my-bash/lambda.theme.sh,hypr/hyprland.lua,hypr/utils/functions.lua,hypr/utils/json.lua,hypr/utils/LICENSE.caelestia,caelestia/shell.json,caelestia/cli.json,systemd/user/docker-vm-monitor.service}; do
		[[ -f "$file" && -s "$file" && ! -L "$file" ]] || die "Falta un archivo requerido o es inválido: $file"
	done
	for file in "$REPO_DIR"/{clst,post-bootstrap}.sh "$OVERLAYS_DIR"/bin/*; do
		[[ -f "$file" && ! -L "$file" ]] || die "Archivo de instalación inválido: $file"
		if [[ "$(head -n 1 "$file")" == '#!'*bash* ]]; then
			bash -n "$file" || die "Sintaxis Bash inválida: $file"
		fi
	done
	for pkg in "${REQUIRED_OFFICIAL_PACKAGES[@]}"; do
		grep -Fxq -- "$pkg" "$OFFICIAL_LIST" || die "Falta $pkg en paquetes-oficiales.txt"
	done
	for pkg in "${REQUIRED_AUR_PACKAGES[@]}"; do
		grep -Fxq -- "$pkg" "$AUR_LIST" || die "Falta $pkg en paquetes-aur.txt"
	done
}

require_system() {
	local cmd
	for cmd in pacman pacman-conf sudo systemctl visudo grub-script-check mkinitcpio \
		findmnt mountpoint swapon mkswap blkid filefrag getconf getent realpath stat \
		install tar awk sed grep head sha256sum gzip df; do
		command -v "$cmd" >/dev/null || die "Falta el comando requerido: $cmd"
	done
	[[ -d /run/systemd/system ]] || die "Ejecuta sobre Arch arrancado con systemd."
	[[ ! -e /var/lib/pacman/db.lck && ! -L /var/lib/pacman/db.lck ]] ||
		die "Pacman tiene un bloqueo activo; revisalo antes de continuar."
	[[ -s /etc/pacman.conf && -s /etc/fstab && -s /etc/mkinitcpio.conf ]] ||
		die "Falta la configuracion inicial de pacman, fstab o mkinitcpio."
}

require_target_user() {
	[[ -n "${TARGET_USER}" ]] || die "No se pudo detectar usuario objetivo"
	id "${TARGET_USER}" >/dev/null 2>&1 || die "No existe el usuario ${TARGET_USER}"
	[[ "$(id -u "$TARGET_USER")" != 0 && "$(id -u "$TARGET_USER")" == "${SUDO_UID:-}" ]] ||
		die "Ejecuta el bootstrap con sudo desde tu usuario normal"
	TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
	[[ -n "${TARGET_HOME}" ]] || die "No se pudo detectar HOME para ${TARGET_USER}"
	[[ "$TARGET_HOME" == /* && "$TARGET_HOME" != / && "$TARGET_HOME" != /root &&
		-d "$TARGET_HOME" && "$(realpath -e "$TARGET_HOME")" == "$TARGET_HOME" &&
		"$(stat -c %u "$TARGET_HOME")" == "$(id -u "$TARGET_USER")" ]] ||
		die "HOME invalido para ${TARGET_USER}: ${TARGET_HOME}"
}

setup_git_global() {
	log "Configurando git global: rama por defecto main"
	sudo -u "${TARGET_USER}" git config --global init.defaultBranch main
}

install_repo_prerequisites() {
	# Actualizar Arch antes de instalar herramientas o agregar otras fuentes.
	pacman -Syu --noconfirm --needed archlinux-keyring git gawk gcc curl gnupg
}

setup_oh_my_bash() {
	local omb_dir="${TARGET_HOME}/.config/oh-my-bash"

	log "Configurando oh-my-bash en .config/oh-my-bash"
	sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.config"

	if [[ ! -d "${omb_dir}/.git" ]]; then
		sudo -H -u "${TARGET_USER}" rm -rf "${omb_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/ohmybash/oh-my-bash.git "${omb_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${omb_dir}" pull --ff-only || true
	fi

	sudo -H -u "${TARGET_USER}" cp -T --remove-destination "${OVERLAYS_DIR}/home/.config/oh-my-bash/lambda.theme.sh" "${omb_dir}/themes/lambda/lambda.theme.sh"
}

setup_nvim_tmux() {
	local nvim_dir="${TARGET_HOME}/.config/nvim"
	local tmux_dir="${TARGET_HOME}/.config/tmux"
	local tpm_dir="${tmux_dir}/plugins/tpm"

	log "Configurando nvim desde GitHub"
	sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.config"
	if [[ ! -d "${nvim_dir}/.git" ]]; then
		sudo -H -u "${TARGET_USER}" rm -rf "${nvim_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/TommyBermu/nvim.git "${nvim_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${nvim_dir}" pull --ff-only || true
	fi
	# Se clona por HTTPS (no requiere la clave SSH autorizada en GitHub). El
	# remote se pasa a SSH (git@) en post-bootstrap.sh, una vez la clave ya
	# esta subida a GitHub, junto con los demas repos propios.
	sudo -u "${TARGET_USER}" git -C "${nvim_dir}" pull --ff-only || true

	log "Configurando tmux desde GitHub"
	if [[ ! -d "${tmux_dir}/.git" ]]; then
		sudo -H -u "${TARGET_USER}" rm -rf "${tmux_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/TommyBermu/tmux.git "${tmux_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${tmux_dir}" pull --ff-only || true
	fi

	log "Instalando TPM"
	sudo -u "${TARGET_USER}" mkdir -p "${tmux_dir}/plugins"
	if [[ ! -d "${tpm_dir}/.git" ]]; then
		sudo -H -u "${TARGET_USER}" rm -rf "${tpm_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/tmux-plugins/tpm "${tpm_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${tpm_dir}" pull --ff-only || true
	fi

	log "Instalando plugins de tmux con TPM"
	if [[ -x "${tpm_dir}/bin/install_plugins" ]]; then
		sudo -u "${TARGET_USER}" bash -lc "HOME='${TARGET_HOME}' '${tpm_dir}/bin/install_plugins'" || warn "No se pudieron instalar plugins de tmux automaticamente"
	else
		warn "No existe install_plugins en ${tpm_dir}/bin"
	fi

}

setup_cachyos_repo() {
	log "Configurando repos de CachyOS con cachyos-repo.sh oficial"
	local repos tmp_dir
	repos="$(pacman-conf --repo-list)"
	if grep -Fxq cachyos <<< "$repos"; then
		pacman -Qq cachyos-keyring cachyos-mirrorlist >/dev/null ||
			die "CachyOS configurado parcialmente; falta llavero o mirrorlist"
		log "CachyOS ya configurado; se conservan los repositorios y espejos"
		return
	fi
	# Archivo revisado y cotejado con https://github.com/CachyOS/cachyos-repo-add-script.
	# SHA-256 fijado por el bootstrap (no es un checksum publicado por CachyOS).
	local repo_sha256="5b3ba76080b570d9935e10ace5ef16f43667289b08752b03333a6546f0910020"
	tmp_dir="$(mktemp -d /tmp/cachyos-repo.XXXXXX)"

	if ! curl --proto '=https' --proto-redir '=https' -fsSL https://mirror.cachyos.org/cachyos-repo.tar.xz -o "${tmp_dir}/cachyos-repo.tar.xz"; then
		rm -rf "$tmp_dir"
		die "No se pudo descargar cachyos-repo.tar.xz de CachyOS"
	fi

	if ! printf '%s  %s\n' "$repo_sha256" "${tmp_dir}/cachyos-repo.tar.xz" | sha256sum -c --status; then
		rm -rf "$tmp_dir"
		die "Cambio el instalador de CachyOS; revisa la nueva version antes de actualizar su SHA-256"
	fi

	if ! tar -xf "${tmp_dir}/cachyos-repo.tar.xz" -C "$tmp_dir"; then
		rm -rf "$tmp_dir"
		die "No se pudo extraer cachyos-repo.tar.xz"
	fi

	# Aplicar cambios solo a esta version verificada: huella completa de la
	# llave publicada por CachyOS y actualizacion completa obligatoria.
	sed -i \
		-e 's/F3B607488DB35A47/882DCFE48E2051D48E2562ABF3B607488DB35A47/g' \
		-e 's/--keyserver keyserver.ubuntu.com/--keyserver hkps:\/\/keyserver.ubuntu.com:443/' \
		-e 's/^    pacman -U /    pacman -U --noconfirm /' \
		-e 's/^    pacman -Syu$/    pacman -Syu --noconfirm/' \
		-e 's/\(gawk -i inplace -f \$gawk_script \$pacman_conf_cachyos\) || true/\1/' \
		"${tmp_dir}/cachyos-repo/cachyos-repo.sh"
	grep -Fxq '    pacman -Syu --noconfirm' "${tmp_dir}/cachyos-repo/cachyos-repo.sh" ||
		die "La adaptacion del instalador de CachyOS requiere revision"
	if ! (cd "${tmp_dir}/cachyos-repo" && bash ./cachyos-repo.sh --install); then
		rm -rf "$tmp_dir"
		die "Fallo ejecutando cachyos-repo.sh de CachyOS"
	fi

	rm -rf "$tmp_dir"
	repos="$(pacman-conf --repo-list)"
	grep -Fxq cachyos <<< "$repos" || die "CachyOS no quedo configurado en pacman"
	pacman -Qq cachyos-keyring cachyos-mirrorlist >/dev/null ||
		die "Falta el llavero o mirrorlist de CachyOS"
}

install_cachyos_kernels() {
	log "Instalando kernels LTS y CachyOS (normal + hardened con headers)"

	local kernels=(
		linux-lts
		linux-lts-headers
		linux-cachyos
		linux-cachyos-headers
		linux-cachyos-hardened
		linux-cachyos-hardened-headers
	)

	# Ambos instaladores ya hicieron una actualizacion completa.
	pacman -S --noconfirm --needed "${kernels[@]}" ||
		die "Fallo instalando los tres kernels requeridos"
}

setup_blackarch_repo() {
	log "Configurando BlackArch (obligatorio) con strap.sh oficial"
	local repos
	repos="$(pacman-conf --repo-list)"
	if grep -Fxq blackarch <<< "$repos"; then
		pacman -Qq blackarch-keyring blackarch-mirrorlist >/dev/null ||
			die "BlackArch configurado parcialmente; falta llavero o mirrorlist"
		log "BlackArch ya configurado; se conservan los espejos"
		return
	fi

	local tmp_strap
	tmp_strap="$(mktemp /tmp/blackarch-strap.XXXXXX.sh)"
	if ! curl --proto '=https' --proto-redir '=https' -fsSL https://blackarch.org/strap.sh -o "$tmp_strap"; then
		rm -f "$tmp_strap"
		die "No se pudo descargar strap.sh de BlackArch"
	fi

	# SHA-256 oficial publicado en https://www.blackarch.org/downloads.html.
	local strap_sha256="dc0737cc75d64d03e9ec2212f989f17cdcf0162c2db5980e256093e293abfb8b"
	if ! printf '%s  %s\n' "$strap_sha256" "$tmp_strap" | sha256sum -c --status; then
		rm -f "$tmp_strap"
		die "Cambio strap.sh de BlackArch; revisa la nueva version antes de actualizar su SHA-256"
	fi

	# El strap verificado sincroniza y luego pregunta si se actualiza. Sustituir
	# ese bloque por una actualizacion completa que aborte ante cualquier fallo.
	sed -i \
		-e '/^  if pacman_update; then$/,/^  fi$/c\  pacman -Syu --noconfirm || err "Full system upgrade failed"' \
		-e 's/^  pacman -S --noconfirm blackarch-mirrorlist$/  pacman -S --noconfirm blackarch-mirrorlist || err "Mirrorlist installation failed"/' \
		"$tmp_strap"
	grep -Fxq '  pacman -Syu --noconfirm || err "Full system upgrade failed"' "$tmp_strap" ||
		die "La adaptacion de strap.sh requiere revision"
	chmod +x "$tmp_strap"
	if ! bash "$tmp_strap"; then
		rm -f "$tmp_strap"
		die "Fallo ejecutando strap.sh de BlackArch"
	fi

	rm -f "$tmp_strap"

	repos="$(pacman-conf --repo-list)"
	grep -Fxq blackarch <<< "$repos" || die "BlackArch no quedo configurado en pacman"
	pacman -Qq blackarch-keyring blackarch-mirrorlist >/dev/null ||
		die "Falta el llavero o mirrorlist de BlackArch"
	if [[ ! -f /etc/pacman.d/blackarch-mirrorlist ]]; then
		die "BlackArch no quedo configurado: falta /etc/pacman.d/blackarch-mirrorlist"
	fi
}

setup_nipe() {
	log "Configurando nipe (instalacion desde BlackArch + Status.pm propio)"

	# nipe no esta en repos oficiales ni AUR; viene del repo BlackArch.
	if ! pacman -Qq nipe >/dev/null 2>&1; then
		pacman -S --noconfirm --needed nipe || warn "No se pudo instalar nipe desde los repos (¿BlackArch configurado?)"
	else
		log "nipe ya esta instalado"
	fi

	local src="${OVERLAYS_DIR}/home/.config/nipe/Status.pm"
	local dst_dir="/usr/share/nipe/lib/Nipe/Utils"
	local dst="${dst_dir}/Status.pm"

	if [[ ! -f "$src" ]]; then
		warn "No existe el overlay de Status.pm en ${src}; se omite"
		return 0
	fi

	if [[ ! -d "$dst_dir" ]]; then
		warn "No existe ${dst_dir}; nipe no quedo instalado donde se espera, se omite Status.pm"
		return 0
	fi

	cp -f --no-preserve=ownership "$src" "$dst"
	log "Status.pm de nipe colocado en ${dst}"
}

read_pkg_list() {
	local file="$1"
	grep -Ev '^[[:space:]]*(#|$)' "$file" || true
}

package_failed() {
	local pkg="$1" message="$2" required
	for required in "${REQUIRED_OFFICIAL_PACKAGES[@]}" "${REQUIRED_AUR_PACKAGES[@]}"; do
		[[ "$pkg" != "$required" ]] || die "$message (paquete esencial)"
	done
	warn "$message"
}

verify_required_packages() {
	local pkg
	for pkg in "$@"; do
		pacman -Qq "$pkg" >/dev/null || die "Falta instalar el paquete esencial $pkg"
	done
}

install_official_packages() {
	log "Instalando paquetes oficiales"
	mapfile -t pkgs < <(read_pkg_list "$OFFICIAL_LIST")

	if (( ${#pkgs[@]} == 0 )); then
		die "Lista oficial vacia"
	fi

	local pkg
	for pkg in "${pkgs[@]}"; do
		if pacman -Si "$pkg" >/dev/null 2>&1; then
			pacman -S --noconfirm --needed "$pkg" || package_failed "$pkg" "Fallo instalando ${pkg}"
		else
			package_failed "$pkg" "Paquete no encontrado en repos actuales: ${pkg}"
		fi
	done
	verify_required_packages "${REQUIRED_OFFICIAL_PACKAGES[@]}"
}

ensure_paru() {
	if command -v paru >/dev/null 2>&1; then
		return 0
	fi

	log "Instalando paru desde AUR"
	pacman -S --noconfirm --needed base-devel git

	sudo -u "$TARGET_USER" bash -lc '
		set -euo pipefail
		cd "$HOME"
		rm -rf paru
		git clone https://aur.archlinux.org/paru.git
		cd paru
		makepkg -si --noconfirm
	'
}

# caelestia-shell depende de 'quickshell-git'. En los repos binarios (CachyOS)
# el unico paquete que provee 'quickshell-git' es noctalia-qs, que esta compilado
# para Qt < 6.12 y rompe Caelestia con el Qt 6.12 del sistema. Si dejamos que paru
# resuelva la dependencia sola, elige noctalia-qs del repo en vez de compilar
# aur/quickshell-git.
#
# Solucion: instalar aur/quickshell-git explicitamente ANTES que caelestia-shell.
# Una vez instalado, satisface el 'Depends On: quickshell-git' y paru ya no busca
# otro proveedor en ningun -S ni -Syu posterior.
install_quickshell_first() {
	log "Instalando aur/quickshell-git antes que caelestia-shell (evita noctalia-qs)"

	local -a args=(-S --needed --sudoloop --aur quickshell-git)
	# Si existe un proveedor conflictivo, dejar que el gestor proponga el
	# reemplazo y compruebe las dependencias antes de retirar noctalia-qs.
	if pacman -Qq noctalia-qs >/dev/null 2>&1; then
		[[ -t 0 ]] || die "noctalia-qs instalado; ejecuta paru -S --aur --needed quickshell-git en una terminal"
		log "Revisa y confirma el reemplazo de noctalia-qs cuando paru lo solicite"
	else
		args+=(--noconfirm)
	fi

	if ! sudo -H -u "$TARGET_USER" paru "${args[@]}"; then
		die "Fallo instalando aur/quickshell-git"
	fi
	verify_required_packages quickshell-git
}

# El proveedor ftxui-git de CachyOS se ha distribuido con bibliotecas estaticas
# sin simbolos utilizables. Instalar el paquete estable de AUR primero evita que
# paru lo seleccione como dependencia de caelestia-cli.
install_ftxui_first() {
	log "Instalando aur/ftxui antes que caelestia-cli (evita ftxui-git)"
	local -a args=(-S --needed --sudoloop --aur ftxui)
	if pacman -Qq ftxui-git >/dev/null 2>&1; then
		[[ -t 0 ]] || die "ftxui-git instalado; ejecuta paru -S --aur --needed ftxui en una terminal"
		log "Revisa y confirma el reemplazo de ftxui-git cuando paru lo solicite"
	else
		args+=(--noconfirm)
	fi
	if ! sudo -H -u "$TARGET_USER" paru "${args[@]}"; then
		die "Fallo instalando aur/ftxui"
	fi
	[[ "$(pacman -Qq ftxui 2>/dev/null)" == ftxui ]] || die "No quedo instalado el paquete estable ftxui"
	if pacman -Qq ftxui-git >/dev/null 2>&1; then
		die "ftxui-git sigue instalado; revisa el proveedor de FTXUI"
	fi
}

install_noctalia_guard() {
	install -DT -o root -g root -m 0644 \
		"$OVERLAYS_DIR/etc/pacman.d/hooks/block-noctalia-qs.hook" \
		/etc/pacman.d/hooks/block-noctalia-qs.hook
}

install_ftxui_guard() {
	install -DT -o root -g root -m 0644 \
		"$OVERLAYS_DIR/etc/pacman.d/hooks/block-ftxui-git.hook" \
		/etc/pacman.d/hooks/block-ftxui-git.hook
}

install_aur_packages() {
	[[ -f "$AUR_LIST" ]] || die "No existe ${AUR_LIST}"

	log "Instalando paquetes AUR"
	ensure_paru

	install_quickshell_first
	install_ftxui_first

	mapfile -t aur_pkgs < <(read_pkg_list "$AUR_LIST")
	if (( ${#aur_pkgs[@]} == 0 )); then
		die "Lista AUR vacia"
	fi

	# Instalacion en serie: un paquete por iteracion para que el fallo de uno
	# no aborte la instalacion de los demas (paru en una sola llamada corta
	# todo el batch ante el primer error).
	local pkg
	for pkg in "${aur_pkgs[@]}"; do
		[[ "$pkg" != quickshell-git && "$pkg" != ftxui ]] || continue
		if ! sudo -u "$TARGET_USER" AUR_PKG="$pkg" bash -lc '
			set -euo pipefail
			paru -S --noconfirm --needed --sudoloop "$AUR_PKG"
		'; then
			package_failed "$pkg" "Fallo instalando paquete AUR: ${pkg}"
		fi
	done
	verify_required_packages "${REQUIRED_AUR_PACKAGES[@]}"
}

verify_desktop() {
	sudo -H -u "$TARGET_USER" qs --version || die "QuickShell no arranca (revisa Qt)"
	sudo -H -u "$TARGET_USER" Hyprland --version || die "Hyprland no arranca"
	[[ -s /usr/share/sddm/themes/caelestia/Main.qml && -s /usr/share/sddm/themes/caelestia/theme.conf ]] ||
		die "Tema Caelestia de SDDM incompleto"
}

apply_overlays() {
	local home_dst="${TARGET_HOME}"

	log "Aplicando overlays de binarios"
	if [[ -d "${OVERLAYS_DIR}/bin" ]]; then
		mkdir -p /usr/local/bin
		local src
		for src in "${OVERLAYS_DIR}"/bin/*; do
			[[ -f "$src" && ! -L "$src" ]] || die "Binario de overlay invalido: $src"
			install -T -o root -g root -m 0755 "$src" "/usr/local/bin/${src##*/}"
		done
	fi

	log "Aplicando overlays de HOME"
	if [[ -d "${OVERLAYS_DIR}/home" ]]; then
		# Copia HOME completo (incluye .config/hypr, que ahora vive en su ruta
		# estandar ~/.config/hypr en lugar de dentro de Caelestia).
		(
			cd "${OVERLAYS_DIR}/home"
			tar --exclude='./.local/share/applications/net.code-industry.masterpdfeditor5.desktop' -cf - .
		) | (
			sudo -H -u "${TARGET_USER}" tar -xf - -C "$home_dst" \
				--no-same-owner --no-same-permissions --no-overwrite-dir
		)
	fi

	log "Aplicando overlays de SDDM"
	if [[ -f "${OVERLAYS_DIR}/etc/sddm/sddm.conf" ]]; then
		cp -f --no-preserve=ownership "${OVERLAYS_DIR}/etc/sddm/sddm.conf" /etc/sddm.conf
	fi
}

setup_quickshell() {
	log "Aplicando overlays de quickshell (Caelestia) via clst.sh"

	local clst="${REPO_DIR}/clst.sh"
	[[ -f "$clst" ]] || die "No existe ${clst}"
	bash "$clst" || die "clst.sh fallo aplicando la config de quickshell"
}

get_swap_offset() {
	local fstype
	fstype="$(findmnt -no FSTYPE -T "$SWAP_FILE")"

	case "$fstype" in
		btrfs) btrfs inspect-internal map-swapfile -r "$SWAP_FILE" ;;
		ext4) LC_ALL=C filefrag -v -b"$(getconf PAGESIZE)" "$SWAP_FILE" |
			awk '$1=="0:" && $2 ~ /^0\.\./ {sub(/\.\.$/,"",$4); print $4}' ;;
		*) die "Filesystem de swap no admitido: $fstype" ;;
	esac
}

check_boot() {
	[[ -d /sys/firmware/efi && -s /etc/default/grub && -s /boot/grub/grub.cfg ]] ||
		die "Se requiere GRUB instalado en modo UEFI desde Archinstall"
	if ! mountpoint -q /boot || [[ "$(findmnt -nro FSTYPE -M /boot)" != vfat ]]; then
		die "/boot debe ser la ESP FAT32 montada"
	fi
	grub-script-check /boot/grub/grub.cfg || die "La configuracion existente de GRUB no es valida"

	# Estimar el espacio de los kernels que faltan con las imagenes LTS existentes.
	local kernel missing=0 bytes=0 image free
	for kernel in linux-lts linux-cachyos linux-cachyos-hardened; do
		if [[ ! -s "/boot/vmlinuz-$kernel" || ! -s "/boot/initramfs-$kernel.img" ]]; then
			(( missing += 1 ))
		fi
	done
	for image in /boot/vmlinuz-linux-lts /boot/initramfs-linux-lts*.img; do
		[[ -f "$image" ]] || continue
		(( bytes += $(stat -c %s "$image") ))
	done
	free="$(df -B1 --output=avail /boot | awk 'NR==2 {print $1}')"
	[[ "$free" =~ ^[0-9]+$ ]] || die "No se pudo comprobar el espacio de /boot"
	log "Espacio libre en /boot: $((free / 1024**2)) MiB"
	# Es una estimacion. La instalacion y mkinitcpio comprobaran la escritura real.
	(( free > missing * bytes )) || die "Espacio estimado insuficiente en /boot para los kernels"
}

check_swap() {
	[[ "$SWAP_SIZE_GB" =~ ^[1-9][0-9]{0,3}$ ]] || die "SWAP_SIZE_GB invalido"
	[[ "$SWAP_FILE" =~ ^/[a-zA-Z0-9_./-]+$ && "$(realpath -m "$SWAP_FILE")" == "$SWAP_FILE" &&
		! -L "$SWAP_FILE" ]] || die "SWAP_FILE invalido o enlazado"
	local dir fstype free
	dir="$(dirname "$SWAP_FILE")"
	[[ -d "$dir" ]] || die "No existe el directorio de swap: $dir"
	fstype="$(findmnt -nro FSTYPE -T "$dir")"
	[[ "$fstype" == ext4 || "$fstype" == btrfs ]] || die "Swap requiere ext4 o Btrfs"
	if [[ "$fstype" == btrfs ]]; then
		command -v btrfs >/dev/null || die "Falta btrfs-progs"
	fi
	while [[ "$dir" != / ]]; do
		if [[ "$(stat -c %u "$dir")" != 0 ]] ||
			(( (8#$(stat -c %a "$dir") & 022) != 0 )); then
			die "Directorio de swap inseguro: $dir"
		fi
		dir="$(dirname "$dir")"
	done
	if [[ -e "$SWAP_FILE" ]]; then
		[[ -f "$SWAP_FILE" && "$(stat -c '%u:%a:%h' "$SWAP_FILE")" == 0:600:1 ]] ||
			die "Swap existente con tipo, propietario, permisos o enlaces invalidos"
		[[ "$(blkid -p -s TYPE -o value "$SWAP_FILE")" == swap ]] ||
			die "$SWAP_FILE no es swap; se conserva"
		(( $(stat -c %s "$SWAP_FILE") >= SWAP_SIZE_GB * 1024**3 )) ||
			die "Swap existente menor que SWAP_SIZE_GB"
	else
		free="$(df -B1 --output=avail "$(dirname "$SWAP_FILE")" | awk 'NR==2 {print $1}')"
		(( free > SWAP_SIZE_GB * 1024**3 )) || die "Espacio insuficiente para el swapfile"
	fi
}

configure_resume_hook() {
	local conf=/etc/mkinitcpio.conf file line hook has_systemd=no has_udev=no has_fs=no
	local -a hooks=() updated=()
	for file in /etc/mkinitcpio.conf.d/*.conf; do
		[[ -f "$file" ]] || continue
		if grep -Eq '^[[:space:]]*HOOKS[[:space:]]*\+?=' "$file"; then
			die "Revisa los HOOKS personalizados en $file"
		fi
	done
	line="$(grep -E '^[[:blank:]]*HOOKS[[:blank:]]*\+?=' "$conf")" ||
		die "Faltan HOOKS activos en $conf"
	local pattern='^[[:blank:]]*HOOKS=\(([a-zA-Z0-9_.[:blank:]-]+)\)[[:blank:]]*(#.*)?$'
	[[ "$line" != *$'\n'* && "$line" =~ $pattern ]] ||
		die "No se pudo interpretar HOOKS de mkinitcpio"
	read -ra hooks <<< "${BASH_REMATCH[1]}"
	for hook in "${hooks[@]}"; do
		case "$hook" in
			systemd) has_systemd=yes ;;
			udev) has_udev=yes ;;
			filesystems) has_fs=yes ;;
		esac
	done
	[[ "$has_fs" == yes && ( "$has_systemd" == yes || "$has_udev" == yes ) ]] ||
		die "HOOKS de mkinitcpio incompletos"
	for hook in "${hooks[@]}"; do
		[[ "$hook" != resume ]] || continue
		# systemd ya proporciona reanudacion. El hook resume es para udev.
		if [[ "$hook" == filesystems && "$has_systemd" == no ]]; then
			updated+=(resume)
		fi
		updated+=("$hook")
	done
	sed -i -E "s|^[[:blank:]]*HOOKS=\([^)]*\)|HOOKS=(${updated[*]})|" "$conf"
}

setup_grub() {
	log "Configurando GRUB (theme yorha + desactivar 31_efi_bootnext)"
	check_boot

	if [[ -d "${OVERLAYS_DIR}/boot/grub/themes" ]]; then
		mkdir -p /boot/grub/themes
		cp -rf --no-preserve=ownership "${OVERLAYS_DIR}/boot/grub/themes/." /boot/grub/themes/
	fi

	local theme_path="/boot/grub/themes/yorha/theme.txt"
	if [[ -f "$theme_path" ]]; then
		if [[ ! -f /etc/default/grub ]]; then
			touch /etc/default/grub
		fi
		if grep -q '^GRUB_THEME=' /etc/default/grub; then
			sed -i -E "s|^GRUB_THEME=.*$|GRUB_THEME=\"${theme_path}\"|" /etc/default/grub
		else
			echo "GRUB_THEME=\"${theme_path}\"" >> /etc/default/grub
		fi
	else
		warn "No se encontro ${theme_path}; se omite GRUB_THEME"
	fi

	if [[ -f /etc/grub.d/31_efi_bootnext ]]; then
		chmod -x /etc/grub.d/31_efi_bootnext
	fi
}

configure_apparmor_lsm() {
	local conf=/etc/default/grub key=GRUB_CMDLINE_LINUX_DEFAULT line list
	if grep -Eq '^GRUB_CMDLINE_LINUX(_DEFAULT)?=.*apparmor=0' "$conf"; then
		die "GRUB desactiva AppArmor con apparmor=0; revisa $conf"
	fi
	# Conservar la ubicacion de un lsm= existente.
	if grep -Eq '^GRUB_CMDLINE_LINUX=.*lsm=' "$conf"; then
		if grep -Eq '^GRUB_CMDLINE_LINUX_DEFAULT=.*lsm=' "$conf"; then
			die "Hay dos listas lsm= en GRUB; deja una sola antes de continuar"
		fi
		key=GRUB_CMDLINE_LINUX
	fi
	line=$(sed -n "s/^${key}=//p" "$conf")
	line=${line#\"}; line=${line%\"}
	line=${line#\'}; line=${line%\'}
	list=$(grep -oE '(^|[[:blank:]])lsm=[a-zA-Z0-9_,]+' <<< "$line" | sed 's/.*lsm=//' || true)
	if [[ -z $list ]]; then list=$(cat /sys/kernel/security/lsm); fi
	[[ $list =~ ^[a-zA-Z0-9_]+(,[a-zA-Z0-9_]+)*$ ]] || die "No se pudo interpretar la lista LSM"
	if [[ ",$list," == *,apparmor,* && " $line " == *" lsm=$list "* ]]; then return; fi
	if [[ ",$list," =~ ,(selinux|smack|tomoyo), && ",$list," != *,apparmor,* ]]; then
		die "Ya hay otro LSM principal. Revisa su configuración antes de activar AppArmor."
	fi
	list=$(sed -E 's/(^|,)capability(,|$)/\1/; s/,$//' <<< "$list")
	if [[ ",$list," != *,apparmor,* ]]; then
		if [[ ",$list," == *,bpf,* ]]; then
			list=$(sed -E 's/(^|,)bpf(,|$)/\1apparmor,bpf\2/' <<< "$list")
		else
			list="${list:+$list,}apparmor"
		fi
	fi
	line=$(sed -E 's/(^|[[:blank:]])lsm=[^[:blank:]]+//g' <<< "$line")
	if grep -q "^${key}=" "$conf"; then
		local replacement="${line}${line:+ }lsm=${list}"
		replacement=$(sed 's/[\\&|]/\\&/g' <<< "$replacement")
		sed -i -E "s|^${key}=.*$|${key}=\"$replacement\"|" "$conf"
	else
		printf '%s="lsm=%s"\n' "$key" "$list" >> "$conf"
	fi
}

configure_swap_hibernate() {
	log "Configurando swap e hibernacion"

	check_swap
	local fstype
	fstype="$(findmnt -nro FSTYPE -T "$(dirname "$SWAP_FILE")")"
	if [[ ! -f "$SWAP_FILE" ]]; then
		if [[ "$fstype" == btrfs ]]; then
			btrfs filesystem mkswapfile --size "${SWAP_SIZE_GB}G" "$SWAP_FILE"
			chmod 600 "$SWAP_FILE"
		else
			(umask 077; dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$((SWAP_SIZE_GB * 1024))" conv=excl,fsync status=progress)
			mkswap "$SWAP_FILE"
		fi
		check_swap
	fi

	if ! swapon --show=NAME --noheadings --raw | grep -Fx "$SWAP_FILE" >/dev/null; then
		swapon "$SWAP_FILE" || die "No se pudo activar $SWAP_FILE"
	fi
	swapon --show=NAME --noheadings --raw | grep -Fx "$SWAP_FILE" >/dev/null ||
		die "$SWAP_FILE no esta activo"
	# Archinstall configura zram. Mantener su prioridad por encima del disco.
	if ! swapon --show=NAME,PRIO --noheadings --raw |
		awk -v file="$SWAP_FILE" '$1==file {disk=$2; d=1} $1=="/dev/zram0" {ram=$2; z=1} END {exit !(d && z && ram>disk)}'; then
		warn "Comprueba que zram0 tenga prioridad mayor que el swap en disco (swapon --show)"
	fi
	if awk -v file="$SWAP_FILE" '$1==file {found=1} END {exit !found}' /etc/fstab; then
		awk -v file="$SWAP_FILE" '
			$1==file {count++; if ($3!="swap" || $4 ~ /(^|,)noauto(,|$)/) bad=1}
			END {exit !(count==1 && !bad)}' /etc/fstab ||
			die "Entrada de swap conflictiva en /etc/fstab"
	else
		printf '%s none swap defaults 0 0\n' "$SWAP_FILE" >> /etc/fstab
	fi
	systemctl daemon-reload

	local resume_uuid resume_offset
	resume_uuid="$(findmnt -no UUID -T "$SWAP_FILE")"
	resume_offset="$(get_swap_offset)"

	[[ -n "$resume_uuid" ]] || die "No se pudo calcular UUID de resume"
	[[ "$resume_offset" =~ ^[1-9][0-9]*$ ]] || die "No se pudo calcular resume_offset"

	if [[ ! -f /etc/default/grub ]]; then
		touch /etc/default/grub
	fi

	local current_cmdline cleaned_cmdline new_cmdline
	current_cmdline="$(awk -F= '/^GRUB_CMDLINE_LINUX_DEFAULT=/{sub(/^GRUB_CMDLINE_LINUX_DEFAULT=/,""); print; exit}' /etc/default/grub || true)"
	# Quita comillas simples/dobles externas si existen.
	current_cmdline="${current_cmdline#\"}"
	current_cmdline="${current_cmdline%\"}"
	current_cmdline="${current_cmdline#\'}"
	current_cmdline="${current_cmdline%\'}"

	cleaned_cmdline="$(printf '%s' "$current_cmdline" | sed -E 's/(^|[[:space:]])resume=[^[:space:]]+//g; s/(^|[[:space:]])resume_offset=[^[:space:]]+//g; s/[[:space:]]+/ /g; s/^ //; s/ $//')"
	if [[ -n "$cleaned_cmdline" ]]; then
		new_cmdline="${cleaned_cmdline} resume=UUID=${resume_uuid} resume_offset=${resume_offset}"
	else
		new_cmdline="resume=UUID=${resume_uuid} resume_offset=${resume_offset}"
	fi

	if grep -q '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub; then
		sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*$|GRUB_CMDLINE_LINUX_DEFAULT=\"${new_cmdline}\"|" /etc/default/grub
	else
		echo "GRUB_CMDLINE_LINUX_DEFAULT=\"${new_cmdline}\"" >> /etc/default/grub
	fi

	configure_resume_hook
	configure_apparmor_lsm
	mkinitcpio -P || die "mkinitcpio fallo; revisa antes de reiniciar"
	local kernel grub_cfg
	grub_cfg="$(mktemp /boot/grub/grub.cfg.bootstrap.XXXXXXXX)"
	grub-mkconfig -o "$grub_cfg" || die "grub-mkconfig fallo; se conserva grub.cfg anterior"
	grub-script-check "$grub_cfg" || die "Nueva configuracion de GRUB invalida"
	for kernel in linux-lts linux-cachyos linux-cachyos-hardened; do
		[[ -s "/boot/vmlinuz-$kernel" && -s "/boot/initramfs-$kernel.img" ]] ||
			die "Falta kernel o initramfs de $kernel"
		awk -v kernel="/vmlinuz-$kernel" -v uuid="resume=UUID=$resume_uuid" -v offset="resume_offset=$resume_offset" '
			$1 ~ /^linux(efi)?$/ && $2 ~ (kernel "$") {
				u=o=aa=0
				for (i=3; i<=NF; i++) {
					if ($i==uuid) u=1
					if ($i==offset) o=1
					if ($i ~ /^lsm=/ && ("," substr($i,5) ",") ~ /,apparmor,/) aa=1
				}
				if (u && o && aa) ok=1
			}
			END {exit !ok}' "$grub_cfg" || die "Falta entrada con resume y AppArmor para $kernel"
	done
	mv -fT -- "$grub_cfg" /boot/grub/grub.cfg
}

setup_dns() {
	log "Configurando DNS estatico (NetworkManager dns=none + resolv.conf)"

	# NetworkManager no debe gestionar resolv.conf; usamos uno estatico.
	local nm_src_dir="${OVERLAYS_DIR}/etc/NetworkManager/conf.d"
	if [[ -d "$nm_src_dir" ]]; then
		mkdir -p /etc/NetworkManager/conf.d
		cp -rf --no-preserve=ownership "${nm_src_dir}/." /etc/NetworkManager/conf.d/
	fi

	# resolv.conf estatico (1.1.1.1 / 8.8.8.8). Si existe como symlink
	# (p. ej. hacia systemd-resolved), lo reemplazamos por el archivo real.
	if [[ -f "${OVERLAYS_DIR}/etc/resolv.conf" ]]; then
		[[ -L /etc/resolv.conf ]] && rm -f /etc/resolv.conf
		cp -f --no-preserve=ownership "${OVERLAYS_DIR}/etc/resolv.conf" /etc/resolv.conf
	fi
}

enable_services() {
	log "Habilitando servicios base"
	systemctl enable sddm || die "No se pudo habilitar sddm"
	systemctl enable bluetooth || warn "No se pudo habilitar bluetooth"

	# UFW: 'systemctl enable ufw' NO aplica reglas por si solo; UFW guarda su
	# estado (ENABLED=yes + politicas) via su propio comando. Por eso fijamos
	# aqui la politica por defecto y lo activamos explicitamente, para que un
	# sistema recien instalado quede con firewall real y no con los defaults.
	if command -v ufw >/dev/null 2>&1; then
		# Deny entrante, permite saliente: postura estandar de escritorio sin
		# servicios expuestos (este equipo no corre sshd ni servidores).
		# Conservar reglas locales. La VM usa SLIRP y túneles en loopback.
		ufw default deny incoming || die "ufw: no se pudo fijar deny incoming"
		ufw default allow outgoing || die "ufw: no se pudo fijar allow outgoing"
		ufw --force enable || die "ufw: no se pudo activar"
		systemctl enable --now ufw || die "No se pudo habilitar ufw"
	else
		die "ufw no instalado; falta el firewall"
	fi

	# NetworkManager-wait-online queda enabled por preset al instalar networkmanager
	# y bloquea la critical-chain del arranque grafico: tras poner la contrasena en
	# SDDM, la sesion queda en negro hasta que vence su timeout. Lo deshabilitamos.
	systemctl disable NetworkManager-wait-online.service >/dev/null 2>&1 || true
}

verify_services() {
	systemctl is-enabled --quiet sddm || die "SDDM no quedo habilitado"
	if ! systemctl is-enabled --quiet ufw || ! systemctl is-active --quiet ufw; then
		die "UFW no quedo habilitado y activo"
	fi
	local status
	status="$(LC_ALL=C ufw status verbose)"
	grep -Fxq 'Status: active' <<< "$status" || die "El firewall UFW no esta activo"
	grep -q '^Default: deny (incoming), allow (outgoing)' <<< "$status" ||
		die "Las politicas efectivas de UFW no coinciden con las configuradas"
}

setup_security_baseline() {
	log "Generando baselines de seguridad (aide + clamav + lynis)"
	(umask 022; printf '%s\n' "$TARGET_USER" > /etc/bootstrap-scan-user)
	install -m 0644 "$OVERLAYS_DIR"/etc/systemd/system/security-notify.{service,timer} /etc/systemd/system/
	systemctl daemon-reload
	systemctl enable --now security-notify.timer

	# Las units y scripts de escaneo asumen /usr/local/bin/security-notify y los
	# *-run ya desplegados; eso lo hace apply_overlays (corre antes que esta
	# funcion en main). Aqui solo instalamos config, units y arrancamos timers.

	# Limpieza de la generacion anterior (rkhunter + chkrootkit). Si se reaplica
	# el bootstrap sobre un sistema que los tenia, retiramos sus restos para que
	# no queden timers apuntando a binarios/scripts inexistentes.
	local stale_unit
	for stale_unit in rkhunter-check rkhunter-scan chkrootkit-scan; do
		if [[ -f "/etc/systemd/system/${stale_unit}.timer" || -f "/etc/systemd/system/${stale_unit}.service" ]]; then
			systemctl disable --now "${stale_unit}.timer" >/dev/null 2>&1 || true
			rm -f "/etc/systemd/system/${stale_unit}.service" "/etc/systemd/system/${stale_unit}.timer"
		fi
	done
	rm -f /usr/local/bin/rkhunter-check-run /usr/local/bin/rkhunter-scan-run /usr/local/bin/chkrootkit-scan-run
	rm -f /etc/rkhunter.conf.local
	rm -f /etc/pacman.d/hooks/rkhunter.hook
	rm -rf /var/lib/rkhunter
	systemctl daemon-reload

	# --- aide (integridad de archivos / FIM) ---
	if command -v aide >/dev/null 2>&1; then
		mkdir -p /var/log/aide

		# Timer de chequeo diario (solo compara y notifica, no toca el baseline).
		local ad_svc="${OVERLAYS_DIR}/etc/systemd/system/aide-check.service"
		local ad_timer="${OVERLAYS_DIR}/etc/systemd/system/aide-check.timer"
		if [[ -f "$ad_svc" && -f "$ad_timer" ]]; then
			cp -f --no-preserve=ownership "$ad_svc" /etc/systemd/system/aide-check.service
			cp -f --no-preserve=ownership "$ad_timer" /etc/systemd/system/aide-check.timer
			systemctl daemon-reload
			systemctl enable --now aide-check.timer || die "No se pudo habilitar aide-check.timer"
			systemctl is-active --quiet aide-check.timer || die "aide-check.timer inactivo"
		else
			die "Faltan units de aide-check en overlays"
		fi

		# Si el paquete de Arch dejo su propio aidecheck.* habilitado, lo
		# desactivamos: hace 'aide --check' crudo sin notificacion ni logica.
		if systemctl list-unit-files aidecheck.timer >/dev/null 2>&1; then
			systemctl disable --now aidecheck.timer aidecheck.service >/dev/null 2>&1 || true
		fi
	else
		die "aide no instalado; falta la comprobacion de integridad"
	fi

	# --- clamav ---
	if command -v freshclam >/dev/null 2>&1; then
		sudo -H -u "$TARGET_USER" mkdir -p -- "$TARGET_HOME/Downloads"
		log "clamav: descargando firmas iniciales (freshclam)"
		# El servicio freshclam toma un lock; detenerlo para la descarga manual.
		systemctl stop clamav-freshclam.service >/dev/null 2>&1 || true
		freshclam >/dev/null 2>&1 || warn "freshclam fallo descargando firmas"
		# Habilita la actualizacion automatica de firmas.
		systemctl enable --now clamav-freshclam.service >/dev/null 2>&1 || warn "No se pudo habilitar clamav-freshclam"

		# Escaneo diario de zonas de riesgo (clamscan puntual, sin daemon).
		local cv_svc="${OVERLAYS_DIR}/etc/systemd/system/clamav-scan.service"
		local cv_timer="${OVERLAYS_DIR}/etc/systemd/system/clamav-scan.timer"
		if [[ -f "$cv_svc" && -f "$cv_timer" ]]; then
			cp -f --no-preserve=ownership "$cv_svc" /etc/systemd/system/clamav-scan.service
			cp -f --no-preserve=ownership "$cv_timer" /etc/systemd/system/clamav-scan.timer
			systemctl daemon-reload
			systemctl enable --now clamav-scan.timer >/dev/null 2>&1 || warn "No se pudo habilitar clamav-scan.timer"
		else
			warn "Faltan units de clamav-scan en overlays; se omite el timer"
		fi
	else
		warn "clamav/freshclam no instalado; se omite"
	fi

	# --- lynis ---
	# Auditoria de hardening (no detecta malware; recomienda endurecer config).
	# Semanal, sin notificacion: el informe se lee en /var/log/lynis-report.dat.
	if command -v lynis >/dev/null 2>&1; then
		local ly_svc="${OVERLAYS_DIR}/etc/systemd/system/lynis-audit.service"
		local ly_timer="${OVERLAYS_DIR}/etc/systemd/system/lynis-audit.timer"
		if [[ -f "$ly_svc" && -f "$ly_timer" ]]; then
			cp -f --no-preserve=ownership "$ly_svc" /etc/systemd/system/lynis-audit.service
			cp -f --no-preserve=ownership "$ly_timer" /etc/systemd/system/lynis-audit.timer
			systemctl daemon-reload
			systemctl enable --now lynis-audit.timer >/dev/null 2>&1 || warn "No se pudo habilitar lynis-audit.timer"
		else
			warn "Faltan units de lynis-audit en overlays; se omite el timer"
		fi
	else
		warn "lynis no instalado; se omite"
	fi
}

setup_sddm_sync() {
	# El template de SDDM (~/.config/caelestia/templates/sddm-theme.conf) ya se
	# copia como overlay de HOME en apply_overlays. Aqui aplicamos ese config al
	# tema de login ejecutando el sync.sh que instala caelestia-sddm, igual que
	# documenta el proyecto (ItsABigIgloo/caelestia-sddm). sync.sh usa SUDO_USER
	# para resolver el usuario real, por eso se corre tal cual (root con SUDO_USER
	# ya presente en el entorno del bootstrap).
	local sync="/usr/share/sddm/themes/caelestia/scripts/sync.sh"
	if [[ ! -x "$sync" ]]; then
		warn "No existe ${sync}; se omite sync de SDDM (¿caelestia-sddm instalado?)"
		return 0
	fi

	# --- Posthook: sync automatico en cada cambio de wallpaper/esquema --------
	# El cli.json (overlay de HOME) ya define el postHook que corre
	# 'sudo sync.sh --posthook'. Para que no se cuelgue pidiendo contrasena,
	# instalamos un sudoers drop-in acotado al binario con --posthook. El archivo del
	# overlay trae __TARGET_USER__ como placeholder; aqui lo sustituimos por el
	# usuario real y validamos con 'visudo -c' ANTES de colocarlo (un sudoers
	# roto puede inutilizar sudo en todo el sistema).
	local sudoers_src="${OVERLAYS_DIR}/etc/sudoers.d/caelestia-sddm-sync"
	local sudoers_dst="/etc/sudoers.d/caelestia-sddm-sync"
	if [[ -f "$sudoers_src" ]]; then
		local tmp_sudoers
		tmp_sudoers="$(mktemp)"
		sed "s/__TARGET_USER__/${TARGET_USER}/g" "$sudoers_src" > "$tmp_sudoers"
		if visudo -cf "$tmp_sudoers" >/dev/null 2>&1; then
			install -o root -g root -m 0440 "$tmp_sudoers" "$sudoers_dst"
			log "sudoers de SDDM instalado para sync.sh --posthook"
		else
			warn "El sudoers de caelestia-sddm no valido (visudo -c); NO se instala"
		fi
		rm -f "$tmp_sudoers"
	else
		warn "No existe el sudoers de caelestia-sddm en overlays; posthook pedira contrasena"
	fi

	# Sync inmediato una vez (deja el login al dia ya, sin esperar un cambio de
	# wallpaper). De aqui en adelante el posthook lo mantiene automatico.
	log "Sincronizando tema de SDDM (caelestia sync.sh)"
	SUDO_USER="${TARGET_USER}" bash "$sync" >/dev/null 2>&1 \
		|| warn "sync.sh de SDDM devolvio avisos (revisar login tras reiniciar)"
}

setup_sysctl_hardening() {
	log "Aplicando hardening de kernel via sysctl"

	local src="${OVERLAYS_DIR}/etc/sysctl.d/99-hardening.conf"
	if [[ ! -f "$src" ]]; then
		warn "No existe 99-hardening.conf en overlays; se omite"
		return 0
	fi

	cp -f --no-preserve=ownership "$src" /etc/sysctl.d/99-hardening.conf
	chmod 644 /etc/sysctl.d/99-hardening.conf

	# Aplica ya, sin esperar al reinicio. --system relee todos los sysctl.d.
	# No abortamos si una clave no existe en este kernel (p. ej. modulos no
	# compilados): sysctl avisa pero seguimos.
	sysctl --system >/dev/null 2>&1 || warn "sysctl --system reporto avisos (revisa claves no soportadas)"
	log "sysctl: hardening aplicado (se mantiene en cada arranque)"
}

setup_firejail() {
	log "Configurando Firejail para Master PDF Editor"
	if [[ ! -x /opt/master-pdf-editor-5/masterpdfeditor5 ||
		! -f /etc/firejail/masterpdfeditor5.profile ]] || ! command -v firejail >/dev/null; then
		warn "Falta Master PDF Editor, Firejail o su perfil; se omite el lanzador"
		return
	fi
	if ! sudo -H -u "$TARGET_USER" firejail --quiet --profile=masterpdfeditor5 /usr/bin/true; then
		warn "No se pudo usar el perfil Firejail de Master PDF; se omite su lanzador"
		return
	fi
	local rel=.local/share/applications/net.code-industry.masterpdfeditor5.desktop
	sudo -H -u "$TARGET_USER" install -DT -m 0644 "$OVERLAYS_DIR/home/$rel" "$TARGET_HOME/$rel"
	log "Master PDF usara Firejail al abrirse desde su lanzador"
}

setup_apparmor() {
	log "Configurando AppArmor y el notificador"
	# curl consulta known_hosts incluso para HTTPS; permitir solo este archivo
	# mantiene protegidas las claves y conserva la verificacion de SCP/SFTP.
	local curl_local=/etc/apparmor.d/local/curl
	local curl_include='include <local/curl-known-hosts.bootstrap>'
	[[ ! -L "$curl_local" ]] || die "El archivo $curl_local es un enlace simbólico"
	install -D -m 0644 "$OVERLAYS_DIR/etc/apparmor.d/local/curl-known-hosts.bootstrap" /etc/apparmor.d/local/curl-known-hosts.bootstrap
	if ! grep -Fxq -- "$curl_include" "$curl_local" 2>/dev/null; then
		printf '\n%s\n' "$curl_include" >> "$curl_local"
	fi
	apparmor_parser -Q -K /etc/apparmor.d || die "Hay perfiles AppArmor invalidos"
	install -m 0644 "$OVERLAYS_DIR/etc/systemd/system/apparmor-notify.service" /etc/systemd/system/
	systemctl daemon-reload
	systemctl enable apparmor.service apparmor-notify.service
	if aa-status --enabled; then
		systemctl reload-or-restart apparmor.service
		local profiles processes
		profiles=$(aa-status --show=profiles --filter.mode=enforce --count)
		processes=$(aa-status --show=processes --filter.mode=enforce --count)
		(( profiles > 0 )) || die "AppArmor no cargo perfiles en enforce"
		log "AppArmor en enforce. Perfiles: $profiles. Procesos: $processes"
		systemctl restart apparmor-notify.service
	else
		log "AppArmor habilitado para el siguiente arranque. Comprueba sudo aa-status al reiniciar."
	fi
}

setup_docker_vm() {
	# Arch empaqueta cliente y motor juntos. No iniciar el motor local.
	if systemctl is-active --quiet docker.service || systemctl is-enabled --quiet docker.socket; then
		warn "Docker local ya configurado. No se detienen contenedores existentes."
	fi
	sudo -H -u "$TARGET_USER" mkdir -p -- "$TARGET_HOME/Projects"
	getent group libvirt >/dev/null || groupadd -r libvirt
	getent group input >/dev/null || groupadd -r input
	usermod -aG libvirt,input "$TARGET_USER" || die "No se pudieron configurar los grupos libvirt e input"
	# La conexión de sistema de virt-manager se activa mediante el socket de libvirt.
	systemctl enable --now libvirtd.socket || die "No se pudo habilitar el socket de libvirt"
	log "Docker VM: ejecutar docker-vm start como $TARGET_USER tras iniciar sesión"
}

disable_old_aide_hook() {
	local hook=/etc/pacman.d/hooks/aide.hook
	[[ -f "$hook" ]] || return 0
	# Solo migrar la version anterior de este repo.
	if [[ "$(sha256sum < "$hook")" == "671eeced671f07833e88a986905bbb0fbcfe23a9add6cac9f881b21eccf9a860  -" ]]; then
		mv --backup=numbered "$hook" "$hook.disabled"
	else
		die "Hook de AIDE personalizado en $hook. Revisalo antes de instalar paquetes."
	fi
}

init_aide_before_aur() {
	local db=/var/lib/aide/aide.db.gz
	if [[ -e "$db" ]]; then
		[[ -s "$db" && ! -L "$db" ]] || die "Base de AIDE invalida. Recupera la copia de confianza."
		gzip -t "$db" || die "Base de AIDE ilegible"
		aide --config /etc/aide.conf --list >/dev/null || die "No se pudo leer la base AIDE"
		log "AIDE: conservando la base existente"
		return
	fi
	command -v aide >/dev/null || die "Falta AIDE antes de instalar el AUR"
	[[ ! -e "$db.previous" ]] || die "Falta la referencia activa de AIDE; recupera una copia de confianza"
	local conf="$OVERLAYS_DIR/etc/aide.conf"
	aide --config "$conf" --config-check
	install -T -o root -g root -m 0600 "$conf" /etc/aide.conf
	log "AIDE: creando la primera referencia antes del AUR"
	bash "$OVERLAYS_DIR/bin/aide-init"
	[[ -s "$db" ]] || die "AIDE no genero la referencia inicial"
}

main() {
	trap 'finish "$?"' EXIT
	trap 'printf "[x] Error en %s, linea %s\n" "$STEP" "$LINENO" >&2' ERR
	case "$#:${1:-}" in
		0:) ;;
		1:--check) CHECK_ONLY=yes ;;
		*) die "Uso: sudo bash bootstrap.sh [--check]" ;;
	esac
	run_step require_root
	run_step require_system
	run_step require_files
	run_step require_target_user
	run_step check_boot
	run_step check_swap
	sudo -H -u "$TARGET_USER" test -w "$TARGET_HOME" || die "El usuario no puede escribir en su HOME."
	sudo -H -u "$TARGET_USER" test -r "$REPO_DIR/bootstrap.sh" || die "El usuario no puede leer el repositorio."
	if [[ "$CHECK_ONLY" == yes ]]; then return 0; fi
	run_step disable_old_aide_hook
	run_step install_repo_prerequisites
	run_step setup_git_global
	run_step setup_oh_my_bash
	run_step setup_cachyos_repo
	run_step setup_blackarch_repo
	run_step install_cachyos_kernels
	run_step setup_nipe
	run_step install_official_packages
	run_step install_noctalia_guard
	run_step install_ftxui_guard
	run_step init_aide_before_aur
	run_step install_aur_packages
	run_step verify_desktop
	run_step apply_overlays
	run_step setup_quickshell
	run_step setup_sddm_sync
	run_step setup_nvim_tmux
	run_step setup_security_baseline
	run_step setup_dns
	run_step setup_grub
	run_step configure_swap_hibernate
	run_step enable_services
	run_step setup_sysctl_hardening
	run_step setup_firejail
	run_step setup_apparmor
	run_step setup_docker_vm
	run_step verify_services
	STEP="acciones manuales"

	log "Tras docker-vm start: http://localhost:9000 (crea el administrador en el primer acceso)"

	printf '\n'
	printf '========================================================================\n'
	printf '  ACCIONES MANUALES PENDIENTES\n'
	printf '========================================================================\n'
	printf '\n'
	printf '  [1] Ejecuta bash post-bootstrap.sh como tu usuario para preparar SSH y OneDrive.\n'
	printf '\n'
	printf '  [2] Instala el driver de huella manualmente (colisiona con libfprint\n'
	printf '      y hay que confirmar el reemplazo a mano):\n'
	printf '\n'
	printf '          paru -S libfprint-2-tod1-elan\n'
	printf '\n'
	printf '========================================================================\n'
}

main "$@"
