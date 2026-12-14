# Utilities

## `set-hostname.sh`

Safely changes the short hostname and local FQDN after cloning a Debian or Ubuntu server.

Run it as root and follow the interactive prompts:

```bash
sudo ./set-hostname.sh
```

Before making changes, the script reports the current hostname configuration and files under `/etc` that reference it. It then shows the proposed changes and requires explicit confirmation. After applying the change, it prints the updated configuration and an `OK`, `WARN`, or `FAIL` verification summary.

The script modifies only `/etc/hostname`, the `127.0.1.1` entry in `/etc/hosts`, and the hostname managed by `hostnamectl`. It creates backups under `/var/backups/server-utils/`. It does not modify DNS, `/etc/mailname`, cloud-init, or service-specific configuration.

## `set-ubuntu-ip.sh`

Configures an Ubuntu Server 24.04 network interface through Netplan, using either DHCP or a static OVH Additional IP configuration.

Requirements:

- Ubuntu Server 24.04
- Netplan with `systemd-networkd`
- Root privileges

Run it from the repository:

```bash
sudo ./set-ubuntu-ip.sh
```

The script detects suitable Ethernet interfaces, backs up `/etc/netplan/50-cloud-init.yaml`, writes the selected configuration with mode `600`, and validates it with `netplan generate`. It does not use or enable Cloud-Init and does not run `netplan apply`.

When working over SSH, use the offered `netplan try` step. If the new network configuration is not confirmed, Netplan can roll back the runtime change.

Example OVH `/32` values:

```text
IP/CIDR: 203.0.113.10/32
Gateway: 198.51.100.254
Primary DNS: 8.8.8.8
Secondary DNS: 1.1.1.1
On-link: yes
```

## `chk-cve.sh`

Read-only check for the PHP, nginx, and Apache vulnerabilities published between October and December 2026, on the host and inside running Docker containers. It supersedes `chk-cve-2026nov.sh`.

Run it as root:

```bash
sudo bash ./chk-cve.sh
```

Or run a pinned revision directly:

```bash
curl -fsSL https://raw.githubusercontent.com/kopernix/server-utils/<COMMIT>/scripts/chk-cve.sh | sudo bash
```

It covers:

- PHP: the October and November 2026 releases (fixed in 8.2.36, 8.3.37, 8.4.28, and 8.5.13).
- nginx: the 18 November 2026 release (fixed in 1.30.7 and 1.31.9) and the 9 December 2026 release (fixed in 1.30.9 and 1.31.11).
- Apache: CVE-2026-119618 (fixed in 2.4.71) and the CVEs fixed in 2.4.72 (9 December 2026), including the critical CVE-2026-137827.

The script compares installed versions against the fixed upstream releases. When a version is older, it looks for the CVE identifiers in the Debian package changelog or the RPM changelog to detect distribution backports. HTTP/3 CVEs are only required on nginx 1.25.0 and later. For Apache, each CVE is only required for the versions it affects. Missing November nginx fixes and missing critical Apache fixes with HTTP/2 enabled are reported as vulnerable; other missing December fixes are reported for review, because the distribution may mark them as not affected.

Distribution packages without a changelog, as in `slim` container images, are reported for review: the backport cannot be verified, so check the package version in the distribution security tracker.

It also reports services still running with replaced binaries or modules, whether Apache has HTTP/2 enabled, whether Apache uses reverse DNS lookups (a condition of CVE-2026-137827), and the nginx directives related to the affected features. nginx configuration comments are ignored.

For PHP, it verifies the `session.upload_progress.enabled = Off` mitigation in the same way as `chk-cve-2026nov.sh`.

Each running container is inspected through `docker exec` with `sh`. Containers without a shell are reported for manual review.

The script ends with an `OK`, `review`, or `vulnerable` summary and exits with a non-zero status when a vulnerable component is found. The CVE lists reflect the state on 14 December 2026; verify them against the official advisories. Set `NO_COLOR=1` to disable colors.

The script modifies nothing.

## `chk-cve-2026nov.sh`

Read-only check for the November 2026 PHP, nginx, and Apache vulnerabilities, on the host and inside running Docker containers.

Run it as root:

```bash
sudo bash ./chk-cve-2026nov.sh
```

Or run a pinned revision directly:

```bash
curl -fsSL https://raw.githubusercontent.com/kopernix/server-utils/<COMMIT>/scripts/chk-cve-2026nov.sh | sudo bash
```

The script compares installed PHP, nginx, and Apache versions against the fixed upstream releases. When a version is older, it looks for the CVE identifiers in the Debian package changelog to detect distribution backports. It also reports services still running with replaced binaries or modules, and whether Apache has HTTP/2 enabled.

For PHP, it verifies the `session.upload_progress.enabled = Off` mitigation for every web SAPI. On Debian and Ubuntu it reads `php.ini`, `conf.d`, PHP-FPM pool overrides, and Apache `php_admin_flag` overrides. On official `php` images and other layouts it queries the PHP binary. It does not check `.htaccess` or `.user.ini` files, and it does not detect configuration changes that have not been reloaded.

Each running container is inspected through `docker exec` with `sh`. Containers without a shell are reported for manual review.

The script ends with an `OK`, `review`, or `vulnerable` summary and exits with a non-zero status when a vulnerable component is found. The CVE lists reflect the state on 20 November 2026; verify them against the official advisories. Set `NO_COLOR=1` to disable colors.

The script modifies nothing. At the end it points to `chk-cve.sh`, which also covers the December 2026 vulnerabilities.

## Planned

- `docker-cleanup.sh`: Clean selected Docker data according to a procedure that will be provided later.
