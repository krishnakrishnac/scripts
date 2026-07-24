#!/bin/bash

set -euo pipefail

echo "=== Kubernetes Control Plane Installer ==="

# Ensure script is run as root
if [[ $EUID -ne 0 ]]; then
    echo "Run this script as root or with sudo."
    exit 1
fi

# Ask for API server advertise address
read -rp "Enter API server advertise IP address: " APISERVER_IP

if [[ -z "${APISERVER_IP}" ]]; then
    echo "API server IP cannot be empty."
    exit 1
fi

# Detect original sudo user
if [[ -n "${SUDO_USER:-}" ]]; then
    KUBE_USER="${SUDO_USER}"
    KUBE_HOME=$(eval echo "~${SUDO_USER}")
else
    KUBE_USER="root"
    KUBE_HOME="/root"
fi

echo "Using Kubernetes user: ${KUBE_USER}"
echo "Using home directory: ${KUBE_HOME}"

#######################################
# Disable swap
#######################################

echo "Disabling swap..."

swapoff -a

sed -i '/\sswap\s/s/^/#/' /etc/fstab


#######################################
# Kernel modules
#######################################

echo "Loading kernel modules..."

cat <<EOF >/etc/modules-load.d/kubernetes.conf
overlay
br_netfilter
EOF

modprobe overlay
modprobe br_netfilter


#######################################
# Sysctl configuration
#######################################

echo "Configuring sysctl..."

cat <<EOF >/etc/sysctl.d/kubernetes.conf
net.bridge.bridge-nf-call-iptables = 1
net.bridge.bridge-nf-call-ip6tables = 1
net.ipv4.ip_forward = 1
EOF

sysctl --system


#######################################
# Install prerequisites
#######################################

echo "Installing prerequisites..."

apt-get update

apt-get install -y \
    ca-certificates \
    curl \
    gnupg \
    apt-transport-https


#######################################
# Install containerd
#######################################

echo "Installing containerd..."

apt-get install -y containerd


echo "Configuring containerd..."

mkdir -p /etc/containerd

containerd config default \
    | sed 's/SystemdCgroup = false/SystemdCgroup = true/' \
    > /etc/containerd/config.toml


systemctl enable containerd
systemctl restart containerd


#######################################
# Install Kubernetes packages
#######################################

echo "Installing Kubernetes packages..."

mkdir -p /etc/apt/keyrings

curl -fsSL \
https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key \
| gpg --dearmor \
-o /etc/apt/keyrings/kubernetes-apt-keyring.gpg


cat <<EOF >/etc/apt/sources.list.d/kubernetes.list
deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] \
https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /
EOF


apt-get update

apt-get install -y \
    kubelet \
    kubeadm \
    kubectl


apt-mark hold kubelet kubeadm kubectl


systemctl enable kubelet


#######################################
# Initialize cluster
#######################################

if [[ -f /etc/kubernetes/admin.conf ]]; then
    echo "Existing Kubernetes cluster detected."

    read -rp "Reset existing cluster? (yes/no): " RESET

    if [[ "${RESET}" == "yes" ]]; then
        kubeadm reset -f
        rm -rf /etc/cni/net.d
    else
        echo "Skipping kubeadm init."
        exit 0
    fi
fi


echo "Initializing Kubernetes..."

kubeadm init \
    --apiserver-advertise-address="${APISERVER_IP}" \
    --pod-network-cidr="10.244.0.0/16" \
    --upload-certs


#######################################
# Configure kubectl
#######################################

echo "Configuring kubectl..."

mkdir -p "${KUBE_HOME}/.kube"

cp -f /etc/kubernetes/admin.conf \
"${KUBE_HOME}/.kube/config"


chown \
"$(id -u "${KUBE_USER}")":"$(id -g "${KUBE_USER}")" \
"${KUBE_HOME}/.kube/config"


#######################################
# Install Flannel CNI
#######################################

echo "Installing Flannel network plugin..."

sudo -u "${KUBE_USER}" kubectl apply -f \
https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml


#######################################
# Display cluster information
#######################################

echo
echo "===================================="
echo " Kubernetes installation complete"
echo "===================================="
echo

sudo -u "${KUBE_USER}" kubectl get nodes

echo
echo "Worker nodes can join using:"
echo
kubeadm token create --print-join-command
