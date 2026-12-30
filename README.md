# Linux Bootstrap

Script para dejar una instalacion nueva de Arch igual a mi setup (paquetes + configs + themes + hibernacion).

## Requisitos

- Arch ya instalado con GRUB UEFI, ESP FAT32 montada en `/boot` y raíz ext4, según el perfil de Archinstall.
- Usuario normal creado
- Repositorio clonado en la maquina destino

## Uso

```bash
cd ~/Linux
sudo bash bootstrap.sh --check
sudo bash bootstrap.sh
```

El script detecta automaticamente el usuario que ejecuto sudo (`SUDO_USER`).
`--check` comprueba los requisitos locales antes de instalar paquetes.
Al terminar, ejecuta `bash post-bootstrap.sh` como usuario normal. Ahí se
prepara la clave SSH con frase de paso y se verifica el acceso a GitHub antes
de cambiar los remotos propios. OneDrive comprueba el acceso y la
sincronización antes de habilitar su servicio o enlazar Documents y Pictures.

## Que aplica

1. Actualiza Arch e instala los requisitos de los repositorios.
2. Clona/actualiza oh-my-bash en `~/.config/oh-my-bash` y copia el tema lambda.
3. Configura los repos de CachyOS y BlackArch e instala tres kernels con sus headers
   (`linux-lts`, `linux-cachyos` y `linux-cachyos-hardened`).
4. Instala `nipe` desde BlackArch y coloca el `Status.pm` propio
   en `/usr/share/nipe/lib/Nipe/Utils/Status.pm`.
5. Instala paquetes oficiales (`paquetes-oficiales.txt`).
6. Instala `aur/quickshell-git` y `aur/ftxui` antes de Caelestia para evitar
   los proveedores incompatibles de CachyOS. Hooks de pacman bloquean la
   instalación de `noctalia-qs` y `ftxui-git`. Después instala los paquetes AUR
   (`paquetes-aur.txt`) **uno por uno** (un fallo no aborta
   el resto).
7. Copia overlays de home, binarios, quickshell (via `clst.sh`) y SDDM.
8. Clona nvim/tmux e instala TPM + plugins.
9. Crea/configura `/swapfile` (16GB) y ajusta resume para hibernacion.
10. Regenera `mkinitcpio` y valida las entradas de los tres kernels antes de sustituir `grub.cfg`.
    Si falla el swap, mkinitcpio o la generación de GRUB, detiene el bootstrap. La hibernación se comprueba tras reiniciar.
11. Habilita SDDM, Bluetooth y UFW. Prepara Docker y Portainer en una VM bajo demanda.

## Seguridad

