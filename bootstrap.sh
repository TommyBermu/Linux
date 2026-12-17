#!/usr/bin/env bash
set -Eeuo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OVERLAYS_DIR="${REPO_DIR}/overlays"
OFFICIAL_LIST="${REPO_DIR}/paquetes-oficiales.txt"
AUR_LIST="${REPO_DIR}/paquetes-aur.txt"

TARGET_USER="${SUDO_USER:-$(whoami)}"
TARGET_HOME="$(getent passwd "${TARGET_USER}" | cut -d: -f6)"
SWAP_SIZE_GB="${SWAP_SIZE_GB:-16}"
SWAP_FILE="${SWAP_FILE:-/swapfile}"

log() {
	printf '[*] %s\n' "$*"
}

warn() {
	printf '[!] %s\n' "$*" >&2
}

die() {
	printf '[x] %s\n' "$*" >&2
	exit 1
}

require_root() {
	if [[ $EUID -ne 0 ]]; then
		die "Ejecuta con sudo: sudo ${REPO_DIR}/bootstrap.sh"
	fi
}

require_files() {
	[[ -d "$OVERLAYS_DIR" ]] || die "No existe overlays en ${OVERLAYS_DIR}"
	[[ -f "$OFFICIAL_LIST" ]] || die "No existe ${OFFICIAL_LIST}"
	[[ -f "$AUR_LIST" ]] || warn "No existe ${AUR_LIST}; se omitira AUR"
}

require_target_user() {
	[[ -n "${TARGET_USER}" ]] || die "No se pudo detectar usuario objetivo"
	id "${TARGET_USER}" >/dev/null 2>&1 || die "No existe el usuario ${TARGET_USER}"
	[[ -n "${TARGET_HOME}" ]] || die "No se pudo detectar HOME para ${TARGET_USER}"
	[[ -d "${TARGET_HOME}" ]] || die "No existe HOME de ${TARGET_USER}: ${TARGET_HOME}"
}

setup_ssh_key() {
	local ssh_dir="${TARGET_HOME}/.ssh"
	local key_file="${ssh_dir}/id_ed25519"

	log "Configurando clave SSH para ${TARGET_USER}"
	pacman -S --noconfirm --needed openssh || true

	sudo -u "${TARGET_USER}" mkdir -p "${ssh_dir}"
	chmod 700 "${ssh_dir}"

	if [[ ! -f "${key_file}" ]]; then
		local host
		host="$(cat /etc/hostname 2>/dev/null)"
		[[ -z "$host" ]] && host="$(hostname 2>/dev/null || uname -n)"
		# Se crea SIN passphrase (-N "") a proposito: el bootstrap es desatendido
		# y pedir passphrase aqui lo bloquearia (ademas ssh-keygen no siempre
		# hereda stdin a traves de 'sudo -u'). La passphrase se añade despues a
		# mano con 'ssh-keygen -p' (ver ACCIONES MANUALES PENDIENTES al final).
		sudo -u "${TARGET_USER}" ssh-keygen -t ed25519 -C "${TARGET_USER}@${host}" -f "${key_file}" -N ""
	else
		log "Ya existe ${key_file}; se reutiliza"
	fi

	if ! sudo -u "${TARGET_USER}" grep -q '^github\.com ' "${ssh_dir}/known_hosts" 2>/dev/null; then
		sudo -u "${TARGET_USER}" bash -c "ssh-keyscan -t ed25519 github.com >> '${ssh_dir}/known_hosts' 2>/dev/null" || true
	fi

	chown -R "${TARGET_USER}:${TARGET_USER}" "${ssh_dir}"
	chmod 600 "${key_file}"
	chmod 644 "${key_file}.pub"
	[[ -f "${ssh_dir}/known_hosts" ]] && chmod 644 "${ssh_dir}/known_hosts"
}

setup_git_global() {
	log "Configurando git global: rama por defecto main"
	sudo -u "${TARGET_USER}" git config --global init.defaultBranch main
}

