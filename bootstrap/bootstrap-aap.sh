#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

umask 077

export AAP_CAC_IMAGE="${AAP_CAC_IMAGE:-image-registry.openshift-image-registry.svc:5000/aap/aap-cac-ee:latest}"

CAC_LOCAL_IMAGE="${CAC_LOCAL_IMAGE:-aap-cac-ee:latest}"

echo "Starting AAP Configuration as Code bootstrap"
echo "Local EE: ${CAC_LOCAL_IMAGE}"
echo "AAP EE:   ${AAP_CAC_IMAGE}"

# Validate prerequisites
command -v oc >/dev/null
command -v podman >/dev/null

oc whoami >/dev/null

podman image inspect "${CAC_LOCAL_IMAGE}" >/dev/null

oc get serviceaccount aap-cac-bootstrap -n aap >/dev/null

# Validate required Secrets
for secret in \
    aap-admin-api-creds \
    pqc-ssh-creds \
    pqc-idm-creds \
    pqc-satellite-creds
do
    oc get secret "${secret}" -n aap >/dev/null
done

# Create temporary authentication directory
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Retrieve OpenShift API endpoint
server=$(oc config view --minify \
    -o jsonpath='{.clusters[0].cluster.server}')

test -n "$server"

# Retrieve OpenShift API CA
oc config view --raw --flatten --minify \
    -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' \
    | base64 -d > "$tmp/ca.crt"

test -s "$tmp/ca.crt"

# Generate short-lived bootstrap token
token=$(oc create token aap-cac-bootstrap \
    -n aap --duration=30m)

test -n "$token"

# Generate restricted kubeconfig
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

# Optional AAP CA certificate
if [[ -n ${AAP_CA_FILE:-} ]]; then
    test -r "$AAP_CA_FILE"

    cp "$AAP_CA_FILE" "$tmp/aap-ca.pem"

    args+=(--env REQUESTS_CA_BUNDLE=/bootstrap-auth/aap-ca.pem)
fi

# Allow the EE runtime user to read authentication files
chown -R 1000:0 "$tmp"
chmod 700 "$tmp"
chmod 600 "$tmp"/*

echo "Executing AAP Configuration as Code"

podman run --rm \
    --user 1000:0 \
    --cap-drop=ALL \
    --security-opt=no-new-privileges \
    -v "$PWD:/runner/project:ro,z" \
    -v "$tmp:/bootstrap-auth:ro,Z" \
    -e K8S_AUTH_KUBECONFIG=/bootstrap-auth/config \
    -e AAP_CAC_IMAGE \
    "${args[@]}" \
    --entrypoint ansible-playbook \
    "${CAC_LOCAL_IMAGE}" \
    /runner/project/aap/configure.yml

echo "AAP Configuration as Code bootstrap completed"