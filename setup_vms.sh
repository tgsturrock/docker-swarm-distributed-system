#!/bin/bash
set -e

IMAGE_URL="https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img"
IMG_NAME="jammy-server-cloudimg-amd64.img"
DISK_DIR="/var/lib/libvirt/images"
SSH_KEY=$(cat ~/.ssh/id_*.pub | head -n 1)

echo "--- Checking base image ---"

if [ ! -f "$DISK_DIR/$IMG_NAME" ]; then
  wget "$IMAGE_URL"
  sudo mv "$IMG_NAME" "$DISK_DIR/"
fi

vm_exists() {
  sudo virsh dominfo "$1" >/dev/null 2>&1
}

create_vm() {
  vm_name=$1

  echo "--- Checking if $vm_name exists ---"

  if vm_exists "$vm_name"; then
    echo "$vm_name already exists."

    STATE=$(sudo virsh domstate "$vm_name")

    if [[ "$STATE" != "running" ]]; then
      echo "Starting $vm_name..."
      sudo virsh start "$vm_name"
    else
      echo "$vm_name is already running."
    fi

  else
    echo "--- Creating $vm_name ---"

    cat <<EOF > "${vm_name}-user-data"
#cloud-config
hostname: ${vm_name}
users:
  - name: ubuntu
    sudo: ALL=(ALL) NOPASSWD:ALL
    shell: /bin/bash
    ssh_authorized_keys:
      - $SSH_KEY
packages:
  - docker.io
runcmd:
  - systemctl enable --now docker
  - usermod -aG docker ubuntu
EOF

    DISK_PATH="$DISK_DIR/$vm_name.qcow2"

    sudo qemu-img create -f qcow2 \
      -b "$DISK_DIR/$IMG_NAME" \
      -F qcow2 \
      "$DISK_PATH" 10G

    sudo virt-install \
      --name "$vm_name" \
      --memory 2048 \
      --vcpus 2 \
      --disk path="$DISK_PATH",format=qcow2 \
      --import \
      --os-variant ubuntu22.04 \
      --network network=default \
      --cloud-init user-data="${vm_name}-user-data" \
      --graphics none \
      --noautoconsole

    rm "${vm_name}-user-data"
  fi

  echo "--- Waiting for IP ($vm_name) ---"

  while true; do
    ip=$(sudo virsh domifaddr "$vm_name" | awk '/ipv4/ {print $4}' | cut -d/ -f1)
    [ -n "$ip" ] && break
    sleep 2
  done

  echo "$vm_name IP: $ip"

  SSH_OPTS="-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"

  echo "--- Waiting for Docker ($vm_name) ---"

  until ssh $SSH_OPTS ubuntu@"$ip" "docker ps" >/dev/null 2>&1; do
    sleep 3
  done

  echo "--- $vm_name READY ---"
}

create_vm worker1
create_vm worker2

echo "--- Setup complete ---"
sudo virsh list --all
