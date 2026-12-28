variable "name" {
  description = "Name to be used on all the resources as identifier"
  type        = string
  default     = ""
  validation {
    condition     = length(var.name) > 0
    error_message = "The name value must be a valid! Example: example-name"
  }
}
variable "type" {
  description = "Type of deployment: standalone, cluster, autoscale"
  type        = string
  default     = ""
  validation {
    condition     = var.type == "standalone" || var.type == "cluster" || var.type == "autoscale"
    error_message = "The type value must be a valid! Example: standalone, cluster, autoscale"
  }
}
variable "path_to_red5pro_build" {
  description = "Path to the Red5 Pro build zip file, absolute path or relative path. https://account.red5.net/downloads. Example: /home/ubuntu/terraform-aws-red5pro/red5pro-server-0.0.0.b0-release.zip"
  type        = string
  default     = ""
}
variable "aws_region" {
  description = "AWS region to deploy the resources"
  default     = ""
}

# SSH key configuration
variable "ssh_key_use_existing" {
  description = "Use existing SSH key pair or create a new one. true = use existing, false = create new"
  type        = bool
  default     = false
}
variable "ssh_key_name_existing" {
  description = "SSH key name existing in AWS"
  type        = string
  default     = ""
}
variable "ssh_key_private_key_path_existing" {
  description = "SSH private key path existing in local machine"
  type        = string
  default     = ""
}
# VPC configuration
variable "vpc_use_existing" {
  description = "Use existing VPC or create a new one. true = use existing, false = create new"
  type        = bool
  default     = false
}
variable "vpc_id_existing" {
  description = "VPC ID, this VPC should have public subnets. Use vpc_subnet_ids_existing to select which subnets to deploy into."
  type        = string
  default     = "vpc-12345"
  validation {
    condition     = length(var.vpc_id_existing) > 4 && substr(var.vpc_id_existing, 0, 4) == "vpc-"
    error_message = "The vpc_id_existing value must be a valid! Example: vpc-12345"
  }
}
variable "vpc_subnet_ids_existing" {
  description = "Existing public subnet IDs to deploy into, used only when vpc_use_existing = true. Leave empty to use all subnets of the existing VPC. Every subnet must be public: auto-assign public IP enabled and a 0.0.0.0/0 route via an Internet Gateway. Deployment type standalone/cluster requires minimum 1 subnet, autoscale requires minimum 2 subnets in different availability zones. These subnets are also used by the Stream Manager for the autoscaling nodes."
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for subnet_id in var.vpc_subnet_ids_existing : can(regex("^subnet-", subnet_id))])
    error_message = "The vpc_subnet_ids_existing value must be a list of valid subnet IDs! Example: [\"subnet-12345\", \"subnet-67890\"]"
  }
}

# Elastic IP configuration for Stream Manager 2.0
variable "stream_manager_elastic_ip_use_existing" {
  description = "Stream Manager 2.0 -  Use existing elastic IP or create a new one. true = use existing, false = create new"
  type        = bool
  default     = false
}
variable "stream_manager_elastic_ip_existing" {
  description = "Stream Manager 2.0 - Elastic IP Existing"
  type        = string
  default     = "1.2.3.4"
}

# Elastic IP configuration for Kafka
variable "standalone_elastic_ip_use_existing" {
  description = "Standalone Red5 Pro - Use existing elastic IP or create a new one. true = use existing, false = create new"
  type        = bool
  default     = false
}
variable "standalone_elastic_ip_existing" {
  description = "Standalone Red5 Pro - Elastic IP Existing"
  type        = string
  default     = "1.2.3.4"
}

