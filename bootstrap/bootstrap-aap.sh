
#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

umask 077

# Default configuration
export AAP_CAC_IMAGE="${AAP_CAC_IMAGE:-image-registry.openshift-image-registry.svc:5000/aap/aap-cac-ee:latest}"

CAC_LOCAL_IMAGE="${CAC_LOCAL_IMAGE:-aap-cac-ee:latest}"
INSECURE=false
export AAP_VALIDATE_CERTS=true

# Error handling
die() {
    echo "ERROR: $*" >&2
    exit 1
}

# Usage information
usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --insecure      Disable OpenShift API TLS verification
  --insecure-aap  Disable AAP API TLS verification
  -h, --help      Display this help message

Environment variables:
  AAP_CAC_IMAGE    Published AAP Execution Environment image
  CAC_LOCAL_IMAGE  Local bootstrap Execution Environment image
  OCP_CA_FILE      Optional trusted OpenShift API CA certificate
  AAP_CA_FILE      Optional trusted AAP API CA certificate

Examples:
  $0
  $0 --insecure
  $0 --insecure-aap
  $0 --insecure --insecure-aap
  OCP_CA_FILE=/path/to/ocp-ca.pem $0
  AAP_CA_FILE=/path/to/aap-ca.pem $0
EOF
}

# Parse command-line arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        --insecure)
            INSECURE=true
            shift
            ;;
        --insecure-aap)
            export AAP_VALIDATE_CERTS=false
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "Unknown parameter: $1"
            ;;
    esac
done

echo "=================================================="
echo "Starting AAP Configuration as Code bootstrap"
echo "=================================================="
echo "Local EE: ${CAC_LOCAL_IMAGE}"
echo "AAP EE:   ${AAP_CAC_IMAGE}"
echo "OpenShift insecure: ${INSECURE}"
echo "AAP TLS verification: ${AAP_VALIDATE_CERTS}"
echo

# Validate prerequisites
echo "[1/7] Validating prerequisites"

command -v oc >/dev/null 2>&1 \
    || die "OpenShift CLI (oc) is not installed"

command -v podman >/dev/null 2>&1 \
    || die "Podman is not installed"

oc whoami >/dev/null \
    || die "Not authenticated to OpenShift"

podman image inspect "${CAC_LOCAL_IMAGE}" >/dev/null \
    || die "Local EE image not found: ${CAC_LOCAL_IMAGE}"

oc get serviceaccount aap-cac-bootstrap -n aap >/dev/null \
    || die "Bootstrap service account not found"

echo "Prerequisite validation successful"

# Validate required Secrets
echo
echo "[2/7] Validating required OpenShift Secrets"

for secret in \
    aap-admin-api-creds \
    pqc-ssh-creds \
    pqc-idm-creds \
    pqc-satellite-creds
do
    oc get secret "${secret}" -n aap >/dev/null \
        || die "Required Secret not found: ${secret}"

    echo "  [OK] ${secret}"
done

# Create temporary authentication directory
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Retrieve OpenShift API endpoint
echo
echo "[3/7] Configuring OpenShift API connection"

server=$(oc config view --minify \
    -o jsonpath='{.clusters[0].cluster.server}')

[[ -n "$server" ]] \
    || die "Unable to determine OpenShift API endpoint"

echo "OpenShift API: ${server}"

# Configure OpenShift API TLS verification
if [[ "$INSECURE" == "true" ]]; then

    echo "WARNING: OpenShift API TLS verification disabled"
    echo "WARNING: Use this option only in trusted lab environments"

    TLS_CONFIG="insecure-skip-tls-verify: true"

else

    echo "OpenShift API TLS verification enabled"

    if [[ -n ${OCP_CA_FILE:-} ]]; then

        [[ -r "$OCP_CA_FILE" ]] \
            || die "Unable to read OpenShift CA: ${OCP_CA_FILE}"

        cp "$OCP_CA_FILE" "$tmp/ca.crt"

        echo "Using supplied OpenShift CA certificate"

    else

        echo "Retrieving CA certificate from kubeconfig"

        oc config view --raw --flatten --minify \
            -o jsonpath='{.clusters[0].cluster.certificate-authority-data}' \
            | base64 -d > "$tmp/ca.crt"

    fi

    if [[ ! -s "$tmp/ca.crt" ]]; then
        echo "ERROR: OpenShift CA certificate is unavailable" >&2
        echo >&2
        echo "Available options:" >&2
        echo "  1. Supply a trusted CA using OCP_CA_FILE" >&2
        echo "  2. Use --insecure for temporary lab testing" >&2
        exit 1
    fi

    TLS_CONFIG="certificate-authority: /bootstrap-auth/ca.crt"

fi

# Generate short-lived bootstrap token
echo
echo "[4/7] Generating short-lived bootstrap token"

token=$(oc create token aap-cac-bootstrap \
    -n aap --duration=30m)

[[ -n "$token" ]] \
    || die "Unable to generate bootstrap service account token"

echo "Bootstrap token generated successfully"

# Generate restricted kubeconfig
cat > "$tmp/config" <<EOF
apiVersion: v1
kind: Config
clusters:
- name: lab
  cluster:
    server: $server
    ${TLS_CONFIG}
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

# Configure optional container arguments
args=()

# Configure AAP API certificate trust
echo
echo "[5/7] Configuring AAP API certificate trust"

if [[ "$AAP_VALIDATE_CERTS" == "false" ]]; then

    echo "WARNING: AAP API TLS verification disabled"
    echo "WARNING: Use this option only in trusted lab environments"

    if [[ -n ${AAP_CA_FILE:-} ]]; then
        echo "WARNING: AAP_CA_FILE ignored because --insecure-aap is enabled"
    fi

elif [[ -n ${AAP_CA_FILE:-} ]]; then

    [[ -r "$AAP_CA_FILE" ]] \
        || die "Unable to read AAP CA: ${AAP_CA_FILE}"

    cp "$AAP_CA_FILE" "$tmp/aap-ca.pem"

    args+=(
        --env REQUESTS_CA_BUNDLE=/bootstrap-auth/aap-ca.pem
        --env SSL_CERT_FILE=/bootstrap-auth/aap-ca.pem
    )

    echo "Using supplied AAP CA certificate"

else

    echo "AAP API TLS verification enabled"
    echo "Using default EE certificate trust"

fi

# Allow the EE runtime user to read authentication files
echo
echo "[6/7] Configuring bootstrap file permissions"

chown -R 1000:0 "$tmp"
chmod 700 "$tmp"
chmod 600 "$tmp"/*

echo "Bootstrap authentication files prepared"

# Execute AAP Configuration as Code
echo
echo "[7/7] Executing AAP Configuration as Code"
echo "=================================================="

podman run --rm \
    --user 1000:0 \
    --cap-drop=ALL \
    --security-opt=no-new-privileges \
    -v "$PWD:/runner/project:ro,z" \
    -v "$tmp:/bootstrap-auth:ro,Z" \
    -e K8S_AUTH_KUBECONFIG=/bootstrap-auth/config \
    -e AAP_CAC_IMAGE \
    -e AAP_VALIDATE_CERTS \
    "${args[@]}" \
    --entrypoint ansible-playbook \
    "${CAC_LOCAL_IMAGE}" \
    /runner/project/aap/configure.yml \
    || die "AAP Configuration as Code execution failed"

echo
echo "=================================================="
echo "AAP Configuration as Code bootstrap completed"
echo "=================================================="
