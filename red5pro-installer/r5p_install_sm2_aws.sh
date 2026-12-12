#!/bin/bash
############################################################################################################
# Script Name: r5p_install_sm2_aws.sh
# Description: This script install Stream Manager 2.0 instance with Docker containers (docker-compose)
# AUTHOR: Oles Prykhodko
# COMPANY: Infrared5, Inc.
# Date: 2024-11-07
############################################################################################################

# Variables
# SM_STANDALONE=""
# SM_SSL=""
# CONTAINER_REGISTRY=""
# CONTAINER_REGISTRY_USER=""
# CONTAINER_REGISTRY_PASSWORD=""
# STREAM_PROXY_ENABLE=""
# SWAGGER_ENABLE=""

export DEBIAN_FRONTEND=noninteractive
export NEEDRESTART_SUSPEND=1

SM_HOME="/usr/local/stream-manager"
CURRENT_DIRECTORY=$(pwd)
PACKAGES=(ca-certificates curl)

log_i() {
    log
    printf "\033[0;32m [INFO]  --- %s \033[0m\n" "${@}"
}
log_d() {
    log
    printf "\033[0;33m [DEBUG]  --- %s \033[0m\n" "${@}"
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

wait_for_dns() {
    log_i "Waiting for DNS resolution to become available"
    local timeout=90
    local elapsed=0
    while ! getent hosts archive.ubuntu.com &>/dev/null; do
        if [ "$elapsed" -ge "$timeout" ]; then
            log_w "DNS still not resolving after ${timeout}s, proceeding anyway"
            break
        fi
        sleep 2
        elapsed=$((elapsed + 2))
    done
    log_i "DNS resolution check finished after ${elapsed}s"
}

install_pkg() {
    for i in {1..20}; do

        local install_issuse=0
        apt-get -y update --fix-missing &>/dev/null

        for index in ${!PACKAGES[*]}; do
            log_i "Install utility ${PACKAGES[$index]}"
            apt-get install -y ${PACKAGES[$index]} &>/dev/null
        done

        for index in ${!PACKAGES[*]}; do
            PKG_OK=$(dpkg-query -W --showformat='${Status}\n' ${PACKAGES[$index]} | grep "install ok installed")
            if [ -z "$PKG_OK" ]; then
                log_i "${PACKAGES[$index]} utility didn't install. Will try again"
                install_issuse=$(($install_issuse + 1))
            else
                log_i "${PACKAGES[$index]} utility installed"
            fi
        done

        if [ $install_issuse -eq 0 ]; then
            break
        fi
        if [ $i -ge 20 ]; then
            log_e "Something wrong with packages installation!!! Exit."
            exit 1
        fi
        sleep 30
    done
}

install_docker() {
    log_i "Install Docker"

    # Add Docker's official GPG key:
    install -m 0755 -d /etc/apt/keyrings
    curl -4fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc
    chmod a+r /etc/apt/keyrings/docker.asc

    # Add the repository to Apt sources:
    echo \
        "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu \
    $(. /etc/os-release && echo "$VERSION_CODENAME") stable" |
        tee /etc/apt/sources.list.d/docker.list >/dev/null

    # Install Docker
    PACKAGES=(docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin)
    install_pkg

    # Add user to the docker group
    usermod -aG docker ubuntu
}

# The Stream Proxy runs nginx, which needs the certificate as PEM files. With
# SM_SSL=letsencrypt the Stream Manager certificate lives inside the Traefik ACME
# store (certs/red5.json) and there are no PEM files to mount, so a dedicated
# self-signed pair is created for the proxy.
create_stream_proxy_certs() {
    local certs_dir="$SM_HOME/stream-proxy-certs"

    if [ -s "$certs_dir/cert.pem" ] && [ -s "$certs_dir/privkey.pem" ]; then
        log_i "Stream Proxy certificate already exists in $certs_dir"
        return
    fi

    local cert_cn
    cert_cn=$(grep -E '^TRAEFIK_HOST=' "$SM_HOME/.env" | tail -n 1 | cut -d= -f2-)
    if [ -z "$cert_cn" ]; then
        cert_cn="stream-proxy"
    fi

    log_i "Generate self-signed certificate for the Stream Proxy, CN=$cert_cn"
    mkdir -p "$certs_dir"
    if ! openssl req -x509 -nodes -days 3650 -newkey rsa:2048 \
        -keyout "$certs_dir/privkey.pem" \
        -out "$certs_dir/cert.pem" \
        -subj "/CN=$cert_cn" \
        -addext "subjectAltName=DNS:$cert_cn" &>/dev/null; then
        log_e "Failed to generate the Stream Proxy self-signed certificate"
        exit 1
    fi
    chmod 644 "$certs_dir/cert.pem"
    chmod 600 "$certs_dir/privkey.pem"
}

config_sm() {
    log_i "Config Stream Manager"

    mkdir -p "$SM_HOME"

    log_i "Copy sm.service file to $SM_HOME/scripts"
    if [ -f "$CURRENT_DIRECTORY/sm.service" ]; then
        cp "$CURRENT_DIRECTORY/sm.service" /lib/systemd/system/sm.service
    else
        log_e "File $CURRENT_DIRECTORY/sm.service not found"
        ls -la "$CURRENT_DIRECTORY/"
        exit 1
    fi

    log_i "Install red5-block-imds.service"
    if ! cp "$CURRENT_DIRECTORY/red5-block-imds.service" /etc/systemd/system/red5-block-imds.service ||
        ! systemctl daemon-reload ||
        ! systemctl enable --now red5-block-imds.service ||
        ! iptables -w -C DOCKER-USER -d 169.254.169.254/32 -p tcp -m tcp --dport 80 -j DROP; then
        log_e "Failed to block container access to the cloud metadata service"
        exit 1
    fi

    log_i "Copy update_run.sh file to $CURRENT_DIRECTORY/update_run.sh"
    if [ -f "$CURRENT_DIRECTORY/update_run.sh" ]; then
        mkdir -p "$SM_HOME/scripts"
        cp "$CURRENT_DIRECTORY/update_run.sh" "$SM_HOME/scripts/update_run.sh"
        # The Kafka container runs it as a non-root user. chmod +x is not enough
        # with the 027 umask of CIS images, it leaves no access for others.
        chmod 755 "$SM_HOME/scripts/update_run.sh"
    else
        log_e "File $CURRENT_DIRECTORY/update_run.sh not found"
        ls -la "$CURRENT_DIRECTORY/"
        exit 1
    fi

    if [[ -n "$CONTAINER_REGISTRY" && -n "$CONTAINER_REGISTRY_USER" && -n "$CONTAINER_REGISTRY_PASSWORD" ]]; then
        log_i "Login to container registry $CONTAINER_REGISTRY"
        docker login "$CONTAINER_REGISTRY" -u "$CONTAINER_REGISTRY_USER" -p "$CONTAINER_REGISTRY_PASSWORD"
    fi

    if [ "$SM_SSL" == "letsencrypt" ] || [ "$SM_SSL" == "imported" ]; then
        mkdir -p "$SM_HOME/certs"
    fi

    log_i "Copy docker-compose.yml"
    if [ -f "$CURRENT_DIRECTORY/docker-compose.yml" ]; then
        cp "$CURRENT_DIRECTORY/docker-compose.yml" "$SM_HOME/"
    else
        log_e "File $CURRENT_DIRECTORY/docker-compose.yml not found"
        ls -la "$CURRENT_DIRECTORY/"
        exit 1
    fi
    compose_files="docker-compose.yml"

    if [ "$SM_SSL" == "imported" ]; then
        log_i "Stream Manager 2.0 with imported SSL - layering docker-compose.ssl.yml"
        if [ -f "$CURRENT_DIRECTORY/docker-compose.ssl.yml" ]; then
            cp "$CURRENT_DIRECTORY/docker-compose.ssl.yml" "$SM_HOME/"
            compose_files="$compose_files:docker-compose.ssl.yml"
        else
            log_e "File $CURRENT_DIRECTORY/docker-compose.ssl.yml not found"
            ls -la "$CURRENT_DIRECTORY/"
            exit 1
        fi
    else
        log_i "Stream Manager 2.0 with SSL=$SM_SSL - using base docker-compose.yml (plain HTTP Traefik entrypoint). For letsencrypt the SSL overlay is layered later by r5p_ssl_check_sm2.sh once the DNS record resolves."
    fi

    if [ "${KAFKA_REPLICAS:-0}" != "0" ]; then
        log_i "KAFKA_REPLICAS=$KAFKA_REPLICAS - Kafka runs embedded in the SM compose stack, layering docker-compose.embedded-kafka.yml"
        if [ -f "$CURRENT_DIRECTORY/docker-compose.embedded-kafka.yml" ]; then
            cp "$CURRENT_DIRECTORY/docker-compose.embedded-kafka.yml" "$SM_HOME/"
            compose_files="$compose_files:docker-compose.embedded-kafka.yml"
        else
            log_e "File $CURRENT_DIRECTORY/docker-compose.embedded-kafka.yml not found"
            ls -la "$CURRENT_DIRECTORY/"
            exit 1
        fi
    else
        log_i "KAFKA_REPLICAS=0 - Kafka runs on a standalone instance, no embedded kafka0 service"
    fi

    if [ "$STREAM_PROXY_ENABLE" == "true" ]; then
        log_i "STREAM_PROXY_ENABLE=true - layering docker-compose.stream-proxy.yml"
        if [ -f "$CURRENT_DIRECTORY/docker-compose.stream-proxy.yml" ]; then
            cp "$CURRENT_DIRECTORY/docker-compose.stream-proxy.yml" "$SM_HOME/"
            compose_files="$compose_files:docker-compose.stream-proxy.yml"
            create_stream_proxy_certs
        else
            log_e "File $CURRENT_DIRECTORY/docker-compose.stream-proxy.yml not found"
            ls -la "$CURRENT_DIRECTORY/"
            exit 1
        fi
    fi

    if [ "$SWAGGER_ENABLE" == "false" ]; then
        log_i "SWAGGER_ENABLE=false - layering docker-compose.no-swagger.yml"
        if [ -f "$CURRENT_DIRECTORY/docker-compose.no-swagger.yml" ]; then
            cp "$CURRENT_DIRECTORY/docker-compose.no-swagger.yml" "$SM_HOME/"
            compose_files="$compose_files:docker-compose.no-swagger.yml"
        else
            log_e "File $CURRENT_DIRECTORY/docker-compose.no-swagger.yml not found"
            ls -la "$CURRENT_DIRECTORY/"
            exit 1
        fi
    fi

    log_i "Compose files in use: $compose_files"
    echo "COMPOSE_FILE=$compose_files" >>"$SM_HOME/.env"

    # log_i "Debug info"
    # cat "$SM_HOME/.env"
}

pull_docker_images() {
    log_i "Pull Docker images"
    cd "$SM_HOME" || exit 1
    if docker compose pull >/dev/null 2>&1; then
        log_i "Docker images pulled"
    else
        log_w "Silent pull failed, retrying with visible output"
        if docker compose pull; then
            log_i "Docker images pulled on retry"
        else
            log_e "Docker images not pulled"
            exit 1
        fi
    fi
}

start_sm() {
    log_i "Start SM2.0 service"

    if [[ -n "$CONTAINER_REGISTRY" && -n "$CONTAINER_REGISTRY_USER" && -n "$CONTAINER_REGISTRY_PASSWORD" ]]; then
        log_i "Logout from container registry $CONTAINER_REGISTRY"
        docker logout "$CONTAINER_REGISTRY" >/dev/null 2>&1
    fi
    
    if [ "$SM_STANDALONE" == "true" ]; then
        log_i "Stream Manager 2.0 standalone mode - start service"
        systemctl daemon-reload
        systemctl enable sm.service
        systemctl start sm.service
        sleep 5

        # Check if the service is running
        if systemctl is-active --quiet sm.service; then
            log_i "Stream Manager 2.0 service is running"
        else
            log_e "Stream Manager 2.0 service is not running"
            exit 1
        fi

        if [ "$SM_SSL" == "letsencrypt" ]; then

            if ! grep -qE '^TRAEFIK_HOST=.+' "$SM_HOME/.env"; then
                log_e "TRAEFIK_HOST is empty in $SM_HOME/.env - Let's Encrypt issues the certificate for that FQDN. Set stream_manager_public_hostname to the hostname clients use."
                exit 1
            fi

            if [ ! -f "$CURRENT_DIRECTORY/r5p_ssl_check_sm2.sh" ]; then
                log_e "File $CURRENT_DIRECTORY/r5p_ssl_check_sm2.sh not found"
                ls -la "$CURRENT_DIRECTORY/"
                exit 1
            fi

            log_i "Start SSL check script"
            nohup sudo -E "$CURRENT_DIRECTORY/r5p_ssl_check_sm2.sh" >>"$CURRENT_DIRECTORY/r5p_ssl_check_sm2.log" &
        fi

    fi
}

if [ "$EUID" -ne 0 ]; then
    log_e "Please run as root"
    exit 1
fi

# Use Google DNS instead of the default VPC resolver, which can be slow or
# unresponsive right after boot and stall apt/curl for several minutes.
log_i "Modify DNS servers in systemd-resolved"
echo "DNS=8.8.8.8 8.8.4.4" >>/etc/systemd/resolved.conf
echo "FallbackDNS=2001:4860:4860::8888 2001:4860:4860::8844" >>/etc/systemd/resolved.conf
systemctl restart systemd-resolved

wait_for_dns

log_i "Forcing apt to use IPv4 (avoids slow/failed IPv6 attempts to Ubuntu mirrors on networks without IPv6 routing)"
echo 'Acquire::ForceIPv4 "true";' >/etc/apt/apt.conf.d/99force-ipv4

if command -v flock &>/dev/null; then
    log_i "Check if apt is locked"
    while ! flock -n /var/lib/apt/lists/lock true; do
        echo "apt is locked, wait 5 sec"
        sleep 5
    done
fi

install_pkg
install_docker
config_sm
pull_docker_images
start_sm
