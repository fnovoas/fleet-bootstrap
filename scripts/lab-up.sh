#!/usr/bin/env bash
# Launch the Multipass lab VMs and regenerate the Ansible inventory.
# Idempotent: VMs that already exist are skipped (and started if stopped).
#
# Environment:
#   SSH_PUBKEY       public key authorized for 'ubuntu' (default: ~/.ssh/id_ed25519.pub)
#   UBUNTU_RELEASE   Multipass image (default: 24.04)
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly repo_root
readonly template="${repo_root}/lab/cloud-init.yaml.tpl"
readonly ubuntu_release="${UBUNTU_RELEASE:-24.04}"
readonly ssh_pubkey_file="${SSH_PUBKEY:-${HOME}/.ssh/id_ed25519.pub}"

# name cpus memory disk
readonly VMS=(
  "fleet-01 2 2G 15G"
  "fleet-02 2 2G 15G"
  "fleet-03 2 2G 15G"
  "awx-01 4 8G 40G"
)

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || die "'${cmd}' is required but not installed"
  done
}

render_cloud_init() {
  local pubkey
  pubkey="$(head -n 1 "$ssh_pubkey_file")"
  [[ "$pubkey" =~ ^(ssh-ed25519|ssh-rsa|ecdsa-sha2-[a-z0-9-]+)\ [A-Za-z0-9+/=]+ ]] \
    || die "${ssh_pubkey_file} does not look like an SSH public key"
  sed "s|@SSH_PUBKEY@|${pubkey}|" "$template"
}

# Print the VM state (Running, Stopped, ...) or nothing if the VM does not exist.
vm_state() {
  local json
  json="$(multipass info "$1" --format json 2>/dev/null)" || return 0
  jq -r --arg n "$1" '.info[$n].state // empty' <<<"$json"
}

launch_vm() {
  local name="$1" cpus="$2" memory="$3" disk="$4" state
  state="$(vm_state "$name")"
  case "$state" in
    "")
      echo "==> Launching ${name} (${cpus} vCPU, ${memory} RAM, ${disk} disk)"
      # The cloud-init is passed on stdin: the Multipass snap cannot read the host's /tmp.
      render_cloud_init | multipass launch "$ubuntu_release" \
        --name "$name" --cpus "$cpus" --memory "$memory" --disk "$disk" --cloud-init -
      ;;
    Running)
      echo "==> ${name} already running, skipping"
      ;;
    *)
      echo "==> ${name} is ${state}, starting it"
      multipass start "$name"
      ;;
  esac
}

main() {
  require multipass jq sed
  [[ -r "$ssh_pubkey_file" ]] || die "public key not found: ${ssh_pubkey_file} (set SSH_PUBKEY)"
  [[ -r "$template" ]] || die "cloud-init template not found: ${template}"

  local vm
  for vm in "${VMS[@]}"; do
    # shellcheck disable=SC2086  # word splitting of the VM spec is intended
    launch_vm $vm
  done

  "${repo_root}/scripts/lab-inventory.sh"
}

main "$@"
