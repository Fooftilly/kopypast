# Compatibility

Kopypast declares Plasma 6.0 as its minimum (`X-Plasma-API-Minimum-Version`
in `package/metadata.json`). The optional native module needs Qt 6.5 or later
(`native/CMakeLists.txt`). The widget itself is plain QML and needs no
compiled code.

## Tested versions

| Environment | Plasma | Qt | Kirigami | Pure QML | Native module | X11 | Wayland |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Arch Linux (rolling) | current | current | current | yes | yes | yes | yes |
| Debian 13 "trixie" | 6.3 | 6.8 | 6.13 | yes | yes | yes | yes |
| Qt 6.5.3 from the Qt online installer | none | 6.5 | none | no | yes | no | no |

The Arch rows are the jobs in `.github/workflows/plasmoid.yml` and
`native-fileio.yml`. The other rows are `.github/workflows/compatibility.yml`,
which runs on every pull request and every Monday. Each Debian run writes the
exact package versions to its job summary. The first passing run, on
2026-11-28, used libplasma 6.3.5, plasma-workspace 6.3.6, plasma-sdk 6.3.4,
Kirigami 6.13.0, Qt 6.8.2 and Weston 14.0.2.

Debian 13 is the oldest maintained distribution release that ships Plasma 6.
No maintained distribution ships Plasma 6.0 to 6.2 any more, so those
releases are supported on a best-effort basis: the widget uses no newer API
that we know of, but nothing tests them. Report a problem on one of them and
it will be fixed or the declared minimum raised.

No maintained distribution ships Qt 6.5 to 6.7 with Plasma 6 either. The Qt 6.5
job therefore builds the native module against Qt's own 6.5.3 build and runs
its `ctest` suite, without Plasma.

## What each environment checks

Debian 13, in one job:

- translation catalogs compile and match the sources
- the Qt Quick unit tests in `tests/`
- the native module builds and passes its tests, then loads from its install
  prefix in the backup file dialog and clipboard writer tests
- `integration/smoke.sh` on X11 and on Wayland: install the package with
  `kpackagetool6`, load it in `plasmoidviewer`, check the popup and the
  focus-loss settings, run the Kirigami tests in `integration/` and copy to a
  second process
- `integration/popup-clipboard.sh` on X11 and Wayland: copy from the popup
  through the native module and read the text from another client

Qt 6.5: configure, build and `ctest` for `native/`.

## Limits of these tests

- The widget runs in `plasmoidviewer`, not in a full Plasma session. Panels,
  the system tray, global shortcuts and KWin are not tested; panel behavior is
  tracked in #89.
- X11 runs on Xvfb. Wayland runs on Weston with its X11 backend, not on KWin.
- Rendering uses Qt's software backend.
- Debian packages split QML modules finely. If a module is missing on another
  distribution the widget fails to load with `module "…" is not installed`;
  the Debian job lists the packages it needs.

## Running a check locally

The Debian job needs only Docker:

```sh
docker run --rm -it -v "$PWD:/src" -w /src debian:trixie bash
```

Then run the install and test commands from the `debian-13` job in
`.github/workflows/compatibility.yml`.
