#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
server=$(oc config view --minify -o jsonpath='{.clusters[0].cluster.server}')
oc config view --raw --flatten --minify -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' | base64 -d > "$tmp/ca.crt"
test -s "$tmp/ca.crt"
token=$(oc create token aap-cac-bootstrap -n aap --duration=30m)
# Token is written only to a protected temporary file.
cat > "$tmp/config" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: lab
  cluster:
    server: $server
    certificate-authority: /bootstrap-auth/ca.crt
users:
- name: bootstrap
  user:
    token: $token
contexts:
- name: lab
  context:
    cluster: lab
    user: bootstrap
    namespace: aap
current-context: lab
EOF
unset token
args=()
if [[ -n ${AAP_CA_FILE:-} ]]; then
  cp "$AAP_CA_FILE" "$tmp/aap-ca.pem"
  args+=(--env REQUESTS_CA_BUNDLE=/bootstrap-auth/aap-ca.pem)
fi
podman run --rm --user 0 --security-opt label=disable \
  -v "$PWD:/runner/project:ro" -v "$tmp:/bootstrap-auth:ro" \
  -e K8S_AUTH_KUBECONFIG=/bootstrap-auth/config -e AAP_CAC_IMAGE \
  "${args[@]}" --entrypoint ansible-playbook \
  "${CAC_LOCAL_IMAGE:-ee-aap-cac:latest}" /runner/project/aap/configure.yml