setup_oh_my_bash() {
	local omb_dir="${TARGET_HOME}/.config/oh-my-bash"

	log "Configurando oh-my-bash en .config/oh-my-bash"
	pacman -S --noconfirm --needed git || true
	sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.config"

	if [[ ! -d "${omb_dir}/.git" ]]; then
		rm -rf "${omb_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/ohmybash/oh-my-bash.git "${omb_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${omb_dir}" pull --ff-only || true
	fi

    cp -f "${OVERLAYS_DIR}/home/.config/oh-my-bash/lambda.theme.sh" "${omb_dir}/themes/lambda/lambda.theme.sh"

	chown -R "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config"
}

setup_nvim_tmux() {
	local nvim_dir="${TARGET_HOME}/.config/nvim"
	local tmux_dir="${TARGET_HOME}/.config/tmux"
	local tpm_dir="${tmux_dir}/plugins/tpm"

	log "Configurando nvim desde GitHub"
	sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.config"
	if [[ ! -d "${nvim_dir}/.git" ]]; then
		rm -rf "${nvim_dir}"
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
		rm -rf "${tmux_dir}"
		sudo -u "${TARGET_USER}" git clone --depth 1 https://github.com/TommyBermu/tmux.git "${tmux_dir}"
	else
		sudo -u "${TARGET_USER}" git -C "${tmux_dir}" pull --ff-only || true
	fi

	log "Instalando TPM"
	sudo -u "${TARGET_USER}" mkdir -p "${tmux_dir}/plugins"
	if [[ ! -d "${tpm_dir}/.git" ]]; then
		rm -rf "${tpm_dir}"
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

	chown -R "${TARGET_USER}:${TARGET_USER}" "${nvim_dir}" "${tmux_dir}"
}

setup_cachyos_repo() {
	log "Configurando repos de CachyOS con cachyos-repo.sh oficial"
	# Nota de seguridad: CachyOS no publica un checksum estable del tarball, asi
	# que esto se ejecuta sin verificar (su metodo oficial es curl|bash). Confia
	# en HTTPS + el origen; es nuestra mayor superficie de confianza en terceros.
	command -v curl >/dev/null 2>&1 || die "Falta curl; instala curl y vuelve a ejecutar"
	pacman -S --noconfirm --needed gawk || true

	local tmp_dir
	tmp_dir="$(mktemp -d /tmp/cachyos-repo.XXXXXX)"

	if ! curl -fsSL https://mirror.cachyos.org/cachyos-repo.tar.xz -o "${tmp_dir}/cachyos-repo.tar.xz"; then
		rm -rf "$tmp_dir"
		die "No se pudo descargar cachyos-repo.tar.xz de CachyOS"
	fi

	if ! tar -xf "${tmp_dir}/cachyos-repo.tar.xz" -C "$tmp_dir"; then
		rm -rf "$tmp_dir"
		die "No se pudo extraer cachyos-repo.tar.xz"
	fi

	if ! (cd "${tmp_dir}/cachyos-repo" && bash ./cachyos-repo.sh --install); then
		rm -rf "$tmp_dir"
		die "Fallo ejecutando cachyos-repo.sh de CachyOS"
	fi

	rm -rf "$tmp_dir"
}

install_cachyos_kernels() {
	log "Instalando kernels de CachyOS (normal + hardened con headers)"

	local kernels=(
		linux-cachyos
		linux-cachyos-headers
		linux-cachyos-hardened
		linux-cachyos-hardened-headers
	)

	# Refresca la base de datos para ver los paquetes del repo recien agregado.
	pacman -Sy --noconfirm || warn "No se pudo refrescar la base de datos de pacman"

	local pkg
	for pkg in "${kernels[@]}"; do
		if pacman -Si "$pkg" >/dev/null 2>&1; then
			pacman -S --noconfirm --needed "$pkg" || warn "Fallo instalando kernel ${pkg}"
		else
			warn "Kernel no encontrado en repos (¿CachyOS configurado?): ${pkg}"
		fi
	done
}

setup_blackarch_repo() {
    pacman -Syy --noconfirm
	log "Configurando BlackArch (obligatorio) con strap.sh oficial"
	command -v curl >/dev/null 2>&1 || die "Falta curl; instala curl y vuelve a ejecutar"

	local tmp_strap
	tmp_strap="$(mktemp /tmp/blackarch-strap.XXXXXX.sh)"
	if ! curl -fsSL https://blackarch.org/strap.sh -o "$tmp_strap"; then
		rm -f "$tmp_strap"
		die "No se pudo descargar strap.sh de BlackArch"
	fi

	# Verifica el SHA1 oficial publicado en https://www.blackarch.org/downloads.html
	# ANTES de ejecutar como root. Protege contra un mirror/descarga alterados.
	# Nota: si BlackArch actualiza strap.sh este hash cambiara y la verificacion
	# fallara a proposito; actualiza el valor tras revisar el nuevo script.
	local strap_sha1="d338a4bb95d9e09f97508da68ac9e17d963b85f6"
	if ! printf '%s  %s\n' "$strap_sha1" "$tmp_strap" | sha1sum -c --status; then
		rm -f "$tmp_strap"
		die "strap.sh de BlackArch no coincide con el SHA1 esperado (${strap_sha1}); se aborta por seguridad"
	fi

	chmod +x "$tmp_strap"
	if ! bash "$tmp_strap"; then
		rm -f "$tmp_strap"
		die "Fallo ejecutando strap.sh de BlackArch"
	fi

	rm -f "$tmp_strap"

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

install_official_packages() {
	log "Instalando paquetes oficiales"
	mapfile -t pkgs < <(read_pkg_list "$OFFICIAL_LIST")

	if (( ${#pkgs[@]} == 0 )); then
		warn "Lista oficial vacia"
		return 0
	fi

	pacman -Syu --noconfirm

	local pkg
	for pkg in "${pkgs[@]}"; do
		if pacman -Si "$pkg" >/dev/null 2>&1; then
			pacman -S --noconfirm --needed "$pkg" || warn "Fallo instalando ${pkg}"
		else
			warn "Paquete no encontrado en repos actuales: ${pkg}"
		fi
	done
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

	# Si por un bootstrap previo quedo noctalia-qs ocupando el provides, lo quitamos
	# para que no bloquee la instalacion de quickshell-git.
	if pacman -Qq noctalia-qs >/dev/null 2>&1; then
		warn "noctalia-qs presente; se elimina (-Rdd) para liberar el provides quickshell-git"
		pacman -Rdd --noconfirm noctalia-qs || warn "No se pudo eliminar noctalia-qs"
	fi

	# --aur fuerza a paru a tomar el paquete del AUR y no un proveedor del repo.
	if ! sudo -u "$TARGET_USER" bash -lc '
		set -euo pipefail
		paru -S --noconfirm --needed --sudoloop --aur quickshell-git
	'; then
		warn "Fallo instalando aur/quickshell-git; caelestia-shell podria caer en noctalia-qs"
	fi
}

install_aur_packages() {
	[[ -f "$AUR_LIST" ]] || return 0

	log "Instalando paquetes AUR"
	ensure_paru

	install_quickshell_first

	mapfile -t aur_pkgs < <(read_pkg_list "$AUR_LIST")
	if (( ${#aur_pkgs[@]} == 0 )); then
		warn "Lista AUR vacia"
		return 0
	fi

	# Instalacion en serie: un paquete por iteracion para que el fallo de uno
	# no aborte la instalacion de los demas (paru en una sola llamada corta
	# todo el batch ante el primer error).
	local pkg
	for pkg in "${aur_pkgs[@]}"; do
		if ! sudo -u "$TARGET_USER" AUR_PKG="$pkg" bash -lc '
			set -euo pipefail
			paru -S --noconfirm --needed --sudoloop "$AUR_PKG"
		'; then
			warn "Fallo instalando paquete AUR: ${pkg}"
		fi
	done
}

apply_overlays() {
	local home_dst="${TARGET_HOME}"

	log "Aplicando overlays de binarios"
	if [[ -d "${OVERLAYS_DIR}/bin" ]]; then
		mkdir -p /usr/local/bin
		cp -rf --no-preserve=ownership "${OVERLAYS_DIR}/bin/." /usr/local/bin/
		chmod -R a+rx /usr/local/bin
	fi

	log "Aplicando overlays de HOME"
	if [[ -d "${OVERLAYS_DIR}/home" ]]; then
		# Copia HOME completo (incluye .config/hypr, que ahora vive en su ruta
		# estandar ~/.config/hypr en lugar de dentro de Caelestia).
		(
			cd "${OVERLAYS_DIR}/home"
			tar -cf - .
		) | (
			cd "$home_dst"
			tar -xf -
		)

		chown -R "${TARGET_USER}:${TARGET_USER}" "$home_dst"
	fi

	log "Enlazando Documents y Pictures a OneDrive"
	# Documents y Pictures son symlinks a las carpetas sincronizadas por OneDrive
	# (mismo layout que ya se usa a mano). OJO: OneDrive se autentica y sincroniza
	# aparte (post-bootstrap), asi que ~/OneDrive puede no existir todavia en un
	# sistema recien instalado; el symlink se crea igual y quedara valido cuando
	# OneDrive baje las carpetas. Se usan rutas relativas (OneDrive/...) para que
	# el enlace no dependa de la ruta absoluta del home.
	local link
	for link in Documents Pictures; do
		# Si ya existe algo en esa ruta (carpeta real o symlink viejo), lo
		# reemplazamos solo si es un symlink; una carpeta real con datos NO se
		# toca para no borrar archivos del usuario.
		if [[ -L "${home_dst}/${link}" ]]; then
			rm -f "${home_dst}/${link}"
		elif [[ -e "${home_dst}/${link}" ]]; then
			warn "${home_dst}/${link} existe y no es symlink; se deja intacto (revisar a mano)"
			continue
		fi
		sudo -u "${TARGET_USER}" ln -s "OneDrive/${link}" "${home_dst}/${link}"
	done

	log "Aplicando overlays de SDDM"
	if [[ -f "${OVERLAYS_DIR}/etc/sddm/sddm.conf" ]]; then
		cp -f --no-preserve=ownership "${OVERLAYS_DIR}/etc/sddm/sddm.conf" /etc/sddm.conf
	fi
}

setup_quickshell() {
	log "Aplicando overlays de quickshell (Caelestia) via clst.sh"

	local clst="${REPO_DIR}/clst.sh"
	if [[ ! -f "$clst" ]]; then
		warn "No existe ${clst}; se omite quickshell"
		return 0
	fi

	bash "$clst" || warn "clst.sh fallo aplicando la config de quickshell"
}

get_swap_offset() {
	local fstype
	fstype="$(findmnt -no FSTYPE -T "$SWAP_FILE")"

	if [[ "$fstype" == "btrfs" ]] && command -v btrfs >/dev/null 2>&1; then
		btrfs inspect-internal map-swapfile -r "$SWAP_FILE"
	else
		filefrag -v "$SWAP_FILE" | awk '$1=="0:"{gsub(/\.+/,"",$4); print $4; exit}'
	fi
}

setup_grub() {
	log "Configurando GRUB (theme yorha + desactivar 31_efi_bootnext)"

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

configure_swap_hibernate() {
	log "Configurando swap e hibernacion"

	if [[ ! -f "$SWAP_FILE" ]]; then
		fallocate -l "${SWAP_SIZE_GB}G" "$SWAP_FILE" || \
			dd if=/dev/zero of="$SWAP_FILE" bs=1M count="$((SWAP_SIZE_GB * 1024))" status=progress
		chmod 600 "$SWAP_FILE"
		mkswap "$SWAP_FILE"
	fi

	swapon "$SWAP_FILE" || true
	grep -qE '^/swapfile[[:space:]]' /etc/fstab || echo '/swapfile none swap defaults 0 0' >> /etc/fstab

	local resume_uuid resume_offset
	resume_uuid="$(findmnt -no UUID -T "$SWAP_FILE")"
	resume_offset="$(get_swap_offset)"

	[[ -n "$resume_uuid" ]] || die "No se pudo calcular UUID de resume"
	[[ -n "$resume_offset" ]] || die "No se pudo calcular resume_offset"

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

	cleaned_cmdline="$(printf '%s' "$current_cmdline" | sed -E 's/(^|[[:space:]])resume=UUID=[^[:space:]]+//g; s/(^|[[:space:]])resume_offset=[^[:space:]]+//g; s/[[:space:]]+/ /g; s/^ //; s/ $//')"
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

	if [[ -f /etc/mkinitcpio.conf ]] && ! grep -qE '(^|[[:space:]])resume([[:space:]]|$)' /etc/mkinitcpio.conf; then
		sed -i -E 's/^HOOKS=\((.*)filesystems(.*)\)/HOOKS=(\1resume filesystems\2)/' /etc/mkinitcpio.conf
	fi

	mkinitcpio -P || warn "mkinitcpio fallo"
	grub-mkconfig -o /boot/grub/grub.cfg || warn "grub-mkconfig fallo"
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
	systemctl enable sddm >/dev/null 2>&1 || warn "No se pudo habilitar sddm"
	systemctl enable --now docker >/dev/null 2>&1 || warn "No se pudo habilitar/iniciar docker"

	# Añade al usuario al grupo docker para usar docker sin sudo. Requiere
	# cerrar sesion y volver a entrar (o 'newgrp docker') para que tome efecto.
	if getent group docker >/dev/null 2>&1; then
		if ! id -nG "${TARGET_USER}" | tr ' ' '\n' | grep -qx docker; then
			gpasswd -a "${TARGET_USER}" docker >/dev/null 2>&1 \
				&& log "Usuario ${TARGET_USER} añadido al grupo docker (re-login para aplicar)" \
				|| warn "No se pudo añadir ${TARGET_USER} al grupo docker"
		else
			log "Usuario ${TARGET_USER} ya esta en el grupo docker"
		fi
	else
		warn "No existe el grupo docker; se omite (¿docker instalado?)"
	fi
	systemctl enable bluetooth >/dev/null 2>&1 || true

	# UFW: 'systemctl enable ufw' NO aplica reglas por si solo; UFW guarda su
	# estado (ENABLED=yes + politicas) via su propio comando. Por eso fijamos
	# aqui la politica por defecto y lo activamos explicitamente, para que un
	# sistema recien instalado quede con firewall real y no con los defaults.
	if command -v ufw >/dev/null 2>&1; then
		# Deny entrante, permite saliente: postura estandar de escritorio sin
		# servicios expuestos (este equipo no corre sshd ni servidores).
		ufw --force reset >/dev/null 2>&1 || true
		ufw default deny incoming >/dev/null 2>&1 || warn "ufw: no se pudo fijar deny incoming"
		ufw default allow outgoing >/dev/null 2>&1 || warn "ufw: no se pudo fijar allow outgoing"
		ufw --force enable >/dev/null 2>&1 || warn "ufw: no se pudo activar"
		systemctl enable ufw >/dev/null 2>&1 || true
	else
		warn "ufw no instalado; se omite configuracion de firewall"
	fi

	# NetworkManager-wait-online queda enabled por preset al instalar networkmanager
	# y bloquea la critical-chain del arranque grafico: tras poner la contrasena en
	# SDDM, la sesion queda en negro hasta que vence su timeout. Lo deshabilitamos.
	systemctl disable NetworkManager-wait-online.service >/dev/null 2>&1 || true
}

setup_security_baseline() {
	log "Generando baselines de seguridad (aide + clamav + lynis)"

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
	# Reemplaza la funcion de integridad que hacia rkhunter, mejor hecha.
	# Modelo de seguridad: el baseline SOLO se regenera tras una transaccion de
	# pacman (hook aide.hook), nunca tras un chequeo "limpio". Asi un cambio en
	# binarios fuera de pacman jamas se "bendice" y el chequeo diario lo detecta.
	if command -v aide >/dev/null 2>&1; then
		mkdir -p /var/log/aide

		# Hook de pacman: re-baseline PostTransaction (cambios legitimos).
		local aide_hook="${OVERLAYS_DIR}/etc/pacman.d/hooks/aide.hook"
		if [[ -f "$aide_hook" ]]; then
			mkdir -p /etc/pacman.d/hooks
			cp -f --no-preserve=ownership "$aide_hook" /etc/pacman.d/hooks/aide.hook
			log "aide: hook de pacman instalado (re-baseline PostTransaction)"
		else
			warn "Falta aide.hook en overlays; el baseline no se regenerara tras pacman"
		fi

		log "aide: generando baseline inicial (puede tardar unos minutos)"
		# aide-init genera y promueve la DB. Si falla, avisar pero no abortar.
		if [[ -x /usr/local/bin/aide-init ]]; then
			/usr/local/bin/aide-init || warn "aide-init fallo generando el baseline inicial"
		else
			warn "Falta /usr/local/bin/aide-init; se omite baseline inicial de AIDE"
		fi

		# Timer de chequeo diario (solo compara y notifica, no toca el baseline).
		local ad_svc="${OVERLAYS_DIR}/etc/systemd/system/aide-check.service"
		local ad_timer="${OVERLAYS_DIR}/etc/systemd/system/aide-check.timer"
		if [[ -f "$ad_svc" && -f "$ad_timer" ]]; then
			cp -f --no-preserve=ownership "$ad_svc" /etc/systemd/system/aide-check.service
			cp -f --no-preserve=ownership "$ad_timer" /etc/systemd/system/aide-check.timer
			systemctl daemon-reload
			systemctl enable --now aide-check.timer >/dev/null 2>&1 || warn "No se pudo habilitar aide-check.timer"
		else
			warn "Faltan units de aide-check en overlays; se omite el timer"
		fi

		# Si el paquete de Arch dejo su propio aidecheck.* habilitado, lo
		# desactivamos: hace 'aide --check' crudo sin notificacion ni logica.
		if systemctl list-unit-files aidecheck.timer >/dev/null 2>&1; then
			systemctl disable --now aidecheck.timer aidecheck.service >/dev/null 2>&1 || true
		fi
	else
		warn "aide no instalado; se omite baseline de integridad"
	fi

	# --- clamav ---
	if command -v freshclam >/dev/null 2>&1; then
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
	# instalamos un sudoers drop-in acotado SOLO a ese binario. El archivo del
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
			log "sudoers de posthook SDDM instalado (NOPASSWD solo para sync.sh)"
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
	log "Configurando firejail para masterpdfeditor"

	if ! command -v firejail >/dev/null 2>&1; then
		warn "firejail no instalado; se omite sandboxing"
		return 0
	fi

	# Solo sandboxeamos masterpdfeditor: es la unica app de riesgo que abre
	# archivos externos (PDFs) y NO trae sandbox propio. Navegadores (Brave,
	# Tor) y apps Electron (zapzap) ya traen su propio sandbox de Chromium y
	# meterlos en firejail estorba mas que ayuda (choque de zygote en Wayland).
	if [[ ! -f /etc/firejail/masterpdfeditor5.profile ]]; then
		warn "No existe perfil firejail masterpdfeditor5; se omite"
		return 0
	fi

	# El .desktop con el Exec envuelto en firejail se despliega como overlay de
	# HOME (en apply_overlays). Aqui solo refrescamos la base de datos de
	# aplicaciones para que el cambio tome efecto sin reiniciar la sesion.
	local apps_dir="${TARGET_HOME}/.local/share/applications"
	if [[ -f "${apps_dir}/net.code-industry.masterpdfeditor5.desktop" ]]; then
		sudo -u "${TARGET_USER}" update-desktop-database "${apps_dir}" >/dev/null 2>&1 || true
		log "firejail: masterpdfeditor queda confinado al abrirse (menu y PDFs)"
	else
		warn "No se encontro el .desktop de masterpdfeditor en overlays de HOME"
	fi
}

setup_apparmor() {
	log "Configurando AppArmor + notificador de denegaciones reales"

	if ! command -v apparmor_parser >/dev/null 2>&1; then
		warn "apparmor no instalado; se omite confinamiento"
		return 0
	fi

	# AppArmor necesita estar en la linea de kernel como LSM. setup_grub arma
	# GRUB_CMDLINE_LINUX_DEFAULT; aqui solo garantizamos que 'apparmor' este en
	# la lista lsm= de /etc/default/grub. Si falta, lo agregamos y avisamos que
	# toca regenerar grub (setup_grub corre despues en main y lo hara).
	local grub_def=/etc/default/grub
	if [[ -f "$grub_def" ]] && ! grep -q 'lsm=[^"]*apparmor' "$grub_def"; then
		warn "AppArmor no esta en lsm= de GRUB; agregalo a GRUB_CMDLINE_LINUX_DEFAULT (lsm=...,apparmor,bpf) y regenera grub"
	fi

	# Habilita el servicio que carga los perfiles en cada arranque.
	systemctl enable --now apparmor.service >/dev/null 2>&1 || warn "No se pudo habilitar apparmor.service"

	# Notificador acotado: avisa SOLO de denegaciones reales (DENIED en enforce),
	# no del ruido de perfiles en complain. Reemplaza al viejo
	# 'aa-notify -f /var/log/audit/audit.log' que spameaba con cada operacion de
	# git. El script vive en /usr/local/bin (desplegado por apply_overlays).
	local aa_svc="${OVERLAYS_DIR}/etc/systemd/system/apparmor-notify.service"
	if [[ -f "$aa_svc" && -x /usr/local/bin/apparmor-notify-run ]]; then
		cp -f --no-preserve=ownership "$aa_svc" /etc/systemd/system/apparmor-notify.service
		systemctl daemon-reload
		systemctl enable --now apparmor-notify.service >/dev/null 2>&1 || warn "No se pudo habilitar apparmor-notify.service"
		log "apparmor: notificador de denegaciones activo (solo DENIED, con throttle)"
	else
		warn "Falta apparmor-notify.service en overlays o el script en /usr/local/bin; se omite notificador"
	fi
}

setup_portainer() {
	log "Desplegando Portainer como servicio systemd (HTTP 9000, solo loopback)"
	command -v docker >/dev/null 2>&1 || die "Falta docker; agrega docker a paquetes oficiales"
	systemctl is-active --quiet docker || systemctl start docker || die "No se pudo iniciar docker para desplegar Portainer"

	# Volumen persistente para los datos de Portainer.
	docker volume inspect portainer_data >/dev/null 2>&1 || docker volume create portainer_data >/dev/null

	# Instala el unit versionado (contenedor manejado por systemd: start/stop).
	local unit_src="${OVERLAYS_DIR}/etc/systemd/system/portainer.service"
	if [[ -f "$unit_src" ]]; then
		cp -f --no-preserve=ownership "$unit_src" /etc/systemd/system/portainer.service
		systemctl daemon-reload
		# Si ya existe un contenedor suelto (p. ej. de un run manual), lo quitamos
		# para que el servicio lo cree limpio.
		if docker ps -a --format '{{.Names}}' | grep -qx portainer; then
			docker rm -f portainer >/dev/null 2>&1 || true
		fi
		systemctl enable --now portainer.service >/dev/null 2>&1 || warn "No se pudo habilitar/iniciar portainer.service"
	else
		warn "No existe ${unit_src}; se omite el servicio de Portainer"
	fi
}

main() {
	require_root
	require_files
	require_target_user
	setup_git_global
    setup_oh_my_bash
	setup_cachyos_repo
	install_cachyos_kernels
	setup_blackarch_repo
	setup_nipe
	install_official_packages
	install_aur_packages
	apply_overlays
	setup_quickshell
	setup_sddm_sync
	setup_nvim_tmux
	setup_security_baseline
	setup_dns
	setup_grub
	configure_swap_hibernate
	enable_services
	setup_sysctl_hardening
	setup_firejail
	setup_apparmor
	setup_portainer

	setup_ssh_key
 
	log "Bootstrap completo para ${TARGET_USER} (${TARGET_HOME})"
	log "Reinicia para validar SDDM, GRUB theme y hibernacion"

	log "Portainer disponible en http://localhost:9000 (crea el usuario admin en el primer acceso)"

	printf '\n'
	printf '========================================================================\n'
	printf '  ACCIONES MANUALES PENDIENTES\n'
	printf '========================================================================\n'
	printf '\n'
	printf '  [1] Agrega esta clave SSH publica en https://github.com/settings/keys:\n'
	printf '\n'
	cat "${TARGET_HOME}/.ssh/id_ed25519.pub"
	printf '\n'
	printf '  [2] Pon una passphrase a tu clave SSH (se creo sin ella para no\n'
	printf '      bloquear el bootstrap). Te pedira la actual (vacia: pulsa Enter)\n'
	printf '      y luego la nueva. El keyring (gnome-keyring) la recordara tras\n'
	printf '      el primer uso:\n'
	printf '\n'
	printf '          ssh-keygen -p -f ~/.ssh/id_ed25519\n'
	printf '\n'
	printf '  [3] Instala el driver de huella manualmente (colisiona con libfprint\n'
	printf '      y hay que confirmar el reemplazo a mano):\n'
	printf '\n'
	printf '          paru -S libfprint-2-tod1-elan\n'
	printf '\n'
	printf '========================================================================\n'
}

main "$@"
