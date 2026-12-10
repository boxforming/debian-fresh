# strongSwan on Trixie

The recipe builds strongSwan `6.2.0-0+boxforming13.2` for Debian 13 on `amd64` and `arm64`. Its starting point is [Trixie Security's `6.0.1-6+deb13u9`](https://tracker.debian.org/news/1834813/accepted-strongswan-601-6deb13u9-source-into-stable-security/).

## Packaging changes

- `recipe.env` pins both Debian packaging archives by SHA-256 from their `.dsc` files. It also pins the upstream release tarball, signature, and signer fingerprint. The upstream verification key comes from the pinned Trixie Security packaging archive.
- `packaging-overlay.list` lists the files taken from [Debian's `6.2.0-2` upload](https://tracker.debian.org/news/1834367/accepted-strongswan-620-2-source-into-unstable/). It keeps the binary package split and adopts the maintainer's changes for removed plugins, the new `compsigs` plugin, the `/run/strongswan` runtime directory, AppArmor, and systemd service integration. No unstable packages are installed as build dependencies.
- `patch-series` keeps four Debian-specific patches from Trixie and adds the two runtime-directory and service-hardening patches from `6.2.0-2`. The old upstream backports are superseded by fixes in 6.2.0, including fixes split into multiple upstream commits. `rules.patch` corrects the configure option for separately packaged plugins.
- `changelog-entry` describes the local revision. It satisfies the package's internal `>= 6.2.0` dependencies and sorts below Debian's `6.2.0-2`.

## Building

Run **Build strongSwan** in GitHub Actions. The [`prepare-source.sh`](prepare-source.sh) script assembles the quilt source package once. On each native runner, the [shared build script](../build/build-binary.sh) resolves dependencies from the same `.dsc` in a fresh Trixie container, builds as an unprivileged user, and checks the package inventory and versions. The `strongswan-trixie-amd64` and `strongswan-trixie-arm64` artifacts each have a `source/` and `binary/` directory.

The `arm64` build is for Debian 13 on machines such as AWS Graviton and Hetzner CAX. Check with `dpkg --print-architecture`. Use the [APT repository](https://boxforming.github.io/debian-fresh/) for published builds. To try an unpublished ARM build directly from its unpacked Actions artifact, select the matching local packages together:

```bash
sudo apt install \
  ./binary/charon-systemd_*_arm64.deb \
  ./binary/strongswan-swanctl_*_arm64.deb \
  ./binary/strongswan-libcharon_*_arm64.deb \
  ./binary/libstrongswan_*_arm64.deb \
  ./binary/libstrongswan-standard-plugins_*_arm64.deb
```

The first runtime target is `charon-systemd` with `strongswan-swanctl`. Trixie users upgrading existing configs should account for [6.2.0's changes to authentication and proposal defaults](https://www.strongswan.org/blog/2026/12/07/strongswan-6.2.0-released.html), and for upstream disabling IKEv1 by default. A fresh install, an upgrade, and a working IKEv2 tunnel in a booted Trixie VM are still required before publishing a release.
