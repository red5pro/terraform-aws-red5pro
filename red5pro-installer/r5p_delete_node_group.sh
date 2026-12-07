#!/bin/bash

# SM_IP="1.2.3.4"
# R5AS_AUTH_USER="user"
# R5AS_AUTH_PASS="password"

SM_IP=$1
R5AS_AUTH_USER=$2
R5AS_AUTH_PASS=$3

log_i() {
    log
    printf "\033[0;32m [INFO]  --- %s \033[0m\n" "${@}"
}
log_d() {
    log
    printf "\033[0;34m [DEBUG]  --- %s \033[0m\n" "${@}"
}
log_w() {
    log
    printf "\033[0;33m [WARN] --- %s \033[0m\n" "${@}"
}
log_e() {
    log
    printf "\033[0;31m [ERROR]  --- %s \033[0m\n" "${@}"
}
log() {
    echo -n "[$(date '+%Y-%m-%d %H:%M:%S')]"
}

check_sm_url() {
    if [ -z "$SM_IP" ]; then
        log_e "SM_IP is empty. EXIT."
        exit 1
    fi

    # Check HTTPS
    https_response=$(curl -s -m 10 -o /dev/null -w "%{http_code}" --insecure "https://$SM_IP/as/v1/admin/healthz")
    if [ "$https_response" -eq 200 ]; then
        SM_URL="https://$SM_IP"
        log_i "SM URL is accessible over HTTPS: $SM_URL"
    fi

    # Check HTTP
    http_response=$(curl -s -m 10 -o /dev/null -w "%{http_code}" "http://$SM_IP/as/v1/admin/healthz")
    if [ "$http_response" -eq 200 ]; then
        SM_URL="http://$SM_IP"
        log_i "SM URL is accessible over HTTP: $SM_URL"
    fi

    if [ -z "$SM_URL" ]; then
        log_e "SM URL is not accessible. EXIT."
        exit 1
    fi
}

create_jwT_token() {
    log_i "Creating JWT token..."
    USER_AND_PASSWORD_IN_BASE64=$(echo -n "$R5AS_AUTH_USER:$R5AS_AUTH_PASS" | base64)

    for i in {1..5}; do
        JWT_TOKEN_JSON=$(curl --insecure -s -X 'PUT' "$SM_URL/as/v1/auth/login" -H 'accept: application/json' -H "Authorization: Basic $USER_AND_PASSWORD_IN_BASE64" -H 'Content-Length: 0')
        JWT_TOKEN=$(jq -r '.token' <<<"$JWT_TOKEN_JSON")

        if [ -z "$JWT_TOKEN" ] || [ "$JWT_TOKEN" == "null" ]; then
            log_w "JWT token was not created! - Attempt $i"
            log_d "JWT_TOKEN_JSON: $JWT_TOKEN_JSON"
        else
            log_i "JWT token created successfully."
            break
        fi

        if [ "$i" -eq 5 ]; then
            log_e "JWT token was not created!!! EXIT..."
            exit 1
        fi
        sleep 5
    done
}

delete_node_group(){
    log_i "Checking active node groups ..."
    error=0
    NODE_GROUPS=$(curl --insecure -s -H "Content-Type: application/json" -H "Authorization: Bearer ${JWT_TOKEN}" "$SM_URL/as/v1/admin/nodegroup" | jq -r '.[]')
    
    for group in $NODE_GROUPS
    do
        log_i "Deleting node group: $group"
        DELETE_NODE_GROUP=$(curl --insecure -s -o /dev/null -w "%{http_code}" --location --request DELETE "$SM_URL/as/v1/admin/nodegroup/${group}" --header "Authorization: Bearer ${JWT_TOKEN}" --header 'Content-Type: application/json')
        if [[ "$DELETE_NODE_GROUP" == "200" ]]; then
            log_i "Node group deleted successfully."
        else
            log_e "Node group was not deleted!"
            error=1
        fi
    done
    
    if [[ $error -eq 1 ]]; then
        log_e "One or more node groups was not deleted. Please check and delete Node group manualy using SM2.0 API!!!"
        exit 1
    fi
}

# Stream Manager terminates the nodes in the background after the node group is
# deleted. Wait for it, because terraform destroy removes Stream Manager next and
# nodes that are still running would be left behind.
# Only warns on timeout, so that an unexpected API answer can't block the destroy.
wait_for_nodes_termination() {
    local group i response http_code nodes
    local max_attempts="${NODE_DELETE_CHECK_MAX_ATTEMPTS:-20}"
    local interval="${NODE_DELETE_CHECK_INTERVAL_SECONDS:-15}"

    for group in $NODE_GROUPS; do
        for ((i = 1; i <= max_attempts; i++)); do
            response=$(curl --insecure -s -m 10 -w '\n%{http_code}' -H "Authorization: Bearer ${JWT_TOKEN}" "$SM_URL/as/v1/admin/nodegroup/status/${group}")
            http_code="${response##*$'\n'}"
            nodes="unknown (HTTP $http_code)"
            if [[ "$http_code" == "404" ]]; then
                nodes=""
            elif [[ "$http_code" == "200" ]]; then
                nodes=$(jq -r '[.[]? | select(type == "object") | .scalingEvent | select(.state != "TERMINATED") | "\(.nodeId) \(.state)"] | join(", ")' <<<"${response%$'\n'*}" 2>/dev/null) || nodes="unknown (invalid response)"
            fi

            if [[ -z "$nodes" ]]; then
                log_i "Node group $group: Stream Manager reports no running nodes."
                break
            fi
            log_i "Node group $group: waiting for nodes to terminate: $nodes - Attempt $i/$max_attempts"

            if [[ $i -eq $max_attempts ]]; then
                log_w "Node group $group: nodes not confirmed as terminated. Check the AWS console and terminate leftover nodes manually: $nodes"
                break
            fi
            sleep "$interval"
        done
    done
}

check_sm_url
create_jwT_token
delete_node_group
wait_for_nodes_termination
