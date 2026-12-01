#!/usr/bin/env bash
#
# https://github.com/vcarus/warp.sh
# Description: Cloudflare WARP Installer
# System Required: Debian, Ubuntu, Fedora, CentOS, Oracle Linux, Arch Linux
# Version: 1.2.0
#
# Fork of https://github.com/P3TERX/warp.sh
#
# MIT License
#
# Copyright (c) 2021-2024 P3TERX <https://p3terx.com>
# Modifications copyright (c) 2026 vcarus <https://github.com/vcarus>
#
# Permission is hereby granted, free of charge, to any person obtaining a copy
# of this software and associated documentation files (the "Software"), to deal
# in the Software without restriction, including without limitation the rights
# to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
# copies of the Software, and to permit persons to whom the Software is
# furnished to do so, subject to the following conditions:
#
# The above copyright notice and this permission notice shall be included in all
# copies or substantial portions of the Software.
#
# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
# IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
# FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
# AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
# LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
# OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
# SOFTWARE.
#

shVersion='1.2.0'

FontColor_Red="\033[31m"
FontColor_Red_Bold="\033[1;31m"
FontColor_Green="\033[32m"
FontColor_Green_Bold="\033[1;32m"
FontColor_Yellow="\033[33m"
FontColor_Yellow_Bold="\033[1;33m"
FontColor_Purple="\033[35m"
FontColor_Purple_Bold="\033[1;35m"
FontColor_Suffix="\033[0m"

log() {
    local LEVEL="$1"
    local MSG="$2"
    case "${LEVEL}" in
    INFO)
        local LEVEL="[${FontColor_Green}${LEVEL}${FontColor_Suffix}]"
        local MSG="${LEVEL} ${MSG}"
        ;;
    WARN)
        local LEVEL="[${FontColor_Yellow}${LEVEL}${FontColor_Suffix}]"
        local MSG="${LEVEL} ${MSG}"
        ;;
    ERROR)
        local LEVEL="[${FontColor_Red}${LEVEL}${FontColor_Suffix}]"
        local MSG="${LEVEL} ${MSG}"
        ;;
    *) ;;
    esac
    echo -e "${MSG}"
}

if [[ $(uname -s) != Linux ]]; then
    log ERROR "This operating system is not supported."
    exit 1
fi

if [[ $(id -u) != 0 ]]; then
    log ERROR "This script must be run as root."
    exit 1
fi

if [[ -z $(command -v curl) ]]; then
    log ERROR "cURL is not installed."
    exit 1
fi

WGCF_Profile='wgcf-profile.conf'
WGCF_ProfileDir="/etc/warp"
WGCF_ProfilePath="${WGCF_ProfileDir}/${WGCF_Profile}"

Bin_InstallDir='/usr/local/bin'
GitHub_API_URL='https://api.github.com/repos'

WireGuard_Interface='wgcf'
WireGuard_ConfPath="/etc/wireguard/${WireGuard_Interface}.conf"

WireGuard_Interface_DNS_IPv4='8.8.8.8,8.8.4.4'
WireGuard_Interface_DNS_IPv6='2001:4860:4860::8888,2001:4860:4860::8844'
WireGuard_Interface_DNS_46="${WireGuard_Interface_DNS_IPv4},${WireGuard_Interface_DNS_IPv6}"
WireGuard_Interface_DNS_64="${WireGuard_Interface_DNS_IPv6},${WireGuard_Interface_DNS_IPv4}"

# The WireGuard profile has no `DNS =` line by default, so the system resolver is
# left untouched. Opt back in with `--dns`, `--dns=1.1.1.1,1.0.0.1` or WARP_DNS=.
# Enabling it requires a resolvconf provider, which is `openresolv` on older
# distributions and `systemd-resolved` on Ubuntu >= 24.04, where openresolv was
# dropped from the archive.
WireGuard_Interface_DNS_Enabled='0'
WireGuard_Interface_DNS_Custom=''
WireGuard_Interface_Rule_table='51888'
WireGuard_Interface_Rule_fwmark='51888'
WireGuard_Interface_MTU='1280'

WireGuard_Peer_Endpoint_IP4='162.159.192.1'
WireGuard_Peer_Endpoint_IP6='2606:4700:d0::a29f:c001'
WireGuard_Peer_Endpoint_IPv4="${WireGuard_Peer_Endpoint_IP4}:2408"
WireGuard_Peer_Endpoint_IPv6="[${WireGuard_Peer_Endpoint_IP6}]:2408"
WireGuard_Peer_Endpoint_Domain='engage.cloudflareclient.com:2408'
WireGuard_Peer_AllowedIPs_IPv4='0.0.0.0/0'
WireGuard_Peer_AllowedIPs_IPv6='::/0'
WireGuard_Peer_AllowedIPs_DualStack='0.0.0.0/0,::/0'
# Keeps the NAT mapping alive and makes the peer rekey on a fixed cadence, so a
# tunnel that lost its handshake or moved to a new source address recovers on
# its own instead of waiting for outbound traffic to notice.
WireGuard_Peer_PersistentKeepalive='25'

Keepalive_Helper="${Bin_InstallDir}/warp-keepalive"
Keepalive_Unit='warp-keepalive'
Keepalive_StateDir='/var/lib/warp'
Keepalive_Interval='60'
# A WireGuard session is rejected after 180s without a handshake, and with
# PersistentKeepalive set the peer rekeys about every 120s. Past that window the
# tunnel is dead rather than merely idle.
Keepalive_Handshake_MaxAge='180'
Keepalive_Fail_Threshold='2'
# The wait before a restart. It doubles after each restart that did not bring
# the tunnel back, up to the maximum, and returns to the cooldown once the
# tunnel is healthy. Restarts of a dead tunnel then come 2, 4, 8 and 15 minutes
# apart, and every 15 minutes after that.
Keepalive_Cooldown='120'
Keepalive_Max_Backoff='900'

TestIPv4_1='1.0.0.1'
TestIPv4_2='9.9.9.9'
TestIPv6_1='2606:4700:4700::1001'
TestIPv6_2='2620:fe::fe'
CF_Trace_URL='https://www.cloudflare.com/cdn-cgi/trace'

Get_System_Info() {
    source /etc/os-release
    SysInfo_OS_CodeName="${VERSION_CODENAME}"
    # Derivatives such as Linux Mint report their own codename in VERSION_CODENAME
    # and the upstream one here, which is what the package repositories carry.
    SysInfo_OS_CodeName_Upstream="${UBUNTU_CODENAME}"
    SysInfo_OS_Name_lowercase="${ID}"
    SysInfo_OS_Name_Full="${PRETTY_NAME}"
    SysInfo_RelatedOS="${ID_LIKE}"
    SysInfo_Kernel="$(uname -r)"
    SysInfo_Kernel_Ver_major="$(uname -r | awk -F . '{print $1}')"
    SysInfo_Kernel_Ver_minor="$(uname -r | awk -F . '{print $2}')"
    SysInfo_Arch="$(uname -m)"
    SysInfo_Virt="$(systemd-detect-virt)"
    case ${SysInfo_Arch} in
    x86_64 | amd64)
        SysInfo_Arch_deb='amd64'
        ;;
    aarch64 | arm64)
        SysInfo_Arch_deb='arm64'
        ;;
    *)
        SysInfo_Arch_deb=''
        ;;
    esac
    case ${SysInfo_RelatedOS} in
    *fedora* | *rhel*)
        SysInfo_OS_Ver_major="$(rpm -E '%{rhel}')"
        ;;
    *)
        SysInfo_OS_Ver_major="$(echo ${VERSION_ID} | cut -d. -f1)"
        ;;
    esac
}

Print_System_Info() {
    echo -e "
System Information
---------------------------------------------------
  Operating System: ${SysInfo_OS_Name_Full}
      Linux Kernel: ${SysInfo_Kernel}
      Architecture: ${SysInfo_Arch}
    Virtualization: ${SysInfo_Virt}
---------------------------------------------------
"
}

Install_Requirements_Debian() {
    if [[ ! $(command -v gpg) ]]; then
        apt update
        apt install gnupg -y
    fi
    if [[ ! $(apt list 2>/dev/null | grep apt-transport-https | grep installed) ]]; then
        apt update
        apt install apt-transport-https -y
    fi
}

# Codenames Cloudflare currently builds packages for. Anything outside these lists
# is probed against the repository before giving up, so a release that ships after
# this script was written still installs without an edit here.
WARP_Client_Repo_Ubuntu='xenial bionic focal jammy noble resolute'
WARP_Client_Repo_Debian='stretch buster bullseye bookworm trixie'

Check_WARP_Client_Repo_CodeName() {
    curl -sfL -o /dev/null --connect-timeout 10 "https://pkg.cloudflareclient.com/dists/${1}/Release"
}

# Resolves the codename to point the apt repository at, into WARP_Client_Repo_CodeName.
Get_WARP_Client_Repo_CodeName() {
    local KnownCodeNames CandidateCodeName
    case ${SysInfo_OS_Name_lowercase} in
    ubuntu)
        KnownCodeNames="${WARP_Client_Repo_Ubuntu}"
        ;;
    debian)
        KnownCodeNames="${WARP_Client_Repo_Debian}"
        ;;
    *)
        KnownCodeNames="${WARP_Client_Repo_Ubuntu} ${WARP_Client_Repo_Debian}"
        ;;
    esac
    for CandidateCodeName in "${SysInfo_OS_CodeName}" "${SysInfo_OS_CodeName_Upstream}"; do
        if [[ -z ${CandidateCodeName} ]]; then
            continue
        fi
        if [[ " ${KnownCodeNames} " = *" ${CandidateCodeName} "* ]]; then
            WARP_Client_Repo_CodeName="${CandidateCodeName}"
            return 0
        fi
        log WARN "${CandidateCodeName} is not a known Cloudflare WARP release, checking the repository..."
        if Check_WARP_Client_Repo_CodeName "${CandidateCodeName}"; then
            log INFO "The repository has packages for ${CandidateCodeName}."
            WARP_Client_Repo_CodeName="${CandidateCodeName}"
            return 0
        fi
    done
    log ERROR "Cloudflare does not publish WARP packages for ${SysInfo_OS_Name_Full} (${SysInfo_OS_CodeName})."
    log INFO "Supported Ubuntu releases: ${WARP_Client_Repo_Ubuntu}"
    log INFO "Supported Debian releases: ${WARP_Client_Repo_Debian}"
    exit 1
}

