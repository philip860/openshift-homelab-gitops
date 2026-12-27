# Day 0 — AAP bootstrap
Run from the repository root. Existing `automation/` and `gitops/` are unchanged.

1. Keep the validated `aap-admin-api-creds` Secret in namespace `aap`. Its token must have write scope.
2. Run `bash bootstrap/stage-secrets.sh ~/.ssh/aap-controller` using an authorized OpenShift login. Supply the existing SSH key (matching cloud-init), IdM enrollment account and RHEL 9 activation key. Existing Secrets are preserved.
3. Apply `oc apply -f bootstrap/rbac/` as a cluster administrator.
4. Authenticate to registry.redhat.io and the Automation Hub collection source as needed. Build with `cd execution-environments/aap-cac && ansible-builder build -t aap-cac-ee:latest --container-runtime podman`, then return to repository root. The base image and collection versions are proposed; verify compatibility and access before building. Configure Automation Hub authentication outside Git.
5. Run `bash bootstrap/bootstrap-aap.sh`. The script creates a short-lived service account token and a temporary kubeconfig, then runs the EE. The current oc user must be allowed to request that token. Set `AAP_CA_FILE` to a trusted ingress CA PEM if the EE does not trust the AAP route. The Kubernetes API CA is copied from the active kubeconfig (embedded CA required).
6. Verify objects in AAP and launch onboarding manually for the initial RHEL 9 test.

The EE registration is optional: set `AAP_CAC_IMAGE` to a registry image accessible to AAP if desired; the local Podman tag alone is not pullable by AAP. Guest jobs use the AAP default EE; ensure it contains their dependencies. The existing onboarding playbook must accept SAT_ACTIVATION_KEY, IPA_USERNAME and IPA_PASSWORD; update legacy OTP tasks separately. Assessment uses existing assess.yml. No remediation or workflow auto-launch is included. Verify Satellite CA trust and activation key before onboarding. SSH host key verification remains enabled; arrange trusted guest host keys in the job runtime. The bootstrap has not been tested against your live AAP. Do not commit secrets or temporary kubeconfigs.
