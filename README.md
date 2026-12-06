# atomic-lxqt

Imagen atómica ([bootc](https://github.com/bootc-dev/bootc)) de **Fedora 45 con
LXQt**, construida con el
[image-template de Universal Blue](https://github.com/ublue-os/image-template).

La idea es tener el modelo de Fedora Silverblue (sistema de solo lectura,
actualizaciones atómicas, `/etc` y `/var` persistentes, apps fuera del sistema)
pero con el escritorio LXQt en lugar de GNOME.

## Base

```
quay.io/fedora/fedora-bootc:45
```

Se parte de `fedora-bootc` y no de una imagen de escritorio para que el
resultado sea realmente "pelado": sin GNOME, sin aplicaciones heredadas y sin
remotos de Flatpak preconfigurados.

## Persistencia de `/etc` y `/var`

Como en Silverblue, el modelo bootc deja `/usr` inmutable y `/etc` + `/var`
escribibles por root y persistentes entre reinicios y actualizaciones. Los archivos que
crea esta imagen en `/etc` (`mimeapps.list`, `sddm.conf.d`, `sudoers.d`,
`dnf/repos.override.d`, `xdg/lxqt`, etc.) son defaults editables: si los cambiás,
el cambio sobrevive al reboot y bootc lo mezcla en los upgrades.

Las cosas que van en `/usr` (la unidad de usuario, el preset, el helper
`open-oauth-callback` y la config de instalación de bootc) son inmutables a
propósito. Para cambiarlas se rebuilda la imagen, o se usan overrides en
`/etc`/`~/.config`.

Comprobación rápida:

```bash
sudo sh -c 'echo test > /etc/.rw-test'
# reiniciar
cat /etc/.rw-test
sudo rm /etc/.rw-test
```

## Blueprint

La receta es deliberadamente corta y usa lo que Fedora ya prueba:

1. `@^lxqt-desktop-environment`, el mismo grupo de entorno que el LXQt Spin.
2. `flatpak`, los portales de LXQt, `qtxdg-tools` y `lxqt-labwc-session`.
3. Se quitan las aplicaciones y la sesión X11/Xorg; queda solo Wayland + labwc.
4. SDDM como display manager y `graphical.target` como target por defecto.
5. Btrfs como filesystem raíz por defecto.

No hay parches propios ni wrappers de `xdg-open`. La única unidad extra es
`lxqt-graphical-session.service`, que activa el target de sesión y el portal.

## Qué incluye

- Identidad de Fedora 45 LXQt (`fedora-release-identity-lxqt`).
- LXQt con **sesión Wayland y labwc** como window manager.
- SDDM como gestor de inicio de sesión, también en Wayland.
- Mesa, drivers de video/entrada y fuentes básicas. Xwayland queda solo para
  aplicaciones X11; no hay sesión X11 ni servidor Xorg.
- NetworkManager con applet de LXQt y soporte Wi-Fi.
- PipeWire + WirePlumber (audio).
- `qtxdg-tools`, necesario para que `xdg-open` abra URLs y archivos desde la
  sesión LXQt (sin él, `xdg-open` falla con exit code 3).
- Flatpak y los portales de escritorio de LXQt, **sin ningún remoto**.
  `flatpak-add-fedora-repos.service` queda enmascarado para que no agregue el
  remoto OCI de Fedora en el primer arranque.
- Btrfs con compresión **zstd:3** y checksums por defecto (CRC32C).
- Fondos de Fedora 45, microcódigo de CPU, módulos de kernel extra y langpacks.
- Los servicios systemd que Fedora trae por defecto, más SDDM y
  `graphical.target`.

## Qué no incluye

- Navegadores preinstalados: Firefox, Chromium, Falkon, Epiphany, etc. Las
  apps se instalan como Flatpak.
- Editor de texto, visor de imágenes, gestor de paquetes gráfico, capturador de
  pantalla ni apps ofimáticas.
- Los remotos de Flatpak `fedora` (incluido el OCI) y `flathub`.
- La sesión X11, Openbox, el servidor Xorg y los drivers Xorg.
- GNOME, GDM ni aplicaciones de otras ediciones.
- Servicios systemd extra (podman.socket, etc.).

Xwayland sigue presente porque `miriway`/SDDM lo requieren; es un puente para
apps X11 dentro de una sesión Wayland, no una sesión X11. Por el mismo motivo
quedan `xauth`, `xinit` y las librerías X11 que usan SDDM y Qt: quitarlas
rompería el escritorio.

La receta completa está en el [`Containerfile`](Containerfile).

## Btrfs y bootloader

El filesystem raíz por defecto es **btrfs**, definido en el `Containerfile`
como `/usr/lib/bootc/install/20-atomic-lxqt.toml`. El ISO además pasa
`--rootfs btrfs` a `bootc-image-builder`.

Las instalaciones desde la ISO montan el root con **zstd nivel 3**
(`rootflags=subvol=root,compress=zstd:3`) y ajustan `/etc/fstab` para que
`/home` y `/var` usen el mismo nivel. Se asume el layout btrfs por defecto de
Fedora (`subvol=root`, `home`, `var`).

Btrfs activa **checksums por defecto** (CRC32C); no hace falta habilitarlos. Si
querés otro algoritmo (`xxhash`, `sha256`, `blake2`), hay que elegirlo al crear
el filesystem con `mkfs.btrfs --csum`; no es un ajuste de la imagen.

La compresión se aplica a las escrituras nuevas; en un `bootc switch` sobre un
sistema ya instalado no se cambian el filesystem ni sus opciones de montaje.

El bootloader es **GRUB2**, que es el camino soportado por Fedora 45 bootc
(backend ostree). Dakota usa `systemd-boot`, pero bootc solo lo soporta con el
backend composefs/UKI; forzarlo sobre una imagen bootc de Fedora rompería la
instalación. Si en el futuro se migra a UKI/composefs, se puede activar.

## Seguridad y root

- SDDM oculta `root` y solo lista usuarios con UID >= 1000. No hay autologin.
- Si `sshd` está instalado, queda con `PermitRootLogin no` y autenticación por
  clave únicamente (sin password).
- `sudo` pide la contraseña **siempre** (`timestamp_timeout=0`), usa `pty` y
  registra los comandos en `/var/log/sudo.log`.
- El usuario diario no se crea en la imagen: lo crea Anaconda. Para darle menos
  privilegios, no marques “Make this user administrator” y creá una cuenta
  admin separada. Si preferís que el usuario diario sea admin, Anaconda lo
  agrega a `wheel` y `sudo` sigue pidiendo contraseña.
- La cuenta de `root` queda bloqueada por defecto, salvo que le pongas una
  contraseña en el instalador.

## FLOSS

El espacio de usuario es **100% FLOSS**: no se instalan OpenH264, paquetes de
RPM Fusion, COPRs, navegadores preinstalados ni apps cerradas. Los repos
`fedora-cisco-openh264`, RPM Fusion y COPR quedan eliminados y deshabilitados
con un override de DNF.

Por decisión de hardware se mantienen `linux-firmware`, los paquetes
`*-firmware` y el microcódigo de CPU: son blobs propietarios que Fedora
distribuye para que funcionen Wi-Fi, GPU y audio. Quitarlos daría un FLOSS más
estricto, pero muchos equipos perderían esos periféricos.

### xdg-open en LXQt

`xdg-utils` detecta LXQt y delega la apertura de URLs y archivos en
`qtxdg-mat open`. Ese binario lo provee `qtxdg-tools`, que por eso forma parte
de la receta. Sin él, cualquier `xdg-open` termina con:

```text
xdg-open: no method available for opening 'https://example.com'
```

En una sesión gráfica LXQt, la verificación es:

```bash
rpm -q qtxdg-tools
command -v qtxdg-mat
XDG_UTILS_DEBUG_LEVEL=2 xdg-open https://example.com
```

Debe mostrar `Selected DE lxqt` y salir con código 0.

## Portales, OAuth y Ladybird

La sesión LXQt Wayland no activa `graphical-session.target` por sí sola. La
imagen instala `lxqt-graphical-session.service` y lo habilita con un preset;
esa unidad activa el target y arranca `xdg-desktop-portal`, que necesita el
`Requisite=graphical-session.target`.

Los schemes de Desktop Plus quedan pre-registrados en
`/etc/xdg/mimeapps.list`:

```text
x-scheme-handler/x-github-client=desktop-plus.desktop
x-scheme-handler/x-github-desktop-auth=desktop-plus.desktop
```

Ladybird Flatpak tiene un bug upstream
([ladybird#15570](https://github.com/LadybirdBrowser/ladybird/issues/15570)):
resuelve los handlers dentro del sandbox y no ve los `.desktop` del host. No se
arregla desde la distro y **no** hay que darle `--filesystem=host` ni
`--talk-name=org.freedesktop.Flatpak`.

Opciones para el callback OAuth:

1. Usar un navegador del host (Firefox/Chromium RPM) para el login; el callback
   vuelve solo a Desktop Plus.
2. Con Ladybird: copiar el link de callback al portapapeles y ejecutar:

   ```bash
   open-oauth-callback
   ```

   El helper `open-oauth-callback` extrae
   `x-github-desktop-auth://...` del portapapeles y lo abre con `xdg-open`.
   Requiere `wl-clipboard`, que ya viene en la imagen.

Verificación rápida en una sesión gráfica real:

```bash
rpm -q qtxdg-tools xdg-desktop-portal-lxqt
command -v qtxdg-mat
systemctl --user is-active graphical-session.target
systemctl --user is-active xdg-desktop-portal.service
XDG_UTILS_DEBUG_LEVEL=2 xdg-open https://example.com
```

## Construir en GitHub

No hace falta compilar localmente. El flujo es:

1. Push a `main` → [`.github/workflows/build.yml`](.github/workflows/build.yml)
   construye, firma y publica `ghcr.io/nicobm/atomic-lxqt:latest`.
2. En GitHub, **Actions → Build ISO → Run workflow**. Eso genera la ISO con
   `bootc-image-builder` y la deja como artifact para descargar.

La ISO usa btrfs por defecto y Anaconda como instalador.

## Cambiar un sistema existente a esta imagen

Desde un Fedora Silverblue, Kinoite o cualquier sistema bootc:

```bash
sudo bootc switch ghcr.io/nicobm/atomic-lxqt:latest
sudo systemctl reboot
```

## Firma de la imagen

El workflow de GitHub Actions firma la imagen con Cosign. Para que el build
publique, hay que crear el par de claves y guardar la privada como secreto
`SIGNING_SECRET` en el repositorio:

```bash
COSIGN_PASSWORD="" cosign generate-key-pair
gh secret set SIGNING_SECRET < cosign.key
```

`cosign.key` está en `.gitignore`; no se debe commitear.

## GitHub Actions

- [`.github/workflows/build.yml`](.github/workflows/build.yml): construye y
  publica `ghcr.io/nicobm/atomic-lxqt` en cada push a `main` y una vez al día.
- [`.github/workflows/build-disk.yml`](.github/workflows/build-disk.yml):
  genera la ISO de instalación con `bootc-image-builder` (`anaconda-iso`,
  btrfs). Se ejecuta a mano desde Actions.

Si cambiás `REPO_ORGANIZATION` o `IMAGE_NAME`, actualizá también
[`disk_config/iso.toml`](disk_config/iso.toml) y las variables de
`build-disk.yml`.

## Estructura

```
Containerfile              toda la receta: LXQt, Flatpak, Wayland/labwc,
                           btrfs, servicios y limpieza
disk_config/iso.toml       configuración de bootc-image-builder para la ISO
image-template.env         nombre, dueño, descripción y tag de la imagen
Justfile                   recetas usadas por el CI de la imagen
.github/workflows/         CI de imagen y de ISO
```

## Agregar software

La filosofía de la imagen es no incluir aplicaciones. Para el usuario final lo
recomendado es Flatpak: la imagen trae `flatpak` y los portales, pero ningún
remoto. Por ejemplo:

```bash
flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
flatpak install flathub org.mozilla.firefox
```

Si querés que una aplicación forme parte de la imagen, agregala al
`dnf5 install` del `Containerfile` y volvé a compilar.

## Notas

- Fedora no publica una edición "Workstation LXQt": el escritorio LXQt se
  distribuye como *Fedora LXQt Spin*. Esta imagen toma ese conjunto de
  paquetes y lo lleva al modelo atómico de Silverblue.
- El `Containerfile` y los workflows están basados en
  [ublue-os/image-template](https://github.com/ublue-os/image-template)
  (Apache-2.0). Ver [`NOTICE`](NOTICE).
- Se revisó el repo histórico
  [ublue-os/lxqt](https://github.com/ublue-os/lxqt) (archivado, Fedora 37 y
  manifiestos rpm-ostree) como referencia del set de paquetes y del
  `graphical.target`. No se usa como base porque está congelado, usa el modelo
  rpm-ostree de 2024 y `xdg-desktop-portal-kde`. Acá se usa bootc, Fedora 45,
  LXQt con sesión Wayland/labwc y `xdg-desktop-portal-lxqt`.
- De [ublue-os/bazzite](https://github.com/ublue-os/bazzite) se tomó la forma de
  fijar btrfs por defecto en `/usr/lib/bootc/install/*.toml` y el flujo de
  publicación de la imagen en GHCR.
- De [projectbluefin/dakota](https://github.com/projectbluefin/dakota) se tomó
  la idea de `systemd-boot`, pero **no se aplicó**: bootc solo lo soporta con
  composefs/UKI y Fedora 45 bootc usa ostree + GRUB2.
