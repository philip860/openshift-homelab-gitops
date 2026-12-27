#!/usr/bin/env bash

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

IMAGE_NAME="${IMAGE_NAME:-aap-cac-ee}"
IMAGE_TAG="${IMAGE_TAG:-latest}"

EE_DIR="${REPO_ROOT}/execution-environments/aap-cac"

echo "========================================"
echo "Building ${IMAGE_NAME}:${IMAGE_TAG}"
echo "========================================"

command -v podman >/dev/null
command -v ansible-builder >/dev/null

cd "${EE_DIR}"

ansible-builder build \
    --tag "${IMAGE_NAME}:${IMAGE_TAG}" \
    --container-runtime podman \
    --verbosity 3

podman image inspect \
    "${IMAGE_NAME}:${IMAGE_TAG}" >/dev/null

echo "Execution Environment built successfully"

podman images "${IMAGE_NAME}"