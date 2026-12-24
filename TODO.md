# Pendientes antes de formatear

Auditoría de `de93669` (informe completo al final) · 23 de diciembre de 2026.
Las líneas y el estado del equipo en el informe corresponden a esa revisión.
Las casillas registran implementación. La prueba real de instalación se sigue en el punto 12.

## 1. Proteger configuraciones y permisos · crítica

- [x] Rechazar root como usuario destino y comprobar que HOME sea una ruta real propiedad del usuario de sudo.
- [x] Copiar los archivos del usuario sin root y evitar permisos recursivos sobre HOME, SSH y /usr/local/bin.
- [ ] Probar una segunda ejecución con archivos existentes, enlaces y permisos privados.

## 2. Comprobaciones y resumen · crítica

- [ ] Comprobar requisitos, archivos y destino antes de instalar.
- [x] Separar fallos críticos, avisos opcionales y comprobaciones posteriores. Evitar anunciar éxito o sugerir reiniciar si fallan GRUB, initramfs, swap, escritorio o firewall.
- [x] Probar fallos simulados y verificar el código de salida y el resumen.
- [ ] Validar funciones activas tras reiniciar en el sistema de destino.

## 3. Paquetes, repositorios y autenticación · alta

- [ ] Conservar las dos listas de paquetes y resolver entradas que requieren fuentes adicionales, como chatgpt-bin.
- [x] Verificar los instaladores de CachyOS y BlackArch mediante SHA-256. Conservar la selección de CPU y documentar las adaptaciones.
- [x] Actualizar Arch y exigir transacciones completas al refrescar los índices de CachyOS y BlackArch, antes de instalar los demás paquetes.
- [ ] Revisar agrupación de transacciones y validar dependencias antes de sustituir noctalia-qs. No usar -Rdd a ciegas.
- [ ] Revisar PKGBUILD, fuentes y scripts del AUR. Revisar --noconfirm y --sudoloop. Resolver el conflicto libfprint-tod en una única fase manual.
- [ ] Verificar la identidad SSH de GitHub, proteger la clave con frase de paso y manejar claves sin .pub o equipos sin /etc/hostname.
- [ ] En post-bootstrap comprobar el origen antes de cambiar remotos a SSH. Conservar forks.

## 4. GRUB, hibernación y zram · alta

- [x] Instalar únicamente linux-lts, linux-cachyos y linux-cachyos-hardened con sus headers en la instalación nueva.
- [x] Comprobar GRUB UEFI, montaje FAT32 de /boot, espacio estimado y entradas de los tres kernels.
- [x] Validar swap existente y resume, distinguir los hooks de udev y systemd, y respetar SWAP_FILE en fstab. Detener la instalación ante fallos de swap, mkinitcpio o GRUB.
- [x] Conservar el zram configurado por Archinstall y comprobar su prioridad frente al swap de disco.
- [ ] Validar kernel predeterminado, arranque y reanudación física tras reiniciar.
- [ ] Revisar imágenes boot_menu_*.png ausentes en el tema Yorha.

## 5. AppArmor · alta

- [ ] Declararlo explícitamente, comprobar LSM efectivo y cargar perfiles compatibles. Revisar los restos de apparmor.d en el equipo actual si se conserva. Hubo 578 mensajes de error con abstracciones ausentes.
- [ ] Verificar perfiles y procesos en enforce. No confundir notificador activo con carga correcta. Probar entrega de denegaciones con auditd y corregir README y prompt de Lynis.

## 6. AIDE · alta

- [ ] Versionar reglas con hashes para sudoers.d, systemd, sysctl.d, pacman, arranque, /usr/local/bin y archivos sensibles del usuario. Revisar consumo de memoria.
- [ ] Documentar confianza previa al AUR, validar la base existente, evitar concurrencia, conservar una copia externa y promover la base revisada. Revisar aplicar-aide.sh sin base. El bootstrap se detiene ante hooks desconocidos.
- [ ] Devolver error operativo si falta la base o falla el chequeo. Separar diferencias, errores e informe limpio. No delegar la aprobación en una IA.

## 7. ClamAV, Lynis y avisos · alta

