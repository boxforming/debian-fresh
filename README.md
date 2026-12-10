# Debian package builder

Build newer upstream releases for Debian stable using the stable release's Debian packaging as the starting point. The first target is **strongSwan 6.2.0 for Debian 13 (Trixie), amd64 and arm64**.

## Plan

1. **Prepare the source.** Pin the Debian source revision, preferably the one from the security archive, and verify the upstream release signature and checksum. Keep a reviewed packaging delta for each release. Retire security patches only after verifying that the new upstream release includes the fixes.
2. **Build in a clean Trixie environment.** Use an unmodified Trixie Security rebuild as a reference. Build a `3.0 (quilt)` source package for the new version and use it to build the complete binary package set, including `Architecture: all` packages. Use only `trixie`, `trixie-updates`, and `trixie-security` for dependencies. Keep the package's build tests enabled and retain the `.dsc`, source tarballs, `.deb` files, `.changes`, and `.buildinfo`.
3. **Verify installation and upgrade.** Run Lintian and compare package names, dependencies, and installed files with the Trixie baseline. In a booted Trixie VM, test a clean install and a Trixie Security upgrade, preserve an edited configuration, check `strongswan.service` and `swanctl`, and pass traffic through a local IKEv2 tunnel. Test the legacy starter path separately if it's supported.
4. **Publish the tested artifacts.** Promote the same artifacts from a successful build to a signed APT repository on GitHub Pages and archive the complete build on GitHub Releases. Keep signing and release permissions out of PR builds.
5. **Add more packages and architectures.** Extract a reusable workflow once there's a second package recipe. Publish architecture-independent packages once per version when extending the APT archive to more architectures. Release discovery can open review PRs with updated recipes.

## First build

The [strongSwan recipe](strongswan/README.md) starts from Debian Security's `6.0.1-6+deb13u9`, uses Debian unstable's `6.2.0-2` as a reference for the packaging changes, and produces local version `6.2.0-0+boxforming13.1`.

The [Build strongSwan workflow](.github/workflows/strongswan.yml) prepares one source package and builds it natively for `amd64` and `arm64` in Trixie containers. It checks the binary package inventory and uploads an Actions artifact for each architecture. The [publish workflow](.github/workflows/publish-apt.yml) currently tests and publishes the signed `amd64` archive. The service and upgrade checks in a booted VM remain separate.

## Publishing and installing

Install from the [Boxforming APT repository](https://boxforming.github.io/debian-fresh/). Verify the primary RSA-4096 key fingerprint before installing the key: `199E 30F3 98E8 C737 B1D3  32F0 4E56 F5B7 6A60 A138`.

See the [APT repository setup and release guide](apt/README.md) for signing-key setup, Pages configuration, and the publication process.
