from html import escape
import sys


url, fingerprint, suite, nginx_version, strongswan_version, releases_url = (
    escape(value) for value in sys.argv[1:]
)

print(f"""<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Boxforming APT repository</title>
<h1>Boxforming APT repository</h1>
<p>Debian 13 (Trixie), amd64 and arm64.</p>
<ul>
<li><a href="{releases_url}/tag/nginx-{nginx_version.replace('~', '-')}">NGINX {nginx_version}</a></li>
<li><a href="{releases_url}/tag/strongswan-{strongswan_version.replace('~', '-')}">strongSwan {strongswan_version}</a></li>
</ul>
<h2>Add the repository</h2>
<pre><code>curl -fsSLo boxforming-archive-keyring.gpg {url}/boxforming-archive-keyring.gpg
gpg --show-keys --with-fingerprint boxforming-archive-keyring.gpg</code></pre>
<p>Check that the primary fingerprint matches <code>{fingerprint}</code> before installing the key.</p>
<pre><code>sudo install -D -m 0644 boxforming-archive-keyring.gpg /etc/apt/keyrings/boxforming-archive-keyring.gpg
curl -fsSLo boxforming.sources {url}/boxforming.sources
sudo install -D -m 0644 boxforming.sources /etc/apt/sources.list.d/boxforming.sources
sudo apt update</code></pre>
<h2>Install strongSwan</h2>
<pre><code>apt-cache policy charon-systemd strongswan-swanctl
sudo apt install -t {suite} charon-systemd strongswan-swanctl</code></pre>
<h2>Install or upgrade NGINX</h2>
<pre><code>apt-cache policy nginx nginx-full nginx-extras
sudo apt install -t {suite} nginx</code></pre>
<p>Use <code>nginx-full</code> or <code>nginx-extras</code> instead for the corresponding Debian module selection. The archive has rebuilt versions of the Trixie dynamic modules.</p>
<p>The first installation is opt-in. Later updates to this build are available through normal APT upgrades.</p>
</html>""")