- [ ] Escanear el HOME correcto sin sesión, proteger informes y distinguir errores de detecciones. Comprobar firmas y FreshClam.
- [ ] Separar horarios de AIDE y ClamAV, registrar último éxito y entregar avisos pendientes en la sesión correcta.
- [ ] Resumir Lynis semanalmente y comprobar estado real de SSH y servicios antes de recomendar cambios.

## 8. Firejail · media

- [ ] Validar el perfil y el lanzador de Master PDF Editor. Decidir si cambiar la asociación PDF de Brave y probar ambos accesos.
- [ ] Evaluar aislamiento selectivo de visores, aplicaciones propietarias y ofimática. Evitar aplicar perfiles globalmente sin pruebas.

## 9. Red, UFW y kernel · alta

- [ ] Reproducir NetworkManager con backend iwd y revisar DNS estático, VPN, hotspot y portales cautivos. Conservar configuración previa.
- [ ] Revisar reglas ap0 y virbr0, decidir cuáles reproducir y comprobar firewall efectivo. Docker VM usa loopback.
- [ ] Verificar sysctl al aplicar y al reiniciar. Revisar kptr_restrict, kexec_load_disabled, send_redirects, log_martians y rp_filter con VPN.
- [ ] Revisar Nipe. El resultado de una consulta por SOCKS no acredita el resto del tráfico. Comprobar Status.pm tras actualizaciones.

## 10. Recuperación y servicios · media

- [ ] Configurar Timeshift si se usará, copias externas y restauración de proyectos, secretos y volúmenes de Docker antes de formatear.
- [ ] Decidir si habilitar smartd, auditd y CUPS. Revisar si se necesita haveged.
- [ ] En OneDrive verificar autenticación antes de arrancar el servicio y comprobar los enlaces a Documents y Pictures.

## 11. Escritorio y utilidades · media

- [ ] Investigar la terminal que ocupa toda la pantalla al abrirla. Reproducir en una instalación nueva.
- [ ] Resolver GeoClue, gammastep, ydotool, sweet-cursors y kiro frente a kiro-cli. Sustituir UID 1000 fijo y revisar identificadores de monitores.
- [ ] Revisar historial de cliphist, capturas y pegado durante el bloqueo, y borrado automático de papelera a los 30 días.
- [ ] Revisar compatibilidad del QML al actualizar Caelestia, navegación desde hibernar y posthooks de SDDM. Restringir sudoers al argumento --posthook.
- [ ] Revisar privacidad de avatar, identificadores y reportes de fallos antes de publicar. Actualizar .gitignore y documentación del post-bootstrap.
- [ ] Proteger flash-iso contra destinos peligrosos y errores de dd. Limitar automac a la interfaz elegida. Verificar origen del ELF de Lenovo y evitar sudo -E con ruta relativa.
- [ ] Mejorar sync.py para detectar versiones antiguas, escrituras parciales, procedencia de paquetes y limitaciones de hardlinks.
- [ ] Docker VM requiere diagnóstico de KVM y plugins, puertos ocupados, recuperación de Portainer, actualizaciones de Debian y respaldo de datos. Revisar permisos de Projects y picos de RAM.

## 12. Prueba integral · imprescindible

- [ ] Probar desde Arch limpio en VM con ESP, ext4, GRUB, red y usuario normal. Repetir el bootstrap y comprobar restauración. Registrar paquetes omitidos y fallos.
- [ ] Verificar arranque, escritorio, Wi-Fi, DNS, swap, zram, servicios, protecciones y notificaciones. Probar suspensión e hibernación en hardware real.
- [ ] Validar docker-vm start tras instalación limpia con systemd --user, Compose, Buildx, Portainer, persistencia y liberación de puertos.
- [ ] Comprobar que todo instale y funcione bien antes de formatear. Tener medio de recuperación.

<details>
<summary>Auditoría completa de de93669</summary>

# Auditoría del bootstrap de Arch Linux

**23 de diciembre de 2026 · main · de93669**
Revisión de 84 archivos versionados dentro del alcance. Se examinaron el flujo Bash, programas auxiliares, unidades, listas, configuraciones, documentación y referencias a recursos. Para imágenes, fuentes y el ELF de Lenovo se revisaron formato, uso y procedencia visible, sin ejecutar ni descompilar el binario. No se hizo una reinstalación completa ni se cambiaron archivos del repositorio.

