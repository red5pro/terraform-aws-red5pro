#!/bin/bash
############################################################################################################
# Terminate autoscaling nodes that Stream Manager left behind.
# Runs locally (terraform destroy), after Stream Manager is removed and before the network is removed.
#
# Usage: r5p_delete_orphan_nodes.sh <aws-region> <node-security-group-id>
#
# Terminates only instances that are in the node security group of this deployment AND have a Stream Manager
# node name: <node group>-<region>-<role>-<12 character node ID>. Other instances in the group are reported.
#
# Exit code 0 - no orphan nodes left, or AWS CLI can't be used to check (warning only)
# Exit code 1 - orphan nodes found, but not terminated. Run terraform destroy again.
############################################################################################################

REGION=$1
NODE_SG_ID=$2

export AWS_PAGER=""

log_i() {
    log
    printf "\033[0;32m [INFO]  --- %s \033[0m\n" "${@}"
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

if [[ -z "$REGION" || ! "$NODE_SG_ID" =~ ^sg-[0-9a-f]+$ ]]; then
    log_e "Usage: $0 <aws-region> <node-security-group-id>"
    exit 1
fi

log_i "Checking for orphan nodes in security group $NODE_SG_ID ($REGION)"

# describe-instances returns an empty list in a wrong account, so check first that the group is visible
if ! aws ec2 describe-security-groups --region "$REGION" --group-ids "$NODE_SG_ID" --output text >/dev/null; then
    log_w "AWS CLI can't read security group $NODE_SG_ID, orphan nodes were NOT checked. Check the AWS CLI credentials (aws sts get-caller-identity). If the destroy fails with DependencyViolation, terminate the nodes manually."
    exit 0
fi

if ! instances=$(aws ec2 describe-instances --region "$REGION" \
    --filters "Name=instance.group-id,Values=$NODE_SG_ID" "Name=instance-state-name,Values=pending,running,shutting-down,stopping,stopped" \
    --query 'Reservations[].Instances[].[InstanceId, State.Name, Tags[?Key==`Name`] | [0].Value]' --output text); then
    log_w "AWS CLI can't list instances, orphan nodes were NOT checked. If the destroy fails with DependencyViolation, terminate the nodes manually."
    exit 0
fi

node_name_regex="^.+-${REGION}-.+-[a-z0-9]{12}$"
terminate_ids=()
wait_ids=()

while read -r id state name; do
    [[ -z "$id" ]] && continue
    if [[ ! "$name" =~ $node_name_regex ]]; then
        log_w "Instance $id ($name, $state) uses the node security group but is not a Stream Manager node. Not terminated, please check it manually."
        continue
    fi
    wait_ids+=("$id")
    if [[ "$state" != "shutting-down" ]]; then
        log_w "Orphan node found: $id ($name, $state)"
        terminate_ids+=("$id")
    fi
done <<<"$instances"

if [[ ${#wait_ids[@]} -eq 0 ]]; then
    log_i "No orphan nodes found."
    exit 0
fi

if [[ ${#terminate_ids[@]} -gt 0 ]]; then
    log_i "Terminating orphan nodes: ${terminate_ids[*]}"
    if ! aws ec2 terminate-instances --region "$REGION" --instance-ids "${terminate_ids[@]}" --output text >/dev/null; then
        log_e "Orphan nodes were not terminated: ${terminate_ids[*]}. Terminate them manually or fix the error above, then run terraform destroy again."
        exit 1
    fi
fi

log_i "Waiting until the nodes are terminated: ${wait_ids[*]}"
if ! aws ec2 wait instance-terminated --region "$REGION" --instance-ids "${wait_ids[@]}"; then
    log_e "Nodes are not terminated yet: ${wait_ids[*]}. Run terraform destroy again."
    exit 1
fi
log_i "All orphan nodes are terminated."