Install_WARP_Client_Debian() {
    Get_WARP_Client_Repo_CodeName
    Install_Requirements_Debian
    curl -fsSL https://pkg.cloudflareclient.com/pubkey.gpg | gpg --yes --dearmor --output /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
    # A failed fetch would otherwise leave an empty keyring behind, turning a
    # network error into a confusing signature error later on.
    if [[ ! -s /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg ]]; then
        log ERROR "Failed to fetch the Cloudflare signing key."
        rm -f /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
        exit 1
    fi
    echo "deb [arch=${SysInfo_Arch_deb} signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflareclient.com/ ${WARP_Client_Repo_CodeName} main" | tee /etc/apt/sources.list.d/cloudflare-client.list
    apt update
    apt install cloudflare-warp -y
}

Install_WARP_Client_CentOS() {
    if [[ ${SysInfo_OS_Ver_major} -lt 9 ]]; then
        log ERROR "This operating system is not supported: ${SysInfo_OS_Name_Full}"
        log INFO "Cloudflare WARP requires RHEL/CentOS 9 or later."
        exit 1
    fi
    # RHEL 9+ packages pull in the tray icon and captive portal webview from EPEL.
    if ! rpm -q epel-release >/dev/null 2>&1; then
        yum install epel-release -y || yum install https://dl.fedoraproject.org/pub/epel/epel-release-latest-${SysInfo_OS_Ver_major}.noarch.rpm -y
    fi
    rpm --import https://pkg.cloudflareclient.com/pubkey.gpg
    curl -fsSL https://pkg.cloudflareclient.com/cloudflare-warp-ascii.repo -o /etc/yum.repos.d/cloudflare-warp.repo
    yum install cloudflare-warp -y
}

Check_WARP_Client() {
    WARP_Client_Status=$(systemctl is-active warp-svc)
    WARP_Client_SelfStart=$(systemctl is-enabled warp-svc 2>/dev/null)
}

Install_WARP_Client() {
    Print_System_Info
    log INFO "Installing Cloudflare WARP Client..."
    if [[ -z ${SysInfo_Arch_deb} ]]; then
        log ERROR "This CPU architecture is not supported: ${SysInfo_Arch}"
        exit 1
    fi
    case ${SysInfo_OS_Name_lowercase} in
    *debian* | *ubuntu*)
        Install_WARP_Client_Debian
        ;;
    *centos* | *rhel*)
        Install_WARP_Client_CentOS
        ;;
    *)
        # Derivatives report their own ID (Linux Mint is ID=linuxmint), so the
        # family they are built from decides the package manager path.
        if [[ ${SysInfo_RelatedOS} = *ubuntu* || ${SysInfo_RelatedOS} = *debian* ]]; then
            Install_WARP_Client_Debian
        elif [[ ${SysInfo_RelatedOS} = *rhel* || ${SysInfo_RelatedOS} = *fedora* ]]; then
            Install_WARP_Client_CentOS
        else
            log ERROR "This operating system is not supported."
            exit 1
        fi
        ;;
    esac
    Check_WARP_Client
    if [[ ${WARP_Client_Status} = active ]]; then
        log INFO "Cloudflare WARP Client installed successfully!"
    else
        log ERROR "warp-svc failure to run!"
        journalctl -u warp-svc --no-pager
        exit 1
    fi
}

Uninstall_WARP_Client() {
    log INFO "Uninstalling Cloudflare WARP Client..."
    case ${SysInfo_OS_Name_lowercase} in
    *debian* | *ubuntu*)
        apt purge cloudflare-warp -y
        rm -f /etc/apt/sources.list.d/cloudflare-client.list /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
        ;;
    *centos* | *rhel*)
        yum remove cloudflare-warp -y
        rm -f /etc/yum.repos.d/cloudflare-warp.repo
        ;;
    *)
        if [[ ${SysInfo_RelatedOS} = *ubuntu* || ${SysInfo_RelatedOS} = *debian* ]]; then
            apt purge cloudflare-warp -y
            rm -f /etc/apt/sources.list.d/cloudflare-client.list /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
        elif [[ ${SysInfo_RelatedOS} = *rhel* || ${SysInfo_RelatedOS} = *fedora* ]]; then
            yum remove cloudflare-warp -y
            rm -f /etc/yum.repos.d/cloudflare-warp.repo
        else
            log ERROR "This operating system is not supported."
            exit 1
        fi
        ;;
    esac
}

Restart_WARP_Client() {
    log INFO "Restarting Cloudflare WARP Client..."
    systemctl restart warp-svc
    Check_WARP_Client
    if [[ ${WARP_Client_Status} = active ]]; then
        log INFO "Cloudflare WARP Client has been restarted."
    else
        log ERROR "Cloudflare WARP Client failure to run!"
        journalctl -u warp-svc --no-pager
        exit 1
    fi
}

# Cloudflare removed the deprecated warp-cli subcommands in the 2024.8 releases
# (`register` -> `registration new`, `set-mode` -> `mode`, ...), so pick the
# spelling the installed client actually understands.
WARP_CLI_Supports() {
    warp-cli --help 2>&1 | grep -qE "^[[:space:]]+${1}([[:space:]]|$)"
}

Init_WARP_Client() {
    Check_WARP_Client
    if [[ ${WARP_Client_SelfStart} != enabled || ${WARP_Client_Status} != active ]]; then
        Install_WARP_Client
    fi
    if WARP_CLI_Supports registration; then
        local Registration
        Registration="$(warp-cli --accept-tos registration show 2>&1)"
        if [[ ${Registration} = *[Mm]issing* || ${Registration} = *[Ee]rror* || ${Registration} = *"not registered"* ]]; then
            log INFO "Cloudflare WARP Account Registration in progress..."
            warp-cli --accept-tos registration new
        fi
    elif [[ $(warp-cli --accept-tos account) = *Missing* ]]; then
        log INFO "Cloudflare WARP Account Registration in progress..."
        warp-cli --accept-tos register
    fi
}

Connect_WARP() {
    log INFO "Connecting to WARP..."
    warp-cli --accept-tos connect
    if WARP_CLI_Supports enable-always-on; then
        log INFO "Enable WARP Always-On..."
        warp-cli --accept-tos enable-always-on
    fi
}

Disconnect_WARP() {
    if WARP_CLI_Supports disable-always-on; then
        log INFO "Disable WARP Always-On..."
        warp-cli --accept-tos disable-always-on
    fi
    log INFO "Disconnect from WARP..."
    warp-cli --accept-tos disconnect
}

Set_WARP_Mode_Proxy() {
    log INFO "Setting up WARP Proxy Mode..."
    if WARP_CLI_Supports mode; then
        warp-cli --accept-tos mode proxy
    else
        warp-cli --accept-tos set-mode proxy
    fi
}

Enable_WARP_Client_Proxy() {
    Init_WARP_Client
    Set_WARP_Mode_Proxy
    Connect_WARP
    Print_WARP_Client_Status
}

Get_WARP_Proxy_Port() {
    WARP_Proxy_Port=$(warp-cli --accept-tos settings 2>/dev/null | grep -i 'proxy port' | grep -oE '[0-9]+' | tail -1)
    if [[ -z ${WARP_Proxy_Port} ]]; then
        WARP_Proxy_Port='40000'
    fi
}

Print_Delimiter() {
    printf '=%.0s' $(seq $(tput cols))
    echo
}

# wgcf and wireguard-go used to be installed by piping two helper scripts from
# P3TERX/script into bash. They are inlined below so that warp.sh depends on no
# other repository and stays runnable as a single file.

# Maps the running architecture onto the keyword a project uses to name its
# release assets, into Release_Arch_Keyword. Projects differ in the separator
# ('linux_amd64' vs 'linux-amd64') and in how they spell 32 bit ARM.
Get_Release_Arch_Keyword() {
    local Separator="${1}" ArmKeyword="${2}" OS_Arch PkgTool
    if [[ $(command -v apk) ]]; then
        PkgTool='(apk)'
        OS_Arch=$(apk --print-arch)
    elif [[ $(command -v dpkg) ]]; then
        PkgTool='(dpkg)'
        OS_Arch=$(dpkg --print-architecture | awk -F- '{ print $NF }')
    else
        OS_Arch=$(uname -m)
    fi
    case ${OS_Arch} in
    *86)
        Release_Arch_Keyword="linux${Separator}386"
        ;;
    x86_64 | amd64)
        Release_Arch_Keyword="linux${Separator}amd64"
        ;;
    aarch64 | arm64)
        Release_Arch_Keyword="linux${Separator}arm64"
        ;;
    arm*)
        Release_Arch_Keyword="linux${Separator}${ArmKeyword}"
        ;;
    *)
        log ERROR "Unsupported architecture: ${OS_Arch} ${PkgTool}"
        exit 1
        ;;
    esac
    log INFO "Architecture: ${OS_Arch} ${PkgTool}"
}

# Checks a downloaded file against the checksum the project publishes alongside
# it. Both layouts in use are handled: a per asset '<asset>.sha256', and a single
# 'checksums.txt' listing every asset. The download is executed as root, so a
# published checksum that does not match is fatal.
Verify_SHA256() {
    local File="${1}" URL="${2}"
    # Declared separately: within one `local` statement a name cannot yet see a
    # value assigned to an earlier name in that same statement.
    local AssetName="${URL##*/}"
    local Expected Actual
    Expected=$(curl -fsSL "${URL}.sha256" 2>/dev/null | awk '{print $1}' | head -1)
    if [[ -z ${Expected} ]]; then
        Expected=$(curl -fsSL "${URL%/*}/checksums.txt" 2>/dev/null | awk -v n="${AssetName}" '$2 == n {print $1}' | head -1)
    fi
    if [[ -z ${Expected} ]]; then
        log WARN "${AssetName} publishes no checksum, its integrity cannot be verified."
        return 0
    fi
    Actual=$(sha256sum "${File}" | awk '{print $1}')
    if [[ ${Actual} != "${Expected}" ]]; then
        log ERROR "Checksum mismatch for ${AssetName}!"
        log ERROR "  expected: ${Expected}"
        log ERROR "  actual:   ${Actual}"
        return 1
    fi
    log INFO "Checksum verified: ${AssetName}"
}