**Decisión recomendada.** Antes de formatear, resolver la seguridad de las escrituras como root, el tratamiento de errores en el arranque y la verificación de los controles de seguridad. No hay evidencia suficiente para atribuir las anomalías a una intrusión. Un fallo local actual y un defecto reproducible del instalador se distinguen abajo.

## 1. Riesgos prioritarios en el bootstrap

### 1.1 Pérdida de configuraciones y permisos

- `bootstrap.sh:9-10,39-44` acepta root si falta SUDO_USER. Con una shell root podría desplegar sobre /root. Rechazar UID 0 como destino, comprobar HOME absoluto, propietario y grupo primario real. Comprobar que se dispone de Git antes de la línea 81, que lo usa antes de instalarlo.
- `84-145,289-305` elimina directorios sin .git de Oh My Bash, nvim, tmux y TPM. El fallback de paru borra ~/paru. Una copia restaurada sin metadatos de Git puede desaparecer. Ante una ruta inesperada, guardar una copia fechada y detener esa operación. En repos existentes, comprobar origen y cambios antes de actualizar. El pull de nvim se repite.
- `363-386` aplica permisos de lectura y ejecución a **todo** /usr/local/bin, incluso archivos ajenos. Cambia recursivamente el propietario de todo el HOME y sobrescribe dotfiles desde una extracción con privilegios. En la segunda pasada puede afectar archivos protegidos, enlaces o montajes. Instalar solo los destinos previstos, copiar HOME sin privilegios y comprobar los enlaces de los directorios padre. Usar permisos explícitos por archivo. Hacer que la segunda ejecución respete las ediciones locales.
- `573-584` elimina unidades, configuración y datos de herramientas antiguas, incluso si el usuario las personalizó. Limitar la migración a versiones conocidas y guardar una copia, como ya se intenta con el hook de AIDE.

### 1.2 Arranque, hibernación y errores que pasan por éxito

