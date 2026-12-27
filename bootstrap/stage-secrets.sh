
#!/usr/bin/env bash

set -euo pipefail

key=${1:?Usage: stage-secrets.sh PRIVATE_KEY_PATH}
ns=aap


# ============================================================
# Validate prerequisites
# ============================================================

echo "============================================================"
echo "PQC Lab - Bootstrap Secret Configuration"
echo "============================================================"

oc get secret aap-admin-api-creds -n "$ns" >/dev/null


# ============================================================
# SSH credentials - Required
# ============================================================

echo
echo "[1/3] Configure SSH credentials"

if ! oc get secret pqc-ssh-creds -n "$ns" >/dev/null 2>&1; then

    test -f "$key" && test -f "$key.pub"

    [[ $(ssh-keygen -y -f "$key" | awk '{print $1,$2}') == \
       $(awk '{print $1,$2}' "$key.pub") ]]

    oc create secret generic pqc-ssh-creds \
        -n "$ns" \
        --from-literal=username=cloud-user \
        --from-file=ssh_private_key="$key" \
        --from-file=ssh_public_key="$key.pub"

    echo "SSH credentials created."

else

    echo "Existing SSH credentials retained."

fi


# ============================================================
# Red Hat Identity Management credentials - Optional
# ============================================================

echo
echo "[2/3] Configure optional IdM enrollment credentials"
echo
echo "Press Enter to skip IdM credential configuration."

idm_secret=pqc-idm-creds

if oc get secret "$idm_secret" \
    -n "$ns" >/dev/null 2>&1; then

    echo "Existing IdM enrollment credentials retained."

else

    read -rp 'IdM enrollment username [optional]: ' username

    if [[ -z "$username" ]]; then

        echo "IdM credential configuration skipped."

    else

        read -rsp 'IdM enrollment password [optional]: ' password
        echo

        if [[ -z "$password" ]]; then

            echo "No password provided."
            echo "IdM credential configuration skipped."

        else

            printf '%s' "$password" | \
                oc create secret generic "$idm_secret" \
                    -n "$ns" \
                    --from-literal=username="$username" \
                    --from-file=password=/dev/stdin

            echo "IdM enrollment credentials created."

        fi

        unset password

    fi

    unset username

fi


# ============================================================
# Red Hat Satellite activation keys - Optional
# ============================================================

echo
echo "[3/3] Configure optional Satellite activation keys"
echo
echo "Enter activation keys for the RHEL versions you require."
echo "Press Enter to skip or retain an existing activation key."
echo

satellite_secret=pqc-satellite-creds


# ============================================================
# Configure individual Satellite activation keys
# ============================================================

configure_activation_key() {

    local version="$1"
    local field="rhel${version}_activation_key"
    local activation=""
    local existing=""

    # Check whether the Satellite Secret and activation
    # key already exist without displaying their values.

    if oc get secret "$satellite_secret" \
        -n "$ns" >/dev/null 2>&1; then

        existing=$(oc get secret "$satellite_secret" \
            -n "$ns" \
            -o "jsonpath={.data.${field}}")

    fi

    # Prompt for the activation key.

    if [[ -n "$existing" ]]; then

        read -rsp \
            "Satellite RHEL ${version} activation key [configured, Enter to retain]: " \
            activation

    else

        read -rsp \
            "Satellite RHEL ${version} activation key [optional, Enter to skip]: " \
            activation

    fi

    echo

    # Skip empty responses without overwriting
    # existing activation keys.

    if [[ -z "$activation" ]]; then

        if [[ -n "$existing" ]]; then

            echo "  RHEL ${version}: existing activation key retained."

        else

            echo "  RHEL ${version}: skipped."

        fi

        return 0

    fi

    # Create the Satellite Secret only when at least
    # one activation key has been provided.

    if ! oc get secret "$satellite_secret" \
        -n "$ns" >/dev/null 2>&1; then

        printf '%s' "$activation" | \
            oc create secret generic "$satellite_secret" \
                -n "$ns" \
                --from-file="${field}=/dev/stdin"

    else

        # Merge only the supplied activation key.
        # Preserve all other existing activation keys.
        #
        # Pass the patch through stdin to avoid exposing
        # credentials in process command-line arguments.

        printf '{"data":{"%s":"%s"}}' \
            "$field" \
            "$(printf '%s' "$activation" | base64 | tr -d '\n')" \
            | oc patch secret "$satellite_secret" \
                -n "$ns" \
                --type=merge \
                --patch-file=/dev/stdin

    fi

    unset activation

    echo "  RHEL ${version}: activation key configured."

}


# ============================================================
# Prompt for supported RHEL versions
# ============================================================

for version in 7 8 9 10; do

    configure_activation_key "$version"

done


# ============================================================
# Display SSH credential status
# ============================================================

echo
echo "============================================================"
echo "Bootstrap Credential Configuration Summary"
echo "============================================================"

echo
echo "SSH Credentials"
echo "------------------------------------------------------------"

if oc get secret pqc-ssh-creds \
    -n "$ns" >/dev/null 2>&1; then

    echo "SSH machine credentials : CONFIGURED"

else

    echo "SSH machine credentials : NOT CONFIGURED"

fi


# ============================================================
# Display IdM credential status
# ============================================================

echo
echo "Identity Management"
echo "------------------------------------------------------------"

if oc get secret "$idm_secret" \
    -n "$ns" >/dev/null 2>&1; then

    echo "IdM enrollment credentials : CONFIGURED"

else

    echo "IdM enrollment credentials : NOT CONFIGURED (optional)"

fi


# ============================================================
# Display Satellite activation key status
# ============================================================

echo
echo "Satellite Activation Keys"
echo "------------------------------------------------------------"

if oc get secret "$satellite_secret" \
    -n "$ns" >/dev/null 2>&1; then

    for version in 7 8 9 10; do

        field="rhel${version}_activation_key"

        configured=$(oc get secret "$satellite_secret" \
            -n "$ns" \
            -o "jsonpath={.data.${field}}")

        if [[ -n "$configured" ]]; then

            printf 'RHEL %-2s : CONFIGURED\n' "$version"

        else

            printf 'RHEL %-2s : NOT CONFIGURED (optional)\n' "$version"

        fi

    done

else

    for version in 7 8 9 10; do

        printf 'RHEL %-2s : NOT CONFIGURED (optional)\n' "$version"

    done

fi

unset configured activation existing


# ============================================================
# Bootstrap secret configuration complete
# ============================================================

echo
echo "============================================================"
echo "PQC Lab bootstrap secret configuration complete."
echo "============================================================"
