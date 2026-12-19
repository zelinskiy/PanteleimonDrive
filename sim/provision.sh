#!/usr/bin/env bash
# Provision a Debian (x86-64) simulation stand for the Panteleimon CC software.
# Idempotent: safe to run again. Run as root inside the VM:
#   sudo ./sim/provision.sh
# The VM itself is disposable; this script is the source of truth for it.
set -euo pipefail

if [ "$(id -u)" -ne 0 ]; then
    echo "run as root (sudo)" >&2
    exit 1
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y --no-install-recommends \
    build-essential cmake ninja-build git pkg-config ca-certificates \
    linux-headers-amd64 dkms v4l2loopback-dkms v4l2loopback-utils v4l-utils \
    can-utils iproute2 socat ffmpeg \
    libjpeg-dev libv4l-dev openssh-server \
    gstreamer1.0-tools gstreamer1.0-plugins-base gstreamer1.0-plugins-good \
    gstreamer1.0-plugins-bad gstreamer1.0-libav libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
    python3 python3-pip python3-venv \
    gcc-arm-none-eabi libnewlib-arm-none-eabi make tmux wget

# Virtual camera node for the bridge (/dev/video10, NV12 frames written by the bridge).
cat > /etc/modprobe.d/panteleimon-sim.conf <<'CONF'
options v4l2loopback devices=1 video_nr=10 card_label=SimCam exclusive_caps=1
CONF
printf 'v4l2loopback\nvcan\n' > /etc/modules-load.d/panteleimon-sim.conf

# Virtual CAN bus vcan0 (DroneCAN nodes of the bay / body node run on it).
cat > /etc/systemd/system/panteleimon-vcan.service <<'UNIT'
[Unit]
Description=Panteleimon virtual CAN bus vcan0
After=network-pre.target systemd-modules-load.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/sbin/modprobe vcan
ExecStart=/bin/sh -c 'ip link show vcan0 >/dev/null 2>&1 || ip link add dev vcan0 type vcan'
ExecStart=/sbin/ip link set up vcan0

[Install]
WantedBy=multi-user.target
UNIT
# Hyper-V has no AF_VSOCK CID; the generator would log an error on every daemon-reload.
mkdir -p /etc/systemd/system-generators
ln -sf /dev/null /etc/systemd/system-generators/systemd-ssh-generator
systemctl daemon-reload
systemctl enable panteleimon-vcan.service

# Renode (bay firmware simulation, SocketCAN bridge to vcan0).
# Portable tarball: the .deb needs dotnet-runtime-10.0, which Debian 13 does not ship.
RENODE_VERSION=1.17.1
if [ ! -x /opt/renode/renode ] || ! /opt/renode/renode --version 2>/dev/null | grep -q "$RENODE_VERSION"; then
    wget -q -O /tmp/renode.tar.gz "https://github.com/renode/renode/releases/download/v${RENODE_VERSION}/renode-${RENODE_VERSION}.linux-portable.tar.gz"
    rm -rf /opt/renode
    mkdir -p /opt/renode
    tar xzf /tmp/renode.tar.gz -C /opt/renode --strip-components=1
    rm -f /tmp/renode.tar.gz
fi
ln -sf /opt/renode/renode /usr/local/bin/renode

echo "done. reboot once so that the kernel modules load, then check:"
echo "  ls /dev/video10 && ip link show vcan0"