# Installs the latest release binary of a GitHub project into Bin_InstallDir.
#   $1 binary name                  $2 GitHub <owner>/<repo>
#   $3 release asset keyword        $4 'archive' for a .tar.gz asset, else 'binary'
#   $5 flag that makes the binary print something once it works
Install_GitHub_Binary() {
    local BinName="${1}" Repo="${2}" AssetKeyword="${3}" AssetType="${4}" VersionFlag="${5}"
    local BinFile="${Bin_InstallDir}/${BinName}" AssetFilter DownloadURL TmpFile
    if [[ ${AssetType} = archive ]]; then
        AssetFilter='browser_download_url.*gz"'
    else
        AssetFilter='browser_download_url'
    fi
    log INFO "Getting the ${BinName} download URL..."
    DownloadURL=$(curl -fsSL "${GitHub_API_URL}/${Repo}/releases/latest" | grep "${AssetFilter}" | cut -d'"' -f4 | grep "${AssetKeyword}")
    if [[ -z ${DownloadURL} ]]; then
        log ERROR "No ${BinName} release asset matching '${AssetKeyword}' was found."
        exit 1
    fi
    if [[ ${DownloadURL} != https://* ]]; then
        log ERROR "Refusing to download ${BinName} over a non-HTTPS URL: ${DownloadURL}"
        exit 1
    fi
    log INFO "Download URL: ${DownloadURL}"
    log INFO "Installing ${BinName}..."
    # Download to a temporary file so the checksum can be checked before anything
    # is unpacked into a directory on PATH or executed.
    TmpFile=$(mktemp) || exit 1
    if ! curl -LS "${DownloadURL}" -o "${TmpFile}"; then
        rm -f "${TmpFile}"
        log ERROR "Failed to download ${BinName}."
        exit 1
    fi
    if ! Verify_SHA256 "${TmpFile}" "${DownloadURL}"; then
        rm -f "${TmpFile}"
        exit 1
    fi
    mkdir -p ${Bin_InstallDir}
    if [[ ${AssetType} = archive ]]; then
        tar xzf "${TmpFile}" -C ${Bin_InstallDir} ${BinName}
        chmod 0755 ${BinFile}
    else
        install -m 0755 "${TmpFile}" ${BinFile}
    fi
    rm -f "${TmpFile}"
    if [[ ! $(echo ${PATH} | grep ${Bin_InstallDir}) ]]; then
        ln -sf ${BinFile} /usr/bin/${BinName}
    fi
    if [[ -s ${BinFile} && $(${BinFile} ${VersionFlag} 2>/dev/null) ]]; then
        log INFO "${BinName} has been installed."
    else
        log ERROR "${BinName} installation failed!"
        exit 1
    fi
}

Install_wgcf() {
    Get_Release_Arch_Keyword '_' 'armv7'
    Install_GitHub_Binary wgcf ViRb3/wgcf "${Release_Arch_Keyword}" binary -h
}

Uninstall_wgcf() {
    rm -f ${Bin_InstallDir}/wgcf /usr/bin/wgcf
}

Register_WARP_Account() {
    while [[ ! -f wgcf-account.toml ]]; do
        Install_wgcf
        log INFO "Cloudflare WARP Account registration in progress..."
        # wgcf writes the account key into the working directory, so restrict the
        # mode it is created with rather than widening it again afterwards.
        (
            umask 077
            yes | wgcf register
        )
        sleep 5
    done
}

Generate_WGCF_Profile() {
    while [[ ! -f ${WGCF_Profile} ]]; do
        Register_WARP_Account
        log INFO "WARP WireGuard profile (wgcf-profile.conf) generation in progress..."
        (
            umask 077
            wgcf generate
        )
    done
    Uninstall_wgcf
}

Backup_WGCF_Profile() {
    mkdir -p ${WGCF_ProfileDir}
    chmod 0700 ${WGCF_ProfileDir}
    # Name the two files wgcf produces rather than globbing wgcf*, which also
    # swept up unrelated files that happened to sit in the working directory.
    mv -f wgcf-account.toml ${WGCF_ProfileDir} 2>/dev/null
    mv -f ${WGCF_Profile} ${WGCF_ProfileDir} 2>/dev/null
    # Covers profiles generated before the umask above was in place.
    chmod 0600 ${WGCF_ProfileDir}/wgcf-account.toml ${WGCF_ProfileDir}/${WGCF_Profile} 2>/dev/null
}

Read_WGCF_Profile() {
    WireGuard_Interface_PrivateKey=$(cat ${WGCF_ProfilePath} | grep ^PrivateKey | cut -d= -f2- | awk '$1=$1')
    WireGuard_Interface_Address=$(cat ${WGCF_ProfilePath} | grep ^Address | cut -d= -f2- | awk '$1=$1' | sed ":a;N;s/\n/,/g;ta")
    WireGuard_Peer_PublicKey=$(cat ${WGCF_ProfilePath} | grep ^PublicKey | cut -d= -f2- | awk '$1=$1')
    WireGuard_Interface_Address_IPv4=$(echo ${WireGuard_Interface_Address} | cut -d, -f1 | cut -d'/' -f1)
    WireGuard_Interface_Address_IPv6=$(echo ${WireGuard_Interface_Address} | cut -d, -f2 | cut -d'/' -f1)
}

Load_WGCF_Profile() {
    if [[ -f ${WGCF_Profile} ]]; then
        Backup_WGCF_Profile
        Read_WGCF_Profile
    elif [[ -f ${WGCF_ProfilePath} ]]; then
        Read_WGCF_Profile
    else
        Generate_WGCF_Profile
        Backup_WGCF_Profile
        Read_WGCF_Profile
    fi
}

Check_APT_Package_Available() {
    [[ $(apt-cache policy "${1}" 2>/dev/null | grep -m1 'Candidate:' | grep -v '(none)') ]]
}

# wg-quick only writes the `DNS =` line through a resolvconf implementation.
# openresolv provided it up to Ubuntu 22.04 / Debian 12, but Ubuntu dropped the
# package from 24.04 onwards, where systemd-resolved ships the resolvconf shim
# instead. Nothing here is needed when the profile carries no DNS line at all.
Install_ResolvConf_Debian() {
    if [[ ${WireGuard_Interface_DNS_Enabled} != 1 ]] || [[ $(command -v resolvconf) ]]; then
        return 0
    fi
    log INFO "Installing a resolvconf provider for the WireGuard DNS setting..."
    if Check_APT_Package_Available openresolv; then
        apt install openresolv -y
    elif Check_APT_Package_Available systemd-resolved; then
        apt install systemd-resolved -y
    else
        log WARN "No resolvconf provider found. wg-quick may fail to apply the DNS setting."
        log WARN "Re-run without --dns to leave DNS to the system resolver."
    fi
}

Install_WireGuardTools_Debian() {
    case ${SysInfo_OS_Ver_major} in
    10)
        if [[ -z $(grep "^deb.*buster-backports.*main" /etc/apt/sources.list{,.d/*}) ]]; then
            echo "deb http://deb.debian.org/debian buster-backports main" | tee /etc/apt/sources.list.d/backports.list
        fi
        ;;
    *)
        # Rolling releases (Debian testing/sid, Kali) carry no VERSION_ID, which
        # would otherwise compare as 0 and be rejected as too old.
        if [[ ${SysInfo_OS_Ver_major} =~ ^[0-9]+$ && ${SysInfo_OS_Ver_major} -lt 10 ]]; then
            log ERROR "This operating system is not supported."
            exit 1
        fi
        ;;
    esac
    apt update
    apt install iproute2 -y
    Install_ResolvConf_Debian
    apt install wireguard-tools --no-install-recommends -y
}

Install_WireGuardTools_Ubuntu() {
    apt update
    apt install iproute2 -y
    Install_ResolvConf_Debian
    apt install wireguard-tools --no-install-recommends -y
}

Install_WireGuardTools_CentOS() {
    yum install epel-release -y || yum install https://dl.fedoraproject.org/pub/epel/epel-release-latest-${SysInfo_OS_Ver_major}.noarch.rpm -y
    yum install iproute iptables wireguard-tools -y
}

Install_WireGuardTools_Fedora() {
    dnf install iproute iptables wireguard-tools -y
}

Install_WireGuardTools_Arch() {
    pacman -Sy iproute2 wireguard-tools --noconfirm
    if [[ ${WireGuard_Interface_DNS_Enabled} = 1 && -z $(command -v resolvconf) ]]; then
        pacman -S openresolv --noconfirm
    fi
}

Install_WireGuardTools() {
    log INFO "Installing wireguard-tools..."
    case ${SysInfo_OS_Name_lowercase} in
    *debian*)
        Install_WireGuardTools_Debian
        ;;
    *ubuntu*)
        Install_WireGuardTools_Ubuntu
        ;;
    *centos* | *rhel*)
        Install_WireGuardTools_CentOS
        ;;
    *fedora*)
        Install_WireGuardTools_Fedora
        ;;
    *arch*)
        Install_WireGuardTools_Arch
        ;;
    *)
        if [[ ${SysInfo_RelatedOS} = *ubuntu* ]]; then
            Install_WireGuardTools_Ubuntu
        elif [[ ${SysInfo_RelatedOS} = *debian* ]]; then
            Install_WireGuardTools_Debian
        elif [[ ${SysInfo_RelatedOS} = *rhel* || ${SysInfo_RelatedOS} = *fedora* ]]; then
            Install_WireGuardTools_CentOS
        elif [[ ${SysInfo_RelatedOS} = *arch* ]]; then
            Install_WireGuardTools_Arch
        else
            log ERROR "This operating system is not supported."
            exit 1
        fi
        ;;
    esac
}

Install_WireGuardGo_Binary() {
    log INFO "Installing wireguard-go..."
    # Debian and Ubuntu package wireguard-go and keep it patched, so prefer that
    # over a prebuilt binary from a third party release page. No other supported
    # distribution ships it, and those fall through to the release binary.
    if [[ $(command -v apt-get) ]] && Check_APT_Package_Available wireguard-go; then
        apt install wireguard-go -y && return 0
        log WARN "The wireguard-go package failed to install, falling back to a release binary."
    fi
    Get_Release_Arch_Keyword '-' 'arm\.'
    Install_GitHub_Binary wireguard-go P3TERX/wireguard-go-builder "${Release_Arch_Keyword}" archive --version
}

# WireGuard was merged into the mainline kernel in 5.6. Below that, and inside
# containers that cannot load kernel modules, wg-quick needs the userspace
# implementation instead.
Check_Kernel_HasWireGuard() {
    [[ ${SysInfo_Kernel_Ver_major} -gt 5 ]] ||
        [[ ${SysInfo_Kernel_Ver_major} -eq 5 && ${SysInfo_Kernel_Ver_minor} -ge 6 ]]
}

Install_WireGuardGo() {
    case ${SysInfo_Virt} in
    openvz | lxc*)
        Install_WireGuardGo_Binary
        ;;
    *)
        if ! Check_Kernel_HasWireGuard; then
            Install_WireGuardGo_Binary
        fi
        ;;
    esac
}

Check_WireGuard() {
    WireGuard_Status=$(systemctl is-active wg-quick@${WireGuard_Interface})
    WireGuard_SelfStart=$(systemctl is-enabled wg-quick@${WireGuard_Interface} 2>/dev/null)
}

Install_WireGuard() {
    Print_System_Info
    Check_WireGuard
    if [[ ${WireGuard_SelfStart} != enabled || ${WireGuard_Status} != active ]]; then
        Install_WireGuardTools
        Install_WireGuardGo
    else
        log INFO "WireGuard is installed and running."
    fi
}

Start_WireGuard() {
    Check_WARP_Client
    log INFO "Starting WireGuard..."
    if [[ ${WARP_Client_Status} = active ]]; then
        systemctl stop warp-svc
        systemctl enable wg-quick@${WireGuard_Interface} --now
        systemctl start warp-svc
    else
        systemctl enable wg-quick@${WireGuard_Interface} --now
    fi
    Check_WireGuard
    if [[ ${WireGuard_Status} = active ]]; then
        log INFO "WireGuard is running."
    else
        log ERROR "WireGuard failure to run!"
        journalctl -u wg-quick@${WireGuard_Interface} --no-pager
        exit 1
    fi
}

Restart_WireGuard() {
    Check_WARP_Client
    log INFO "Restarting WireGuard..."
    if [[ ${WARP_Client_Status} = active ]]; then
        systemctl stop warp-svc
        systemctl restart wg-quick@${WireGuard_Interface}
        systemctl start warp-svc
    else
        systemctl restart wg-quick@${WireGuard_Interface}
    fi
    Check_WireGuard
    if [[ ${WireGuard_Status} = active ]]; then
        log INFO "WireGuard has been restarted."
    else
        log ERROR "WireGuard failure to run!"
        journalctl -u wg-quick@${WireGuard_Interface} --no-pager
        exit 1
    fi
}

Enable_IPv6_Support() {
    if [[ $(sysctl -a | grep 'disable_ipv6.*=.*1') || $(cat /etc/sysctl.{conf,d/*} | grep 'disable_ipv6.*=.*1') ]]; then
        sed -i '/disable_ipv6/d' /etc/sysctl.{conf,d/*}
        echo 'net.ipv6.conf.all.disable_ipv6 = 0' >/etc/sysctl.d/ipv6.conf
        sysctl -w net.ipv6.conf.all.disable_ipv6=0
    fi
}

Enable_WireGuard() {
    Enable_IPv6_Support
    Check_WireGuard
    if [[ ${WireGuard_SelfStart} = enabled ]]; then
        Restart_WireGuard
    else
        Start_WireGuard
    fi
}

Stop_WireGuard() {
    Check_WARP_Client
    if [[ ${WireGuard_Status} = active ]]; then
        log INFO "Stoping WireGuard..."
        if [[ ${WARP_Client_Status} = active ]]; then
            systemctl stop warp-svc
            systemctl stop wg-quick@${WireGuard_Interface}
            systemctl start warp-svc
        else
            systemctl stop wg-quick@${WireGuard_Interface}
        fi
        Check_WireGuard
        if [[ ${WireGuard_Status} != active ]]; then
            log INFO "WireGuard has been stopped."
        else
            log ERROR "WireGuard stop failure!"
        fi
    else
        log INFO "WireGuard is stopped."
    fi
}

Disable_WireGuard() {
    Check_WARP_Client
    Check_WireGuard
    if [[ ${WireGuard_SelfStart} = enabled || ${WireGuard_Status} = active ]]; then
        log INFO "Disabling WireGuard..."
        if [[ ${WARP_Client_Status} = active ]]; then
            systemctl stop warp-svc
            systemctl disable wg-quick@${WireGuard_Interface} --now
            systemctl start warp-svc
        else
            systemctl disable wg-quick@${WireGuard_Interface} --now
        fi
        Check_WireGuard
        if [[ ${WireGuard_SelfStart} != enabled && ${WireGuard_Status} != active ]]; then
            log INFO "WireGuard has been disabled."
        else
            log ERROR "WireGuard disable failure!"
        fi
    else
        log INFO "WireGuard is disabled."
    fi
}

Print_WireGuard_Log() {
    journalctl -u wg-quick@${WireGuard_Interface} -f
}

# The generated profile carries PersistentKeepalive, but a profile written by an
# earlier version of this script does not. Add it in place rather than sending
# the user through a full `wg6`, which tears the tunnel down before rebuilding
# it and re-probes the MTU.
Set_WireGuard_PersistentKeepalive() {
    Keepalive_Profile_Changed=0
    if [[ ! -f ${WireGuard_ConfPath} ]]; then
        log ERROR "${WireGuard_ConfPath} not found. Configure WARP WireGuard first."
        exit 1
    fi
    if grep -q '^[[:space:]]*PersistentKeepalive' ${WireGuard_ConfPath}; then
        return 0
    fi
    # Appending only lands inside [Peer] if that is the last section, which is
    # how every profile this script generates is laid out.
    if [[ $(grep -o '^\[[A-Za-z]*\]' ${WireGuard_ConfPath} | tail -n1) != '[Peer]' ]]; then
        log WARN "[Peer] is not the last section of ${WireGuard_ConfPath}, leaving it alone."
        log WARN "Add 'PersistentKeepalive = ${WireGuard_Peer_PersistentKeepalive}' to the [Peer] section by hand."
        return 0
    fi
    log INFO "Adding PersistentKeepalive to ${WireGuard_ConfPath}..."
    # A hand-edited profile may not end in a newline, which would splice the new
    # setting onto the last line.
    [[ -s ${WireGuard_ConfPath} && -z $(tail -c1 ${WireGuard_ConfPath}) ]] || echo >>${WireGuard_ConfPath}
    echo "PersistentKeepalive = ${WireGuard_Peer_PersistentKeepalive}" >>${WireGuard_ConfPath}
    Keepalive_Profile_Changed=1
}

# Written as a standalone script rather than a `warp.sh` subcommand so the timer
# does not depend on this file still being around: it is commonly run straight
# from a pipe, and the unattended path is better off small and self-contained.
Generate_Keepalive_Helper() {
    log INFO "Installing keepalive helper (${Keepalive_Helper})..."
    # Write beside the target and rename over it: a check started by the timer
    # may be running right now, and bash reads a script as it goes, so
    # truncating the file underneath it would corrupt that run.
    install -m 0755 /dev/null ${Keepalive_Helper}.new
    cat <<EOF >${Keepalive_Helper}.new
#!/usr/bin/env bash
#
# Cloudflare WARP WireGuard keepalive, generated by warp.sh ${shVersion}.
# 'warp.sh keepalive' overwrites this file, 'warp.sh unkeepalive' removes it.
# https://github.com/vcarus/warp.sh

Interface='${WireGuard_Interface}'
ConfPath='${WireGuard_ConfPath}'
StateDir='${Keepalive_StateDir}'
Handshake_MaxAge=${Keepalive_Handshake_MaxAge}
Fail_Threshold=${Keepalive_Fail_Threshold}
Cooldown=${Keepalive_Cooldown}
Max_Backoff=${Keepalive_Max_Backoff}
Underlay_TestIP_1='${TestIPv4_1}'
Underlay_TestIP_2='${TestIPv4_2}'
TestIPv6_1='${TestIPv6_1}'
TestIPv6_2='${TestIPv6_2}'
EOF
    cat <<'EOF' >>${Keepalive_Helper}.new

set -u

Unit="wg-quick@${Interface}"
StateFile="${StateDir}/keepalive.state"
LockFile="${StateDir}/keepalive.lock"
Reason=''

log() {
    # Under the timer this lands in the journal, tagged with the unit name.
    echo "$*"
}

# iputils dropped the separate ping6 binary a while back; ping -6 works on both.
if [[ $(command -v ping6) ]]; then
    CMD_Ping6='ping6'
else
    CMD_Ping6='ping -6'
fi

mkdir -p ${StateDir} && chmod 0700 ${StateDir}

# Serialise, so a slow check cannot overlap with the next timer firing. Missing
# flock is not fatal; the repair rate limit still bounds what can go wrong.
if [[ $(command -v flock) ]]; then
    exec 9>${LockFile}
    flock -n 9 || {
        log "Another check is still running, skipping this one."
        exit 0
    }
fi

# Repairs counts the restarts since the tunnel was last healthy.
Fail_Streak=0
Last_Repair=0
Repairs=0
if [[ -r ${StateFile} ]]; then
    read -r Fail_Streak Last_Repair Repairs <${StateFile}
fi
# A truncated or hand-edited state file must not make the arithmetic below throw.
# A state file written before 1.2.0 has four fields; read joins the last two
# into Repairs, which is then not a number and starts again from 0.
for Field in Fail_Streak Last_Repair Repairs; do
    [[ ${!Field} =~ ^[0-9]+$ ]] || printf -v ${Field} '%s' 0
done

Save_State() {
    printf '%s %s %s\n' ${Fail_Streak} ${Last_Repair} ${Repairs} >${StateFile}
}

Tunnel_Healthy() {
    local Handshake Age
    if [[ $(systemctl is-active ${Unit} 2>/dev/null) != active ]]; then
        Reason='the service is not active'
        return 1
    fi
    Handshake=$(wg show ${Interface} latest-handshakes 2>/dev/null | awk 'NR==1{print $2}')
    if [[ ! ${Handshake} =~ ^[0-9]+$ || ${Handshake} -eq 0 ]]; then
        Reason='no handshake on record'
        return 1
    fi
    Age=$((${Now} - ${Handshake}))
    if [[ ${Age} -gt ${Handshake_MaxAge} ]]; then
        Reason="the last handshake was ${Age}s ago"
        return 1
    fi
    if ! ${CMD_Ping6} -c1 -W2 ${TestIPv6_1} >/dev/null 2>&1 &&
        ! ${CMD_Ping6} -c1 -W2 ${TestIPv6_2} >/dev/null 2>&1; then
        Reason="the handshake is ${Age}s old but IPv6 is unreachable"
        return 1
    fi
    return 0
}

Now=$(date +%s)

# Respect a deliberate `warp.sh dwg`, and stay out of the way while `warp.sh
# wg6` reconfigures the tunnel: both leave the unit disabled.
if [[ $(systemctl is-enabled ${Unit} 2>/dev/null) != enabled ]]; then
    Fail_Streak=0
    Save_State
    exit 0
fi

# Restarting cannot fix a broken underlay, so do not spend the repair budget on
# one. The probe only measures the underlay while IPv4 stays off the tunnel,
# which is the IPv6-only case; under a profile that routes 0.0.0.0/0 it would
# just re-measure the thing being tested, so skip the gate there.
if ! grep -q '^[[:space:]]*AllowedIPs.*0\.0\.0\.0/0' ${ConfPath} 2>/dev/null; then
    if ! ping -c1 -W2 ${Underlay_TestIP_1} >/dev/null 2>&1 &&
        ! ping -c1 -W2 ${Underlay_TestIP_2} >/dev/null 2>&1; then
        log "The IPv4 underlay is down; a restart would not fix that. Skipping."
        # The first restart after the underlay returns should not wait out a
        # backoff earned while it was down.
        Fail_Streak=0
        Repairs=0
        Save_State
        exit 0
    fi
fi

if Tunnel_Healthy; then
    if [[ ${Fail_Streak} -gt 0 ]]; then
        log "The tunnel recovered on its own."
    fi
    Fail_Streak=0
    Repairs=0
    Save_State
    exit 0
fi

# One bad probe is not a dead tunnel. Wait for a streak before acting.
Fail_Streak=$((${Fail_Streak} + 1))
log "Unhealthy: ${Reason} (${Fail_Streak}/${Fail_Threshold})."
if [[ ${Fail_Streak} -lt ${Fail_Threshold} ]]; then
    Save_State
    exit 0
fi

# A restart that did not help is not worth repeating at once, but the tunnel
# can come back on a later one, so the wait grows and never becomes a stop.
Backoff=${Cooldown}
for ((i = 1; i < Repairs && Backoff < Max_Backoff; i++)); do
    Backoff=$((${Backoff} * 2))
done
if [[ ${Backoff} -gt ${Max_Backoff} ]]; then
    Backoff=${Max_Backoff}
fi
if [[ $((${Now} - ${Last_Repair})) -lt ${Backoff} ]]; then
    log "Restarted $((${Now} - ${Last_Repair}))s ago; the next restart is ${Backoff}s after the last one."
    Save_State
    exit 0
fi

# Record the attempt before making it, so a restart that hangs or fails still
# counts against the limit.
Repairs=$((${Repairs} + 1))
Last_Repair=${Now}
Fail_Streak=0
Save_State

log "Restarting ${Unit} (restart ${Repairs} since the tunnel was last healthy)..."
# The official client and wg-quick fight over the same routes, so the client is
# parked for the restart the same way warp.sh does it.
if [[ $(systemctl is-active warp-svc 2>/dev/null) = active ]]; then
    systemctl stop warp-svc
    systemctl restart ${Unit}
    systemctl start warp-svc
else
    systemctl restart ${Unit}
fi

sleep 10
Now=$(date +%s)
# The source port and the byte counters tell a handshake that got no answer
# from one that was answered and still failed.
Port=$(wg show ${Interface} listen-port 2>/dev/null)
read -r Rx Tx < <(wg show ${Interface} transfer 2>/dev/null | awk 'NR==1{print $2, $3}')
Detail="source port ${Port:-unknown}, ${Tx:-0} bytes sent, ${Rx:-0} bytes received"
if Tunnel_Healthy; then
    log "The tunnel is back up (${Detail})."
    Repairs=0
    Save_State
else
    log "Still unhealthy after the restart: ${Reason} (${Detail})."
fi
EOF
    mv -f ${Keepalive_Helper}.new ${Keepalive_Helper}
}

Generate_Keepalive_Units() {
    log INFO "Installing systemd units (${Keepalive_Unit}.service, ${Keepalive_Unit}.timer)..."
    cat <<EOF >/etc/systemd/system/${Keepalive_Unit}.service
# Generated by warp.sh
[Unit]
Description=Cloudflare WARP WireGuard keepalive
Documentation=https://github.com/vcarus/warp.sh
After=network-online.target wg-quick@${WireGuard_Interface}.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=${Keepalive_Helper}
EOF
    cat <<EOF >/etc/systemd/system/${Keepalive_Unit}.timer
# Generated by warp.sh
[Unit]
Description=Cloudflare WARP WireGuard keepalive
Documentation=https://github.com/vcarus/warp.sh

[Timer]
OnBootSec=2min
OnUnitActiveSec=${Keepalive_Interval}s
AccuracySec=10s
Unit=${Keepalive_Unit}.service

[Install]
WantedBy=timers.target
EOF
    systemctl daemon-reload
}

Enable_WARP_Keepalive() {
    Check_WireGuard
    if [[ ${WireGuard_SelfStart} != enabled ]]; then
        log ERROR "WARP WireGuard is not enabled. Configure it first, e.g. 'warp.sh wg6'."
        exit 1
    fi
    if [[ -z $(command -v wg) ]]; then
        log ERROR "wireguard-tools is not installed. Run 'warp.sh wg' first."
        exit 1
    fi
    Set_WireGuard_PersistentKeepalive
    mkdir -p ${Keepalive_StateDir}
    chmod 0700 ${Keepalive_StateDir}
    Generate_Keepalive_Helper
    Generate_Keepalive_Units
    systemctl enable ${Keepalive_Unit}.timer --now
    if [[ ${Keepalive_Profile_Changed} = 1 ]]; then
        log INFO "Restarting WireGuard to pick up PersistentKeepalive..."
        Restart_WireGuard
    fi
    Print_Keepalive_Status
}

Disable_WARP_Keepalive() {
    log INFO "Disabling WARP WireGuard keepalive..."
    systemctl disable ${Keepalive_Unit}.timer --now 2>/dev/null
    rm -f /etc/systemd/system/${Keepalive_Unit}.timer /etc/systemd/system/${Keepalive_Unit}.service
    systemctl daemon-reload
    rm -f ${Keepalive_Helper}
    rm -f ${Keepalive_StateDir}/keepalive.state ${Keepalive_StateDir}/keepalive.lock
    rmdir ${Keepalive_StateDir} 2>/dev/null
    # PersistentKeepalive is left in place: it is a plain WireGuard setting that
    # costs nothing and is useful with or without the timer.
    log INFO "Keepalive has been disabled."
}

Run_Keepalive_Check() {
    if [[ ! -x ${Keepalive_Helper} ]]; then
        log ERROR "Keepalive is not installed. Run 'warp.sh keepalive' first."
        exit 1
    fi
    ${Keepalive_Helper}
}

Print_Keepalive_Log() {
    journalctl -u ${Keepalive_Unit} -f
}

Check_Keepalive_Status() {
    if [[ $(systemctl is-enabled ${Keepalive_Unit}.timer 2>/dev/null) = enabled ]]; then
        Keepalive_Status_en="${FontColor_Green}Enabled${FontColor_Suffix}"
        Keepalive_Status_zh="${FontColor_Green}已启用${FontColor_Suffix}"
    else
        Keepalive_Status_en="Disabled"
        Keepalive_Status_zh="未启用"
    fi
}

Print_Keepalive_Status() {
    Check_Keepalive_Status
    echo -e "
 ----------------------------
 Keepalive\t: ${Keepalive_Status_en}
 Interval\t: ${Keepalive_Interval}s
 Logs\t\t: journalctl -u ${Keepalive_Unit} -f
 ----------------------------
"
    log INFO "Done."
}

Check_Network_Status_IPv4() {
    if ping -c1 -W1 ${TestIPv4_1} >/dev/null 2>&1 || ping -c1 -W1 ${TestIPv4_2} >/dev/null 2>&1; then
        IPv4Status='on'
    else
        IPv4Status='off'
    fi
}

Check_Network_Status_IPv6() {
    if ping6 -c1 -W1 ${TestIPv6_1} >/dev/null 2>&1 || ping6 -c1 -W1 ${TestIPv6_2} >/dev/null 2>&1; then
        IPv6Status='on'
    else
        IPv6Status='off'
    fi
}

Check_Network_Status() {
    Disable_WireGuard
    Check_Network_Status_IPv4
    Check_Network_Status_IPv6
}

Check_IPv4_addr() {
    IPv4_addr=$(
        ip route get ${TestIPv4_1} 2>/dev/null | grep -oP 'src \K\S+' ||
            ip route get ${TestIPv4_2} 2>/dev/null | grep -oP 'src \K\S+'
    )
}

Check_IPv6_addr() {
    IPv6_addr=$(
        ip route get ${TestIPv6_1} 2>/dev/null | grep -oP 'src \K\S+' ||
            ip route get ${TestIPv6_2} 2>/dev/null | grep -oP 'src \K\S+'
    )
}

Get_IP_addr() {
    Check_Network_Status
    if [[ ${IPv4Status} = on ]]; then
        log INFO "Getting the network interface IPv4 address..."
        Check_IPv4_addr
        if [[ ${IPv4_addr} ]]; then
            log INFO "IPv4 Address: ${IPv4_addr}"
        else
            log WARN "Network interface IPv4 address not obtained."
        fi
    fi
    if [[ ${IPv6Status} = on ]]; then
        log INFO "Getting the network interface IPv6 address..."
        Check_IPv6_addr
        if [[ ${IPv6_addr} ]]; then
            log INFO "IPv6 Address: ${IPv6_addr}"
        else
            log WARN "Network interface IPv6 address not obtained."
        fi
    fi
}

Get_WireGuard_Interface_MTU() {
    log INFO "Getting the best MTU value for WireGuard..."
    MTU_Preset=1500
    MTU_Increment=10
    if [[ ${IPv4Status} = off && ${IPv6Status} = on ]]; then
        CMD_ping='ping6'
        MTU_TestIP_1="${TestIPv6_1}"
        MTU_TestIP_2="${TestIPv6_2}"
    else
        CMD_ping='ping'
        MTU_TestIP_1="${TestIPv4_1}"
        MTU_TestIP_2="${TestIPv4_2}"
    fi
    while true; do
        if ${CMD_ping} -c1 -W1 -s$((${MTU_Preset} - 28)) -Mdo ${MTU_TestIP_1} >/dev/null 2>&1 || ${CMD_ping} -c1 -W1 -s$((${MTU_Preset} - 28)) -Mdo ${MTU_TestIP_2} >/dev/null 2>&1; then
            MTU_Increment=1
            MTU_Preset=$((${MTU_Preset} + ${MTU_Increment}))
        else
            MTU_Preset=$((${MTU_Preset} - ${MTU_Increment}))
            if [[ ${MTU_Increment} = 1 ]]; then
                break
            fi
        fi
        if [[ ${MTU_Preset} -le 1360 ]]; then
            log WARN "MTU is set to the lowest value."
            MTU_Preset='1360'
            break
        fi
    done
    WireGuard_Interface_MTU=$((${MTU_Preset} - 80))
    log INFO "WireGuard MTU: ${WireGuard_Interface_MTU}"
}

Set_WireGuard_Interface_DNS() {
    if [[ ${WireGuard_Interface_DNS_Custom} ]]; then
        WireGuard_Interface_DNS="${WireGuard_Interface_DNS_Custom}"
    elif [[ ${IPv4Status} = off && ${IPv6Status} = on ]]; then
        WireGuard_Interface_DNS="${WireGuard_Interface_DNS_64}"
    else
        WireGuard_Interface_DNS="${WireGuard_Interface_DNS_46}"
    fi
}

Generate_WireGuardProfile_Interface() {
    Get_WireGuard_Interface_MTU
    log INFO "WireGuard profile (${WireGuard_ConfPath}) generation in progress..."
    mkdir -p "$(dirname "${WireGuard_ConfPath}")"
    # The profile holds the interface private key. Create it 0600 up front so it
    # is never briefly world readable; wg-quick warns about that too.
    install -m 0600 /dev/null ${WireGuard_ConfPath}
    cat <<EOF >${WireGuard_ConfPath}
# Generated by vcarus/warp.sh
# Visit https://github.com/vcarus/warp.sh for more information

[Interface]
PrivateKey = ${WireGuard_Interface_PrivateKey}
Address = ${WireGuard_Interface_Address}
EOF
    if [[ ${WireGuard_Interface_DNS_Enabled} = 1 ]]; then
        echo "DNS = ${WireGuard_Interface_DNS}" >>${WireGuard_ConfPath}
    else
        log INFO "DNS is left to the system resolver. Use --dns to let WireGuard set it."
    fi
    cat <<EOF >>${WireGuard_ConfPath}
MTU = ${WireGuard_Interface_MTU}
EOF
}

Generate_WireGuardProfile_Interface_Rule_TableOff() {
    cat <<EOF >>${WireGuard_ConfPath}
Table = off
EOF
}

Generate_WireGuardProfile_Interface_Rule_IPv4_nonGlobal() {
    cat <<EOF >>${WireGuard_ConfPath}
PostUP = ip -4 route add default dev ${WireGuard_Interface} table ${WireGuard_Interface_Rule_table}
PostUP = ip -4 rule add from ${WireGuard_Interface_Address_IPv4} lookup ${WireGuard_Interface_Rule_table}
PostDown = ip -4 rule delete from ${WireGuard_Interface_Address_IPv4} lookup ${WireGuard_Interface_Rule_table}
PostUP = ip -4 rule add fwmark ${WireGuard_Interface_Rule_fwmark} lookup ${WireGuard_Interface_Rule_table}
PostDown = ip -4 rule delete fwmark ${WireGuard_Interface_Rule_fwmark} lookup ${WireGuard_Interface_Rule_table}
PostUP = ip -4 rule add table main suppress_prefixlength 0
PostDown = ip -4 rule delete table main suppress_prefixlength 0
EOF
}

Generate_WireGuardProfile_Interface_Rule_IPv6_nonGlobal() {
    cat <<EOF >>${WireGuard_ConfPath}
PostUP = ip -6 route add default dev ${WireGuard_Interface} table ${WireGuard_Interface_Rule_table}
PostUP = ip -6 rule add from ${WireGuard_Interface_Address_IPv6} lookup ${WireGuard_Interface_Rule_table}
PostDown = ip -6 rule delete from ${WireGuard_Interface_Address_IPv6} lookup ${WireGuard_Interface_Rule_table}
PostUP = ip -6 rule add fwmark ${WireGuard_Interface_Rule_fwmark} lookup ${WireGuard_Interface_Rule_table}
PostDown = ip -6 rule delete fwmark ${WireGuard_Interface_Rule_fwmark} lookup ${WireGuard_Interface_Rule_table}
PostUP = ip -6 rule add table main suppress_prefixlength 0
PostDown = ip -6 rule delete table main suppress_prefixlength 0
EOF
}

Generate_WireGuardProfile_Interface_Rule_DualStack_nonGlobal() {
    Generate_WireGuardProfile_Interface_Rule_TableOff
    Generate_WireGuardProfile_Interface_Rule_IPv4_nonGlobal
    Generate_WireGuardProfile_Interface_Rule_IPv6_nonGlobal
}

Generate_WireGuardProfile_Interface_Rule_IPv4_Global_srcIP() {
    cat <<EOF >>${WireGuard_ConfPath}
PostUp = ip -4 rule add from ${IPv4_addr} lookup main prio 18
PostDown = ip -4 rule delete from ${IPv4_addr} lookup main prio 18
EOF
}

Generate_WireGuardProfile_Interface_Rule_IPv6_Global_srcIP() {
    cat <<EOF >>${WireGuard_ConfPath}
PostUp = ip -6 rule add from ${IPv6_addr} lookup main prio 18
PostDown = ip -6 rule delete from ${IPv6_addr} lookup main prio 18
EOF
}

Generate_WireGuardProfile_Peer() {
    cat <<EOF >>${WireGuard_ConfPath}

[Peer]
PublicKey = ${WireGuard_Peer_PublicKey}
AllowedIPs = ${WireGuard_Peer_AllowedIPs}
Endpoint = ${WireGuard_Peer_Endpoint}
PersistentKeepalive = ${WireGuard_Peer_PersistentKeepalive}
EOF
}

Check_WARP_Client_Status() {
    Check_WARP_Client
    case ${WARP_Client_Status} in
    active)
        WARP_Client_Status_en="${FontColor_Green}Running${FontColor_Suffix}"
        WARP_Client_Status_zh="${FontColor_Green}运行中${FontColor_Suffix}"
        ;;
    *)
        WARP_Client_Status_en="${FontColor_Red}Stopped${FontColor_Suffix}"
        WARP_Client_Status_zh="${FontColor_Red}未运行${FontColor_Suffix}"
        ;;
    esac
}

Check_WARP_Proxy_Status() {
    Check_WARP_Client
    if [[ ${WARP_Client_Status} = active ]]; then
        Get_WARP_Proxy_Port
        WARP_Proxy_Status=$(curl -sx "socks5h://127.0.0.1:${WARP_Proxy_Port}" ${CF_Trace_URL} --connect-timeout 2 | grep warp | cut -d= -f2)
    else
        unset WARP_Proxy_Status
    fi
    case ${WARP_Proxy_Status} in
    on)
        WARP_Proxy_Status_en="${FontColor_Green}${WARP_Proxy_Port}${FontColor_Suffix}"
        WARP_Proxy_Status_zh="${WARP_Proxy_Status_en}"
        ;;
    plus)
        WARP_Proxy_Status_en="${FontColor_Green}${WARP_Proxy_Port}(WARP+)${FontColor_Suffix}"
        WARP_Proxy_Status_zh="${WARP_Proxy_Status_en}"
        ;;
    *)
        WARP_Proxy_Status_en="${FontColor_Red}Off${FontColor_Suffix}"
        WARP_Proxy_Status_zh="${FontColor_Red}未开启${FontColor_Suffix}"
        ;;
    esac
}

Check_WireGuard_Status() {
    Check_WireGuard
    case ${WireGuard_Status} in
    active)
        WireGuard_Status_en="${FontColor_Green}Running${FontColor_Suffix}"
        WireGuard_Status_zh="${FontColor_Green}运行中${FontColor_Suffix}"
        ;;
    *)
        WireGuard_Status_en="${FontColor_Red}Stopped${FontColor_Suffix}"
        WireGuard_Status_zh="${FontColor_Red}未运行${FontColor_Suffix}"
        ;;
    esac
}

Check_WARP_WireGuard_Status() {
    Check_Network_Status_IPv4
    if [[ ${IPv4Status} = on ]]; then
        WARP_IPv4_Status=$(curl -s4 ${CF_Trace_URL} --connect-timeout 2 | grep warp | cut -d= -f2)
    else
        unset WARP_IPv4_Status
    fi
    case ${WARP_IPv4_Status} in
    on)
        WARP_IPv4_Status_en="${FontColor_Green}WARP${FontColor_Suffix}"
        WARP_IPv4_Status_zh="${WARP_IPv4_Status_en}"
        ;;
    plus)
        WARP_IPv4_Status_en="${FontColor_Green}WARP+${FontColor_Suffix}"
        WARP_IPv4_Status_zh="${WARP_IPv4_Status_en}"
        ;;
    off)
        WARP_IPv4_Status_en="Normal"
        WARP_IPv4_Status_zh="正常"
        ;;
    *)
        Check_Network_Status_IPv4
        if [[ ${IPv4Status} = on ]]; then
            WARP_IPv4_Status_en="Normal"
            WARP_IPv4_Status_zh="正常"
        else
            WARP_IPv4_Status_en="${FontColor_Red}Unconnected${FontColor_Suffix}"
            WARP_IPv4_Status_zh="${FontColor_Red}未连接${FontColor_Suffix}"
        fi
        ;;
    esac
    Check_Network_Status_IPv6
    if [[ ${IPv6Status} = on ]]; then
        WARP_IPv6_Status=$(curl -s6 ${CF_Trace_URL} --connect-timeout 2 | grep warp | cut -d= -f2)
    else
        unset WARP_IPv6_Status
    fi
    case ${WARP_IPv6_Status} in
    on)
        WARP_IPv6_Status_en="${FontColor_Green}WARP${FontColor_Suffix}"
        WARP_IPv6_Status_zh="${WARP_IPv6_Status_en}"
        ;;
    plus)
        WARP_IPv6_Status_en="${FontColor_Green}WARP+${FontColor_Suffix}"
        WARP_IPv6_Status_zh="${WARP_IPv6_Status_en}"
        ;;
    off)
        WARP_IPv6_Status_en="Normal"
        WARP_IPv6_Status_zh="正常"
        ;;
    *)
        Check_Network_Status_IPv6
        if [[ ${IPv6Status} = on ]]; then
            WARP_IPv6_Status_en="Normal"
            WARP_IPv6_Status_zh="正常"
        else
            WARP_IPv6_Status_en="${FontColor_Red}Unconnected${FontColor_Suffix}"
            WARP_IPv6_Status_zh="${FontColor_Red}未连接${FontColor_Suffix}"
        fi
        ;;
    esac
    if [[ ${IPv4Status} = off && ${IPv6Status} = off ]]; then
        # One failed round proves nothing: an underlay blip (a NAT gateway
        # rotating its public IP, say) fails these probes exactly like a
        # dead tunnel. Give the network a moment and measure again.
        log WARN "Both IPv4 and IPv6 are unreachable, checking again in 10 seconds..."
        sleep 10
        Check_Network_Status_IPv4
        Check_Network_Status_IPv6
    fi
    if [[ ${IPv4Status} = off && ${IPv6Status} = off ]]; then
        # While IPv4 stays off the tunnel, its probe just measured the bare
        # underlay, and a dead underlay is not a WARP failure: disabling the
        # unit would keep the tunnel down long after the network returns,
        # whereas an enabled unit is something the keepalive can repair.
        if ! grep -q '^[[:space:]]*AllowedIPs.*0\.0\.0\.0/0' ${WireGuard_ConfPath} 2>/dev/null; then
            log ERROR "The network under the tunnel is unreachable; this is not a WARP failure. Leaving WireGuard enabled."
            exit 1
        fi
        log ERROR "Cloudflare WARP network anomaly, WireGuard tunnel established failed."
        Disable_WireGuard
        exit 1
    fi
}

Check_ALL_Status() {
    Check_WARP_Client_Status
    Check_WARP_Proxy_Status
    Check_WireGuard_Status
    Check_WARP_WireGuard_Status
    Check_Keepalive_Status
}

Print_WARP_Client_Status() {
    log INFO "Status check in progress..."
    sleep 3
    Check_WARP_Client_Status
    Check_WARP_Proxy_Status
    echo -e "
 ----------------------------
 WARP Client\t: ${WARP_Client_Status_en}
 SOCKS5 Port\t: ${WARP_Proxy_Status_en}
 ----------------------------
"
    log INFO "Done."
}

Print_WARP_WireGuard_Status() {
    log INFO "Status check in progress..."
    Check_WireGuard_Status
    Check_WARP_WireGuard_Status
    Check_Keepalive_Status
    echo -e "
 ----------------------------
 WireGuard\t: ${WireGuard_Status_en}
 IPv4 Network\t: ${WARP_IPv4_Status_en}
 IPv6 Network\t: ${WARP_IPv6_Status_en}
 Keepalive\t: ${Keepalive_Status_en}
 ----------------------------
"
    log INFO "Done."
}

Print_ALL_Status() {
    log INFO "Status check in progress..."
    Check_ALL_Status
    echo -e "
 ----------------------------
 WARP Client\t: ${WARP_Client_Status_en}
 SOCKS5 Port\t: ${WARP_Proxy_Status_en}
 ----------------------------
 WireGuard\t: ${WireGuard_Status_en}
 IPv4 Network\t: ${WARP_IPv4_Status_en}
 IPv6 Network\t: ${WARP_IPv6_Status_en}
 Keepalive\t: ${Keepalive_Status_en}
 ----------------------------
"
}

View_WireGuard_Profile() {
    Print_Delimiter
    cat ${WireGuard_ConfPath}
    Print_Delimiter
}

Check_WireGuard_Peer_Endpoint() {
    if ping -c1 -W1 ${WireGuard_Peer_Endpoint_IP4} >/dev/null 2>&1; then
        WireGuard_Peer_Endpoint="${WireGuard_Peer_Endpoint_IPv4}"
    elif ping6 -c1 -W1 ${WireGuard_Peer_Endpoint_IP6} >/dev/null 2>&1; then
        WireGuard_Peer_Endpoint="${WireGuard_Peer_Endpoint_IPv6}"
    else
        WireGuard_Peer_Endpoint="${WireGuard_Peer_Endpoint_Domain}"
    fi
}

Set_WARP_IPv4() {
    Install_WireGuard
    Get_IP_addr
    Load_WGCF_Profile
    Set_WireGuard_Interface_DNS
    WireGuard_Peer_AllowedIPs="${WireGuard_Peer_AllowedIPs_IPv4}"
    Check_WireGuard_Peer_Endpoint
    Generate_WireGuardProfile_Interface
    if [[ -n ${IPv4_addr} ]]; then
        Generate_WireGuardProfile_Interface_Rule_IPv4_Global_srcIP
    fi
    Generate_WireGuardProfile_Peer
    View_WireGuard_Profile
    Enable_WireGuard
    Print_WARP_WireGuard_Status
}

Set_WARP_IPv6() {
    Install_WireGuard
    Get_IP_addr
    Load_WGCF_Profile
    Set_WireGuard_Interface_DNS
    WireGuard_Peer_AllowedIPs="${WireGuard_Peer_AllowedIPs_IPv6}"
    Check_WireGuard_Peer_Endpoint
    Generate_WireGuardProfile_Interface
    if [[ -n ${IPv6_addr} ]]; then
        Generate_WireGuardProfile_Interface_Rule_IPv6_Global_srcIP
    fi
    Generate_WireGuardProfile_Peer
    View_WireGuard_Profile
    Enable_WireGuard
    Print_WARP_WireGuard_Status
}

Set_WARP_DualStack() {
    Install_WireGuard
    Get_IP_addr
    Load_WGCF_Profile
    Set_WireGuard_Interface_DNS
    WireGuard_Peer_AllowedIPs="${WireGuard_Peer_AllowedIPs_DualStack}"
    Check_WireGuard_Peer_Endpoint
    Generate_WireGuardProfile_Interface
    if [[ -n ${IPv4_addr} ]]; then
        Generate_WireGuardProfile_Interface_Rule_IPv4_Global_srcIP
    fi
    if [[ -n ${IPv6_addr} ]]; then
        Generate_WireGuardProfile_Interface_Rule_IPv6_Global_srcIP
    fi
    Generate_WireGuardProfile_Peer
    View_WireGuard_Profile
    Enable_WireGuard
    Print_WARP_WireGuard_Status
}

Set_WARP_DualStack_nonGlobal() {
    Install_WireGuard
    Get_IP_addr
    Load_WGCF_Profile
    Set_WireGuard_Interface_DNS
    WireGuard_Peer_AllowedIPs="${WireGuard_Peer_AllowedIPs_DualStack}"
    Check_WireGuard_Peer_Endpoint
    Generate_WireGuardProfile_Interface
    Generate_WireGuardProfile_Interface_Rule_DualStack_nonGlobal
    Generate_WireGuardProfile_Peer
    View_WireGuard_Profile
    Enable_WireGuard
    Print_WARP_WireGuard_Status
}

Menu_Title="${FontColor_Yellow_Bold}Cloudflare WARP 一键安装脚本${FontColor_Suffix} ${FontColor_Red}[${shVersion}]${FontColor_Suffix} by ${FontColor_Purple_Bold}P3TERX.COM${FontColor_Suffix}"

Menu_WARP_Client() {
    clear
    echo -e "
${Menu_Title}

 -------------------------
 WARP 客户端状态 : ${WARP_Client_Status_zh}
 SOCKS5 代理端口 : ${WARP_Proxy_Status_zh}
 -------------------------

管理 WARP 官方客户端：

 ${FontColor_Green_Bold}0${FontColor_Suffix}. 返回主菜单
 -
 ${FontColor_Green_Bold}1${FontColor_Suffix}. 开启 SOCKS5 代理
 ${FontColor_Green_Bold}2${FontColor_Suffix}. 关闭 SOCKS5 代理
 ${FontColor_Green_Bold}3${FontColor_Suffix}. 重启 WARP 官方客户端
 ${FontColor_Green_Bold}4${FontColor_Suffix}. 卸载 WARP 官方客户端
"
    unset MenuNumber
    read -p "请输入选项: " MenuNumber
    echo
    case ${MenuNumber} in
    0)
        Start_Menu
        ;;
    1)
        Enable_WARP_Client_Proxy
        ;;
    2)
        Disconnect_WARP
        ;;
    3)
        Restart_WARP_Client
        ;;
    4)
        Uninstall_WARP_Client
        ;;
    *)
        log ERROR "无效输入！"
        sleep 2s
        Menu_WARP_Client
        ;;
    esac
}

Menu_WARP_WireGuard() {
    clear
    echo -e "
${Menu_Title}

 -------------------------
 WireGuard 状态 : ${WireGuard_Status_zh}
 IPv4 网络状态  : ${WARP_IPv4_Status_zh}
 IPv6 网络状态  : ${WARP_IPv6_Status_zh}
 保活状态       : ${Keepalive_Status_zh}
 -------------------------

管理 WARP WireGuard：

 ${FontColor_Green_Bold}0${FontColor_Suffix}. 返回主菜单
 -
 ${FontColor_Green_Bold}1${FontColor_Suffix}. 查看 WARP WireGuard 日志
 ${FontColor_Green_Bold}2${FontColor_Suffix}. 重启 WARP WireGuard 服务
 ${FontColor_Green_Bold}3${FontColor_Suffix}. 关闭 WARP WireGuard 网络
 -
 ${FontColor_Green_Bold}4${FontColor_Suffix}. 开启隧道保活（掉线自动重连）
 ${FontColor_Green_Bold}5${FontColor_Suffix}. 关闭隧道保活
 ${FontColor_Green_Bold}6${FontColor_Suffix}. 查看保活日志
"
    unset MenuNumber
    read -p "请输入选项: " MenuNumber
    echo
    case ${MenuNumber} in
    0)
        Start_Menu
        ;;
    1)
        Print_WireGuard_Log
        ;;
    2)
        Restart_WireGuard
        ;;
    3)
        Disable_WireGuard
        ;;
    4)
        Enable_WARP_Keepalive
        ;;
    5)
        Disable_WARP_Keepalive
        ;;
    6)
        Print_Keepalive_Log
        ;;
    *)
        log ERROR "无效输入！"
        sleep 2s
        Menu_Other
        ;;
    esac
}

Start_Menu() {
    log INFO "正在检查状态..."
    Check_ALL_Status
    clear
    echo -e "
${Menu_Title}

 -------------------------
 WARP 客户端状态 : ${WARP_Client_Status_zh}
 SOCKS5 代理端口 : ${WARP_Proxy_Status_zh}
 -------------------------
 WireGuard 状态 : ${WireGuard_Status_zh}
 IPv4 网络状态  : ${WARP_IPv4_Status_zh}
 IPv6 网络状态  : ${WARP_IPv6_Status_zh}
 -------------------------

 ${FontColor_Green_Bold}1${FontColor_Suffix}. 安装 Cloudflare WARP 官方客户端
 ${FontColor_Green_Bold}2${FontColor_Suffix}. 自动配置 WARP 客户端 SOCKS5 代理
 ${FontColor_Green_Bold}3${FontColor_Suffix}. 管理 Cloudflare WARP 官方客户端
 -
 ${FontColor_Green_Bold}4${FontColor_Suffix}. 安装 WireGuard 相关组件
 ${FontColor_Green_Bold}5${FontColor_Suffix}. 自动配置 WARP WireGuard IPv4 网络
 ${FontColor_Green_Bold}6${FontColor_Suffix}. 自动配置 WARP WireGuard IPv6 网络
 ${FontColor_Green_Bold}7${FontColor_Suffix}. 自动配置 WARP WireGuard 双栈全局网络
 ${FontColor_Green_Bold}8${FontColor_Suffix}. 管理 WARP WireGuard 网络
"
    unset MenuNumber
    read -p "请输入选项: " MenuNumber
    echo
    case ${MenuNumber} in
    1)
        Install_WARP_Client
        ;;
    2)
        Enable_WARP_Client_Proxy
        ;;
    3)
        Menu_WARP_Client
        ;;
    4)
        Install_WireGuard
        ;;
    5)
        Set_WARP_IPv4
        ;;
    6)
        Set_WARP_IPv6
        ;;
    7)
        Set_WARP_DualStack
        ;;
    8)
        Menu_WARP_WireGuard
        ;;
    *)
        log ERROR "无效输入！"
        sleep 2s
        Start_Menu
        ;;
    esac
}

Print_Usage() {
    echo -e "
Cloudflare WARP Installer [${shVersion}]

USAGE:
    bash <(curl -fsSL https://raw.githubusercontent.com/vcarus/warp.sh/main/warp.sh) [SUBCOMMAND]

OPTIONS:
    --dns           Let WireGuard manage DNS (writes 'DNS = ${WireGuard_Interface_DNS_46}')
    --dns=<SERVERS> Let WireGuard manage DNS with the given comma separated servers
    --no-dns        Leave DNS to the system resolver (default)

    The same can be set with the WARP_DNS environment variable, e.g.
    WARP_DNS=on, WARP_DNS=off, WARP_DNS=1.1.1.1,1.0.0.1

SUBCOMMANDS:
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
"
}

cat <<-'EOM'

[0;1;35;95m__[0m        [0;1;34;94m__[0;1;35;95m_[0m    [0;1;33;93m_[0;1;32;92m__[0;1;36;96m_[0m  [0;1;34;94m_[0;1;35;95m__[0;1;31;91m_[0m    [0;1;32;92m_[0;1;36;96m__[0m           [0;1;36;96m_[0m        [0;1;32;92m_[0m [0;1;36;96m_[0m           
[0;1;31;91m\[0m [0;1;33;93m\[0m      [0;1;34;94m/[0m [0;1;35;95m/[0m [0;1;31;91m\[0m  [0;1;32;92m|[0m  [0;1;36;96m_[0m [0;1;34;94m\[0;1;35;95m|[0m  [0;1;31;91m_[0m [0;1;33;93m\[0m  [0;1;36;96m|_[0m [0;1;34;94m_[0;1;35;95m|_[0m [0;1;31;91m_[0;1;33;93m_[0m  [0;1;32;92m_[0;1;36;96m__[0;1;34;94m|[0m [0;1;35;95m|_[0m [0;1;31;91m_[0;1;33;93m_[0m [0;1;32;92m_|[0m [0;1;36;96m|[0m [0;1;34;94m|[0m [0;1;35;95m_[0;1;31;91m__[0m [0;1;33;93m_[0m [0;1;32;92m_[0;1;36;96m_[0m 
 [0;1;33;93m\[0m [0;1;32;92m\[0m [0;1;36;96m/[0;1;34;94m\[0m [0;1;35;95m/[0m [0;1;31;91m/[0m [0;1;33;93m_[0m [0;1;32;92m\[0m [0;1;36;96m|[0m [0;1;34;94m|_[0;1;35;95m)[0m [0;1;31;91m|[0m [0;1;33;93m|_[0;1;32;92m)[0m [0;1;36;96m|[0m  [0;1;34;94m|[0m [0;1;35;95m|[0;1;31;91m|[0m [0;1;33;93m'_[0m [0;1;32;92m\[0;1;36;96m/[0m [0;1;34;94m__[0;1;35;95m|[0m [0;1;31;91m__[0;1;33;93m/[0m [0;1;32;92m_`[0m [0;1;36;96m|[0m [0;1;34;94m|[0m [0;1;35;95m|[0;1;31;91m/[0m [0;1;33;93m_[0m [0;1;32;92m\[0m [0;1;36;96m'_[0;1;34;94m_|[0m
  [0;1;36;96m\[0m [0;1;34;94mV[0m  [0;1;35;95mV[0m [0;1;31;91m/[0m [0;1;33;93m_[0;1;32;92m__[0m [0;1;36;96m\[0;1;34;94m|[0m  [0;1;35;95m_[0m [0;1;31;91m<[0;1;33;93m|[0m  [0;1;32;92m_[0;1;36;96m_/[0m   [0;1;35;95m|[0m [0;1;31;91m|[0;1;33;93m|[0m [0;1;32;92m|[0m [0;1;36;96m|[0m [0;1;34;94m\_[0;1;35;95m_[0m [0;1;31;91m\[0m [0;1;33;93m||[0m [0;1;32;92m([0;1;36;96m_|[0m [0;1;34;94m|[0m [0;1;35;95m|[0m [0;1;31;91m|[0m  [0;1;32;92m__[0;1;36;96m/[0m [0;1;34;94m|[0m   
   [0;1;34;94m\[0;1;35;95m_/[0;1;31;91m\_[0;1;33;93m/_[0;1;32;92m/[0m   [0;1;34;94m\_[0;1;35;95m\_[0;1;31;91m|[0m [0;1;33;93m\_[0;1;32;92m\_[0;1;36;96m|[0m     [0;1;31;91m|_[0;1;33;93m__[0;1;32;92m|_[0;1;36;96m|[0m [0;1;34;94m|_[0;1;35;95m|_[0;1;31;91m__[0;1;33;93m/\[0;1;32;92m__[0;1;36;96m\_[0;1;34;94m_,[0;1;35;95m_|[0;1;31;91m_|[0;1;33;93m_|[0;1;32;92m\_[0;1;36;96m__[0;1;34;94m|_[0;1;35;95m|[0m   
                                                                    
Copyright (C) P3TERX.COM | Fork: https://github.com/vcarus/warp.sh

EOM

case "$(echo "${WARP_DNS}" | tr '[:upper:]' '[:lower:]')" in
'') ;;
off | 0 | false | no | disable | disabled)
    WireGuard_Interface_DNS_Enabled='0'
    ;;
on | 1 | true | yes | enable | enabled | default)
    WireGuard_Interface_DNS_Enabled='1'
    ;;
*)
    WireGuard_Interface_DNS_Enabled='1'
    WireGuard_Interface_DNS_Custom="${WARP_DNS}"
    ;;
esac

WARP_Subcommands=()
for Argument in "$@"; do
    case "${Argument}" in
    --dns)
        WireGuard_Interface_DNS_Enabled='1'
        ;;
    --dns=*)
        WireGuard_Interface_DNS_Enabled='1'
        WireGuard_Interface_DNS_Custom="${Argument#*=}"
        ;;
    --no-dns)
        WireGuard_Interface_DNS_Enabled='0'
        WireGuard_Interface_DNS_Custom=''
        ;;
    *)
        WARP_Subcommands+=("${Argument}")
        ;;
    esac
done
set -- "${WARP_Subcommands[@]}"

if [ $# -ge 1 ]; then
    Get_System_Info
    case ${1} in
    install)
        Install_WARP_Client
        ;;
    uninstall)
        Uninstall_WARP_Client
        ;;
    restart)
        Restart_WARP_Client
        ;;
    proxy | socks5 | s5)
        Enable_WARP_Client_Proxy
        ;;
    unproxy | unsocks5 | uns5)
        Disconnect_WARP
        ;;
    wg)
        Install_WireGuard
        ;;
    wg4 | 4)
        Set_WARP_IPv4
        ;;
    wg6 | 6)
        Set_WARP_IPv6
        ;;
    wgd | d)
        Set_WARP_DualStack
        ;;
    wgx | x)
        Set_WARP_DualStack_nonGlobal
        ;;
    rwg)
        Restart_WireGuard
        ;;
    dwg)
        Disable_WireGuard
        ;;
    keepalive | ka)
        Enable_WARP_Keepalive
        ;;
    unkeepalive | unka)
        Disable_WARP_Keepalive
        ;;
    keepalive-check | kac)
        Run_Keepalive_Check
        ;;
    status)
        Print_ALL_Status
        ;;
    help)
        Print_Usage
        ;;
    version)
        echo "${shVersion}"
        ;;
    menu)
        Start_Menu
        ;;
    *)
        log ERROR "Invalid Parameters: $*"
        Print_Usage
        exit 1
        ;;
    esac
else
    Print_Usage
fi
