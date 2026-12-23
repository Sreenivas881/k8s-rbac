
#!/bin/sh

# eks-login.sh - Login/logout for RoboShop EKS cluster

# ---------- Settings ----------
CLUSTER_NAME="roboshop-dev"
REGION="ap-southeast-2"
PROFILE="eks-junior"
EXPECTED_ROLE="roboshop-junior"
EXPECTED_GROUP="roboshop-junior"
DEFAULT_NAMESPACE="roboshop"
# ------------------------------

SESSION_DIR="$HOME/.eks-login"
KUBE_CONFIG="$HOME/.kube/config"
KUBE_BACKUP="$HOME/.kube/config.before-eks-login"

err() {
    echo "ERROR: $*"
}

ok() {
    echo "SUCCESS: $*"
}

do_login() {

    if [ -d "$SESSION_DIR" ]; then
        err "Already logged in. Run: sh eks-login.sh status"
        exit 1
    fi

    for cmd in aws kubectl; do
        command -v "$cmd" >/dev/null 2>&1 || {
            err "$cmd is not installed"
            exit 1
        }
    done

    if [ -n "${KUBECONFIG:-}" ]; then
        err "KUBECONFIG is set. Run: unset KUBECONFIG"
        exit 1
    fi

    echo "=================================="
    echo "       ROBOSHOP EKS LOGIN"
    echo "=================================="

    # 1. Verify AWS identity
    echo "Checking AWS identity..."

    identity=$(aws sts get-caller-identity \
        --profile "$PROFILE" \
        --query Arn --output text) || exit 1

    echo "AWS identity: $identity"

    case "$identity" in
        *"assumed-role/$EXPECTED_ROLE/"*)
            ok "Junior IAM role verified"
            ;;
        *)
            err "Expected IAM role $EXPECTED_ROLE"
            exit 1
            ;;
    esac

    # 2. Backup existing kubeconfig
    mkdir -p "$HOME/.kube"

    if [ -f "$KUBE_CONFIG" ]; then
        if [ -f "$KUBE_BACKUP" ]; then
            err "Backup already exists: $KUBE_BACKUP"
            exit 1
        fi
        cp "$KUBE_CONFIG" "$KUBE_BACKUP" || exit 1
    fi

    # 3. Update kubeconfig
    echo "Updating EKS kubeconfig..."

    aws eks update-kubeconfig \
        --region "$REGION" \
        --name "$CLUSTER_NAME" \
        --profile "$PROFILE" || {
            [ -f "$KUBE_BACKUP" ] && cp "$KUBE_BACKUP" "$KUBE_CONFIG"
            exit 1
        }

    # 4. Set namespace
    kubectl config set-context \
        "$(kubectl config current-context)" \
        --namespace="$DEFAULT_NAMESPACE" || exit 1

    # 5. Verify Kubernetes authentication
    echo "Checking Kubernetes authentication..."

    kubectl auth whoami || {
        err "Kubernetes authentication failed"
        exit 1
    }

    # 6. Verify Kubernetes group
    echo "Checking RBAC permissions..."

    kubectl auth can-i get pods -n "$DEFAULT_NAMESPACE" || exit 1

    # 7. Save session information
    mkdir -p "$SESSION_DIR"
    chmod 700 "$SESSION_DIR"

    printf '%s\n' "$identity" > "$SESSION_DIR/info"
    chmod 600 "$SESSION_DIR/info"

    echo "=================================="
    ok "EKS LOGIN SUCCESSFUL"
    echo "Cluster   : $CLUSTER_NAME"
    echo "Role      : $EXPECTED_ROLE"
    echo "Group     : $EXPECTED_GROUP"
    echo "Namespace : $DEFAULT_NAMESPACE"
    echo "=================================="

    kubectl get pods -n "$DEFAULT_NAMESPACE"
}

do_status() {

    if [ ! -f "$SESSION_DIR/info" ]; then
        echo "Not logged in through this script."
        exit 0
    fi

    echo "EKS Login Status"
    echo "Cluster: $CLUSTER_NAME"
    echo "IAM identity:"
    cat "$SESSION_DIR/info"

    echo "Current Kubernetes identity:"
    kubectl auth whoami
}

do_logout() {

    if [ ! -d "$SESSION_DIR" ]; then
        echo "Not logged in through this script."
        exit 0
    fi

    if [ -f "$KUBE_BACKUP" ]; then
        cp "$KUBE_BACKUP" "$KUBE_CONFIG"
        rm -f "$KUBE_BACKUP"
        ok "Previous kubeconfig restored"
    else
        rm -f "$KUBE_CONFIG"
        echo "No previous kubeconfig existed; current config removed."
    fi

    rm -rf "$SESSION_DIR"

    ok "Logged out"
}

case "${1:-}" in
    login)
        do_login
        ;;
    logout)
        do_logout
        ;;
    status)
        do_status
        ;;
    *)
        echo "Usage: sh $0 login | logout | status"
        exit 1
        ;;
esac
