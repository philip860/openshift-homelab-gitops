
#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

IMAGE_NAME="${IMAGE_NAME:-aap-cac-ee}"
IMAGE_TAG="${IMAGE_TAG:-latest}"

ANSIBLE_CFG="${ANSIBLE_CFG:-/root/.ansible.cfg}"

EE_DIR="${REPO_ROOT}/execution-environments/aap-cac"

echo "========================================"
echo "Building ${IMAGE_NAME}:${IMAGE_TAG}"
echo "========================================"

command -v podman >/dev/null
command -v ansible-builder >/dev/null

if [[ ! -r "${ANSIBLE_CFG}" ]]; then
    echo "ERROR: Cannot read ${ANSIBLE_CFG}"
    exit 1
fi

echo "Using Ansible configuration: ${ANSIBLE_CFG}"

cd "${EE_DIR}"

echo "Generating Ansible Builder context"

ansible-builder create \
    --verbosity 3

echo "Configuring secure build-time authentication"

sed -i -E \
    '/^RUN .*ansible-galaxy (collection|role) install/s/^RUN /RUN --mount=type=secret,id=ansible.cfg /' \
    context/Containerfile

echo "Building Execution Environment with Podman"

podman build \
    --secret "id=ansible.cfg,src=${ANSIBLE_CFG}" \
    --file context/Containerfile \
    --tag "${IMAGE_NAME}:${IMAGE_TAG}" \
    context

podman image inspect \
    "${IMAGE_NAME}:${IMAGE_TAG}" >/dev/null

echo "Execution Environment built successfully"

podman images "${IMAGE_NAME}"
