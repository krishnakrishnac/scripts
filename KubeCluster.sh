#!/bin/bash

set -euo pipefail

echo "Installing Kubernetes packages and containerd..."

# Ensure script is run as root
if [[ $EUID -ne 0 ]]; then
    echo "This script must be run as root."
    exit 1
fi

# Ask user for Kubernetes API server advertise address
read -rp "Enter the API server advertise IP address: " APISERVER_IP

if [[ -z "$APISERVER_IP" ]]; then
    echo "API server IP address cannot be empty."
    exit 1
fi

# Identify the user who invoked sudo
if [[ -n "${SUDO_USER:-}" ]]; then
    KUBE_USER="$SUDO_USER"
    KUBE_HOME=$(eval echo "~$SUDO_USER")
else
    KUBE_USER="root"
    KUBE_HOME="/root"
fi

# Install prerequisites
apt-get update
apt-get install -y ca-certificates curl gnupg

# Add Kubernetes repository key
mkdir -p /etc/apt/keyrings

curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key \
    | gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

# Add Kubernetes repository
cat <<EOF > /etc/apt/sources.list.d/kubernetes.list
deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /
EOF

# Install Kubernetes packages
apt-get update
apt-get install -y kubelet kubeadm kubectl

# Hold Kubernetes packages
apt-mark hold kubelet kubeadm kubectl

# Verify kubeadm installation
kubeadm version

# Install containerd
apt-get install -y containerd

# Configure containerd
mkdir -p /etc/containerd

containerd config default \
    | sed 's/SystemdCgroup = false/SystemdCgroup = true/' \
    > /etc/containerd/config.toml

# Restart and enable containerd
systemctl enable containerd
systemctl restart containerd

# Initialize Kubernetes cluster
echo "Initializing Kubernetes cluster with API server address: ${APISERVER_IP}"

kubeadm init \
    --apiserver-advertise-address "${APISERVER_IP}" \
    --pod-network-cidr "10.244.0.0/16" \
    --upload-certs

# Configure kubectl access
echo "Configuring kubectl..."

mkdir -p "${KUBE_HOME}/.kube"

cp -i /etc/kubernetes/admin.conf "${KUBE_HOME}/.kube/config"

chown "$(id -u "${KUBE_USER}")":"$(id -g "${KUBE_USER}")" "${KUBE_HOME}/.kube/config"

# Install Calico CNI
echo "Installing Calico network plugin..."

kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.30.3/manifests/calico.yaml

echo "Waiting for Kubernetes system pods to start..."

sleep 30

# Verify cluster status
kubectl get nodes
kubectl get pods -n kube-system

echo "Kubernetes cluster setup completed successfully."
