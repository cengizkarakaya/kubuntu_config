# Physics education tools (opt-in)

This profile is separate from bootstrap, the signed science APT profile and
`sysup`. It does not change GeoGebra or install a system package. Run as your
regular desktop user on Kubuntu:

```bash
cd ~/kubuntu_config
python3 scripts/install-physics-education.py --plan
python3 scripts/install-physics-education.py --install
```

## PhET

PhET does not offer its full desktop app for Linux. Its
[official offline instructions](https://phet.colorado.edu/en/offline-access)
support individual HTML5 simulations. This profile installs Turkish standalone
copies of Pendulum Lab, Wave Interference and Circuit Construction Kit: DC.
Open **PhET Fizik Laboratuvarı** from the application menu, or open
`~/PhET/index.html` in your browser. The visible home directory allows
[Firefox Snap to read the files](https://documentation.ubuntu.com/security/security-features/privilege-restriction/snap-confinement/)
without weakening confinement. No local web server is needed.
If you installed the previous profile, rerun `--phet-only` or `--launchers` to reuse verified
local files and refresh the KDE launcher. The previous files remain untouched.
Use `--phet-only` if you do not want the Tracker downloads.

## Tracker Online (KDE shortcut)

To add **PhET Fizik Laboratuvarı** and **Tracker Online** to the KDE application
menu without downloading the Tracker desktop installers, run:

```bash
python3 scripts/install-physics-education.py --launchers
```

This creates a user-local shortcut to [Tracker Online](https://opensourcephysics.github.io/tracker-online/index.html)
in the default browser. The first visit needs internet; after the browser has
cached the app, local videos can work offline. The PhET entry opens local files.
To place both entries in an existing top-level **Physics** submenu created by
KMenuEdit, close KMenuEdit and run the explicit menu-only step:

```bash
python3 scripts/install-physics-education.py --physics-menu-plan &&
python3 scripts/install-physics-education.py --physics-menu &&
kbuildsycoca6 --noincremental
```

The installer changes only Physics, backs up the existing menu privately,
and refuses unfamiliar layouts. It neither creates a new Physics category
nor changes the rest of the menu. `--launchers` alone leaves the layout untouched.

## Tracker desktop (optional)

The [upstream downloads](https://opensourcephysics.github.io/tracker-website/)
currently pair the Linux x86-64 **6.2.0** base installer with a **6.3.5** upgrade.
The script downloads both (about 137 MiB total) and prints the two exact
commands; it **does not execute the installers**. Run the first one as your
desktop user and choose a writable per-user destination, for example
`~/.local/opt/tracker`, not `/opt/tracker`. After the base installation
succeeds, run the second command and point it at the same installation.
Do not run either as root. Check **Help → About** and open a short MP4 to
verify the version and video engine on your own desktop. This is an
[upstream standalone installation](https://opensourcephysics.github.io/tracker-website/installers/installer_help.html),
not an APT/Flatpak package.

The script uses fixed official URLs and SHA-256 pins measured from the
official HTTPS downloads reviewed on 13 December 2026; these are not signed
publisher checksums. It refuses to publish a download if the bytes do not
match and never overwrites a different existing file. To refresh either
tool, review the new upstream version and digest before changing the pins.
No binary or simulation HTML is stored in Git.