# Red5 Pro standalone server configuration
variable "standalone_instance_type" {
  description = "Red5 Pro standalone server instance type"
  type        = string
  default     = "t3.medium"
}
variable "standalone_volume_size" {
  description = "Red5 Pro standalone server volume size"
  type        = number
  default     = 16
  validation {
    condition     = var.standalone_volume_size >= 8
    error_message = "The standalone_volume_size value must be a valid! Minimum 8"
  }
}
variable "standalone_red5pro_inspector_enable" {
  description = "Red5 Pro standalone server Inspector enable/disable (https://www.red5.net/docs/troubleshooting/inspector/overview/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_restreamer_enable" {
  description = "Red5 Pro standalone server Restreamer enable/disable (https://www.red5.net/docs/special/restreamer/overview/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_socialpusher_enable" {
  description = "Red5 Pro standalone server SocialPusher enable/disable (https://www.red5.net/docs/special/social-media-plugin/rest-api/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_suppressor_enable" {
  description = "Red5 Pro standalone server Suppressor enable"
  type        = bool
  default     = false
}
variable "standalone_red5pro_hls_enable" {
  description = "Red5 Pro standalone server HLS enable/disable (https://www.red5.net/docs/protocols/hls-plugin/overview/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_hls_output_format" {
  description = "Red5 Pro standalone server - HLS output format. Options: TS, FMP4, SMP4"
  type        = string
  default     = "TS"
}
variable "standalone_red5pro_hls_dvr_playlist" {
  description = "Red5 Pro standalone server - HLS DVR playlist"
  type        = string
  default     = "false"
}
variable "standalone_red5pro_webhooks_enable" {
  description = "Red5 Pro standalone server Webhooks enable/disable (https://www.red5.net/docs/special/webhooks/overview/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_webhooks_endpoint" {
  description = "Red5 Pro standalone server Webhooks endpoint"
  type        = string
  default     = ""
}
variable "standalone_red5pro_round_trip_auth_enable" {
  description = "Round trip authentication on the red5pro server enable/disable - Auth server should be deployed separately (https://www.red5.net/docs/special/round-trip-auth/overview/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_round_trip_auth_host" {
  description = "Round trip authentication server host"
  type        = string
  default     = ""
}
variable "standalone_red5pro_round_trip_auth_port" {
  description = "Round trip authentication server port"
  type        = number
  default     = 3000
}
variable "standalone_red5pro_round_trip_auth_protocol" {
  description = "Round trip authentication server protocol"
  type        = string
  default     = "http"
}
variable "standalone_red5pro_round_trip_auth_endpoint_validate" {
  description = "Round trip authentication server endpoint for validate"
  type        = string
  default     = "/validateCredentials"
}
variable "standalone_red5pro_round_trip_auth_endpoint_invalidate" {
  description = "Round trip authentication server endpoint for invalidate"
  type        = string
  default     = "/invalidateCredentials"
}
variable "standalone_red5pro_cloudstorage_enable" {
  description = "Red5 Pro server cloud storage enable/disable (https://www.red5.net/docs/special/cloudstorage-plugin/aws-s3-cloud-storage/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_cloudstorage_aws_access_key" {
  description = "Red5 Pro server cloud storage - AWS access key (S3 Bucket)"
  type        = string
  default     = ""
}
variable "standalone_red5pro_cloudstorage_aws_secret_key" {
  description = "Red5 Pro server cloud storage - AWS secret key (S3 Bucket)"
  type        = string
  default     = ""
}
variable "standalone_red5pro_cloudstorage_aws_bucket_name" {
  description = "Red5 Pro server cloud storage - AWS bucket name (S3 Bucket)"
  type        = string
  default     = ""
}
variable "standalone_red5pro_cloudstorage_aws_region" {
  description = "Red5 Pro server cloud storage - AWS region (S3 Bucket)"
  type        = string
  default     = ""
}
variable "standalone_red5pro_cloudstorage_postprocessor_enable" {
  description = "Red5 Pro server cloud storage - enable/disable Red5 Pro server postprocessor (https://www.red5.net/docs/special/cloudstorage-plugin/server-configuration/)"
  type        = bool
  default     = false
}
variable "standalone_red5pro_cloudstorage_aws_bucket_acl_policy" {
  description = "Red5 Pro server cloud storage - AWS bucket ACL policy (S3 Bucket). Example: none, public-read, authenticated-read, private, public-read-write"
  type        = string
  default     = "private"
}
variable "standalone_red5pro_stream_auto_record_enable" {
  description = "Red5 Pro server - enable/disable broadcast stream auto record"
  type        = bool
  default     = false
}
variable "standalone_red5pro_coturn_enable" {
  description = "Red5Pro server customized Coturn configuration"
  type        = bool
  default     = false
}
variable "standalone_red5pro_coturn_address" {
  description = "Red5Pro server customized Coturn address. Example: stun:1.2.3.4:3478"
  type        = string
  default     = ""
}
variable "standalone_red5pro_efs_enable" {
  description = "Red5 Pro server enable/disable EFS mount to record streams"
  type        = bool
  default     = false
}
variable "standalone_red5pro_efs_dns_name" {
  description = "Red5 Pro server EFS DNS name"
  type        = string
  default     = ""
}
variable "standalone_red5pro_efs_mount_point" {
  description = "Red5 Pro server EFS mount point"
  type        = string
  default     = "/usr/local/red5pro/webapps/live/streams"
}
variable "standalone_red5pro_brew_mixer_enable" {
  description = "Red5 Pro server enable/disable brew mixer"
  type        = bool
  default     = false
}
# kafka configuration
variable "kafka_standalone_instance_create" {
  description = "Create a new Kafka standalone instance true/false"
  type        = bool
  default     = false
}
variable "kafka_standalone_instance_type" {
  description = "kafka instance type"
  type        = string
  default     = "t3.medium"
}
variable "kafka_standalone_volume_size" {
  description = "value to set the volume size for kafka"
  type        = number
  default     = 24
  validation {
    condition     = var.kafka_standalone_volume_size >= 8
    error_message = "The kafka_standalone_volume_size value must be a valid! Minimum 8"
  }
}
variable "kafka_standalone_instance_arhive_url" {
  description = "Kafka standalone instance - archive URL"
  type        = string
  default     = "https://archive.apache.org/dist/kafka/3.9.2/kafka_2.13-3.9.2.tgz"
}

# RabbitMQ configuration
variable "rabbitmq_create" {
  description = "Create RabbitMQ instances (cluster/autoscale only) true/false"
  type        = bool
  default     = false
}
variable "rabbitmq_mode" {
  description = "RabbitMQ deployment mode: single - one instance, cluster - 3 instances in a RabbitMQ cluster"
  type        = string
  default     = "single"
  validation {
    condition     = contains(["single", "cluster"], var.rabbitmq_mode)
    error_message = "The rabbitmq_mode value must be single or cluster"
  }
}
variable "rabbitmq_image" {
  description = "RabbitMQ Docker image"
  type        = string
  default     = "rabbitmq:4.3.6-management"
}
variable "rabbitmq_instance_type" {
  description = "RabbitMQ instance type"
  type        = string
  default     = "t3.medium"
}
variable "rabbitmq_volume_size" {
  description = "value to set the volume size for RabbitMQ"
  type        = number
  default     = 16
  validation {
    condition     = var.rabbitmq_volume_size >= 8
    error_message = "The rabbitmq_volume_size value must be a valid! Minimum 8"
  }
}
variable "rabbitmq_user" {
  description = "RabbitMQ user name"
  type        = string
  default     = "red5pro"
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]+$", var.rabbitmq_user))
    error_message = "The rabbitmq_user value must contain only letters, digits, '_' and '-'"
  }
}
variable "rabbitmq_password" {
  description = "RabbitMQ user password, empty value - generate a random password"
  type        = string
  default     = ""
  sensitive   = true
  validation {
    condition     = can(regex("^[A-Za-z0-9_-]*$", var.rabbitmq_password))
    error_message = "The rabbitmq_password value must contain only letters, digits, '_' and '-'"
  }
}

# HTTPS/SSL variables for standalone/cluster
variable "https_ssl_certificate" {
  description = "Enable SSL (HTTPS) on the Standalone Red5 Pro server,  Stream Manager 2.0 server or Stream Manager 2.0 Load Balancer"
  type        = string
  default     = "none"
  validation {
    condition     = var.https_ssl_certificate == "none" || var.https_ssl_certificate == "letsencrypt" || var.https_ssl_certificate == "imported" || var.https_ssl_certificate == "existing"
    error_message = "The https_ssl_certificate value must be a valid! Example: none, letsencrypt, imported"
  }
}
variable "https_ssl_certificate_domain_name" {
  description = "Certificate identity. For the Standalone Red5 Pro server it is the certbot domain when https_ssl_certificate=letsencrypt, and the FQDN in the HTTPS URL outputs. For type=autoscale with https_ssl_certificate=existing it is the domain used to look up the ACM certificate, where a wildcard (e.g. *.example.com) is valid. Let's Encrypt cannot issue a wildcard here, it uses HTTP-01. For type=cluster this value is unused: Traefik and the ACME challenge use stream_manager_public_hostname (TRAEFIK_HOST) instead."
  type        = string
  default     = ""
}
variable "https_ssl_certificate_email" {
  description = "Email for SSL certificate (letsencrypt)"
  type        = string
  default     = ""
}
variable "https_ssl_certificate_cert_path" {
  description = "Path to public certificate file (imported)"
  type        = string
  default     = ""
}
variable "https_ssl_certificate_fullchain_path" {
  description = "Path to certificate chain file (imported)"
  type        = string
  default     = ""
}
variable "https_ssl_certificate_key_path" {
  description = "Path to SSL key (imported)"
  type        = string
  default     = ""
}
# HTTPS/SSL variables for autoscaling
variable "stream_manager_instance_type" {
  description = "value to set the instance type for stream manager"
  type        = string
  default     = "t3.xlarge"
}
variable "stream_manager_volume_size" {
  description = "value to set the volume size for stream manager"
  type        = number
  default     = 24
  validation {
    condition     = var.stream_manager_volume_size >= 8
    error_message = "The stream_manager_volume_size value must be a valid! Minimum 8"
  }
}
variable "stream_manager_autoscaling_desired_capacity" {
  description = "value to set the desired capacity for stream manager autoscale"
  type        = number
  default     = 1
}
variable "stream_manager_autoscaling_minimum_capacity" {
  description = "value to set the minimum capacity for stream manager autoscale"
  type        = number
  default     = 1
}
variable "stream_manager_autoscaling_maximum_capacity" {
  description = "value to set the maximum capacity for stream manager autoscale"
  type        = number
  default     = 1
}
variable "stream_manager_auth_user" {
  description = "value to set the user name for Stream Manager 2.0 authentication"
  type        = string
  default     = ""
}
variable "stream_manager_auth_password" {
  description = "value to set the user password for Stream Manager 2.0 authentication"
  type        = string
  default     = ""
}
# Red5 Pro Stream Proxy configuration
variable "stream_proxy_enable" {
  description = "Deploy Red5 Pro Stream Proxy alongside the Stream Manager 2.0 services. Supported for deployment type cluster only. It publishes RTMP/RTMPS 1935-1944, RTSP/RTSPS 8554-8563 and SRT 10100-10149 on the Stream Manager instance, and the matching rules are added to the Stream Manager security group."
  type        = bool
  default     = false
}
variable "stream_proxy_version" {
  description = "Red5 Pro Stream Proxy docker image version, used only when stream_proxy_enable = true. Example: main.b41"
  type        = string
  default     = ""
}

# Red5 Pro general configuration
variable "red5pro_license_key" {
  description = "Red5 Pro license key (https://www.red5.net/docs/installation/installation/license-key/)"
  type        = string
  default     = ""
}
variable "red5pro_api_enable" {
  description = "Red5 Pro Server API enable/disable (https://www.red5.net/docs/development/api/overview/)"
  type        = bool
  default     = true
}
variable "red5pro_api_key" {
  description = "Red5 Pro standalone server API key"
  type        = string
  default     = ""
}

# Red5 Pro Node image configuration
variable "node_image_create" {
  description = "Create new Node image true/false"
  type        = bool
  default     = false
}
variable "node_image_instance_type" {
  description = "Node image - instance type"
  type        = string
  default     = "t3.medium"
}
variable "node_image_volume_size" {
  description = "Node image - volume size in GB. With image_type = cis_ubuntu at least 16 is used, because the CIS image needs 15. The node_group_*_volume_size values must not be smaller than the node image volume."
  type        = number
  default     = 8
  validation {
    condition     = var.node_image_volume_size >= 8
    error_message = "The node_image_volume_size value must be a valid! Minimum 8"
  }
}

# General configuration
variable "tags" {
  description = "A map of tags to add to all resources"
  type        = map(string)
  default     = {}
}
variable "ebs_encrypted" {
  description = "Encrypt the root volumes of all instances with the default EBS KMS key of the AWS account. The node image and the Stream Manager image are encrypted too, so the autoscaling nodes and Stream Managers also get encrypted volumes. Set it before the first deployment: changing it later replaces the instances, and a cluster or autoscale deployment must be destroyed and deployed again. false - use the EBS encryption by default setting of the AWS account"
  type        = bool
  default     = false
}
variable "vpc_cidr_block" {
  description = "CIDR block for the VPC"
  type        = string
  default     = "10.5.0.0/16"
}
variable "vpc_public_subnets" {
  description = "A list of public subnets inside the VPC"
  type        = list(string)
  default     = ["10.5.0.0/22", "10.5.4.0/22", "10.5.8.0/22", "10.5.12.0/22", "10.5.16.0/22", "10.5.20.0/22", "10.5.24.0/22", "10.5.28.0/22", "10.5.32.0/22", "10.5.36.0/22", "10.5.40.0/22", "10.5.44.0/22"]
}

variable "security_group_stream_manager_ingress" {
  description = "Security group for Stream Managers - ingress. Kafka port 9092 is always allowed from the node security group when Kafka runs on the Stream Manager instance"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "SSH"
      from_port       = "22"
      to_port         = "22"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "HTTP"
      from_port       = "80"
      to_port         = "80"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "HTTPS"
      from_port       = "443"
      to_port         = "443"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_stream_manager_egress" {
  description = "Security group for Stream Managers - egress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "All egress traffic"
      from_port       = "-1"
      to_port         = "-1"
      protocol        = "-1"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_stream_proxy_ingress" {
  description = "Security group for Stream Managers - Stream Proxy ingress, used only when stream_proxy_enable = true"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "Stream Proxy RTMP and RTMPS"
      from_port       = "1935"
      to_port         = "1944"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Stream Proxy RTSP and RTSPS"
      from_port       = "8554"
      to_port         = "8563"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Stream Proxy RTSP UDP"
      from_port       = "8554"
      to_port         = "8558"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Stream Proxy SRT"
      from_port       = "10100"
      to_port         = "10149"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_kafka_ingress" {
  description = "Security group for Kafka standalone instance - ingress. Kafka port 9092 is always allowed from the Stream Manager and node security groups"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "SSH"
      from_port       = "22"
      to_port         = "22"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_kafka_egress" {
  description = "Security group for Kafka standalone instance - egress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "All egress traffic"
      from_port       = "-1"
      to_port         = "-1"
      protocol        = "-1"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_rabbitmq_ingress" {
  description = "Security group for RabbitMQ instances - ingress. AMQP port 5672 is always allowed from the VPC CIDR, cluster ports between RabbitMQ instances"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "SSH"
      from_port       = "22"
      to_port         = "22"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_rabbitmq_egress" {
  description = "Security group for RabbitMQ instances - egress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "All egress traffic"
      from_port       = "-1"
      to_port         = "-1"
      protocol        = "-1"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_node_ingress" {
  description = "Security group for Node - ingress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "SSH"
      from_port       = "22"
      to_port         = "22"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "HTTP"
      from_port       = "5080"
      to_port         = "5080"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTMP (TCP)"
      from_port       = "1935"
      to_port         = "1935"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTMPS (TCP)"
      from_port       = "1936"
      to_port         = "1936"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Restreamer, SRT (TCP)"
      from_port       = "8000"
      to_port         = "8100"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTSP (TCP)"
      from_port       = "8554"
      to_port         = "8554"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Restreamer, SRT (UDP)"
      from_port       = "8000"
      to_port         = "8100"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "WebRTC (UDP)"
      from_port       = "40000"
      to_port         = "65535"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_node_egress" {
  description = "Security group for Node - egress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "All egress traffic"
      from_port       = "-1"
      to_port         = "-1"
      protocol        = "-1"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

variable "security_group_standalone_ingress" {
  description = "Security group for standalone Red5Pro server  - ingress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "SSH"
      from_port       = "22"
      to_port         = "22"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "HTTP"
      from_port       = "5080"
      to_port         = "5080"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "HTTPS"
      from_port       = "443"
      to_port         = "443"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTMPS (TCP)"
      from_port       = "1936"
      to_port         = "1936"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTSP (TCP)"
      from_port       = "8554"
      to_port         = "8554"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Restreamer, SRT (TCP)"
      from_port       = "8000"
      to_port         = "8100"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "RTMP (TCP)"
      from_port       = "1935"
      to_port         = "1935"
      protocol        = "tcp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "Restreamer, SRT (UDP)"
      from_port       = "8000"
      to_port         = "8001"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
    {
      description     = "WebRTC (UDP)"
      from_port       = "40000"
      to_port         = "65535"
      protocol        = "udp"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    }
  ]
}

variable "security_group_standalone_egress" {
  description = "Security group for standalone Red5Pro server - egress"
  type = list(object({
    description     = string
    from_port       = string
    to_port         = string
    protocol        = string
    cidr_block      = string
    ipv6_cidr_block = string
  }))
  default = [
    {
      description     = "All egress traffic"
      from_port       = "-1"
      to_port         = "-1"
      protocol        = "-1"
      cidr_block      = "0.0.0.0/0"
      ipv6_cidr_block = "::/0"
    },
  ]
}

# Red5 Pro autoscale Node group - (Optional) 
variable "node_group_create" {
  description = "Create new node group. Linux or Mac OS only."
  type        = bool
  default     = false
}
variable "node_group_origins_min" {
  description = "Number of minimum Origins"
  type        = number
  default     = 1
}
variable "node_group_origins_max" {
  description = "Number of maximum Origins"
  type        = number
  default     = 20
}
variable "node_group_origins_instance_type" {
  description = "Instance type for Origins"
  type        = string
  default     = "t3.medium"
}
variable "node_group_origins_volume_size" {
  description = "Volume size in GB for Origins. Minimum 8GB"
  type        = number
  default     = 16
  validation {
    condition     = var.node_group_origins_volume_size >= 8
    error_message = "The node_group_origins_volume_size value must be a valid! Minimum 8"
  }
}
variable "node_group_edges_min" {
  description = "Number of minimum Edges"
  type        = number
  default     = 1
}
variable "node_group_edges_max" {
  description = "Number of maximum Edges"
  type        = number
  default     = 40
}
variable "node_group_edges_instance_type" {
  description = "Instance type for Edges"
  type        = string
  default     = "t3.medium"
}
variable "node_group_edges_volume_size" {
  description = "Volume size in GB for Edges. Minimum 8GB"
  type        = number
  default     = 16
  validation {
    condition     = var.node_group_edges_volume_size >= 8
    error_message = "The node_group_edges_volume_size value must be a valid! Minimum 8"
  }
}
variable "node_group_transcoders_min" {
  description = "Number of minimum Transcoders"
  type        = number
  default     = 1
}
variable "node_group_transcoders_max" {
  description = "Number of maximum Transcoders"
  type        = number
  default     = 20
}
variable "node_group_transcoders_instance_type" {
  description = "Instance type for Transcoders"
  type        = string
  default     = "t3.medium"
}
variable "node_group_transcoders_volume_size" {
  description = "Volume size in GB for Transcoders. Minimum 8GB"
  type        = number
  default     = 16
  validation {
    condition     = var.node_group_transcoders_volume_size >= 8
    error_message = "The node_group_transcoders_volume_size value must be a valid! Minimum 8"
  }
}
variable "node_group_relays_min" {
  description = "Number of minimum Relays"
  type        = number
  default     = 0
}
variable "node_group_relays_max" {
  description = "Number of maximum Relays"
  type        = number
  default     = 20
}
variable "node_group_relays_instance_type" {
  description = "Instance type for Relays"
  type        = string
  default     = "t3.medium"
}
variable "node_group_relays_volume_size" {
  description = "Volume size in GB for Relays. Minimum 8GB"
  type        = number
  default     = 16
  validation {
    condition     = var.node_group_relays_volume_size >= 8
    error_message = "The node_group_relays_volume_size value must be a valid! Minimum 8"
  }
}
variable "ubuntu_version_aws_image" {
  type = map(string)
  default = {
    18.04 = "ubuntu/images/hvm-ssd/ubuntu-bionic-18.04-amd64-server-*"
    20.04 = "ubuntu/images/hvm-ssd/ubuntu-focal-20.04-amd64-server-*"
    22.04 = "ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"
  }
}
variable "ubuntu_version" {
  description = "Ubuntu version"
  type        = string
  default     = "22.04"
}

# Base image (AMI) selection
variable "image_type" {
  description = "Base image for all instances. ubuntu - Canonical Ubuntu (ubuntu_version), cis_ubuntu - CIS Hardened Image Level 1 on Ubuntu 22.04 LTS from the AWS Marketplace. The AWS account must be subscribed to the Marketplace product (paid, hourly fee per instance, also for every autoscaling node), otherwise apply fails with OptInRequired. See README: AWS Marketplace subscription. With cis_ubuntu, the host nftables firewall is opened for the ports of each security group."
  type        = string
  default     = "ubuntu"
  validation {
    condition     = contains(["ubuntu", "cis_ubuntu"], var.image_type)
    error_message = "The image_type value must be a valid! Options: ubuntu, cis_ubuntu"
  }
}
variable "image_id" {
  description = "Optional AMI ID for all instances. Overrides the image lookup of image_type, which still selects the host configuration (cis_ubuntu - nftables). Example: ami-001f51a9ee429e2ac"
  type        = string
  default     = ""
  validation {
    condition     = var.image_id == "" || can(regex("^ami-[0-9a-f]+$", var.image_id))
    error_message = "The image_id value must be a valid AMI ID or empty! Example: ami-001f51a9ee429e2ac"
  }
}
variable "image_cis_name_filter" {
  description = "AMI name filter for image_type = cis_ubuntu when image_id is empty. The newest AWS Marketplace image matching it is used."
  type        = string
  default     = "CIS Ubuntu Linux 22.04 LTS*Level 1*"
}
variable "nftables_red5pro_ports" {
  description = "Red5 Pro ports opened in the host nftables firewall of the standalone server and the autoscaling node image with image_type = cis_ubuntu, in addition to the ports of their security group. Format: protocol:port or protocol:from-to, protocol tcp or udp."
  type        = list(string)
  default = [
    "tcp:80",          # HTTP
    "tcp:443",         # HTTPS
    "tcp:1935",        # RTMP
    "tcp:3478",        # TURN/STUN
    "udp:3478",        # TURN/STUN
    "tcp:5080",        # Red5 Pro HTTP
    "tcp:8554",        # RTSP
    "udp:40000-65535", # WebRTC media
  ]
  validation {
    condition     = alltrue([for port in var.nftables_red5pro_ports : can(regex("^(tcp|udp):[0-9]+(-[0-9]+)?$", port))])
    error_message = "The nftables_red5pro_ports values must be protocol:port or protocol:from-to, protocol tcp or udp! Example: tcp:5080, udp:40000-65535"
  }
}

# AWS Systems Manager (SSM)
variable "ssm_agent_enable" {
  description = "Install and start the AWS SSM agent on all instances and attach the AmazonSSMManagedInstanceCore policy to their IAM instance profile. Autoscaling nodes launched by the Stream Manager get the agent from the node image, but their instance profile is set by the Stream Manager."
  type        = bool
  default     = false
}
variable "ssm_iam_instance_profile_existing" {
  description = "Existing IAM instance profile name for the standalone, Kafka, RabbitMQ and node image instances when ssm_agent_enable = true. Empty - create a new instance profile with the AmazonSSMManagedInstanceCore policy. The Stream Manager always uses its own instance profile, the policy is attached to its role."
  type        = string
  default     = ""
}

# Red5 Pro default landing page
variable "red5pro_landing_page_hide" {
  description = "Replace the default Red5 Pro landing page (webapps/root/index.jsp or index.html) with an empty HTML page on the standalone server and the autoscaling node image. The root webapp itself stays in place."
  type        = bool
  default     = false
}
variable "red5pro_web_pages_hide" {
  description = "Remove the Red5 Pro test and demo webapps (webrtcexamples, moqexamples, videobandwidth, testintegration, inspector, truetime*) and all web pages of the root and live webapps on the standalone server and the autoscaling node image. Includes red5pro_landing_page_hide: the root path returns 404. Streaming and the Red5 Pro API are not affected."
  type        = bool
  default     = false
}
# Extra configuration for Red5 Pro autoscaling nodes
variable "node_config_webhooks" {
  description = "Webhooks configuration - (Optional) https://www.red5.net/docs/special/webhooks/overview/"
  type = object({
    enable           = bool
    target_nodes     = list(string)
    webhook_endpoint = string
  })
  default = {
    enable           = false
    target_nodes     = []
    webhook_endpoint = ""
  }
}
variable "node_config_round_trip_auth" {
  description = "Round trip authentication configuration - (Optional) https://www.red5.net/docs/special/authplugin/simple-auth/"
  type = object({
    enable                   = bool
    target_nodes             = list(string)
    auth_host                = string
    auth_port                = number
    auth_protocol            = string
    auth_endpoint_validate   = string
    auth_endpoint_invalidate = string
  })
  default = {
    enable                   = false
    target_nodes             = []
    auth_host                = ""
    auth_port                = "443"
    auth_protocol            = "https://"
    auth_endpoint_validate   = "/validateCredentials"
    auth_endpoint_invalidate = "/invalidateCredentials"
  }
}
variable "node_config_social_pusher" {
  description = "Social Pusher configuration - (Optional) https://www.red5.net/docs/development/social-media-plugin/rest-api/"
  type = object({
    enable       = bool
    target_nodes = list(string)
  })
  default = {
    enable       = false
    target_nodes = []
  }
}
variable "stream_manager_proxy_user" {
  description = "value to set the user name for Stream Manager 2.0 proxy"
  type        = string
  default     = ""
}
variable "stream_manager_proxy_password" {
  description = "value to set the user password for Stream Manager 2.0 proxy"
  type        = string
  default     = ""
}
variable "stream_manager_spatial_user" {
  description = "value to set the user name for Stream Manager 2.0 spatial"
  type        = string
  default     = ""
}
variable "stream_manager_spatial_password" {
  description = "value to set the user password for Stream Manager 2.0 spatial"
  type        = string
  default     = ""
}
variable "stream_manager_intent_user" {
  description = "value to set the user name for Stream Manager 2.0 intent API (ROLE_INTENT)"
  type        = string
  default     = "intent_admin"
}
variable "stream_manager_intent_password" {
  description = "value to set the user password for Stream Manager 2.0 intent API (ROLE_INTENT). Generated when empty"
  type        = string
  default     = ""
  sensitive   = true
}
variable "stream_manager_container_registry" {
  description = "value to set the container registry for Stream Manager 2.0 (Optional) Example: container-registry/my-repo"
  type        = string
  default     = ""
}
variable "stream_manager_container_registry_user" {
  description = "value to set the user name for Stream Manager 2.0 container registry (Optional)"
  type        = string
  default     = ""
}
variable "stream_manager_container_registry_password" {
  description = "value to set the user password for Stream Manager 2.0 container registry (Optional)"
  type        = string
  default     = ""
}
variable "stream_manager_version" {
  description = "value to set the version for Stream Manager 2.0"
  type        = string
  default     = "latest"
}
variable "stream_manager_admin_ui_enable" {
  description = "Run the Stream Manager 2.0 admin UI (as-admin-ui container). false - its pages return 404, the Stream Manager API keeps working"
  type        = bool
  default     = true
}
variable "stream_manager_debug_ui_enable" {
  description = "Run the Stream Manager 2.0 debug UI (as-debug-ui container), which serves the root path. false - the root path returns 404, the Stream Manager API keeps working"
  type        = bool
  default     = true
}
variable "stream_manager_testbed_enable" {
  description = "Run the Stream Manager 2.0 testbed (as-testbeds container). false - its pages return 404, the Stream Manager API keeps working"
  type        = bool
  default     = true
}
variable "stream_manager_swagger_enable" {
  description = "Serve the Swagger UI and the OpenAPI docs of the Stream Manager 2.0 API. false - they are turned off, the Stream Manager API keeps working"
  type        = bool
  default     = true
}
variable "stream_manager_dashboard_enable" {
  description = "Serve the Traefik dashboard and the Traefik API of the Stream Manager. They have no login. false - they return 404"
  type        = bool
  default     = true
}
variable "stream_manager_testbed_version" {
  description = "value to set the version for Stream Manager 2.0 Testbed (Optional) - if not set it will use version from stream_manager_version variable"
  type        = string
  default     = ""
}
variable "stream_manager_public_hostname" {
  description = "Public FQDN for Stream Manager 2.0 (cluster/autoscale): TRAEFIK_HOST, admin UI API base, stream_manager_url_https, etc. Must be a real hostname (e.g. sm.example.com), not a wildcard. It is also the certificate subject - with letsencrypt the ACME challenge is issued for this hostname, and with imported the certificate must cover it."
  type        = string
  default     = ""
}
