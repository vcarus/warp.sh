**English** | [中文](https://p3terx.com/archives/cloudflare-warp-configuration-script.html)

# Cloudflare WARP Installer

A Bash script that automatically installs and configures CloudFlare WARP in Linux, connects to WARP networks with WARP official client or WireGuard.

A fork of [P3TERX/warp.sh](https://github.com/P3TERX/warp.sh), updated for current distributions and Cloudflare package repositories. See [Changes in this fork](#changes-in-this-fork).

## Features

- Automatically install CloudFlare WARP Official Linux Client
- Quickly enable WARP Proxy Mode, access WARP network with SOCKS5
- Automatically install WireGuard related components
- Configuration WARP IPv4 Network interface (WireGuard Mode)
- Configuration WARP IPv6 Network interface (WireGuard Mode)
- Configuration WARP Dual Stack Network interface (WireGuard Mode)
- ...

## Requirements

### WARP Official Linux Client

Cloudflare publishes `amd64` and `arm64` packages for these releases, see https://pkg.cloudflareclient.com for the authoritative list:

- Ubuntu: 26.04 (resolute), 24.04 (noble), 22.04 (jammy). Older builds exist for focal, bionic and xenial.
- Debian: 13 (trixie), 12 (bookworm). Older builds exist for bullseye, buster and stretch.
- RHEL / CentOS: 10 and 9, both requiring [EPEL](https://docs.fedoraproject.org/en-US/epel/).

Releases outside this list are probed against the repository before the script gives up, so a newer distribution that Cloudflare has started building for will install without waiting for a script update. Distributions derived from Ubuntu or Debian fall back to their upstream codename.

### WARP WireGuard Network Mode

Supported distributions:

- Debian >= 10
- Ubuntu >= 16.04
- Fedora
- CentOS
- Oracle Linux
- Arch Linux
- Other similar distributions

Supported platform architecture:

- x86(i386)
- x86_64(amd64)
- ARMv8(aarch64)
- ARMv7(armhf)

## Usage

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh) [SUBCOMMAND]
# or
wget https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh
bash warp.sh [SUBCOMMAND]
```

### Subcommands

```
install         Install Cloudflare WARP Official Linux Client
uninstall       uninstall Cloudflare WARP Official Linux Client
restart         Restart Cloudflare WARP Official Linux Client
proxy           Enable WARP Client Proxy Mode (default SOCKS5 port: 40000)
unproxy         Disable WARP Client Proxy Mode
wg              Install WireGuard and related components
wg4             Configuration WARP IPv4 Global Network (with WireGuard), all IPv4 outbound data over the WARP network
wg6             Configuration WARP IPv6 Global Network (with WireGuard), all IPv6 outbound data over the WARP network
wgd             Configuration WARP Dual Stack Global Network (with WireGuard), all outbound data over the WARP network
wgx             Configuration WARP Non-Global Network (with WireGuard), set fwmark or interface IP Address to use the WARP network
rwg             Restart WARP WireGuard service
dwg             Disable WARP WireGuard service
keepalive       Enable the WARP WireGuard keepalive: a timer that restarts the tunnel when its handshake dies
unkeepalive     Disable the WARP WireGuard keepalive
keepalive-check Run a single keepalive check now
status          Prints status information
version         Prints version information
help            Prints this message or the help of the given subcommand(s)
menu            Chinese special features menu
```

### Options

```
--dns           Let WireGuard manage DNS (writes a 'DNS =' line into the profile)
--dns=<SERVERS> Let WireGuard manage DNS with the given comma separated servers
--no-dns        Leave DNS to the system resolver (default)
```

The generated WireGuard profile carries no `DNS =` line by default, so your existing resolver configuration is left untouched. This also avoids depending on a resolvconf provider: `wg-quick` needs one to apply that line, and `openresolv` was dropped from the Ubuntu archive in 24.04, where `systemd-resolved` ships the shim instead.

Opt back in with the flags above, or with the `WARP_DNS` environment variable:

```bash
bash warp.sh wg4 --dns
bash warp.sh wg4 --dns=1.1.1.1,1.0.0.1
WARP_DNS=1.1.1.1,1.0.0.1 bash warp.sh wg4
```

### Keepalive

A WireGuard tunnel can stop passing traffic while the interface still looks up: the
handshake expires, the host's address rotates, or the endpoint stops answering. The
generated profile now carries `PersistentKeepalive = 25`, which keeps the NAT mapping
alive and makes the peer rekey on a fixed cadence, so most of those recover on their
own. For the rest there is a systemd timer:

```bash
bash warp.sh keepalive
```

It installs `/usr/local/bin/warp-keepalive` plus `warp-keepalive.service` and
`warp-keepalive.timer`, checks the tunnel every 60 seconds, and restarts
`wg-quick@wgcf` when it is dead. What counts as dead is the age of the last handshake
(`wg show wgcf latest-handshakes`) rather than a single failed ping, which a
momentarily lossy link would trip.

Restarting is the only repair it performs, and it is bounded:

- Two consecutive failed checks are required before anything happens.
- If the IPv4 underlay carrying the tunnel is down, it does nothing — a restart cannot
  fix that. This gate is skipped for profiles that route `0.0.0.0/0`, where the probe
  could not tell the underlay and the tunnel apart.
- A restart is followed by a 120 second cooldown. Each restart that does not bring
  the tunnel back doubles the wait before the next one, up to 15 minutes, so a dead
  tunnel is restarted 2, 4, 8 and 15 minutes apart and every 15 minutes after that.
  The wait returns to 120 seconds once the tunnel is healthy.
- After a restart the log line carries the WireGuard source port and the bytes sent
  and received, which shows whether the endpoint answered at all.
- While the unit is disabled — after `warp.sh dwg`, or during a `warp.sh wg6` — it
  stands down, so it never fights a reconfiguration.

```bash
warp.sh status                      # shows whether the keepalive is enabled
warp.sh keepalive-check             # run one check now
journalctl -u warp-keepalive -f     # watch what it decides
warp.sh unkeepalive                 # remove the timer, helper and state
```

`unkeepalive` leaves `PersistentKeepalive` in the profile; it is a plain WireGuard
setting that is worth keeping either way.

### Example

- Install and automatically configure the Proxy Mode feature of the WARP client, enable the local loopback port 40000, and use an application that supports SOCKS5 to connect to this port.
    ```
    bash <(curl -fsSL https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh) proxy
    ```

- Install and automatically configure WARP IPv6 Network (with WireGuard)，Giving your Linux server access to IPv6 networks.
    ```
    bash <(curl -fsSL https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh) wg6
    ```

- This Bash script is also a good WireGuard installer.
    ```
    bash <(curl -fsSL https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh) wg
    ```

## Changes in this fork

- Ubuntu 24.04 / 26.04 and Debian 13 are recognised, and unknown releases are probed against the Cloudflare repository instead of being rejected outright.
- `arm64` is supported; Cloudflare now publishes it for every release.
- The RHEL / CentOS path uses Cloudflare's current `cloudflare-warp-ascii.repo`, replacing the `cloudflare-release-el8.rpm` URL that now 404s.
- `warp-cli` invocations adapt to the post-2024.8 subcommand names (`registration new`, `mode`), which replaced the removed `register` and `set-mode`.
- The WireGuard profile no longer sets DNS by default, so `openresolv` — dropped from the Ubuntu archive in 24.04 — is not required. See [Options](#options).
- `wgcf` and `wireguard-go` are installed by inlined logic rather than by piping two scripts from another repository, so `warp.sh` is self-contained. `wireguard-go` now prefers the distribution package where one exists.
- Fixed the kernel version test that decides whether the userspace WireGuard implementation is needed; it wrongly installed it on every 6.0–6.5 kernel, Debian 12 included.
- Ubuntu and Debian derivatives (Linux Mint, Pop!\_OS, Kali, Raspberry Pi OS) are routed by `ID_LIKE`, so they are no longer rejected for reporting their own `ID`. The same now applies to Arch derivatives for `wireguard-tools`.
- Rolling releases that carry no `VERSION_ID` (Debian testing/sid, Kali) are no longer rejected as being older than Debian 10.
- The generated WireGuard profile sets `PersistentKeepalive = 25`, and `warp.sh keepalive` installs a rate limited systemd timer that restarts a tunnel whose handshake has died. See [Keepalive](#keepalive).

### Hardening

- Downloaded release binaries are checksum verified before anything is unpacked onto `PATH` or executed as root. Both publishing layouts are handled — a per asset `.sha256` and a shared `checksums.txt` — and a mismatch aborts the install.
- Files holding a private key are created `0600` instead of inheriting the `0644` that root's default umask produces: `/etc/wireguard/wgcf.conf`, and `wgcf-account.toml` and `wgcf-profile.conf` both while `wgcf` writes them into the working directory and after they are moved to `/etc/warp` (now `0700`).
- Moving the generated profile no longer globs `wgcf*`, which swept unrelated files out of the working directory and into `/etc/warp`.
- A failed signing key download is caught rather than leaving an empty keyring behind, and a release asset URL that is not HTTPS is refused.

## Credits

- [Cloudflare WARP](https://1.1.1.1/)
- [WireGuard](https://www.wireguard.com/)
- [ViRb3/wgcf](https://github.com/ViRb3/wgcf)
- [P3TERX/wireguard-go-builder](https://github.com/P3TERX/wireguard-go-builder)
- [P3TERX/script](https://github.com/P3TERX/script) — the `wgcf` and `wireguard-go` installers, now inlined into `warp.sh`

## License

[MIT](https://github.com/vcarus/warp.sh/blob/main/LICENSE) © **[P3TERX](https://p3terx.com/)**, modifications © **[vcarus](https://github.com/vcarus)**

## Notice of Non-Affiliation and Disclaimer

We are not affiliated, associated, authorized, endorsed by, or in any way officially connected with Cloudflare, or any of its subsidiaries or its affiliates. The official Cloudflare website can be found at https://www.cloudflare.com/.

The names Cloudflare Warp and Cloudflare as well as related names, marks, emblems and images are registered trademarks of their respective owners.
