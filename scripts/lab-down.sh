#!/usr/bin/env bash
# Delete and purge the Multipass lab VMs. Asks for confirmation unless -y is given.
set -euo pipefail

readonly VMS=(fleet-01 fleet-02 fleet-03 awx-01)

usage() {
  echo "Usage: $0 [-y]" >&2
  exit 2
}

assume_yes=false
while getopts ":y" opt; do
  case "$opt" in
    y) assume_yes=true ;;
    *) usage ;;
  esac
done

command -v multipass >/dev/null 2>&1 || { echo "ERROR: multipass is not installed" >&2; exit 1; }

existing=()
for vm in "${VMS[@]}"; do
  if multipass info "$vm" >/dev/null 2>&1; then
    existing+=("$vm")
  fi
done

if ((${#existing[@]} == 0)); then
  echo "No lab VMs found, nothing to do."
  exit 0
fi

echo "This will permanently delete: ${existing[*]}"
if [[ "$assume_yes" != true ]]; then
  read -r -p "Continue? [y/N] " answer
  [[ "$answer" =~ ^[Yy]$ ]] || { echo "Aborted."; exit 1; }
fi

multipass delete --purge "${existing[@]}"
echo "Deleted: ${existing[*]}"
