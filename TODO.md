# Pendientes de seguridad

- [ ] Revisar y acotar las reglas UFW de `virbr0` sin interrumpir la red de las máquinas virtuales.
- [ ] Investigar las denegaciones de AppArmor de `fusermount3`, incluida la limpieza automática de montajes FUSE, sin ocultar las notificaciones.
- [ ] Revisar los avisos de `arch-audit` por CVE y versión, contrastando los paquetes de CachyOS y los avisos antiguos sin versión corregida registrada.
- [ ] Investigar el confinamiento de los procesos QtWebEngine de ZapZap antes de cambiar su perfil.
- [ ] Comprobar DNS con Tailscale conectado y desconectado si reaparecen fallos de resolución.

## Caelestia

- [ ] Actualizar el sincronizador de SDDM: su ruta de ejecución normal usa `scheme get --variant` y `scheme set` con varias opciones a la vez, incompatibles con Caelestia CLI 2.0. Comprobar también la generación del tema antes de modificar el archivo instalado por el paquete.
- [ ] Eliminar todas las referencias a swappy
