#!/bin/bash

set -e

echo "=== Kubernetes Worker Node Setup ==="

# Update system packages
sudo apt-get update
sudo apt-get upgrade -y

echo "=== Installing prerequisites ==="

sudo apt-get install -y apt-transport-https ca-certificates curl gpg

# Create Kubernetes keyring directory
sudo mkdir -p /etc/apt/keyrings

echo "=== Adding Kubernetes repository ==="

# Add Kubernetes signing key
curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.36/deb/Release.key | \
sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg

# Add Kubernetes repository
echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.36/deb/ /' | \
sudo tee /etc/apt/sources.list.d/kubernetes.list

# Update repositories
sudo apt-get update

echo "=== Installing Kubernetes worker components ==="

# Install kubelet, kubeadm, kubectl
sudo apt-get install -y kubelet kubeadm kubectl

# Prevent automatic upgrades
sudo apt-mark hold kubelet kubeadm kubectl

# Verify kubeadm
kubeadm version

echo "=== Installing containerd ==="

sudo apt update
sudo apt install -y containerd

echo "=== Configuring containerd ==="

# Create containerd config directory
sudo mkdir -p /etc/containerd

# Generate default config and enable systemd cgroup driver
containerd config default | \
sed 's/SystemdCgroup = false/SystemdCgroup = true/' | \
sudo tee /etc/containerd/config.toml > /dev/null

# Verify configuration
grep -i SystemdCgroup -B 50 /etc/containerd/config.toml

echo "=== Restarting containerd ==="

sudo systemctl restart containerd
sudo systemctl enable containerd

echo "=== Enabling kubelet service ==="

sudo systemctl enable kubelet

echo "=== Checking services ==="

systemctl status containerd --no-pager
systemctl status kubelet --no-pager || true

echo "=== Worker node preparation completed ==="
echo "Run the kubeadm join command from the control-plane node to join this worker."
