#!/usr/bin/env bash
set -euo pipefail
key=${1:?Usage: stage-secrets.sh PRIVATE_KEY_PATH}
ns=aap
oc get secret aap-admin-api-creds -n "$ns" >/dev/null
if ! oc get secret pqc-ssh-creds -n "$ns" >/dev/null 2>&1; then
  test -f "$key" && test -f "$key.pub"
  [[ $(ssh-keygen -y -f "$key" | awk '{print $1,$2}') == $(awk '{print $1,$2}' "$key.pub") ]]
  oc create secret generic pqc-ssh-creds -n "$ns" --from-literal=username=cloud-user --from-file=ssh_private_key="$key" --from-file=ssh_public_key="$key.pub"
fi
if ! oc get secret pqc-idm-creds -n "$ns" >/dev/null 2>&1; then
  read -rp 'IdM enrollment username: ' username
  read -rsp 'IdM enrollment password: ' password; echo
  test -n "$username" && test -n "$password"
  printf %s "$password" | oc create secret generic pqc-idm-creds -n "$ns" --from-literal=username="$username" --from-file=password=/dev/stdin
  unset password
fi
if ! oc get secret pqc-satellite-creds -n "$ns" >/dev/null 2>&1; then
  read -rsp 'Satellite RHEL 9 activation key: ' activation; echo
  test -n "$activation"
  printf %s "$activation" | oc create secret generic pqc-satellite-creds -n "$ns" --from-file=rhel9_activation_key=/dev/stdin
  unset activation
fi