- **Repositorios.** Se actualiza Arch antes de añadir CachyOS y BlackArch.
  Ambos instaladores se verifican con SHA-256 y se adaptan en una copia
  temporal para exigir una actualización completa. CachyOS conserva la
  detección de CPU y usa la huella completa de su llave de firma. Si cambia
  alguna descarga, revisa el código del instalador y las adaptaciones antes
  de actualizar el hash en `bootstrap.sh`. El hash de [CachyOS](https://github.com/CachyOS/cachyos-repo-add-script)
  corresponde al archivo revisado y el de [BlackArch](https://www.blackarch.org/downloads.html)
  es el publicado por el proyecto.

El stack de seguridad lo arma `setup_security_baseline()` + `setup_apparmor()`:

- **AIDE (integridad de archivos).** Baseline en `/var/lib/aide/aide.db.gz`.
  - En una instalación limpia se aplica `overlays/etc/aide.conf`, con SHA-256
    en configuración, arranque y ejecutables locales, además de rutas de
    inicio seleccionadas en HOME. Con una referencia existente se conservan
    tanto la base como sus reglas.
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
    La referencia anterior se guarda en `/var/lib/aide/aide.db.gz.previous`.
    Repite la revision tras futuras actualizaciones antes de renovar la base.
  - `aide-check.timer` compara a diario y notifica diferencias, incluidas
    actualizaciones legitimas. Informe en `/var/log/aide/aide-check.log`.
- **ClamAV.** Escanea Downloads, OneDrive si existe y los temporales,
  aun sin sesión iniciada.
  `clamav-freshclam` actualiza las firmas. Los errores quedan en el servicio
  y en el informe privado de `/var/log/clamav`.
- **AppArmor.** GRUB incluye AppArmor en la lista LSM. Tras el primer reinicio,
  `sudo aa-status` permite comprobar los perfiles cargados y procesos en
  enforce. El notificador requiere perfiles activos y avisa de denegaciones.
- **Firejail.** Solo el lanzador de Master PDF Editor usa el perfil
  `masterpdfeditor5`. La asociación PDF se conserva.
- **Lynis.** Auditoria de hardening semanal (`lynis-audit.timer`).
- **Avisos.** Si el escritorio está cerrado, se guarda el aviso más reciente
  de cada tipo y se reintenta durante la siguiente sesión.

## Scripts auxiliares

- `clst.sh` — reaplica la config de quickshell (Caelestia) tras cada actualizacion
  que la sobrescribe. Se ejecuta con `sudo`.
- `flash-iso imagen.iso` — muestra los USB extraíbles disponibles, pide
  confirmación y verifica la grabación. También puedes indicar el destino
  explícitamente o usar `flash-iso --check imagen.iso /dev/sdX` para revisarlo sin escribir.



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

## Docker bajo demanda

Inicia una sesión gráfica nueva tras el bootstrap. Usa estos comandos sin sudo:

```bash
docker-vm start
docker ps
docker compose version
docker-vm status
docker-vm portainer   # abre http://localhost:9000
docker-vm ssh         # consola de Debian, salir con exit
docker-vm restart
docker-vm stop
```

La primera vez se descarga Debian 13 generic amd64, se contrasta la imagen
con SHA512SUMS publicado por Debian sobre HTTPS y se crea una VM KVM en
`qemu:///session`. Necesita red, acceso a /dev/kvm, rangos de usuario en
/etc/subuid y /etc/subgid y los puertos locales 22222 y 9000 libres.
Docker Engine se instala desde Debian y Portainer CE LTS usa el volumen
`portainer_data`. Crea el administrador de Portainer en el primer acceso.

- Arch instala el paquete docker para obtener el cliente. El bootstrap no
  activa su motor ni añade al usuario al grupo docker. No migra contenedores
  anteriores ni desactiva servicios ya configurados.
- `start` selecciona el contexto docker-vm, que apunta a un socket local
  conectado por SSH al motor de Debian. `stop` conserva el contexto y el
  disco. Para volver a otro contexto usa `docker context use NOMBRE`.
  Para clientes que ignoren contextos, por ejemplo algunas versiones de
  lazydocker, usa `DOCKER_HOST=unix://$XDG_RUNTIME_DIR/docker-vm/docker.sock lazydocker`.
- Guarda el código y los archivos Compose en `~/Projects`. VirtioFS comparte
  solo esa carpeta con la misma ruta absoluta. La VM puede modificar su
  contenido. Los bind mounts fuera de esa ruta apuntan al disco de Debian.
  Usa volúmenes de Docker para bases de datos. El root de la VM se mapea al
  usuario de Arch y otros UID pueden requerir ajustes de permisos.
- El disco QCOW2 crece hasta 80 GiB. Las imágenes, volúmenes y claves están
  en `~/.local/share/docker-vm/`. No copies esa carpeta al repo. Haz respaldo
  de tus datos antes de formatear. Apaga la VM antes de cerrar sesión.
- Al crear la VM se asigna la mitad de las CPU disponibles y como máximo
  la mitad de la RAM. El monitor pide al balloon reducir memoria en pasos
  de 256 MiB hasta 1 GiB cuando sobra memoria y devolverla bajo presión.
  Es un ajuste periódico y puede haber picos antes de que se adapte.
- La red de usuario SLIRP de QEMU redirige únicamente SSH desde Arch a la VM mediante
  127.0.0.1:22222. Libvirt marca el dominio con argumentos personalizados
  porque el reenvío se configura en la línea de comandos de QEMU. El monitor reenvía por SSH Portainer en HTTP 9000 y
  puertos TCP publicados en 0.0.0.0 o 127.0.0.1 desde 1024, salvo 22222.
  Pueden tardar unos segundos en aparecer. No reenvía UDP ni expone
  servicios a la LAN. UFW conserva sus reglas y debe permitir loopback.
- Para diagnosticar usa `journalctl --user -u docker-vm-monitor` y
  `virsh -c qemu:///session list --all`. Si se interrumpe la preparación
  vuelve a ejecutar `docker-vm start`. Para actualizar Debian usa
  `docker-vm ssh` y dentro `sudo apt update && sudo apt upgrade`.