- `438-515` presupone GRUB instalado como cargador activo. Instalar el paquete o crear /etc/default/grub no instala el cargador en la ESP. Verificar /boot montado, cargador, espacio, sistema de archivos, herramienta de initramfs y entradas antes de escribir. Se instala más de un kernel. No se selecciona por ello el hardened ni se replica la entrada personalizada actual.
- La máquina actual usa ext4 y /boot en vfat, swapfile de 16 GiB y zram de 4 GiB. El cálculo de offset distingue Btrfs, pero la creación con fallocate no garantiza las propiedades requeridas. Usar la [creación específica de Btrfs](https://btrfs.readthedocs.io/en/latest/Swapfile.html) si se elige ese sistema. En ext4 validar unidades del offset y comprobar que el intercambio quedó activo.
- Se ignora cualquier error de swapon, se añade /swapfile fijo aunque cambie SWAP_FILE y se reutiliza un archivo existente sin validar su tipo ni permisos. Las sustituciones en mkinitcpio no distinguen bien hooks activos, comentarios, archivos auxiliares y el mecanismo systemd. El fallo de mkinitcpio o grub-mkconfig solo deja un aviso. Considerarlos fallos críticos y evitar recomendar el reinicio.
- `268-287,335-361,536-561,813-869` puede dejar sin escritorio, firewall o herramientas necesarias y aun imprimir «Bootstrap completo». Separar componentes críticos y opcionales, recoger fallos y validar resultados después del reinicio. Ejecutar primero la preparación mínima de red y firewall antes de activar servicios y SDDM. El reinicio de NetworkManager no debe interrumpir las descargas.

### 1.3 Confianza y paquetes

- El tar de CachyOS se descarga, extrae y ejecuta como root sin verificar un artefacto fijado por una vía independiente. En BlackArch el SHA-1 guardado coincidía con la descarga consultada. Mantener fija una versión revisada y verificar firma o suma moderna obtenida de forma independiente si está disponible. Los dos instaladores externos tienen operaciones de pacman que pueden requerir interacción. BlackArch pregunta en /dev/tty.
- `177-201,235-287` refresca índices y permite instalar kernels o Nipe antes del siguiente upgrade completo garantizado. Usar una actualización completa coherente tras cambiar fuentes. Agrupar paquetes en transacciones para reducir ejecuciones de hooks. Evitar `-Rdd` sobre noctalia-qs antes de tener listo el sustituto. [Manual de pacman](https://man.archlinux.org/man/pacman.8.en).
- Los 207 nombres de paquetes de repositorios se resolvieron en la máquina actual. Ocho proceden exclusivamente de BlackArch en los índices locales, incluido AIDE. `chatgpt-bin` en la línea 26 solo aparece en openai-chatgpt, que el bootstrap no añade. Separar las fuentes e indicar sus requisitos de confianza. Los 18 nombres del AUR estaban disponibles al consultar su API. Eso no prueba compilación, integridad ni compatibilidad.
- `317-361` usa paru sin confirmación y con credenciales sudo mantenidas. Revisar PKGBUILD, fuentes y scripts de instalación antes de aceptar una versión, separar compilación sin privilegios e instalación y aislar fallos. El driver ELAN figura en paquetes-aur.txt:8 y a la vez es «manual» en bootstrap.sh:864-867. Su dependencia libfprint-tod entra en conflicto con libfprint. Dejarlo en una única fase.
- `46-77` crea claves sin frase y acepta la clave del servidor de GitHub obtenida directamente de la red. [ssh-keyscan](https://man.openbsd.org/ssh-keyscan.1) no autentica esa clave. Compararla con una referencia confiable. Si ya existe la privada sin .pub, chmod puede abortar al final. Si falta /etc/hostname, set -e puede impedir el fallback. No cambiar permisos recursivamente a todas las claves.
- El permiso NOPASSWD de `overlays/etc/sudoers.d/caelestia-sddm-sync:10` autoriza cualquier argumento para ese programa. Ajustarlo al único argumento usado, --posthook. El script actual pertenece a root y lee archivos del usuario con privilegios reducidos. No se demostró una escalada. Revisarlo al actualizar el paquete AUR. [Semántica de sudoers](https://man.archlinux.org/man/sudoers.5).

## 2. Qué protecciones se aplican realmente

### AppArmor

El kernel incluye apparmor en la lista LSM. El servicio está deshabilitado y falló en el arranque observado. Hay 578 líneas de error del parser, no necesariamente 578 perfiles distintos. Faltan, entre otras, las abstracciones attached/base y base-strict. Los perfiles concretos NetworkManager y aa-status no tienen propietario según pacman. El historial muestra instalación y retirada de apparmor.d, apparmor.d-base y apparmor.d-tools el 11 de octubre. Es compatible con restos de esa instalación, sin confirmar el origen de cada fichero.

El inventario de procesos mostró dnsmasq y fusermount3 en enforce. No hubo privilegios para enumerar todos los perfiles con aa-status. El notificador sigue activo porque su unidad declara Wants, no requiere éxito del cargador. Además, auditd estaba activo y no se comprobó la entrega de avisos reales mediante journalctl -k. No dar por hecho que toda denegación llegue al escritorio.

El repo no copia esos perfiles huérfanos. Sí tiene una brecha independiente. En `bootstrap.sh:746-778` la lógica únicamente avisa si no detecta apparmor en GRUB. No escribe el parámetro, no verifica la lista activa después del reinicio y no valida perfiles concretos. El README:57 afirma más de lo que prueba. En la máquina actual el paquete llegó como dependencia de Firejail. Declararlo explícitamente si es requisito. Comenzar con perfiles mantenidos, verificar el arranque real y revisar las etiquetas de las aplicaciones que interese proteger. No retirar perfiles en bloque ni usar complain como solución general. [Manual de aa-status](https://man.archlinux.org/man/aa-status.8.en).

### Firejail

`bootstrap.sh:717-744` refresca la base de lanzadores. El .desktop local, línea 11, antepone Firejail a Master PDF Editor. Existen el ejecutable y el perfil. Una prueba inocua de lectura de la etiqueta del propio proceso bajo ese perfil mostró `firejail-default//&unconfined (enforce)`. No se abrió la GUI ni un documento. En el momento de consulta no había sandboxes activos. Brave es el lector predeterminado, por tanto la apertura habitual de un PDF no pasa por ese lanzador. No equivale a que Brave carezca de su sandbox propio.

Si se quiere aislar solo Master PDF Editor, conservar el lanzador y comprobarlo con la aplicación abierta. Si se quiere usarlo como lector predeterminado, configurar la asociación de application/pdf explícitamente. Si Firejail o el perfil faltan, el lanzador ya está copiado y puede fallar o tomar otro perfil. Validar primero los requisitos. [Manual de Firejail](https://man.archlinux.org/man/firejail.1.en).

### AIDE, ClamAV y Lynis

Los temporizadores diarios de AIDE y ClamAV y el semanal de Lynis tienen ejecuciones recientes. FreshClam está activo. El último resumen legible de ClamAV contabilizó 369 archivos y cero infectados. No acredita una exploración de todo el equipo. El daemon y la vigilancia en acceso están desactivados, coherente con el escaneo por lotes. El hook antiguo de AIDE está renombrado a .disabled.

- En una simulación aislada, `aide-check-run:15-19` devolvió éxito sin base y `clamav-scan-run:40-52` también ante un error simulado de clamscan con código 2. Devolver fallo por errores operativos y distinguirlos de diferencias o detecciones. Añadir registro persistente de la última comprobación válida y avisos pendientes.
- `clamav-scan-run:15-32` depende de la primera sesión encontrada. Sin sesión puede limitarse a /tmp y /var/tmp. `security-notify:22-41` descarta avisos si no encuentra un bus. Fijar el usuario objetivo al instalar, resolver su HOME independientemente de la sesión y entregar avisos al iniciar sesión. Restringir permisos del informe de ClamAV, hoy 0644. Separar horarios de ambos escaneos. Los dos tienen la misma ventana de 15 minutos y pueden coincidir al recuperar ejecuciones perdidas. [Temporizadores de systemd](https://man.archlinux.org/man/systemd.timer.5.en).
- La base inicial se crea antes del AUR, pero después de CachyOS y BlackArch. El paquete de AIDE de BlackArch incluye reglas específicas y una regla general /etc PERMS sin hash de contenido. No hay cobertura general del HOME. No pude leer /etc/aide.conf activo, por lo que esta observación corresponde al archivo que distribuiría el paquete. Versionar una política con hashes para sudoers.d, systemd, sysctl.d, pacman y archivos de arranque relevantes. [Reglas de AIDE](https://manpages.debian.org/trixie/aide/aide.conf.5.en.html).
- `aide-init` acepta el disco actual completo y sustituye la referencia previa. Conservar la anterior fuera del equipo, excluir concurrencia entre operaciones y promover los mismos datos revisados. El prompt es apoyo para revisar, no prueba de confianza. Una base existente solo se comprueba por tamaño. El script aplicar-aide.sh asume que existe y el bootstrap únicamente reconoce una versión del hook antiguo. Lynis genera informe semanal sin resumen automático. Su prompt debería verificar si sshd está expuesto y las capas activas en vez de darlo por hecho.

### Red, kernel y copias de seguridad

- UFW figura activo, con entrada y reenvío denegados por defecto y salida permitida en la configuración. Se conservan excepciones locales para ap0 y virbr0. No se inspeccionó el conjunto efectivo de reglas del kernel con privilegios administrativos. La VM Docker actual no necesita esas excepciones. Revisarlas según las otras VM y el hotspot. No asumir que conservar las existentes las reproduce tras formatear.
- `bootstrap.sh:698-715` instala 99-hardening.conf, pero el archivo no existe en el equipo actual. Cinco valores efectivos difieren, kptr_restrict, kexec_load_disabled, send_redirects en all y default y log_martians en all. El script declara éxito incluso si sysctl avisa. Validar después de aplicar y reiniciar. Revisar rp_filter estricto con los VPN y el hotspot antes de fijarlo.
- Timeshift tiene todas las programaciones desactivadas y cronie está inactivo. smartd y haveged están inactivos. El repo no automatiza copias, monitorización de discos o la necesidad de un daemon de entropía. Decidir si usar Timeshift y smartd. No activar servicios solo por estar instalados. Una instantánea en el disco que se va a formatear no basta. Ensayar restauración de proyectos, secretos y volúmenes en otra unidad.
- Nipe se instala con Status.pm modificado, pero la prueba en ese módulo fuerza la consulta por SOCKS de Tor. Un resultado positivo solo demuestra la ruta de esa consulta. No acredita la ruta de las demás aplicaciones. El archivo instalado puede ser reemplazado por el gestor de paquetes.

## 3. Diferencias funcionales después de formatear

| Área | Observación y cambio sugerido |
|---|---|
| Red | Se instala NetworkManager pero se presupone ya habilitado. La máquina usa wifi.backend=iwd en un archivo no versionado. El DNS estático sustituye incluso symlinks de resolv.conf. Comprobar DNS de VPN y redes con portal, y preservar la configuración anterior. |
| Memoria | zram-generator está listado sin el archivo /etc/systemd/zram-generator.conf de la máquina. Comprobar el resultado de zram y prioridades de swap al arrancar. |
| Impresión y auditoría | CUPS y auditd están habilitados hoy. El bootstrap no reproduce explícitamente esa habilitación. Decidir cuáles se necesitan y verificar tras reiniciar. |
| OneDrive | Los enlaces Documents y Pictures se crean antes de autenticar OneDrive. Si ya hay directorios reales se mantienen y no se integran. post-bootstrap.sh:78-95 intenta habilitar la unidad aun si la autenticación dio error. Documentar el segundo script y validar sincronización real. |
| Git | post-bootstrap.sh:29-43 cambia el origen también en repos que podrían ser forks. Comparar URL antes de cambiarla. Las cuatro direcciones HTTPS de clonación respondieron al consultar la disponibilidad. |
| Caelestia | clst.sh sustituye archivos del paquete y necesita reaplicación. Quitar noctalia-qs sin comprobar dependencias puede dejar roto el escritorio. Evitar fijar para siempre una incompatibilidad puntual con Qt. En Content.qml:58 subir desde hibernar vuelve a apagar y salta cerrar sesión. |
| SDDM | Se copia el tema aunque su paquete AUR pueda fallar. Validar que existe antes de seleccionarlo. El cli.json que instala los posthooks no existe hoy en la ruta esperada. Verificar que el tema se regenera al cambiar el fondo. |
| Hyprland | execs.lua:22-23 intenta ejecutar un agente de GeoClue y gammastep ausentes. También faltan ydotool y el tema sweet-cursors en la ubicación global. env.lua:27 fija UID 1000. Usar XDG_RUNTIME_DIR. Los nombres de monitor contienen un identificador físico y no sirven para otra pantalla. |
| Privacidad | execs.lua:10-14 guarda historial de texto e imágenes y vacía la papelera de más de 30 días. keybinds.lua:186-188 marca como disponible bajo bloqueo el pegado del último elemento y lo pasa como argumento. Quitar ese permiso, revisar también Print y no guardar contenido sensible. No se verificó exposición en el bloqueo. |
| Shell y GRUB | .bashrc llama a kiro en el terminal de Kiro, pero aquí solo encontré kiro-cli. El tema de GRUB referencia boot_menu_*.png sin imágenes con ese prefijo en el repo. Comprobar la apariencia tras instalar. |
| Privacidad del repo | Se versionan un avatar .face, identificadores de monitor y el identificador de informes de fallos de Kiro. Revisarlos antes de publicar. No se detectó una clave privada evidente en los archivos de texto revisados. |

## 4. Docker, sincronización y herramientas sueltas

- La prueba temporal previa validó KVM, Docker, Compose, Buildx, persistencia, systemd de usuario, VirtioFS y puertos locales. La auditoría actual no reinstaló la VM. No existe aún en el host el ejecutable instalado ni su unidad, coherente con haber probado en un entorno temporal.
- `bootstrap.sh:781-788` anuncia disponibilidad tras crear Projects, sin verificar todos los paquetes, acceso a KVM, rangos de UID/GID, plugins ni unidad. El comando de inicio debería comprobarlos antes de descargar y explicar el requisito que falta. Si ya hay motor local solo se avisa. No se migran automáticamente datos previos.
- `overlays/bin/docker-vm:154-171,259-293` mantiene Portainer en HTTP local y reenvía puertos TCP mediante SSH. El socket concede control del motor invitado y los contenedores con montajes pueden modificar Projects. Mantener las credenciales fuera de ese árbol. El límite de memoria del invitado no incluye toda la memoria usada por QEMU. El control periódico puede tardar en devolver RAM frente a una carga repentina.
- Si Portainer se elimina tras crear el indicador ready, un nuevo start no repite su instalación. Un puerto de proyecto ocupado puede quedar sin redirigir aunque start indique éxito. Añadir diagnóstico de puertos, restauración opcional de Portainer, comprobación de fallo de los plugins y una política de actualización de la imagen LTS y de Debian. No publicar 9000 en la LAN.
- `sync.py:78-129,132-172,174-189` identifica diferencias pero no sabe cuál versión es más reciente. El aviso de Git no detecta una versión antigua ya confirmada. La copia de varios archivos puede quedar a medias si falla una escritura. Los paquetes nativos incluyen cualquier repo habilitado, no solo Arch, y un foráneo puede no existir en AUR. Registrar el repo o advertir sobre fuentes no reproducibles. Los enlaces duros como .bashrc cambian el repo antes de confirmar y no sobreviven a un clon.
- `overlays/bin/flash-iso:14-32` acepta cualquier dispositivo de bloques y lanza dd sin verificar montajes, disco del sistema o confirmación. Debe rechazar destinos peligrosos, mostrar modelo y tamaño, y detenerse si falla dd. `automac` opera sobre todas las interfaces filtradas por texto y anuncia éxito aun cuando fallan comandos. Limitarlo a una interfaz elegida y restaurar el estado inicial.
- `lenovoLogo/change_lenovo_logo.sh:3` ejecuta con sudo -E un ELF mediante ruta relativa al directorio de trabajo. No forma parte del arranque normal. Evitar ejecutarlo hasta comprobar procedencia, versión y compatibilidad. Resolver la ruta desde el directorio del script. No se evaluó el comportamiento interno del binario.
- La documentación no explica en detalle los requisitos de GRUB, red ni el orden del segundo script. Revisar también la excepción antigua de rkhunter en .gitignore y la diferencia entre el nombre Linux del ejemplo y la ruta real en minúsculas.

## 5. Criterios antes del formateo

1. Hacer copia externa comprobada y probar la restauración de archivos y volúmenes. Mantener un medio de recuperación.
2. Probar el bootstrap sobre Arch limpio en una VM desechable con ESP, ext4, GRUB, usuario normal con sudo y red como en la instalación deseada. Registrar paquetes omitidos y comandos fallidos. Probar una segunda ejecución sobre archivos de prueba preexistentes.
3. Reiniciar y comprobar arranque, SDDM, Wi-Fi y DNS. Verificar el kernel elegido, swap, zram y estado de los servicios. Probar hibernación en hardware real con el trabajo guardado.
4. Confirmar perfiles cargados y procesos confinados con aa-status y etiquetas reales. Comprobar Firejail con Master PDF abierto desde el lanzador y también mediante la asociación de PDF. Validar las reglas UFW y los valores sysctl después del reinicio.
5. Repetir las pruebas de error de AIDE y ClamAV. Exigir que se informe de falta de base, firmas y fallos de lectura aunque no haya sesión. Revisar los cambios de AIDE antes de aprobar una referencia nueva. Verificar restauración de la referencia anterior.
6. Confirmar OneDrive, aplicaciones del escritorio y Docker con un proyecto desechable y un volumen persistente. Aceptar el resultado solo si el resumen distingue fallos, pasos opcionales y lo pendiente de intervención humana.

## Alcance de las pruebas

Pasaron la sintaxis de Bash, el parseo de Python y Lua, el JSON de Caelestia y la verificación de unidades de sistema. ShellCheck no detectó errores graves en el bootstrap. El validador de escritorio avisó de dos categorías principales en Master PDF. Se comprobó la resolución de paquetes sin instalarlos. La validación de sintaxis no prueba las APIs del compositor. El acceso en vivo a Hyprland no respondió, no hubo permisos para leer toda la política de AppArmor o el aide.conf instalado y no se probaron firmware, particionado, suspensión, VPN ni recuperación destructiva.

Este informe no supone que todas las configuraciones actuales vengan del repositorio. Es especialmente importante separar los perfiles que persisten en este equipo, la configuración que prepara el bootstrap y los resultados observables únicamente tras el primer reinicio.

</details>
