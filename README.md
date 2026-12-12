# Debian package builder

Build newer upstream releases of **strongSwan and NGINX** for Debian 13 (Trixie) on `amd64` and `arm64`, starting from Debian’s stable packaging.

## Plan

1. **Prepare the source.** Pin the Debian source revision, preferably the one from the security archive, and verify the upstream release signature and checksum. Keep a reviewed packaging delta for each release. Retire security patches only after verifying that the new upstream release includes the fixes.
2. **Build in a clean Trixie environment.** Use an unmodified Trixie Security rebuild as a reference. Build a `3.0 (quilt)` source package for the new version and use it to build the complete binary package set, including `Architecture: all` packages. Use only `trixie`, `trixie-updates`, and `trixie-security` for dependencies. Keep the package's build tests enabled and retain the `.dsc`, source tarballs, `.deb` files, `.changes`, and `.buildinfo`.
3. **Verify installation and upgrade.** Run Lintian and compare package names, dependencies, and installed files with the Trixie baseline. In a booted Trixie VM, test a clean install and a Trixie Security upgrade, preserve an edited configuration, check `strongswan.service` and `swanctl`, and pass traffic through a local IKEv2 tunnel. Test the legacy starter path separately if it's supported.
4. **Publish the tested artifacts.** Promote the same artifacts from a successful build to a signed APT repository on GitHub Pages and archive the complete build on GitHub Releases. Keep signing and release permissions out of PR builds.
5. **Check for upstream releases.** The [update workflow](.github/workflows/check-updates.yml) runs daily at 06:17 UTC. It verifies newer upstream tarballs, opens a single draft PR per package version, and starts native candidate builds. It skips versions with an existing PR, including closed ones. After reviewing and merging an update, build on the default branch before using the separate manual publish workflow.

## Packages

- [strongSwan](strongswan/README.md) `6.2.0-0+boxforming13.2`, based on Debian Security’s `6.0.1-6+deb13u9`.
- [NGINX](nginx/README.md) `1.30.9-0+boxforming13.2`, based on Debian Security’s `1.26.3-3+deb13u12`, with `nginx-full`, `nginx-extras`, and rebuilt Trixie modules.

The [shared build workflow](.github/workflows/build-package.yml) prepares one source package and builds it natively for both architectures in Trixie containers. The [publish workflow](.github/workflows/publish-apt.yml) retains the other package family in the archive and tests both architectures before deployment.

## Publishing and installing

Install from the [Boxforming APT repository](https://boxforming.github.io/debian-fresh/). Verify the primary RSA-4096 key fingerprint before installing the key: `199E 30F3 98E8 C737 B1D3  32F0 4E56 F5B7 6A60 A138`.

See the [APT repository setup and release guide](apt/README.md) for signing-key setup, Pages configuration, and the publication process.
