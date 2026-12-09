# Publish the Trixie APT repository

[GitHub Pages](https://boxforming.github.io/debian-fresh/) serves the `boxforming-trixie` archive for `amd64` after the first deployment. [GitHub Releases](https://github.com/boxforming/debian-fresh/releases) keeps the complete source and binary artifact for each published version, with a SHA-256 checksum. The live index contains one strongSwan version at a time.

## One-time setup

1. In [Settings → Pages](https://github.com/boxforming/debian-fresh/settings/pages), set **Build and deployment → Source** to **GitHub Actions**.
2. Create or edit the `github-pages` [Actions environment](https://github.com/boxforming/debian-fresh/settings/environments). Limit deployments to the default branch and enable required reviewers if available.
3. Generate a 4096-bit RSA archive key on a trusted machine. Keep the primary secret key offline; Actions only needs the signing subkey.

   ```bash
   gpg --quick-generate-key 'Boxforming APT Archive' rsa4096 cert 2y
   gpg --list-secret-keys --with-fingerprint 'Boxforming APT Archive'
   ```

   Set `FINGERPRINT` to the full 40-character primary fingerprint, without spaces, then run:

   ```bash
   gpg --quick-add-key "$FINGERPRINT" rsa4096 sign 1y
   umask 077
   gpg --armor --export-secret-subkeys "$FINGERPRINT" > boxforming-signing-subkeys.asc
   ```

4. Set these values on the `github-pages` environment:

   | Type | Name | Value |
   | --- | --- | --- |
   | Variable | `APT_SIGNING_FINGERPRINT` | Full primary key fingerprint |
   | Secret | `APT_SIGNING_KEY` | Contents of `boxforming-signing-subkeys.asc` |
   | Secret | `APT_SIGNING_PASSPHRASE` | Signing subkey passphrase, if set |

   The workflow also accepts these values as repository secrets, including `APT_SIGNING_FINGERPRINT` if the variable is unset.

   Keep the private export outside the checkout. Publish the primary fingerprint through a trusted channel, such as the repository README, so users can verify the public key before adding it. Renew the signing subkey and update the environment secret before it expires.

## Publish a build

1. Run **Build strongSwan** manually on the default branch. Record the successful run ID (the number in `/actions/runs/<id>`).
2. Verify the build in a Trixie VM before approving publication: test the upgrade from Debian Security, service startup, and a working IKEv2 tunnel. The workflow’s container test covers signed APT metadata, dependency resolution, installation, and installed versions; it doesn't boot systemd.
3. Tag the exact commit shown on the build run. Use `strongswan-` followed by the Debian version, replacing `~` with `-` because Git tags cannot contain `~`. For the first version:

   ```bash
   git tag strongswan-6.2.0-0-boxforming13.1 BUILD_COMMIT_SHA
   git push origin refs/tags/strongswan-6.2.0-0-boxforming13.1
   ```

4. Run **Publish Trixie APT repository** on the default branch with the build run ID. It uses the original build artifact, publishes a GitHub Release, and deploys the signed archive with the install landing page. Use the same build run ID to retry a Pages deployment. If the build contents change, bump the Debian revision and rebuild before publishing.

## Add the repository

Open the deployed GitHub Pages site and follow its instructions. Download `boxforming-archive-keyring.gpg`, verify its fingerprint, and install it at `/etc/apt/keyrings/boxforming-archive-keyring.gpg`. Download `boxforming.sources` to `/etc/apt/sources.list.d/boxforming.sources`, then:

```bash
sudo apt update
apt-cache policy charon-systemd strongswan-swanctl
sudo apt install -t boxforming-trixie charon-systemd strongswan-swanctl
```

Keep the Debian Trixie sources enabled for dependencies. The archive is opt-in for the first install; later versions from it are available through normal APT upgrades.
