
#!/usr/bin/env bash

set -euo pipefail

IMAGE_NAME="${IMAGE_NAME:-aap-cac-ee}"
IMAGE_TAG="${IMAGE_TAG:-latest}"
REGISTRY_NAMESPACE="${REGISTRY_NAMESPACE:-aap}"

echo "========================================"
echo "Publishing ${IMAGE_NAME}:${IMAGE_TAG}"
echo "========================================"

command -v oc >/dev/null
command -v podman >/dev/null

# Validate OpenShift authentication
oc whoami >/dev/null

# Validate destination namespace
oc get namespace "${REGISTRY_NAMESPACE}" >/dev/null

# Discover the existing registry route
REGISTRY_HOST="$(oc get route default-route \
    -n openshift-image-registry \
    -o jsonpath='{.spec.host}')"

SOURCE_IMAGE="localhost/${IMAGE_NAME}:${IMAGE_TAG}"

DESTINATION_IMAGE="${REGISTRY_HOST}/${REGISTRY_NAMESPACE}/${IMAGE_NAME}:${IMAGE_TAG}"

INTERNAL_IMAGE="image-registry.openshift-image-registry.svc:5000/${REGISTRY_NAMESPACE}/${IMAGE_NAME}:${IMAGE_TAG}"

# Validate local image
podman image inspect "${SOURCE_IMAGE}" >/dev/null

echo "Source:      ${SOURCE_IMAGE}"
echo "Destination: ${DESTINATION_IMAGE}"

# Authenticate to OpenShift internal registry
oc whoami -t | podman login \
    --username "$(oc whoami)" \
    --password-stdin "${REGISTRY_HOST}"

# Tag and push the image
podman tag "${SOURCE_IMAGE}" "${DESTINATION_IMAGE}"

podman push "${DESTINATION_IMAGE}"

# Validate published ImageStreamTag
oc get imagestreamtag "${IMAGE_NAME}:${IMAGE_TAG}" \
    -n "${REGISTRY_NAMESPACE}"

echo "========================================"
echo "Execution Environment published successfully"
echo "AAP Image: ${INTERNAL_IMAGE}"
echo "========================================"
