#!/usr/bin/env python3
"""Sincronización interactiva del sistema hacia el bootstrap."""
import argparse
import difflib
import io
import os
from pathlib import Path
import stat
import subprocess
import sys
import tarfile
import tempfile

ROOT = Path(__file__).resolve().parent
OVER = ROOT / "overlays"
QS = Path("/etc/xdg/quickshell/caelestia")
SPECIAL = {
    "etc/quickshell/Content.qml": QS / "modules/session/Content.qml",
    "etc/quickshell/bongocat.gif": QS / "assets/bongocat.gif",
    "etc/sddm/sddm.conf": Path("/etc/sddm.conf"),
    "home/.config/nipe/Status.pm": Path("/usr/share/nipe/lib/Nipe/Utils/Status.pm"),
    "home/.config/oh-my-bash/lambda.theme.sh":
        Path.home() / ".config/oh-my-bash/themes/lambda/lambda.theme.sh",
}
BASE = {"home": Path.home(), "bin": Path("/usr/local/bin"),
        "etc": Path("/etc"), "boot": Path("/boot")}


def preview(old, new):
    try:
        if b"\0" not in old + new:
            for line in difflib.unified_diff(old.decode().splitlines(True),
                                             new.decode().splitlines(True),
                                             "repo", "sistema"):
                print("".join(c if c.isprintable() or c == "\t" else repr(c)[1:-1]
                              for c in line.removesuffix("\n")))
            return
    except UnicodeDecodeError:
        pass
    print(f"Binario: {len(old)} → {len(new)} bytes")


def choose(label, dry, diff=None):
    print(label)
    if dry:
        return False
    while True:
        answer = input("  ¿Incluir? [s/N" + ("/d=diff" if diff else "") +
                       "/q=cancelar] ").strip().lower()
        if answer in ("s", "si", "sí"):
            return True
        if answer in ("", "n", "no"):
            return False
        if answer == "q":
            raise KeyboardInterrupt
        if answer == "d" and diff:
            preview(*diff)


GRUB = Path("/boot/grub/themes/yorha")


def read_grub():
    # Una sola lectura privilegiada. Nunca extraer el archivo tar al disco.
    names = [p.name for p in (OVER / GRUB.relative_to("/")).iterdir()
             if not p.is_symlink() and p.is_file()]
    result = subprocess.run(
        ["sudo", "--", "/usr/bin/tar", "-cf", "-", "--no-recursion",
         "-C", str(GRUB), "--", *names], stdout=subprocess.PIPE)
    if result.returncode:
        print("No se pudo leer el tema completo. Se omite GRUB.")
        return {}
    with tarfile.open(fileobj=io.BytesIO(result.stdout), mode="r:") as archive:
        return {GRUB / m.name: archive.extractfile(m).read() for m in archive
                if m.isfile() and m.name in names}


def overlays(plan, dry, with_grub=False):
    skipped = {}
    grub = None
    for dst in sorted(OVER.rglob("*")):
        rel = dst.relative_to(OVER)
        if dst.is_symlink() or rel.parts[0] not in BASE:
            continue
        if not dst.is_file() or rel.parts[:2] == ("etc", "sudoers.d"):
            continue  # Plantilla con __TARGET_USER__, nunca importar el usuario real.
        src = SPECIAL.get(str(rel), BASE[rel.parts[0]] / Path(*rel.parts[1:]))
        try:
            old = dst.read_bytes()
            try:
                info = src.lstat()
                if not stat.S_ISREG(info.st_mode):
                    skipped.setdefault("enlace o archivo especial", []).append(src)
                    continue
                if dst.samefile(src):
                    print(f"= {rel} (enlace duro, ya comparte contenido)")
                    continue
                new = src.read_bytes()
            except PermissionError:
                if src.parent != GRUB:
                    raise
                if grub is None:
                    allowed = with_grub or (not dry and sys.stdin.isatty() and
                        input("¿Leer el tema de GRUB con sudo? [s/N] ").strip().lower() in ("s", "si", "sí"))
                    grub = {}
                    if allowed:
                        grub = read_grub()
                    else:
                        print("Para comparar GRUB usa ./sync.py overlays --grub")
                if src not in grub:
                    skipped.setdefault("GRUB sin verificar", []).append(src)
                    continue
                new = grub[src]
        except OSError as exc:
            skipped.setdefault(exc.strerror, []).append(src)
            continue
        if old == new:
            continue
        dirty = subprocess.run(["git", "status", "--porcelain", "--", str(dst)],
                               cwd=ROOT, capture_output=True, check=True).stdout
        label = f"~ {rel} ← {src}"
        if dirty:
            label += "  [¡cambios locales en el repo!]"
        if choose(label, dry, (old, new)):
            plan[dst] = (old, new)
    for reason, paths in skipped.items():
        print(f"Sin comparar ({reason}): {len(paths)}. Se conservan.")
        if dry:
            print(*paths, sep="\n")


