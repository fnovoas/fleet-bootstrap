#!/usr/bin/env bash
# Fail if any Ansible Vault file (vault.yml) in the repository is not encrypted.
# Runs from pre-commit, from `make lint` and in CI.
set -euo pipefail

# shellcheck disable=SC2016  # literal header, nothing to expand
readonly VAULT_HEADER='$ANSIBLE_VAULT;'

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

checked=0
failed=0

while IFS= read -r -d '' file; do
  checked=$((checked + 1))
  first_line=""
  IFS= read -r first_line < "$file" || true
  if [[ "$first_line" != "$VAULT_HEADER"* ]]; then
    echo "NOT ENCRYPTED: ${file#./}" >&2
    failed=$((failed + 1))
  fi
done < <(find . \
  \( -path ./.git -o -path ./.venv -o -path ./.cache -o -path ./.ansible \) -prune \
  -o -type f \( -name 'vault.yml' -o -name 'vault.yaml' \) -print0)

if ((failed > 0)); then
  echo "ERROR: ${failed} of ${checked} vault file(s) are not encrypted. Run: ansible-vault encrypt <file>" >&2
  exit 1
fi

echo "OK: ${checked} vault file(s) checked, all encrypted."
