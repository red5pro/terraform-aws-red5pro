#!/bin/bash
############################################################################################################
# Install and start the AWS Systems Manager (SSM) agent
#
# Canonical Ubuntu images ship the agent as a snap. Other images (CIS hardened) may not have it:
# the snap is installed when snapd is available, otherwise the regional .deb package from AWS.
# The instance needs an IAM instance profile with AmazonSSMManagedInstanceCore to register.
############################################################################################################

# SSM_AGENT_ENABLE="true"  # "true" - install and start the agent, "false" - skip
# AWS_REGION="us-east-1"   # Region of the .deb package download, empty - from the instance metadata

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_SUSPEND=1

CURRENT_DIRECTORY=$(pwd)
SSM_SNAP_SERVICE="snap.amazon-ssm-agent.amazon-ssm-agent.service"
SSM_DEB_SERVICE="amazon-ssm-agent.service"

log_i() {
    log
    printf "\033[0;32m [INFO]  --- %s \033[0m\n" "${@}"
}
log_w() {
    log
    printf "\033[0;35m [WARN] --- %s \033[0m\n" "${@}"
}
log_e() {
    log
    printf "\033[0;31m [ERROR]  --- %s \033[0m\n" "${@}"
}
log() {
    echo -n "[$(date '+%Y-%m-%d %H:%M:%S')]"
}

snap_agent_installed() {
    command -v snap &>/dev/null && snap list amazon-ssm-agent &>/dev/null
}

deb_agent_installed() {
    dpkg-query -W --showformat='${Status}\n' amazon-ssm-agent 2>/dev/null | grep -q "install ok installed"
}

install_snap_agent() {
    log_i "Install the SSM agent snap"
    for i in {1..5}; do
        if snap install amazon-ssm-agent --classic; then
            return 0
        fi
        log_w "snap install failed (attempt $i of 5), retrying in 10 sec"
        sleep 10
    done
    return 1
}

# Region from the instance metadata (IMDSv2), used when AWS_REGION is empty
imds_region() {
    local token
    token=$(curl -4fsS -X PUT "http://169.254.169.254/latest/api/token" -H "X-aws-ec2-metadata-token-ttl-seconds: 60") || return 1
    curl -4fsS -H "X-aws-ec2-metadata-token: $token" "http://169.254.169.254/latest/meta-data/placement/region"
}

install_deb_agent() {
    if [ -z "$AWS_REGION" ]; then
        AWS_REGION=$(imds_region)
    fi
    if [ -z "$AWS_REGION" ]; then
        log_e "AWS_REGION is empty and not available from the instance metadata, can't download the SSM agent package. EXIT."
        exit 1
    fi
    local arch package url
    arch=$(dpkg --print-architecture)
    package="$CURRENT_DIRECTORY/amazon-ssm-agent.deb"
    url="https://s3.${AWS_REGION}.amazonaws.com/amazon-ssm-${AWS_REGION}/latest/debian_${arch}/amazon-ssm-agent.deb"

    log_i "Install the SSM agent package from $url"
    for i in {1..5}; do
        if curl -4fsSL "$url" -o "$package" && dpkg -i "$package"; then
            rm -f "$package"
            return 0
        fi
        log_w "SSM agent package install failed (attempt $i of 5), retrying in 10 sec"
        sleep 10
    done
    rm -f "$package"
    return 1
}

if [[ "$SSM_AGENT_ENABLE" != "true" ]]; then
    log_i "SKIP: AWS SSM agent installation (SSM_AGENT_ENABLE=$SSM_AGENT_ENABLE)"
    exit 0
fi

log_i "Configure the AWS SSM agent"

if snap_agent_installed; then
    log_i "SSM agent snap is already installed"
elif deb_agent_installed; then
    log_i "SSM agent package is already installed"
elif command -v snap &>/dev/null && install_snap_agent; then
    log_i "SSM agent snap installed"
elif install_deb_agent; then
    log_i "SSM agent package installed"
else
    log_e "Failed to install the AWS SSM agent. EXIT."
    exit 1
fi

if snap_agent_installed; then
    snap start --enable amazon-ssm-agent
    service="$SSM_SNAP_SERVICE"
else
    systemctl enable --now "$SSM_DEB_SERVICE"
    service="$SSM_DEB_SERVICE"
fi

if systemctl is-active --quiet "$service"; then
    log_i "SSM agent is running ($service)"
else
    log_e "SSM agent is not running ($service). See: systemctl status $service"
    exit 1
fi
