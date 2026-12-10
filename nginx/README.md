# NGINX on Trixie

The recipe builds upstream NGINX [1.30.9](https://nginx.org/en/download.html) as `1.30.9-0+boxforming13.2` for `amd64` and `arm64`. It starts from Debian Security’s `1.26.3-3+deb13u12` packaging, keeping Debian’s package names, service, and `/etc/nginx` layout. It uses Debian’s `1.30.6-7` packaging only for the refreshed SSL callback patch and the updated upstream README path.

The archive includes `nginx-core`, `nginx-light`, `nginx-full`, and `nginx-extras`. It rebuilds the [22 pinned Trixie module source packages](modules.list) against `nginx-abi-1.30.9-1`, including the `njs` CLI and NDK development headers. The build downloads the module source packages through Debian’s signed index and installs the new `nginx-dev` and NDK in the build containers before building their consumers.

Run **Build nginx** in GitHub Actions to prepare the sources and both native builds. The [publish workflow](../apt/README.md#publish-a-build) tests an upgrade from Trixie’s `nginx-extras`, installs the rest of the rebuilt modules, preserves an edited `nginx.conf`, and checks that NGINX loads the modules and serves HTTP.

To install after adding the [Boxforming APT repository](https://boxforming.github.io/debian-fresh/):

```bash
sudo apt update
sudo apt install -t boxforming-trixie nginx-extras
nginx -v
```

Use `nginx-full` for Debian’s full module selection, `nginx-core` for its standard selection of bundled modules, or `nginx` for the base server package. Modules installed outside APT also need a compatible build.

Bump `module_revision` in `recipe.env` when rebuilding these packages against a new ABI so APT can distinguish the builds.
