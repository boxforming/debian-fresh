# NGINX on Trixie

The recipe builds upstream NGINX [1.30.9](https://nginx.org/en/download.html) as `1.30.9-0+boxforming13.1` for `amd64` and `arm64`. It starts from Debian Security’s `1.26.3-3+deb13u12` packaging, keeping Debian’s package names, service, and `/etc/nginx` layout. It uses Debian’s `1.30.6-7` packaging only for the refreshed SSL callback patch and the updated upstream README path.

The build includes `nginx`, `nginx-common`, `nginx-core`, and the modules shipped in the NGINX source tree. It provides the new `nginx-abi-1.30.9-1`. Debian’s separately packaged third-party modules depend on the older ABI and must be rebuilt before they can be used with this release. The archive does not offer new `nginx-light`, `nginx-full`, or `nginx-extras` metapackages because they require those modules.

Run **Build nginx** in GitHub Actions to create the source package and both native builds. The [publish workflow](../apt/README.md#publish-a-build) tests an upgrade from Trixie’s `nginx-core` on both architectures: it preserves an edited `nginx.conf`, checks the configuration, and serves a local HTTP request.

To install after adding the [Boxforming APT repository](https://boxforming.github.io/debian-fresh/):

```bash
sudo apt update
sudo apt install -t boxforming-trixie nginx
nginx -v
```

Use `nginx-core` instead of `nginx` if you want Debian’s standard selection of bundled dynamic modules. On an existing server, `apt -s install -t boxforming-trixie nginx` shows whether any installed modules would prevent the upgrade or be removed.
