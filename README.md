# Linux Bootstrap

Script para dejar una instalacion nueva de Arch igual a mi setup (paquetes + configs + themes + hibernacion).

## Requisitos

- Arch ya instalado
- Usuario normal creado
- Repositorio clonado en la maquina destino

## Uso

```bash
cd ~/Linux
sudo bash bootstrap.sh
```

El script detecta automaticamente el usuario que ejecuto sudo (`SUDO_USER`).

## Que aplica

1. Configura clave SSH para el usuario.
2. Clona/actualiza oh-my-bash en `~/.config/oh-my-bash` y copia el tema lambda.
3. Configura el repo de CachyOS e instala sus kernels (`linux-cachyos` y
   `linux-cachyos-hardened` con sus headers).
4. Configura el repo de BlackArch, instala `nipe` y coloca el `Status.pm` propio
   en `/usr/share/nipe/lib/Nipe/Utils/Status.pm`.
5. Instala paquetes oficiales (`paquetes-oficiales.txt`).
6. Instala paquetes AUR (`paquetes-aur.txt`) **uno por uno** (un fallo no aborta
   el resto).
7. Copia overlays de home, binarios, quickshell (via `clst.sh`) y SDDM.
8. Clona nvim/tmux e instala TPM + plugins.
9. Crea/configura `/swapfile` (16GB) y ajusta resume para hibernacion.
10. Regenera `mkinitcpio` y `grub.cfg`.
11. Habilita servicios base (sddm, docker, bluetooth, ufw) y despliega Portainer.

## Seguridad

El stack de seguridad lo arma `setup_security_baseline()` + `setup_apparmor()`:

- **AIDE (integridad de archivos).** Baseline en `/var/lib/aide/aide.db.gz`.
  - En una instalacion limpia se crea tras los paquetes de repositorios
    configurados (incluidos CachyOS y BlackArch), antes de instalar paru y
    los paquetes del AUR. Si ya existe, se conserva. Si falla la creacion,
    el bootstrap se detiene antes del AUR.
  - Pacman y paru ya no regeneran la base. El bootstrap desactiva el hook
    antiguo de este repo antes de instalar paquetes.
  - Al terminar el bootstrap ejecuta `sudo aide --check`. Revisa tambien
    los cambios de configuracion y los paquetes instalados desde la primera
    referencia. Investiga cualquier diferencia inesperada antes de seguir.
  - Solo cuando confies en el estado completo ejecuta `sudo aide-init`.
    Repite la revision tras futuras actualizaciones antes de renovar la base.
  - `aide-check.timer` compara a diario y notifica diferencias, incluidas
    actualizaciones legitimas. Informe en `/var/log/aide/aide-check.log`.
- **ClamAV.** `clamav-scan.timer` diario sobre zonas de riesgo (sin daemon).
  `clamav-freshclam` mantiene las firmas al dia.
- **AppArmor.** Activo via LSM (linea de kernel en GRUB). `apparmor-notify`
  avisa SOLO de denegaciones reales (DENIED en enforce), con throttle; no
  spamea con el ruido de perfiles en complain.
- **Lynis.** Auditoria de hardening semanal (`lynis-audit.timer`).

## Scripts auxiliares

- `clst.sh` — reaplica la config de quickshell (Caelestia) tras cada actualizacion
  que la sobrescribe. Se ejecuta con `sudo`.



## Guardar cambios del equipo en el repo

Desde la raíz del repo, con Python 3, Git y pacman, sin sudo:

```bash
./sync.py overlays --grub --dry-run  # comparar también el tema de GRUB
./sync.py --dry-run       # ver diferencias sin guardar
./sync.py                 # elegir overlays y paquetes
./sync.py overlays        # solo archivos
./sync.py paquetes        # solo paquetes
./sync.py paquetes --bajas # incluir posibles bajas de las listas
```

Si falta permiso para leer el tema Yorha, el modo interactivo ofrece usar
sudo una vez para leer esos archivos. Elige Enter para omitirlos. Con
`--dry-run` solo se solicita sudo si añades `--grub`. Las escrituras en el
repo siempre se hacen como tu usuario.

Pulsa `d` para ver el diff de un archivo, `s` para seleccionarlo, Enter para
omitirlo o `q` para cancelar toda la selección. Al final confirma con `s`.
Revisa `git diff` antes de hacer commit, especialmente por posibles secretos.
Los cambios omitidos vuelven a ofrecerse mientras exista la diferencia.

- Solo compara archivos ya presentes en overlays, por contenido. Si el repo
  tiene cambios locales, revisa el diff antes de reemplazarlos. El sistema
  instalado puede ser más antiguo. Los enlaces duros como .bashrc ya comparten
  contenido y quedan fuera de la selección.
- Se conservan archivos ausentes, inaccesibles, enlaces simbólicos y la
  plantilla de sudoers. Usa `--dry-run` para ver las rutas omitidas por errores.
  QuickShell, SDDM, Nipe y el tema lambda se leen de sus rutas de uso.
- Las listas se comparan con paquetes explícitos de repos y foráneos según
  pacman. Un paquete foráneo puede ser local, comprueba que exista en el AUR.
  Se ofrecen altas y cambios de lista. Con `--bajas` también puedes quitar
  entradas que ya no figuran como explícitas. Esto solo edita el repo.
