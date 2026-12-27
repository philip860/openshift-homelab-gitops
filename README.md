# PQC readiness lab | Duncan Networks

One Git repository feeds two consumers. OpenShift GitOps reads only gitops/vms. AAP reads automation/. The initial deployment is one RHEL 9 cloud guest, 2 vCPUs, 4 GiB RAM and a 40 GiB cloned disk. No changes to cluster crypto policy, physical network devices, existing VMs or guest crypto policy are included.

## 1. Prepare a branch

Unzip, enter pqc-lab and run git status. The archive includes a local main branch. Create an empty private repository. Replace both CHANGE-ME repository URLs in gitops/bootstrap/application.yaml. Use the same main branch in AAP. Give both services read access separately. Protect main and review changes before syncing.

Run on the management host:

    oc get argocd -A
    oc get datasources -n openshift-virtualization-os-images
    oc get storageclass
    oc get network-attachment-definitions -A
    oc get vmi -A -o wide
    oc describe nodes | grep -A 8 'Allocated resources'

Use the default openshift-gitops instance. Verify these site dependencies first.

* In gitops/vms/pqc-rhel-09.yaml use an existing ready RHEL 9.7+ cloud DataSource. Confirm its size fits the disk, a default virtualization storage class exists, and CDI allows this namespace to clone it. Otherwise adjust storage.storageClassName and size or arrange clone permission. A boot ISO is unsuitable.
* Replace CHANGE-ME-LAN with an existing bridge-compatible Multus attachment, e.g. pqc-readiness-lab/lab-lan. It must reach the physical 10.0.0.0/24 LAN, allow the VM MAC and static IP, and be available on eligible nodes. No pod NIC is configured. Do not change a node's primary NIC based on this example.
* Verify .212 is unused, the MAC is unique and .113 resolves Satellite and IdM. Update the manifest and automation/inventory/hosts.yml together if needed. Confirm AAP execution nodes can reach the VM on SSH and guests can reach DNS, NTP, Satellite and IdM.
* Replace CHANGE-ME-SSH-PUBLIC-KEY with the single-line public key corresponding to AAP's cloud-user machine credential. Never put a private key in cloud-init. Use a trusted cloud image with cloud-init, Python, chrony, subscription-manager, DNF and the Satellite HTTPS issuing CA already trusted. With an internal CA bake the verified CA into the image trust store first.
* Set automation/settings.yml to the real Satellite FQDN, organization **label** (the org ID from subscription-manager identity), and SHA-256 of the published consumer RPM. On Satellite use sha256sum /var/www/html/pub/katello-ca-consumer-latest.noarch.rpm if served there. Verify independently and renew the pin after package changes. Publish/promote the RHEL 9 BaseOS and AppStream content view and assign a suitable activation key. Ensure pduncan is resolvable through IdM.
* Use a trusted IdM admin session to pre-create the pilot host and OTP. Check for existing records first. For a new host with managed forward and reverse DNS:

      ipa host-add pqc-rhel-09.idm.duncan-networks.com --ip-address=10.0.0.212 --random
      dig @10.0.0.113 +short pqc-rhel-09.idm.duncan-networks.com
      dig @10.0.0.113 +short -x 10.0.0.212

  Verify both answers. Store the OTP in AAP only. Never reuse it across hosts.

## 2. Deploy

    git add gitops automation
    git commit -m "Configure lab pilot"
    git remote add origin https://github.com/YOUR-ACCOUNT/pqc-lab.git
    git push -u origin main
    oc apply -f gitops/bootstrap/namespace.yaml
    oc apply --dry-run=server -k gitops/vms
    oc apply -f gitops/bootstrap/application.yaml

Inspect the diff in Argo CD, then manually Sync pqc-lab with prune disabled. This AppProject permits only VirtualMachine objects in the lab. If denied, inspect the controller service account's VM permissions and namespace delegation. Grant only required namespaced permissions.

    oc get vm,vmi,dv,pvc -n pqc-readiness-lab
    oc get events -n pqc-readiness-lab --sort-by=.lastTimestamp

Confirm the VM boots. Verify its SSH host fingerprint using a trusted console or image provisioning channel. Supply the verified IP-based known_hosts entry to the AAP execution environment under its runner user's ~/.ssh/known_hosts. A verified host CA is also suitable. Keep SSH host checking enabled.

## 3. Configure AAP

1. Create an SCM project from this Git repository. Create inventory PQC Readiness Lab with a source from this project pointing to automation/inventory/hosts.yml. Sync both. Confirm the group pqc contains just the pilot. Inventory is intentionally Git-backed so registration does not depend on Satellite already knowing the guest.
2. Add a machine credential for cloud-user with the matching private key. Create a custom credential type using the inputs and injectors mappings in automation/credential-type.yml. Create one credential per guest with its Satellite activation key and host OTP. The commands mask values in Ansible logs, but privileged local processes can see command arguments. Limit credential access and remove the consumed OTP.
3. Create job template PQC Onboard and Assess using automation/onboard.yml, this inventory, both credentials and limit pqc-rhel-09.idm.duncan-networks.com. Use a compatible RHEL execution environment with OpenSSH, ssh-agent access to the injected key, and ansible-core. The playbook requires one target and waits up to 600 seconds for SSH. Launch after sync. No Argo webhook or background schedule is installed.
4. Create PQC Assess Only using automation/assess.yml and only the machine credential. Schedule this template for recurring checks. Use a modern ML-KEM capable EE. Review job output and workflow artifacts pqc_reports and missing_hosts. Treat failed jobs, missing hosts and empty reports as incomplete. If every host fails no artifact may be emitted.

Onboarding collects initial package versions, registers only when a consumer cert is absent, checks Satellite identity/content, installs ipa-client, joins only when IPA configuration is absent, checks SSSD, the host keytab and user lookup, then assesses. Investigate stale identities instead of forcing registration. The readiness test is fresh SSH from the EE to the VM. PASS requires the target in sshd -T and actual successful negotiation. REVIEW can reflect either endpoint. UNKNOWN means insufficient evidence. This checks one SSH path only. It does not certify signatures, TLS, FIPS compliance or application readiness.

## 4. Expansion and recovery

For each additional target, review its image, IP, cloud-init, network, SSH trust and credentials. Enable its resource in kustomization.yaml and its matching inventory block. Repeat with a single-host limit. RHEL 7 and 8 are staging examples only. Validate image availability, Python compatibility, time checks, package tools and guest support separately. RHEL 7 requires adapting the DNF and timedatectl checks and a compatible automation environment. Keep legacy guests isolated.

Cloud-init runs at first boot. Changing user data in Git does not reconfigure an existing guest reliably. To pause a VM change runStrategy to Halted and sync. Before deletion back up the guest and data, review dependent disks, and retire Satellite/IdM identities separately. Never prune data volumes casually. Git rollback cannot restore disk contents.

## Offline checks

From the repository root, with Python 3.12, PyYAML and ansible-core 2.19.6 installed:

    python tests/check.py

Checks YAML parsing, cloud-init structure, pilot address, unique MACs, playbook syntax and four simulated SSH results. Live API admission, credentials, guest boot and integrations require your environment.