def packages(plan, dry, removals):
    files = [ROOT / f"paquetes-{name}.txt" for name in ("oficiales", "aur")]
    original = [p.read_bytes() for p in files]
    lines = [data.decode().splitlines(keepends=True) for data in original]
    current = [{s.strip() for s in group if s.strip() and not s.lstrip().startswith("#")}
               for group in lines]
    installed = []
    for flag in ("-Qqen", "-Qqem"):
        result = subprocess.run(["pacman", flag], stdout=subprocess.PIPE,
                                text=True, check=True)
        installed.append(set(result.stdout.splitlines()))
    names = ["repos", "foráneos/AUR"]
    for name in sorted(set.union(*installed, *current)):
        before = {i for i in range(2) if name in current[i]}
        after = {i for i in range(2) if name in installed[i]}
        if before == after or (not after and not removals):
            continue
        source = " y ".join(names[i] for i in sorted(before))
        target = " y ".join(names[i] for i in sorted(after))
        if not before:
            label = f"+ {name} ({target})"
        elif not after:
            label = f"- {name} ({source}, ya no figura como explícito)"
        else:
            label = f"↔ {name} ({source} → {target})"
        if not choose(label, dry):
            continue
        for i in before - after:
            lines[i] = [s for s in lines[i] if s.strip() != name]
        for i in after - before:
            group = lines[i]
            pos = next((j for j, s in enumerate(group) if s.strip() > name
                        and not s.lstrip().startswith("#")), len(group))
            if pos and not group[pos-1].endswith("\n"):
                group[pos-1] += "\n"
            group.insert(pos, name + "\n")
    for path, old, group in zip(files, original, lines):
        new = "".join(group).encode()
        if old != new:
            plan[path] = (old, new)


def save(plan):
    for path, (old, _) in plan.items():
        if path.is_symlink() or path.resolve() != path or path.read_bytes() != old:
            raise ValueError(f"Destino modificado o enlazado: {path}")
    for path, (_, new) in plan.items():
        with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
            tmp = Path(f.name)
            try:
                f.write(new)
                f.flush()
                tmp.chmod(stat.S_IMODE(path.stat().st_mode))
                tmp.replace(path)
            finally:
                tmp.unlink(missing_ok=True)
        print(f"Guardado: {path.relative_to(ROOT)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("grupo", choices=["todo", "overlays", "paquetes"],
                        nargs="?", default="todo")
    parser.add_argument("--dry-run", action="store_true", help="listar sin preguntar ni escribir")
    parser.add_argument("--bajas", action="store_true", help="ofrecer quitar paquetes de las listas")
    parser.add_argument("--grub", action="store_true", help="permitir sudo para leer el tema de GRUB")
    args = parser.parse_args()
    if os.geteuid() == 0:
        parser.error("Ejecuta sin sudo. Para leer GRUB usa ./sync.py --grub")
    plan = {}
    if args.grupo != "paquetes":
        overlays(plan, args.dry_run, args.grub)
    if args.grupo != "overlays":
        packages(plan, args.dry_run, args.bajas)
    if not plan:
        print("Sin escrituras.")
        return
    print("Archivos seleccionados:", *(p.relative_to(ROOT) for p in plan), sep="\n  ")
    for path, data in plan.items():
        if path.parent == ROOT:
            preview(*data)
    if input("¿Guardar en el repo? [s/N] ").strip().lower() in ("s", "sí", "si"):
        save(plan)
    else:
        print("Cancelado.")


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, EOFError):
        sys.exit("\nInterrumpido.")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Error: {error}")
