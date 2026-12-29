#cloud-config
# Rendered by scripts/lab-up.sh: @SSH_PUBKEY@ is replaced with the laptop's public key.
# The default 'ubuntu' user is only used for the first run (playbooks/bootstrap.yml).
ssh_pwauth: false
ssh_authorized_keys:
  - "@SSH_PUBKEY@"
package_update: true
