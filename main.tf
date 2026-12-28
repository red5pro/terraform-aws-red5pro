locals {
  standalone           = var.type == "standalone"
  cluster              = var.type == "cluster"
  autoscale            = var.type == "autoscale"
  cluster_or_autoscale = local.cluster || local.autoscale
  ssh_key_name         = var.ssh_key_use_existing ? data.aws_key_pair.ssh_key_pair[0].key_name : aws_key_pair.red5pro_ssh_key[0].key_name
  ssh_private_key      = var.ssh_key_use_existing ? file(var.ssh_key_private_key_path_existing) : tls_private_key.red5pro_ssh_key[0].private_key_pem
  ssh_private_key_path = var.ssh_key_use_existing ? var.ssh_key_private_key_path_existing : local_file.red5pro_ssh_key_pem[0].filename

  # remote-exec uploads its script to /tmp by default. CIS images mount /tmp,
  # /var/tmp and /dev/shm noexec, so the script could not run there.
  remote_exec_script_path = "/home/ubuntu/terraform_%RAND%.sh"

  vpc_id               = var.vpc_use_existing ? var.vpc_id_existing : aws_vpc.red5pro_vpc[0].id
  vpc_name             = var.vpc_use_existing ? data.aws_vpc.selected[0].tags.Name : aws_vpc.red5pro_vpc[0].tags.Name
  vpc_subnets_discover = var.vpc_use_existing && length(var.vpc_subnet_ids_existing) == 0
  subnet_ids           = var.vpc_use_existing ? (length(var.vpc_subnet_ids_existing) > 0 ? var.vpc_subnet_ids_existing : data.aws_subnets.all[0].ids) : tolist(aws_subnet.red5pro_subnets[*].id)
  subnet_ids_minimum   = local.autoscale ? 2 : 1
  # Subnets for the autoscaling nodes, empty value - Stream Manager selects a public subnet of the VPC automatically
  node_group_subnet              = var.vpc_use_existing ? join(",", var.vpc_subnet_ids_existing) : ""
  kafka_standalone_instance      = local.autoscale ? true : local.cluster && var.kafka_standalone_instance_create ? true : false
  kafka_ip                       = local.cluster_or_autoscale ? local.kafka_standalone_instance ? aws_instance.red5pro_kafka[0].private_ip : aws_instance.red5pro_sm[0].private_ip : "null"
  kafka_on_sm_replicas           = local.kafka_standalone_instance ? 0 : 1
  rabbitmq_create                = local.cluster_or_autoscale && var.rabbitmq_create
  rabbitmq_node_count            = local.rabbitmq_create ? var.rabbitmq_mode == "cluster" ? 3 : 1 : 0
  stream_manager_intent_password = local.cluster_or_autoscale ? var.stream_manager_intent_password != "" ? var.stream_manager_intent_password : random_password.r5as_intent_password[0].result : ""
  rabbitmq_password              = local.rabbitmq_create ? var.rabbitmq_password != "" ? var.rabbitmq_password : random_password.rabbitmq_password[0].result : ""
  vpc_cidr_block                 = var.vpc_use_existing ? data.aws_vpc.selected[0].cidr_block : aws_vpc.red5pro_vpc[0].cidr_block
  kafka_ssl_keystore_key         = local.cluster_or_autoscale ? nonsensitive(join("\\\\n", split("\n", trimspace(tls_private_key.kafka_server_key[0].private_key_pem_pkcs8)))) : "null"
  kafka_ssl_truststore_cert      = local.cluster_or_autoscale ? nonsensitive(join("\\\\n", split("\n", tls_self_signed_cert.ca_cert[0].cert_pem))) : "null"
  kafka_ssl_keystore_cert_chain  = local.cluster_or_autoscale ? nonsensitive(join("\\\\n", split("\n", tls_locally_signed_cert.kafka_server_cert[0].cert_pem))) : "null"
  stream_manager_ip              = local.autoscale ? aws_lb.red5pro_sm_lb[0].dns_name : local.cluster ? var.stream_manager_elastic_ip_use_existing ? data.aws_eip.existing_elastic_ip_sm[0].public_ip : aws_eip.elastic_ip_sm[0].public_ip : "null"
  stream_manager_ssh_ip          = local.autoscale ? aws_instance.red5pro_sm[0].public_ip : local.cluster ? var.stream_manager_elastic_ip_use_existing ? data.aws_eip.existing_elastic_ip_sm[0].public_ip : aws_eip.elastic_ip_sm[0].public_ip : "null"
  stream_manager_ssl             = local.autoscale ? "none" : var.https_ssl_certificate
  stream_manager_standalone      = local.autoscale ? false : true
  standalone_elastic_ip          = local.standalone ? var.standalone_elastic_ip_use_existing ? data.aws_eip.existing_elastic_ip_standalone[0].public_ip : aws_eip.elastic_ip_standalone[0].public_ip : "null"
  aws_availability_zones_amount  = var.vpc_use_existing ? 0 : length(data.aws_availability_zones.available[0].names)
  aws_subnets_amount             = var.vpc_use_existing ? 0 : length(aws_subnet.red5pro_subnets)
  # Same value as aws_ami_from_instance.red5pro_node_image name, but computed here so
  # aws_instance.red5pro_sm user_data does not reference the AMI and SM is not ordered after it.
  red5pro_node_image_name = local.cluster_or_autoscale && var.node_image_create ? "${var.name}-node-image-${random_id.node_image_suffix[0].hex}" : ""
  # The Stream Proxy selects a node group by the letter at the end of its name, A first,
  # then B and so on, so with the proxy the name ends with A. Node group name is max 16 characters.
  node_group_name = local.stream_proxy_enable ? "${trimsuffix(substr(var.name, 0, 14), "-")}-A" : substr(var.name, 0, 16)
  # Stream Proxy runs in the Stream Manager compose stack, deployment type cluster only
  stream_proxy_enable = local.cluster && var.stream_proxy_enable
  # The public IP is used instead of stream_manager_public_hostname on purpose: nginx
  # inside the Stream Proxy resolves host names through public resolvers, which fails in
  # a VPC without outbound DNS. Traefik accepts the Stream Manager public IP as a host,
  # it is in the router rules together with TRAEFIK_HOST.
  stream_proxy_sm_url = "${local.stream_manager_ssl == "none" ? "http" : "https"}://${local.stream_manager_ssh_ip}"

  # The load balancer has an HTTPS listener, HTTP is redirected to it
  stream_manager_lb_https = local.autoscale && contains(["imported", "existing"], var.https_ssl_certificate)
  # null instead of false: an explicit false would replace instances whose volumes are already
  # encrypted by the "EBS encryption by default" setting of the AWS account or by an encrypted AMI
  ebs_encrypted = var.ebs_encrypted ? true : null

  # Base image for all instances, image_id overrides the lookup of image_type
  image_cis = var.image_type == "cis_ubuntu"
  # The CIS image snapshot is 15 GB, larger than the default node_image_volume_size
  node_image_volume_size = local.image_cis ? max(var.node_image_volume_size, 16) : var.node_image_volume_size
  base_image_id          = var.image_id != "" ? var.image_id : local.image_cis ? data.aws_ami.latest_cis_ubuntu[0].id : data.aws_ami.latest_ubuntu[0].id

  # Host nftables firewall (CIS image): the same ports as the instance security group,
  # as "protocol:port" or "protocol:from-to" for r5p_config_nftables.sh. Source CIDRs stay in the security group.
  # Red5 Pro servers (standalone, node image) always get the default Red5 Pro ports (nftables_red5pro_ports).
  nft_protocols = { "tcp" = "tcp", "6" = "tcp", "udp" = "udp", "17" = "udp", "-1" = "all" }
  nft_ports_standalone = join(",", distinct(concat(var.nftables_red5pro_ports, [
    for rule in var.security_group_standalone_ingress : "${local.nft_protocols[lower(rule.protocol)]}:${rule.from_port == rule.to_port ? rule.from_port : "${rule.from_port}-${rule.to_port}"}"
    if contains(keys(local.nft_protocols), lower(rule.protocol))
  ])))
  # Kafka 9092 is added by the module outside of security_group_stream_manager_ingress and security_group_kafka_ingress
  nft_ports_stream_manager = join(",", distinct(concat(
    [
      for rule in concat(var.security_group_stream_manager_ingress, local.stream_proxy_enable ? var.security_group_stream_proxy_ingress : []) : "${local.nft_protocols[lower(rule.protocol)]}:${rule.from_port == rule.to_port ? rule.from_port : "${rule.from_port}-${rule.to_port}"}"
      if contains(keys(local.nft_protocols), lower(rule.protocol))
    ],
    local.kafka_standalone_instance ? [] : ["tcp:9092"]
  )))
  nft_ports_node = join(",", distinct(concat(var.nftables_red5pro_ports, [
    for rule in var.security_group_node_ingress : "${local.nft_protocols[lower(rule.protocol)]}:${rule.from_port == rule.to_port ? rule.from_port : "${rule.from_port}-${rule.to_port}"}"
    if contains(keys(local.nft_protocols), lower(rule.protocol))
  ])))
  nft_ports_kafka = join(",", distinct(concat(
    [
      for rule in var.security_group_kafka_ingress : "${local.nft_protocols[lower(rule.protocol)]}:${rule.from_port == rule.to_port ? rule.from_port : "${rule.from_port}-${rule.to_port}"}"
      if contains(keys(local.nft_protocols), lower(rule.protocol))
    ],
    ["tcp:9092"]
  )))
  # RabbitMQ: AMQP and the cluster ports are added by the module outside of security_group_rabbitmq_ingress
  nft_ports_rabbitmq = join(",", concat(
    [
      for rule in var.security_group_rabbitmq_ingress : "${local.nft_protocols[lower(rule.protocol)]}:${rule.from_port == rule.to_port ? rule.from_port : "${rule.from_port}-${rule.to_port}"}"
      if contains(keys(local.nft_protocols), lower(rule.protocol))
    ],
    ["tcp:5672"],
    local.rabbitmq_node_count > 1 ? ["tcp:4369", "tcp:25672", "tcp:35672-35682"] : []
  ))

  # AWS SSM: one instance profile for the standalone, Kafka, RabbitMQ and node image instances.
  # The Stream Manager keeps its own profile, the SSM policy is attached to its role.
  ssm_instance_profile_needed = var.ssm_agent_enable && (local.standalone || local.kafka_standalone_instance || local.rabbitmq_create || (local.cluster_or_autoscale && var.node_image_create))
  ssm_instance_profile_create = local.ssm_instance_profile_needed && var.ssm_iam_instance_profile_existing == ""
  ssm_instance_profile        = var.ssm_agent_enable ? var.ssm_iam_instance_profile_existing != "" ? var.ssm_iam_instance_profile_existing : local.ssm_instance_profile_create ? aws_iam_instance_profile.ssm_profile[0].name : null : null
}

################################################################################
# Elastic IP for Standalone Red5 Pro server
################################################################################

# Create a new Elastic IP (only if standalone_elastic_ip_use_existing = true)
resource "aws_eip" "elastic_ip_standalone" {
  count = local.standalone && var.standalone_elastic_ip_use_existing == false ? 1 : 0
  tags  = merge({ "Name" = "${var.name}-elastic-ip-standalone" }, var.tags, )
}

# Use an existing Elastic IP (only if standalone_elastic_ip_use_existing = false)
data "aws_eip" "existing_elastic_ip_standalone" {
  count     = local.standalone && var.standalone_elastic_ip_use_existing ? 1 : 0
  public_ip = var.standalone_elastic_ip_existing
}

# Associate the EIP with the Stream Manager EC2 instance
resource "aws_eip_association" "elastic_ip_association_standalone" {
  count         = local.standalone ? 1 : 0
  instance_id   = aws_instance.red5pro_standalone[0].id
  allocation_id = var.standalone_elastic_ip_use_existing ? data.aws_eip.existing_elastic_ip_standalone[0].id : aws_eip.elastic_ip_standalone[0].id
}

################################################################################
# Elastic IP for Stream Manager 2.0
################################################################################

# Create a new Elastic IP (only if stream_manager_elastic_ip_use_existing = true)
resource "aws_eip" "elastic_ip_sm" {
  count = local.cluster && var.stream_manager_elastic_ip_use_existing == false ? 1 : 0
  tags  = merge({ "Name" = "${var.name}-elastic-ip-sm" }, var.tags)
}

# Use an existing Elastic IP (only if stream_manager_elastic_ip_use_existing = false)
data "aws_eip" "existing_elastic_ip_sm" {
  count     = local.cluster && var.stream_manager_elastic_ip_use_existing ? 1 : 0
  public_ip = var.stream_manager_elastic_ip_existing
}

# Associate the EIP with the Stream Manager EC2 instance
resource "aws_eip_association" "elastic_ip_association_sm" {
  count         = local.cluster ? 1 : 0
  instance_id   = aws_instance.red5pro_sm[0].id
  allocation_id = var.stream_manager_elastic_ip_use_existing ? data.aws_eip.existing_elastic_ip_sm[0].id : aws_eip.elastic_ip_sm[0].id
}
################################################################################
# SSH_KEY
################################################################################

# SSH key pair generation
resource "tls_private_key" "red5pro_ssh_key" {
  count     = var.ssh_key_use_existing ? 0 : 1
  algorithm = "RSA"
  rsa_bits  = 2048
}

# Import SSH key pair to AWS
resource "aws_key_pair" "red5pro_ssh_key" {
  count      = var.ssh_key_use_existing ? 0 : 1
  key_name   = "${var.name}-ssh-key"
  public_key = tls_private_key.red5pro_ssh_key[0].public_key_openssh
}

# Save SSH key pair files to local folder
resource "local_file" "red5pro_ssh_key_pem" {
  count           = var.ssh_key_use_existing ? 0 : 1
  filename        = "./${var.name}-ssh-key.pem"
  content         = tls_private_key.red5pro_ssh_key[0].private_key_pem
  file_permission = "0400"
}
resource "local_file" "red5pro_ssh_key_pub" {
  count    = var.ssh_key_use_existing ? 0 : 1
  filename = "./${var.name}-ssh-key.pub"
  content  = tls_private_key.red5pro_ssh_key[0].public_key_openssh
}

# Check current SSH key pair on the AWS
data "aws_key_pair" "ssh_key_pair" {
  count    = var.ssh_key_use_existing ? 1 : 0
  key_name = var.ssh_key_name_existing
}
################################################################################
# AWS Cloud Infrastructure
################################################################################

# Get information about AWS image ID with Ubuntu
data "aws_ami" "latest_ubuntu" {
  count       = var.image_id == "" && !local.image_cis ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical
  filter {
    name   = "name"
    values = [lookup(var.ubuntu_version_aws_image, var.ubuntu_version, "what?")]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

# Get information about AWS image ID with CIS Hardened Image Level 1 on Ubuntu 22.04 LTS (AWS Marketplace)
data "aws_ami" "latest_cis_ubuntu" {
  count       = var.image_id == "" && local.image_cis ? 1 : 0
  most_recent = true
  owners      = ["aws-marketplace"]
  filter {
    name   = "name"
    values = [var.image_cis_name_filter]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

data "aws_partition" "current" {}

################################################################################
# VPC - Check existing
################################################################################

data "aws_vpc" "selected" {
  count = var.vpc_use_existing ? 1 : 0
  id    = var.vpc_id_existing
  lifecycle {
    postcondition {
      condition     = self.enable_dns_support == true && self.enable_dns_hostnames == true
      error_message = "ERROR! AWS VPC: ${var.vpc_id_existing} DNS resolution and DNS hostnames need to be enabled. Please check/fix it using AWS console."
    }
  }
}

# Discover all subnets of the existing VPC, only if vpc_subnet_ids_existing is empty
data "aws_subnets" "all" {
  count = local.vpc_subnets_discover ? 1 : 0
  filter {
    name   = "vpc-id"
    values = [var.vpc_id_existing]
  }
}

data "aws_subnet" "selected" {
  for_each = var.vpc_use_existing ? toset(local.subnet_ids) : toset([])
  id       = each.value
  lifecycle {
    postcondition {
      condition     = self.vpc_id == var.vpc_id_existing
      error_message = "ERROR! Subnet ${self.id} belongs to VPC ${self.vpc_id}, but VPC ${var.vpc_id_existing} is used for this deployment. Please check the 'vpc_subnet_ids_existing' variable."
    }
    postcondition {
      condition     = self.map_public_ip_on_launch == true
      error_message = "ERROR! Subnet ${self.id} configured without assigning Public IP on launch instances. Please check/fix it using AWS console or use the 'vpc_subnet_ids_existing' variable to select public subnets only."
    }
  }
}

# Check that every selected subnet is public - has a 0.0.0.0/0 route via an Internet Gateway
data "aws_route_table" "selected" {
  for_each  = var.vpc_use_existing ? toset(local.subnet_ids) : toset([])
  subnet_id = each.value
  lifecycle {
    postcondition {
      condition     = length([for route in self.routes : route if route.cidr_block == "0.0.0.0/0" && can(regex("^igw-", route.gateway_id))]) > 0
      error_message = "ERROR! Subnet ${each.value} is not public - route table doesn't have a 0.0.0.0/0 route via an Internet Gateway. Please use the 'vpc_subnet_ids_existing' variable to select public subnets only."
    }
  }
}

# Check the amount of subnets and availability zones for the selected deployment type
resource "terraform_data" "validate_subnets" {
  count = var.vpc_use_existing ? 1 : 0
  input = local.subnet_ids
  lifecycle {
    precondition {
      condition     = length(local.subnet_ids) >= local.subnet_ids_minimum
      error_message = "ERROR! Deployment type '${var.type}' requires minimum ${local.subnet_ids_minimum} public subnet(s), but ${length(local.subnet_ids)} configured. Please check the 'vpc_subnet_ids_existing' variable."
    }
    precondition {
      condition     = local.autoscale ? length(distinct([for subnet in data.aws_subnet.selected : subnet.availability_zone])) >= 2 : true
      error_message = "ERROR! Deployment type 'autoscale' requires public subnets in minimum 2 different availability zones, it is required by the AWS Load Balancer. Please check the 'vpc_subnet_ids_existing' variable."
    }
  }
}

# Stream Proxy configuration check, it is a separate resource so the errors are
# reported before anything is created
resource "terraform_data" "validate_stream_proxy" {
  count = var.stream_proxy_enable ? 1 : 0
  input = var.stream_proxy_version

  lifecycle {
    precondition {
      condition     = local.cluster
      error_message = "ERROR! stream_proxy_enable = true is supported only for type = cluster, current type is ${var.type}. The Stream Proxy runs on the Stream Manager instance and its RTMP, RTSP and SRT ports cannot be served by the application load balancer of the autoscale deployment."
    }
    precondition {
      condition     = var.stream_proxy_version != ""
      error_message = "ERROR! Value in variable stream_proxy_version is required when stream_proxy_enable = true! Example: main.b41"
    }
  }
}

################################################################################
# VPC - Create new (VPC + Internet geteway + Subnets + Route table)
################################################################################

data "aws_availability_zones" "available" {
  count = var.vpc_use_existing ? 0 : 1
  state = "available"

  filter {
    name   = "zone-type"
    values = ["availability-zone"]
  }

  lifecycle {
    postcondition {
      condition     = length(self.names) >= 2
      error_message = "ERROR! AWS availability zones less than 2. Please try to use different region."
    }
  }
}

resource "aws_vpc" "red5pro_vpc" {
  count                = var.vpc_use_existing ? 0 : 1
  cidr_block           = var.vpc_cidr_block
  instance_tenancy     = "default"
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = merge({ "Name" = "${var.name}-vpc" }, var.tags, )
}

resource "aws_internet_gateway" "red5pro_igw" {
  count  = var.vpc_use_existing ? 0 : 1
  vpc_id = aws_vpc.red5pro_vpc[0].id

  tags = merge({ "Name" = "${var.name}-igw" }, var.tags, )
}

resource "aws_subnet" "red5pro_subnets" {
  count                   = local.aws_availability_zones_amount
  vpc_id                  = aws_vpc.red5pro_vpc[0].id
  cidr_block              = element(var.vpc_public_subnets, count.index)
  map_public_ip_on_launch = true
  availability_zone       = data.aws_availability_zones.available[0].names[count.index]

  tags = merge({ "Name" = "${var.name}-subnet-${count.index}" }, var.tags, )
}

resource "aws_route" "red5pro_route" {
  count                  = var.vpc_use_existing ? 0 : 1
  route_table_id         = aws_vpc.red5pro_vpc[0].main_route_table_id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.red5pro_igw[0].id
  depends_on             = [aws_internet_gateway.red5pro_igw[0]]
}

resource "aws_route_table_association" "red5pro_subnets_association" {
  count          = local.aws_subnets_amount
  subnet_id      = aws_subnet.red5pro_subnets[count.index].id
  route_table_id = aws_vpc.red5pro_vpc[0].main_route_table_id
}

################################################################################
# Security Groups - Create new (Kafka + StreamManager + Nodes)
################################################################################

# Security group for Red5Pro Stream Manager (AWS VPC)
resource "aws_security_group" "red5pro_sm_sg" {
  count       = local.cluster_or_autoscale ? 1 : 0
  name        = "${var.name}-sm-sg"
  description = "Allow inbound/outbound traffic for Stream Manager"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-sm-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_sm_ingress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_stream_manager_ingress) : 0
  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv4         = var.security_group_stream_manager_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_stream_manager_ingress[count.index].protocol
  from_port         = var.security_group_stream_manager_ingress[count.index].protocol == "-1" ? null : var.security_group_stream_manager_ingress[count.index].from_port
  to_port           = var.security_group_stream_manager_ingress[count.index].protocol == "-1" ? null : var.security_group_stream_manager_ingress[count.index].to_port
  description       = var.security_group_stream_manager_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_sm_ingress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_stream_manager_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}
# Kafka in the Stream Manager compose stack: the nodes connect to the Stream Manager private IP.
# A security group reference also covers nodes in the secondary CIDR blocks of an existing VPC.
resource "aws_vpc_security_group_ingress_rule" "red5pro_sm_ingress_kafka" {
  count                        = local.cluster_or_autoscale && !local.kafka_standalone_instance ? 1 : 0
  security_group_id            = aws_security_group.red5pro_sm_sg[0].id
  referenced_security_group_id = aws_security_group.red5pro_node_sg[0].id
  ip_protocol                  = "tcp"
  from_port                    = 9092
  to_port                      = 9092
  description                  = "Kafka from Red5 Pro nodes"
}
# Ports of the Red5 Pro Stream Proxy, added only when stream_proxy_enable = true
resource "aws_vpc_security_group_ingress_rule" "red5pro_sm_stream_proxy_ingress_ipv4" {
  count             = local.stream_proxy_enable ? length(var.security_group_stream_proxy_ingress) : 0
  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv4         = var.security_group_stream_proxy_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_stream_proxy_ingress[count.index].protocol
  from_port         = var.security_group_stream_proxy_ingress[count.index].protocol == "-1" ? null : var.security_group_stream_proxy_ingress[count.index].from_port
  to_port           = var.security_group_stream_proxy_ingress[count.index].protocol == "-1" ? null : var.security_group_stream_proxy_ingress[count.index].to_port
  description       = var.security_group_stream_proxy_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_sm_stream_proxy_ingress_ipv6" {
  for_each = local.stream_proxy_enable ? {
    for idx, rule in var.security_group_stream_proxy_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

resource "aws_vpc_security_group_egress_rule" "red5pro_sm_egress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_stream_manager_egress) : 0
  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv4         = var.security_group_stream_manager_egress[count.index].cidr_block
  ip_protocol       = var.security_group_stream_manager_egress[count.index].protocol
  from_port         = var.security_group_stream_manager_egress[count.index].protocol == "-1" ? null : var.security_group_stream_manager_egress[count.index].from_port
  to_port           = var.security_group_stream_manager_egress[count.index].protocol == "-1" ? null : var.security_group_stream_manager_egress[count.index].to_port
  description       = var.security_group_stream_manager_egress[count.index].description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_sm_egress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_stream_manager_egress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_sm_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

# Security group for Red5Pro Nodes (AWS VPC)
resource "aws_security_group" "red5pro_node_sg" {
  count       = local.cluster_or_autoscale ? 1 : 0
  name        = "${var.name}-node-sg"
  description = "Allow inbound/outbound traffic for Nodes"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-node-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_node_ingress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_node_ingress) : 0
  security_group_id = aws_security_group.red5pro_node_sg[0].id
  cidr_ipv4         = var.security_group_node_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_node_ingress[count.index].protocol
  from_port         = var.security_group_node_ingress[count.index].protocol == "-1" ? null : var.security_group_node_ingress[count.index].from_port
  to_port           = var.security_group_node_ingress[count.index].protocol == "-1" ? null : var.security_group_node_ingress[count.index].to_port
  description       = var.security_group_node_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_node_ingress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_node_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_node_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_node_egress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_node_egress) : 0
  security_group_id = aws_security_group.red5pro_node_sg[0].id
  cidr_ipv4         = var.security_group_node_egress[count.index].cidr_block
  ip_protocol       = var.security_group_node_egress[count.index].protocol
  from_port         = var.security_group_node_egress[count.index].protocol == "-1" ? null : var.security_group_node_egress[count.index].from_port
  to_port           = var.security_group_node_egress[count.index].protocol == "-1" ? null : var.security_group_node_egress[count.index].to_port
  description       = var.security_group_node_egress[count.index].description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_node_egress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_node_egress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_node_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

# Security group for Kafka (AWS VPC)
resource "aws_security_group" "red5pro_kafka_sg" {
  count       = local.cluster_or_autoscale ? 1 : 0
  name        = "${var.name}-kafka-sg"
  description = "Allow inbound/outbound traffic for Kafka"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-kafka-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_kafka_ingress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_kafka_ingress) : 0
  security_group_id = aws_security_group.red5pro_kafka_sg[0].id
  cidr_ipv4         = var.security_group_kafka_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_kafka_ingress[count.index].protocol
  from_port         = var.security_group_kafka_ingress[count.index].protocol == "-1" ? null : var.security_group_kafka_ingress[count.index].from_port
  to_port           = var.security_group_kafka_ingress[count.index].protocol == "-1" ? null : var.security_group_kafka_ingress[count.index].to_port
  description       = var.security_group_kafka_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_kafka_ingress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_kafka_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_kafka_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}
# Kafka standalone instance: Stream Managers and nodes connect to its private IP
resource "aws_vpc_security_group_ingress_rule" "red5pro_kafka_ingress_kafka" {
  for_each = local.kafka_standalone_instance ? {
    stream-manager = { security_group_id = aws_security_group.red5pro_sm_sg[0].id, description = "Kafka from Stream Managers" }
    node           = { security_group_id = aws_security_group.red5pro_node_sg[0].id, description = "Kafka from Red5 Pro nodes" }
  } : {}
  security_group_id            = aws_security_group.red5pro_kafka_sg[0].id
  referenced_security_group_id = each.value.security_group_id
  ip_protocol                  = "tcp"
  from_port                    = 9092
  to_port                      = 9092
  description                  = each.value.description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_kafka_egress_ipv4" {
  count             = local.cluster_or_autoscale ? length(var.security_group_kafka_egress) : 0
  security_group_id = aws_security_group.red5pro_kafka_sg[0].id
  cidr_ipv4         = var.security_group_kafka_egress[count.index].cidr_block
  ip_protocol       = var.security_group_kafka_egress[count.index].protocol
  from_port         = var.security_group_kafka_egress[count.index].protocol == "-1" ? null : var.security_group_kafka_egress[count.index].from_port
  to_port           = var.security_group_kafka_egress[count.index].protocol == "-1" ? null : var.security_group_kafka_egress[count.index].to_port
  description       = var.security_group_kafka_egress[count.index].description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_kafka_egress_ipv6" {
  for_each = local.cluster_or_autoscale ? {
    for idx, rule in var.security_group_kafka_egress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_kafka_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

# Security group for RabbitMQ (AWS VPC)
resource "aws_security_group" "red5pro_rabbitmq_sg" {
  count       = local.rabbitmq_create ? 1 : 0
  name        = "${var.name}-rabbitmq-sg"
  description = "Allow inbound/outbound traffic for RabbitMQ"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-rabbitmq-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_rabbitmq_ingress_amqp" {
  count             = local.rabbitmq_create ? 1 : 0
  security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  cidr_ipv4         = local.vpc_cidr_block
  ip_protocol       = "tcp"
  from_port         = 5672
  to_port           = 5672
  description       = "RabbitMQ AMQP from VPC"
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_rabbitmq_ingress_cluster" {
  for_each = local.rabbitmq_node_count > 1 ? {
    epmd = { from_port = 4369, to_port = 4369, description = "RabbitMQ epmd between cluster nodes" }
    dist = { from_port = 25672, to_port = 25672, description = "RabbitMQ inter-node traffic" }
    cli  = { from_port = 35672, to_port = 35682, description = "RabbitMQ CLI tools between cluster nodes" }
  } : {}
  security_group_id            = aws_security_group.red5pro_rabbitmq_sg[0].id
  referenced_security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  ip_protocol                  = "tcp"
  from_port                    = each.value.from_port
  to_port                      = each.value.to_port
  description                  = each.value.description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_rabbitmq_ingress_ipv4" {
  count             = local.rabbitmq_create ? length(var.security_group_rabbitmq_ingress) : 0
  security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  cidr_ipv4         = var.security_group_rabbitmq_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_rabbitmq_ingress[count.index].protocol
  from_port         = var.security_group_rabbitmq_ingress[count.index].protocol == "-1" ? null : var.security_group_rabbitmq_ingress[count.index].from_port
  to_port           = var.security_group_rabbitmq_ingress[count.index].protocol == "-1" ? null : var.security_group_rabbitmq_ingress[count.index].to_port
  description       = var.security_group_rabbitmq_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_rabbitmq_ingress_ipv6" {
  for_each = local.rabbitmq_create ? {
    for idx, rule in var.security_group_rabbitmq_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_rabbitmq_egress_ipv4" {
  count             = local.rabbitmq_create ? length(var.security_group_rabbitmq_egress) : 0
  security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  cidr_ipv4         = var.security_group_rabbitmq_egress[count.index].cidr_block
  ip_protocol       = var.security_group_rabbitmq_egress[count.index].protocol
  from_port         = var.security_group_rabbitmq_egress[count.index].protocol == "-1" ? null : var.security_group_rabbitmq_egress[count.index].from_port
  to_port           = var.security_group_rabbitmq_egress[count.index].protocol == "-1" ? null : var.security_group_rabbitmq_egress[count.index].to_port
  description       = var.security_group_rabbitmq_egress[count.index].description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_rabbitmq_egress_ipv6" {
  for_each = local.rabbitmq_create ? {
    for idx, rule in var.security_group_rabbitmq_egress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_rabbitmq_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

# Security group for StreamManager and Node images (AWS VPC)
resource "aws_security_group" "red5pro_images_sg" {
  count       = local.cluster || local.autoscale ? 1 : 0
  name        = "${var.name}-images-sg"
  description = "Allow inbound/outbound traffic for SM and Node images"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-images-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_images_ingress_ipv4" {
  count             = local.cluster || local.autoscale ? 1 : 0
  security_group_id = aws_security_group.red5pro_images_sg[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH - IPv4"
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_images_ingress_ipv6" {
  count             = local.cluster || local.autoscale ? 1 : 0
  security_group_id = aws_security_group.red5pro_images_sg[0].id
  cidr_ipv6         = "::/0"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "SSH - IPv6"
}
resource "aws_vpc_security_group_egress_rule" "red5pro_images_egress_ipv4" {
  count             = local.cluster || local.autoscale ? 1 : 0
  security_group_id = aws_security_group.red5pro_images_sg[0].id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "All egress traffic - IPv4"
}
resource "aws_vpc_security_group_egress_rule" "red5pro_images_egress_ipv6" {
  count             = local.cluster || local.autoscale ? 1 : 0
  security_group_id = aws_security_group.red5pro_images_sg[0].id
  cidr_ipv6         = "::/0"
  ip_protocol       = "-1"
  description       = "All egress traffic - IPv6"
}

# Security group for standalone Red5Pro server (AWS VPC)
resource "aws_security_group" "red5pro_standalone_sg" {
  count       = local.standalone ? 1 : 0
  name        = "${var.name}-standalone-sg"
  description = "Allow inbound/outbound traffic for standalone Red5 Pro server"
  vpc_id      = local.vpc_id

  tags = merge({ "Name" = "${var.name}-standalone-sg" }, var.tags, )
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_standalone_ingress_ipv4" {
  count             = local.standalone ? length(var.security_group_standalone_ingress) : 0
  security_group_id = aws_security_group.red5pro_standalone_sg[0].id
  cidr_ipv4         = var.security_group_standalone_ingress[count.index].cidr_block
  ip_protocol       = var.security_group_standalone_ingress[count.index].protocol
  from_port         = var.security_group_standalone_ingress[count.index].protocol == "-1" ? null : var.security_group_standalone_ingress[count.index].from_port
  to_port           = var.security_group_standalone_ingress[count.index].protocol == "-1" ? null : var.security_group_standalone_ingress[count.index].to_port
  description       = var.security_group_standalone_ingress[count.index].description
}
resource "aws_vpc_security_group_ingress_rule" "red5pro_standalone_ingress_ipv6" {
  for_each = local.standalone ? {
    for idx, rule in var.security_group_standalone_ingress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_standalone_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_standalone_egress_ipv4" {
  count             = local.standalone ? length(var.security_group_standalone_egress) : 0
  security_group_id = aws_security_group.red5pro_standalone_sg[0].id
  cidr_ipv4         = var.security_group_standalone_egress[count.index].cidr_block
  ip_protocol       = var.security_group_standalone_egress[count.index].protocol
  from_port         = var.security_group_standalone_egress[count.index].protocol == "-1" ? null : var.security_group_standalone_egress[count.index].from_port
  to_port           = var.security_group_standalone_egress[count.index].protocol == "-1" ? null : var.security_group_standalone_egress[count.index].to_port
  description       = var.security_group_standalone_egress[count.index].description
}
resource "aws_vpc_security_group_egress_rule" "red5pro_standalone_egress_ipv6" {
  for_each = local.standalone ? {
    for idx, rule in var.security_group_standalone_egress : idx => rule
    if rule.ipv6_cidr_block != "" && rule.ipv6_cidr_block != null
  } : {}

  security_group_id = aws_security_group.red5pro_standalone_sg[0].id
  cidr_ipv6         = each.value.ipv6_cidr_block
  ip_protocol       = each.value.protocol
  from_port         = each.value.protocol == "-1" ? null : each.value.from_port
  to_port           = each.value.protocol == "-1" ? null : each.value.to_port
  description       = each.value.description
}

################################################################################
# Red5 Pro Standalone server (AWS EC2)
################################################################################

resource "random_password" "ssl_password_red5pro_standalone" {
  count   = local.standalone && var.https_ssl_certificate != "none" ? 1 : 0
  length  = 16
  special = false
}

# Red5 Pro standalone server instance (AWS EC2)
resource "aws_instance" "red5pro_standalone" {
  count                  = local.standalone ? 1 : 0
  ami                    = local.base_image_id
  instance_type          = var.standalone_instance_type
  key_name               = local.ssh_key_name
  subnet_id              = element(local.subnet_ids, 0)
  vpc_security_group_ids = [aws_security_group.red5pro_standalone_sg[0].id]
  iam_instance_profile   = local.ssm_instance_profile

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # Enforce IMDSv2, disable IMDSv1
  }

  root_block_device {
    volume_size = var.standalone_volume_size
    encrypted   = local.ebs_encrypted
  }

  connection {
    host        = self.public_ip
    type        = "ssh"
    user        = "ubuntu"
    private_key = local.ssh_private_key
    script_path = local.remote_exec_script_path
  }

  provisioner "file" {
    source      = "${abspath(path.module)}/red5pro-installer"
    destination = "/home/ubuntu"
  }

  provisioner "file" {
    source      = var.path_to_red5pro_build
    destination = "/home/ubuntu/red5pro-installer/${basename(var.path_to_red5pro_build)}"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo cloud-init status --wait",
      "export LICENSE_KEY='${var.red5pro_license_key}'",
      "export NODE_API_ENABLE='${var.red5pro_api_enable}'",
      "export NODE_API_KEY='${var.red5pro_api_key}'",
      "export NODE_INSPECTOR_ENABLE='${var.standalone_red5pro_inspector_enable}'",
      "export NODE_RESTREAMER_ENABLE='${var.standalone_red5pro_restreamer_enable}'",
      "export NODE_SOCIALPUSHER_ENABLE='${var.standalone_red5pro_socialpusher_enable}'",
      "export NODE_SUPPRESSOR_ENABLE='${var.standalone_red5pro_suppressor_enable}'",
      "export NODE_HLS_ENABLE='${var.standalone_red5pro_hls_enable}'",
      "export NODE_HLS_OUTPUT_FORMAT='${var.standalone_red5pro_hls_output_format}'",
      "export NODE_HLS_DVR_PLAYLIST='${var.standalone_red5pro_hls_dvr_playlist}'",
      "export NODE_WEBHOOKS_ENABLE='${var.standalone_red5pro_webhooks_enable}'",
      "export NODE_WEBHOOKS_ENDPOINT='${var.standalone_red5pro_webhooks_endpoint}'",
      "export NODE_ROUND_TRIP_AUTH_ENABLE='${var.standalone_red5pro_round_trip_auth_enable}'",
      "export NODE_ROUND_TRIP_AUTH_HOST='${var.standalone_red5pro_round_trip_auth_host}'",
      "export NODE_ROUND_TRIP_AUTH_PORT='${var.standalone_red5pro_round_trip_auth_port}'",
      "export NODE_ROUND_TRIP_AUTH_PROTOCOL='${var.standalone_red5pro_round_trip_auth_protocol}'",
      "export NODE_ROUND_TRIP_AUTH_ENDPOINT_VALIDATE='${var.standalone_red5pro_round_trip_auth_endpoint_validate}'",
      "export NODE_ROUND_TRIP_AUTH_ENDPOINT_INVALIDATE='${var.standalone_red5pro_round_trip_auth_endpoint_invalidate}'",
      "export NODE_CLOUDSTORAGE_ENABLE='${var.standalone_red5pro_cloudstorage_enable}'",
      "export NODE_CLOUDSTORAGE_AWS_ACCESS_KEY='${var.standalone_red5pro_cloudstorage_aws_access_key}'",
      "export NODE_CLOUDSTORAGE_AWS_SECRET_KEY='${var.standalone_red5pro_cloudstorage_aws_secret_key}'",
      "export NODE_CLOUDSTORAGE_AWS_BUCKET_NAME='${var.standalone_red5pro_cloudstorage_aws_bucket_name}'",
      "export NODE_CLOUDSTORAGE_AWS_REGION='${var.standalone_red5pro_cloudstorage_aws_region}'",
      "export NODE_CLOUDSTORAGE_POSTPROCESSOR_ENABLE='${var.standalone_red5pro_cloudstorage_postprocessor_enable}'",
      "export NODE_CLOUDSTORAGE_AWS_BUCKET_ACL_POLICY='${var.standalone_red5pro_cloudstorage_aws_bucket_acl_policy}'",
      "export NODE_STREAM_AUTO_RECORD_ENABLE='${var.standalone_red5pro_stream_auto_record_enable}'",
      "export NODE_LANDING_PAGE_HIDE='${var.red5pro_landing_page_hide}'",
      "export NODE_WEB_PAGES_HIDE='${var.red5pro_web_pages_hide}'",
      "cd /home/ubuntu/red5pro-installer/",
      "sudo chmod +x /home/ubuntu/red5pro-installer/*.sh",
      "export NFT_ENABLE='${local.image_cis}'",
      "export NFT_ALLOWED_PORTS='${local.nft_ports_standalone}'",
      "export NFT_DOCKER='false'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_nftables.sh || exit 1",
      "export SSM_AGENT_ENABLE='${var.ssm_agent_enable}'",
      "export AWS_REGION='${var.aws_region}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_ssm_agent.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_install_server_basic.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_node_apps_plugins.sh",
      "export COTURN_ENABLE='${var.standalone_red5pro_coturn_enable}'",
      "export COTURN_ADDRESS='${var.standalone_red5pro_coturn_address}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_coturn.sh",
      "export NODE_EFS_ENABLE='${var.standalone_red5pro_efs_enable}'",
      "export NODE_EFS_DNS_NAME='${var.standalone_red5pro_efs_dns_name}'",
      "export NODE_EFS_MOUNT_POINT='${var.standalone_red5pro_efs_mount_point}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_efs.sh",
      "export BREW_MIXER_ENABLE='${var.standalone_red5pro_brew_mixer_enable}'",
      "[ $BREW_MIXER_ENABLE = true ] && echo 'Start Brew Mixer configuration...' && cd /usr/local/red5pro/extras/brewmixer/ && sudo bash ./node-mixer-standalone-deploy.sh",
      "sudo systemctl daemon-reload && sudo systemctl enable red5pro && sudo systemctl restart red5pro",
      "sudo mkdir -p /usr/local/red5pro/certs",
      "echo '${try(file(var.https_ssl_certificate_cert_path), "")}' | sudo tee -a /usr/local/red5pro/certs/fullchain.pem >/dev/null",
      "echo '${try(file(var.https_ssl_certificate_key_path), "")}' | sudo tee -a /usr/local/red5pro/certs/privkey.pem >/dev/null",
      "export SSL='${var.https_ssl_certificate}'",
      "export SSL_DOMAIN='${var.https_ssl_certificate_domain_name}'",
      "export SSL_MAIL='${var.https_ssl_certificate_email}'",
      "export SSL_PASSWORD='${try(nonsensitive(random_password.ssl_password_red5pro_standalone[0].result), "")}'",
      "export SSL_CERT_PATH=/usr/local/red5pro/certs",
      "nohup sudo -E /home/ubuntu/red5pro-installer/r5p_ssl_check_install.sh >> /home/ubuntu/red5pro-installer/r5p_ssl_check_install.log &",
      "sleep 2"
    ]
  }

  tags = merge({ "Name" = "${var.name}-standalone-server" }, var.tags, )

  lifecycle {
    ignore_changes = [ami]
    precondition {
      condition     = !(var.red5pro_web_pages_hide && var.standalone_red5pro_inspector_enable)
      error_message = "ERROR! standalone_red5pro_inspector_enable = true can't be used with red5pro_web_pages_hide = true, which removes the inspector webapp"
    }
    precondition {
      condition     = fileexists(var.path_to_red5pro_build) == true
      error_message = "ERROR! Value in variable path_to_red5pro_build must be a valid! Example: /home/ubuntu/terraform-aws-red5pro/red5pro-server-0.0.0.b0-release.zip"
    }
  }
}


################################################################################
# Kafka keys and certificates
################################################################################

# Generate random admin usernames for Kafka cluster
resource "random_string" "kafka_admin_username" {
  count   = local.cluster_or_autoscale ? 1 : 0
  length  = 8
  special = false
  upper   = false
  lower   = true
  numeric = false
}

# Generate random client usernames for Kafka cluster
resource "random_string" "kafka_client_username" {
  count   = local.cluster_or_autoscale ? 1 : 0
  length  = 8
  special = false
  upper   = false
  lower   = true
  numeric = false
}

# Generate random IDs for Kafka cluster
resource "random_id" "kafka_cluster_id" {
  count       = local.cluster_or_autoscale ? 1 : 0
  byte_length = 16
}

# Generate random passwords for Kafka cluster
resource "random_id" "kafka_admin_password" {
  count       = local.cluster_or_autoscale ? 1 : 0
  byte_length = 16
}

# Generate random passwords for Kafka cluster
resource "random_id" "kafka_client_password" {
  count       = local.cluster_or_autoscale ? 1 : 0
  byte_length = 16
}

# Create private key for CA
resource "tls_private_key" "ca_private_key" {
  count     = local.cluster_or_autoscale ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Create private key for kafka server certificate 
resource "tls_private_key" "kafka_server_key" {
  count     = local.cluster_or_autoscale ? 1 : 0
  algorithm = "RSA"
  rsa_bits  = 4096
}

# Create self-signed certificate for CA
resource "tls_self_signed_cert" "ca_cert" {
  count           = local.cluster_or_autoscale ? 1 : 0
  private_key_pem = tls_private_key.ca_private_key[0].private_key_pem

  is_ca_certificate = true

  subject {
    country             = "US"
    common_name         = "Infrared5, Inc."
    organization        = "Red5"
    organizational_unit = "Red5 Root Certification Auhtority"
  }

  validity_period_hours = 87600 # 10 years

  allowed_uses = [
    "digital_signature",
    "key_encipherment",
    "cert_signing",
    "crl_signing",
  ]
}

# Create CSR for server certificate 
resource "tls_cert_request" "kafka_server_csr" {
  count           = local.cluster_or_autoscale ? 1 : 0
  private_key_pem = tls_private_key.kafka_server_key[0].private_key_pem
  ip_addresses    = [local.kafka_ip]
  dns_names       = ["kafka0"]

  subject {
    country             = "US"
    common_name         = "Kafka server"
    organization        = "Infrared5, Inc."
    organizational_unit = "Development"
  }

  depends_on = [aws_instance.red5pro_sm, aws_instance.red5pro_kafka]
}

# Sign kafka server Certificate by Private CA 
resource "tls_locally_signed_cert" "kafka_server_cert" {
  count = local.cluster_or_autoscale ? 1 : 0
  # CSR by the development servers
  cert_request_pem = tls_cert_request.kafka_server_csr[0].cert_request_pem
  # CA Private key 
  ca_private_key_pem = tls_private_key.ca_private_key[0].private_key_pem
  # CA certificate
  ca_cert_pem = tls_self_signed_cert.ca_cert[0].cert_pem

  validity_period_hours = 365 * 24

  allowed_uses = [
    "digital_signature",
    "key_encipherment",
    "server_auth",
    "client_auth",
  ]
}

################################################################################
# Kafka server (AWS instance)
################################################################################

resource "aws_instance" "red5pro_kafka" {
  count                  = local.kafka_standalone_instance ? 1 : 0
  ami                    = local.base_image_id
  instance_type          = var.kafka_standalone_instance_type
  key_name               = local.ssh_key_name
  subnet_id              = element(local.subnet_ids, 0)
  vpc_security_group_ids = [aws_security_group.red5pro_kafka_sg[0].id]
  iam_instance_profile   = local.ssm_instance_profile

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # Enforce IMDSv2, disable IMDSv1
  }

  root_block_device {
    volume_size = var.kafka_standalone_volume_size
    encrypted   = local.ebs_encrypted
  }
  tags = merge({ "Name" = "${var.name}-kafka-standalone", }, var.tags, )


  lifecycle {
    ignore_changes = [ami]
  }
}

resource "null_resource" "red5pro_kafka" {
  count = local.kafka_standalone_instance ? 1 : 0

  connection {
    host        = aws_instance.red5pro_kafka[0].public_ip
    type        = "ssh"
    user        = "ubuntu"
    private_key = local.ssh_private_key
    script_path = local.remote_exec_script_path
  }

  provisioner "file" {
    source      = "${abspath(path.module)}/red5pro-installer"
    destination = "/home/ubuntu"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo iptables -F",
      "sudo netfilter-persistent save",
      "sudo cloud-init status --wait",
      "echo 'ssl.keystore.key=${local.kafka_ssl_keystore_key}' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties >/dev/null",
      "echo 'ssl.truststore.certificates=${local.kafka_ssl_truststore_cert}' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties >/dev/null",
      "echo 'ssl.keystore.certificate.chain=${local.kafka_ssl_keystore_cert_chain}' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties >/dev/null",
      "echo 'listener.name.broker.plain.sasl.jaas.config=org.apache.kafka.common.security.plain.PlainLoginModule required username=\"${nonsensitive(random_string.kafka_admin_username[0].result)}\" password=\"${nonsensitive(random_id.kafka_admin_password[0].id)}\" user_${nonsensitive(random_string.kafka_admin_username[0].result)}=\"${nonsensitive(random_id.kafka_admin_password[0].id)}\" user_${nonsensitive(random_string.kafka_client_username[0].result)}=\"${nonsensitive(random_id.kafka_client_password[0].id)}\";' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties >/dev/null",
      "echo 'listener.name.controller.plain.sasl.jaas.config=org.apache.kafka.common.security.plain.PlainLoginModule required username=\"${nonsensitive(random_string.kafka_admin_username[0].result)}\" password=\"${nonsensitive(random_id.kafka_admin_password[0].id)}\" user_${nonsensitive(random_string.kafka_admin_username[0].result)}=\"${nonsensitive(random_id.kafka_admin_password[0].id)}\" user_${nonsensitive(random_string.kafka_client_username[0].result)}=\"${nonsensitive(random_id.kafka_client_password[0].id)}\";' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties >/dev/null",
      "echo 'advertised.listeners=BROKER://${local.kafka_ip}:9092' | sudo tee -a /home/ubuntu/red5pro-installer/server.properties",
      "export KAFKA_ARCHIVE_URL='${var.kafka_standalone_instance_arhive_url}'",
      "export KAFKA_CLUSTER_ID='${random_id.kafka_cluster_id[0].b64_std}'",
      "cd /home/ubuntu/red5pro-installer/",
      "sudo chmod +x /home/ubuntu/red5pro-installer/*.sh",
      "export NFT_ENABLE='${local.image_cis}'",
      "export NFT_ALLOWED_PORTS='${local.nft_ports_kafka}'",
      "export NFT_DOCKER='false'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_nftables.sh || exit 1",
      "export SSM_AGENT_ENABLE='${var.ssm_agent_enable}'",
      "export AWS_REGION='${var.aws_region}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_ssm_agent.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_kafka_install.sh",
    ]
  }

  depends_on = [tls_cert_request.kafka_server_csr, aws_instance.red5pro_kafka]
}

################################################################################
# RabbitMQ servers (AWS instances)
################################################################################

resource "random_password" "rabbitmq_password" {
  count   = local.rabbitmq_create && var.rabbitmq_password == "" ? 1 : 0
  length  = 32
  special = false
}

resource "random_password" "rabbitmq_erlang_cookie" {
  count   = local.rabbitmq_create ? 1 : 0
  length  = 32
  special = false
  upper   = true
  lower   = false
  numeric = false
}

resource "aws_instance" "red5pro_rabbitmq" {
  count                  = local.rabbitmq_node_count
  ami                    = local.base_image_id
  instance_type          = var.rabbitmq_instance_type
  key_name               = local.ssh_key_name
  subnet_id              = element(local.subnet_ids, count.index)
  vpc_security_group_ids = [aws_security_group.red5pro_rabbitmq_sg[0].id]
  iam_instance_profile   = local.ssm_instance_profile

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # Enforce IMDSv2, disable IMDSv1
  }

  root_block_device {
    volume_size = var.rabbitmq_volume_size
    encrypted   = local.ebs_encrypted
  }
  tags = merge({ "Name" = "${var.name}-rabbitmq-${count.index + 1}", }, var.tags, )

  lifecycle {
    ignore_changes = [ami]
  }
}

resource "null_resource" "red5pro_rabbitmq" {
  count = local.rabbitmq_node_count

  connection {
    host        = aws_instance.red5pro_rabbitmq[count.index].public_ip
    type        = "ssh"
    user        = "ubuntu"
    private_key = local.ssh_private_key
    script_path = local.remote_exec_script_path
  }

  provisioner "file" {
    source      = "${abspath(path.module)}/red5pro-installer"
    destination = "/home/ubuntu"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo iptables -F",
      "sudo netfilter-persistent save",
      "sudo cloud-init status --wait",
      "export RMQ_IMAGE='${var.rabbitmq_image}'",
      "export RMQ_USER='${var.rabbitmq_user}'",
      "export RMQ_PASSWORD='${nonsensitive(local.rabbitmq_password)}'",
      "export RMQ_ERLANG_COOKIE='${nonsensitive(random_password.rabbitmq_erlang_cookie[0].result)}'",
      "export RMQ_NODE_INDEX='${count.index + 1}'",
      "export RMQ_NODE_IPS='${join(",", aws_instance.red5pro_rabbitmq[*].private_ip)}'",
      "cd /home/ubuntu/red5pro-installer/",
      "sudo chmod +x /home/ubuntu/red5pro-installer/*.sh",
      "export NFT_ENABLE='${local.image_cis}'",
      "export NFT_ALLOWED_PORTS='${local.nft_ports_rabbitmq}'",
      "export NFT_DOCKER='true'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_nftables.sh || exit 1",
      "export SSM_AGENT_ENABLE='${var.ssm_agent_enable}'",
      "export AWS_REGION='${var.aws_region}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_ssm_agent.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_rabbitmq_install.sh",
    ]
  }

  depends_on = [aws_instance.red5pro_rabbitmq]
}

################################################################################
# IAM Role for Stream Manager Terraform Operations
################################################################################

# IAM role for Stream Manager to run Terraform operations
resource "aws_iam_role" "stream_manager_terraform_role" {
  count = local.cluster_or_autoscale ? 1 : 0
  name  = "${var.name}-stream-manager-terraform-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = merge({ "Name" = "${var.name}-stream-manager-terraform-role" }, var.tags)
}

# IAM policy for Terraform EC2 operations - Read and Write access
resource "aws_iam_policy" "stream_manager_terraform_policy" {
  count = local.cluster_or_autoscale ? 1 : 0
  name  = "${var.name}-stream-manager-terraform-policy"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          # Authentication
          "sts:GetCallerIdentity",
          # EC2 Instance Management
          "ec2:RunInstances",
          "ec2:TerminateInstances",
          "ec2:StartInstances",
          "ec2:StopInstances",
          "ec2:RebootInstances",
          "ec2:ModifyInstanceAttribute",
          # EC2 Describe Operations
          "ec2:DescribeInstances",
          "ec2:DescribeImages",
          "ec2:DescribeInstanceTypes",
          "ec2:DescribeInstanceStatus",
          "ec2:DescribeAvailabilityZones",
          "ec2:DescribeSubnets",
          "ec2:DescribeVpcs",
          "ec2:DescribeSecurityGroups",
          "ec2:DescribeKeyPairs",
          "ec2:DescribeInstanceAttribute",
          "ec2:DescribeVpcAttribute",
          "ec2:DescribeInstanceTypeOfferings",
          "ec2:DescribeInstanceCreditSpecifications",
          "ec2:DescribeRegions",
          "ec2:DescribeAccountAttributes",
          # Tagging
          "ec2:CreateTags",
          "ec2:DeleteTags",
          "ec2:DescribeTags",
          # Volume Management
          "ec2:DescribeVolumes",
          "ec2:AttachVolume",
          "ec2:DetachVolume",
          "ec2:CreateVolume",
          "ec2:DeleteVolume",
          "ec2:ModifyVolume",
          "ec2:DescribeSnapshots",
          "ec2:CreateSnapshot",
          "ec2:DeleteSnapshot",
          # Network Interface Management
          "ec2:DescribeNetworkInterfaces",
          "ec2:CreateNetworkInterface",
          "ec2:DeleteNetworkInterface",
          "ec2:AttachNetworkInterface",
          "ec2:DetachNetworkInterface",
          "ec2:ModifyNetworkInterfaceAttribute",
          # Placement Groups
          "ec2:DescribePlacementGroups",
          "ec2:CreatePlacementGroup",
          "ec2:DeletePlacementGroup",
          # Spot Instances
          "ec2:DescribeSpotInstanceRequests",
          "ec2:RequestSpotInstances",
          "ec2:CancelSpotInstanceRequests",
          "ec2:DescribeSpotPriceHistory",
          # Reserved Instances
          "ec2:DescribeReservedInstances",
          "ec2:DescribeReservedInstancesOfferings"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge({ "Name" = "${var.name}-stream-manager-terraform-policy" }, var.tags)
}

# Attach policy to role
resource "aws_iam_role_policy_attachment" "stream_manager_terraform_policy_attachment" {
  count      = local.cluster_or_autoscale ? 1 : 0
  role       = aws_iam_role.stream_manager_terraform_role[0].name
  policy_arn = aws_iam_policy.stream_manager_terraform_policy[0].arn
}

# Instance profile for the Stream Manager
resource "aws_iam_instance_profile" "stream_manager_terraform_profile" {
  count = local.cluster_or_autoscale ? 1 : 0
  name  = "${var.name}-stream-manager-terraform-profile"
  role  = aws_iam_role.stream_manager_terraform_role[0].name

  tags = merge({ "Name" = "${var.name}-stream-manager-terraform-profile" }, var.tags)
}

################################################################################
# AWS Systems Manager (SSM) - IAM
################################################################################

# SSM access for the Stream Manager, attached to its existing role
resource "aws_iam_role_policy_attachment" "stream_manager_ssm_policy_attachment" {
  count      = local.cluster_or_autoscale && var.ssm_agent_enable ? 1 : 0
  role       = aws_iam_role.stream_manager_terraform_role[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

# SSM role and instance profile for the standalone, Kafka, RabbitMQ and node image instances
resource "aws_iam_role" "ssm_role" {
  count = local.ssm_instance_profile_create ? 1 : 0
  name  = "${var.name}-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })

  tags = merge({ "Name" = "${var.name}-ssm-role" }, var.tags)
}

resource "aws_iam_role_policy_attachment" "ssm_policy_attachment" {
  count      = local.ssm_instance_profile_create ? 1 : 0
  role       = aws_iam_role.ssm_role[0].name
  policy_arn = "arn:${data.aws_partition.current.partition}:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm_profile" {
  count = local.ssm_instance_profile_create ? 1 : 0
  name  = "${var.name}-ssm-profile"
  role  = aws_iam_role.ssm_role[0].name

  tags = merge({ "Name" = "${var.name}-ssm-profile" }, var.tags)
}

################################################################################
# Stream manager 2.0 - (AWS EC2 instance)
################################################################################

# Generate random password for Red5 Pro Stream Manager 2.0 authentication
resource "random_password" "r5as_auth_secret" {
  count   = local.cluster_or_autoscale ? 1 : 0
  length  = 32
  special = false
}

# Generate the AS-Admin secrets store encryption key. as-admin/as-streams/as-proxy/as-terraform
# all need the same key to decrypt secrets from the shared Kafka-backed secret store.
resource "random_id" "r5as_secrets_key" {
  count       = local.cluster_or_autoscale ? 1 : 0
  byte_length = 32
}

resource "random_password" "r5as_intent_password" {
  count   = local.cluster_or_autoscale && var.stream_manager_intent_password == "" ? 1 : 0
  length  = 24
  special = false
}

resource "random_id" "r5as_conference_secret" {
  count       = local.cluster_or_autoscale ? 1 : 0
  byte_length = 16
}

resource "random_id" "node_image_suffix" {
  count       = local.cluster_or_autoscale && var.node_image_create ? 1 : 0
  byte_length = 4
}

# Stream Manager instance 
resource "aws_instance" "red5pro_sm" {
  count                  = local.cluster || local.autoscale ? 1 : 0
  ami                    = local.base_image_id
  instance_type          = var.stream_manager_instance_type
  key_name               = local.ssh_key_name
  subnet_id              = element(local.subnet_ids, 0)
  vpc_security_group_ids = [aws_security_group.red5pro_sm_sg[0].id]

  # Add IAM instance profile for Terraform operations
  iam_instance_profile = aws_iam_instance_profile.stream_manager_terraform_profile[0].name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Enforce IMDSv2, disable IMDSv1
    http_put_response_hop_limit = 1          # No IMDSv2 token for containers on Docker bridge networks
  }

  root_block_device {
    volume_size = var.stream_manager_volume_size
    encrypted   = local.ebs_encrypted
  }
  # Metadata for the instance
  user_data_base64 = base64gzip(<<-EOF
          #!/bin/bash
          mkdir -p /usr/local/stream-manager/keys
          mkdir -p /usr/local/stream-manager/certs
          echo "${try(file(var.https_ssl_certificate_cert_path), "")}" > /usr/local/stream-manager/certs/cert.pem
          echo "${try(file(var.https_ssl_certificate_key_path), "")}" > /usr/local/stream-manager/certs/privkey.pem
          chmod 400 /usr/local/stream-manager/certs/privkey.pem
          echo "${random_id.r5as_secrets_key[0].b64_std}" > /usr/local/stream-manager/keys/r5as-secrets.key
          chmod 400 /usr/local/stream-manager/keys/r5as-secrets.key
          ############################ .env file #########################################################
          cat >> /usr/local/stream-manager/.env <<- EOM
          KAFKA_CLUSTER_ID=${random_id.kafka_cluster_id[0].b64_std}
          KAFKA_ADMIN_USERNAME=${random_string.kafka_admin_username[0].result}
          KAFKA_ADMIN_PASSWORD=${random_id.kafka_admin_password[0].id}
          KAFKA_CLIENT_USERNAME=${random_string.kafka_client_username[0].result}
          KAFKA_CLIENT_PASSWORD=${random_id.kafka_client_password[0].id}
          R5AS_AUTH_SECRET=${random_password.r5as_auth_secret[0].result}
          R5AS_AUTH_USER=${var.stream_manager_auth_user}
          R5AS_AUTH_PASS=${var.stream_manager_auth_password}
          R5AS_PROXY_USER=${var.stream_manager_proxy_user}
          R5AS_PROXY_PASS=${var.stream_manager_proxy_password}
          R5AS_SPATIAL_USER=${var.stream_manager_spatial_user}
          R5AS_SPATIAL_PASS=${var.stream_manager_spatial_password}
          R5AS_INTENT_USER=${var.stream_manager_intent_user}
          R5AS_INTENT_PASS=${local.stream_manager_intent_password}
          R5AS_CONFERENCE_SECRET=${random_id.r5as_conference_secret[0].hex}
          R5AS_NODE_API_ACCESS_TOKEN=${var.red5pro_api_key}
          CONTAINER_REGISTRY=${var.stream_manager_container_registry}
          AS_VERSION=${var.stream_manager_version}
          AS_TESTBED_VERSION=${var.stream_manager_testbed_version}
          TF_VAR_aws_ssh_key_pair=${local.ssh_key_name}
          TF_VAR_r5p_license_key=${var.red5pro_license_key}
          TRAEFIK_TLS_CHALLENGE=${local.stream_manager_ssl == "letsencrypt" ? "true" : "false"}
          TRAEFIK_HOST=${var.stream_manager_public_hostname}
          TRAEFIK_SSL_EMAIL=${var.https_ssl_certificate_email}
          TRAEFIK_CMD=${local.stream_manager_ssl == "imported" ? "--providers.file.filename=/scripts/traefik.yaml" : ""}
          AS_ADMIN_UI_VERSION=${var.stream_manager_version}
          AS_ADMIN_UI_MAIN_REGION=${var.aws_region}
          AS_ADMIN_UI_NODE_IMAGE_NAME=${local.red5pro_node_image_name}
          AS_ADMIN_UI_AWS_VPC=${local.vpc_name}
          AS_ADMIN_UI_AWS_SECURITY_GROUP=${aws_security_group.red5pro_node_sg[0].name}
          AS_ADMIN_UI_AWS_SUBNET=${local.node_group_subnet}
        EOF
  )
  tags = merge({ "Name" = local.autoscale ? "${var.name}-stream-manager-image" : "${var.name}-stream-manager", }, var.tags, )

  lifecycle {
    ignore_changes = [ami]
    precondition {
      condition     = var.stream_manager_public_hostname != ""
      error_message = "ERROR! Value in variable stream_manager_public_hostname must be a valid FQDN! Example: sm.example.com"
    }
  }

  depends_on = [null_resource.orphan_nodes_cleanup]
}

resource "null_resource" "red5pro_sm" {
  count = local.cluster_or_autoscale ? 1 : 0

  connection {
    host        = local.stream_manager_ssh_ip
    type        = "ssh"
    user        = "ubuntu"
    private_key = local.ssh_private_key
    script_path = local.remote_exec_script_path
  }

  provisioner "file" {
    source      = "${abspath(path.module)}/red5pro-installer"
    destination = "/home/ubuntu"
  }
  provisioner "remote-exec" {
    inline = [
      "until sudo cloud-init status | grep 'done'; do echo 'waiting for cloud-init'; sleep 10; done",
      "echo 'KAFKA_SSL_KEYSTORE_KEY=${local.kafka_ssl_keystore_key}' | sudo tee -a /usr/local/stream-manager/.env >/dev/null",
      "echo 'KAFKA_SSL_TRUSTSTORE_CERTIFICATES=${local.kafka_ssl_truststore_cert}' | sudo tee -a /usr/local/stream-manager/.env >/dev/null",
      "echo 'KAFKA_SSL_KEYSTORE_CERTIFICATE_CHAIN=${local.kafka_ssl_keystore_cert_chain}' | sudo tee -a /usr/local/stream-manager/.env >/dev/null",
      <<-EOT
      sudo tee -a /usr/local/stream-manager/.env <<'EOM'
      KAFKA_REPLICAS=${local.kafka_on_sm_replicas}
      AS_ADMIN_UI_REPLICAS=${var.stream_manager_admin_ui_enable ? 1 : 0}
      AS_DEBUG_UI_REPLICAS=${var.stream_manager_debug_ui_enable ? 1 : 0}
      AS_TESTBEDS_REPLICAS=${var.stream_manager_testbed_enable ? 1 : 0}
      TRAEFIK_DASHBOARD_ENABLE=${var.stream_manager_dashboard_enable}
      KAFKA_IP=${local.kafka_ip}
      TRAEFIK_IP=${local.stream_manager_ssh_ip}
      ${local.stream_proxy_enable ? "STREAM_PROXY_VERSION=${var.stream_proxy_version}\nR5SP_STREAM_MANAGER_URL=${local.stream_proxy_sm_url}" : ""}
      EOM
      EOT
      ,
      "export SM_SSL='${local.stream_manager_ssl}'",
      "export STREAM_PROXY_ENABLE='${local.stream_proxy_enable}'",
      "export SWAGGER_ENABLE='${var.stream_manager_swagger_enable}'",
      "export SM_STANDALONE='${local.stream_manager_standalone}'",
      "export KAFKA_REPLICAS='${local.kafka_on_sm_replicas}'",
      "export CONTAINER_REGISTRY='${var.stream_manager_container_registry}'",
      "export CONTAINER_REGISTRY_USER='${var.stream_manager_container_registry_user}'",
      "export CONTAINER_REGISTRY_PASSWORD='${var.stream_manager_container_registry_password}'",
      "cd /home/ubuntu/red5pro-installer/",
      "sudo chmod +x /home/ubuntu/red5pro-installer/*.sh",
      "export NFT_ENABLE='${local.image_cis}'",
      "export NFT_ALLOWED_PORTS='${local.nft_ports_stream_manager}'",
      "export NFT_DOCKER='true'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_nftables.sh || exit 1",
      "export SSM_AGENT_ENABLE='${var.ssm_agent_enable}'",
      "export AWS_REGION='${var.aws_region}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_ssm_agent.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_install_sm2_aws.sh",
    ]
  }

  depends_on = [tls_cert_request.kafka_server_csr, aws_instance.red5pro_sm, null_resource.red5pro_kafka]
}

################################################################################
# Stream manager autoscaling - (AWS EC2)
################################################################################

# AWS Stream Manager autoscaling - Create image from StreamManager instance (AWS EC2 AMI)
resource "aws_ami_from_instance" "red5pro_sm_image" {
  count              = local.autoscale ? 1 : 0
  name               = "${var.name}-stream-manager-image-${formatdate("DDMMMYY-hhmm", timestamp())}"
  source_instance_id = aws_instance.red5pro_sm[0].id

  depends_on = [aws_instance.red5pro_sm[0], null_resource.red5pro_sm[0]]

  lifecycle {
    ignore_changes = [name, tags]
  }

  tags = merge({ "Name" = "${var.name}-stream-manager-image-${formatdate("DDMMMYY-hhmm", timestamp())}" }, var.tags, )
}

# AWS Stream Manager autoscaling - Launch template
resource "aws_launch_template" "red5pro_sm_lt" {
  count                  = local.autoscale ? 1 : 0
  name                   = "${var.name}-stream-manager-lt"
  image_id               = aws_ami_from_instance.red5pro_sm_image[0].id
  instance_type          = var.stream_manager_instance_type
  key_name               = local.ssh_key_name
  update_default_version = true

  # Add IAM instance profile for Terraform operations
  iam_instance_profile {
    name = aws_iam_instance_profile.stream_manager_terraform_profile[0].name
  }

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # Enforce IMDSv2, disable IMDSv1
    http_put_response_hop_limit = 1          # No IMDSv2 token for containers on Docker bridge networks
  }

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.red5pro_sm_sg[0].id]
  }

  block_device_mappings {
    device_name = "/dev/sda1"

    ebs {
      volume_size = var.stream_manager_volume_size
      encrypted   = local.ebs_encrypted
    }
  }
  tag_specifications {
    resource_type = "instance"

    tags = merge({ "Name" = "${var.name}-stream-manager" }, var.tags, )
  }
  user_data = base64encode(<<-EOF
    #!/bin/bash
    HOSTNAME=$(hostname)
    INSTANCE_NUMBER=$(echo $HOSTNAME | sed 's/.*-//')
    # Append the R5AS_GROUP_INSTANCE_ID to the .env file
    echo "R5AS_GROUP_INSTANCE_ID=$INSTANCE_NUMBER" >> /usr/local/stream-manager/.env
    # Start SM2.0 service
    systemctl enable sm.service
    systemctl start sm.service
  EOF
  )
}

# AWS Stream Manager autoscaling - Placement group
resource "aws_placement_group" "red5pro_sm_pg" {
  count    = local.autoscale ? 1 : 0
  name     = "${var.name}-stream-manager-pg"
  strategy = "partition" # cluster
}

# AWS Stream Manager autoscaling - Autoscaling group
resource "aws_autoscaling_group" "red5pro_sm_ag" {
  count               = local.autoscale ? 1 : 0
  name                = "${var.name}-stream-manager-ag"
  desired_capacity    = var.stream_manager_autoscaling_desired_capacity
  max_size            = var.stream_manager_autoscaling_maximum_capacity
  min_size            = var.stream_manager_autoscaling_minimum_capacity
  placement_group     = aws_placement_group.red5pro_sm_pg[0].id
  vpc_zone_identifier = local.subnet_ids

  launch_template {
    id      = aws_launch_template.red5pro_sm_lt[0].id
    version = "$Latest"
  }

  lifecycle {
    ignore_changes = [
      target_group_arns,
    ]
  }

  depends_on = [null_resource.orphan_nodes_cleanup]
}

# AWS Stream Manager autoscaling - Target group
resource "aws_lb_target_group" "red5pro_sm_tg" {
  count       = local.autoscale ? 1 : 0
  name        = "${var.name}-sm-tg"
  target_type = "instance"
  port        = 80
  protocol    = "HTTP"
  vpc_id      = local.vpc_id

  health_check {
    path = "/as/v1/admin/healthz"
    port = 80
  }
}

# AWS Stream Manager autoscaling - SSL certificate
resource "aws_acm_certificate" "imported_cert" {
  count             = local.autoscale && var.https_ssl_certificate == "imported" ? 1 : 0
  certificate_body  = file(var.https_ssl_certificate_cert_path)
  private_key       = file(var.https_ssl_certificate_key_path)
  certificate_chain = file(var.https_ssl_certificate_fullchain_path)
}
data "aws_acm_certificate" "red5pro_sm_cert" {
  count    = local.autoscale && var.https_ssl_certificate == "existing" ? 1 : 0
  domain   = var.https_ssl_certificate_domain_name
  statuses = ["ISSUED"]
}

# AWS Stream Manager autoscaling - Aplication Load Balancer
resource "aws_lb" "red5pro_sm_lb" {
  count              = local.autoscale ? 1 : 0
  name               = "${var.name}-sm-lb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.red5pro_sm_sg[0].id]
  subnets            = local.subnet_ids

  enable_deletion_protection = false
  drop_invalid_header_fields = true

  tags = merge({ "Name" = "${var.name}-sm-lb" }, var.tags, )

  lifecycle {
    precondition {
      condition     = var.https_ssl_certificate != "letsencrypt"
      error_message = "ERROR! https_ssl_certificate=letsencrypt is not supported for type=autoscale - the AWS application load balancer only gets an HTTPS listener when https_ssl_certificate is imported or existing. The ACME challenge cannot reach Stream Manager through the load balancer."
    }
  }
}

# AWS Stream Manager autoscaling - LB HTTP listener
resource "aws_lb_listener" "red5pro_sm_http" {
  count             = local.autoscale ? 1 : 0
  load_balancer_arn = aws_lb.red5pro_sm_lb[0].arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type             = local.stream_manager_lb_https ? "redirect" : "forward"
    target_group_arn = local.stream_manager_lb_https ? null : aws_lb_target_group.red5pro_sm_tg[0].arn

    dynamic "redirect" {
      for_each = local.stream_manager_lb_https ? [1] : []
      content {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }

  # Redirect only to an existing HTTPS listener. On destroy it keeps HTTPS working until
  # the node group is deleted, see time_sleep.wait_for_delete_nodegroup.
  depends_on = [aws_lb_listener.red5pro_sm_https]
}

# AWS Stream Manager autoscaling - LB HTTPS listener
resource "aws_lb_listener" "red5pro_sm_https" {
  count             = local.stream_manager_lb_https ? 1 : 0
  load_balancer_arn = aws_lb.red5pro_sm_lb[0].arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06" # TLS 1.2 and 1.3 only
  certificate_arn   = var.https_ssl_certificate == "imported" ? aws_acm_certificate.imported_cert[0].arn : var.https_ssl_certificate == "existing" ? data.aws_acm_certificate.red5pro_sm_cert[0].arn : null
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.red5pro_sm_tg[0].arn
  }
}

# AWS Stream Manager autoscaling - Autoscaling attachment
resource "aws_autoscaling_attachment" "red5pro_sm_aa" {
  count                  = local.autoscale ? 1 : 0
  autoscaling_group_name = aws_autoscaling_group.red5pro_sm_ag[0].id
  lb_target_group_arn    = aws_lb_target_group.red5pro_sm_tg[0].arn
}


################################################################################
# Red5 Pro Autoscaling Node - Origin/Edge/Transcoders/Relay (AWS EC2 Instance)
################################################################################

# Node instance for AMI (AWS EC2)
resource "aws_instance" "red5pro_node" {
  count                  = local.cluster_or_autoscale && var.node_image_create ? 1 : 0
  ami                    = local.base_image_id
  instance_type          = var.node_image_instance_type
  key_name               = local.ssh_key_name
  subnet_id              = element(local.subnet_ids, 0)
  vpc_security_group_ids = [aws_security_group.red5pro_images_sg[0].id]
  iam_instance_profile   = local.ssm_instance_profile

  metadata_options {
    http_endpoint = "enabled"
    http_tokens   = "required" # Enforce IMDSv2, disable IMDSv1
  }

  root_block_device {
    volume_size = local.node_image_volume_size
    encrypted   = local.ebs_encrypted
  }

  connection {
    host        = self.public_ip
    type        = "ssh"
    user        = "ubuntu"
    private_key = local.ssh_private_key
    script_path = local.remote_exec_script_path
  }

  provisioner "file" {
    source      = "${abspath(path.module)}/red5pro-installer"
    destination = "/home/ubuntu"
  }

  provisioner "file" {
    source      = var.path_to_red5pro_build
    destination = "/home/ubuntu/red5pro-installer/${basename(var.path_to_red5pro_build)}"
  }

  provisioner "remote-exec" {
    inline = [
      "sudo cloud-init status --wait",
      "export LICENSE_KEY='${var.red5pro_license_key}'",
      "export NODE_API_ENABLE='${var.red5pro_api_enable}'",
      "export NODE_API_KEY='${var.red5pro_api_key}'",
      "export NODE_LANDING_PAGE_HIDE='${var.red5pro_landing_page_hide}'",
      "export NODE_WEB_PAGES_HIDE='${var.red5pro_web_pages_hide}'",
      "cd /home/ubuntu/red5pro-installer/",
      "sudo chmod +x /home/ubuntu/red5pro-installer/*.sh",
      # Rules for the ports of the node security group, baked into the node image
      "export NFT_ENABLE='${local.image_cis}'",
      "export NFT_ALLOWED_PORTS='${local.nft_ports_node}'",
      "export NFT_DOCKER='false'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_nftables.sh || exit 1",
      "export SSM_AGENT_ENABLE='${var.ssm_agent_enable}'",
      "export AWS_REGION='${var.aws_region}'",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_ssm_agent.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_install_server_basic.sh",
      "sudo -E /home/ubuntu/red5pro-installer/r5p_config_node.sh",
    ]
  }

  tags = merge({ "Name" = "${var.name}-node-image" }, var.tags, )

  lifecycle {
    ignore_changes = [ami]
    precondition {
      condition     = fileexists(var.path_to_red5pro_build) == true
      error_message = "ERROR! Value in variable path_to_red5pro_build must be a valid! Example: /home/ubuntu/terraform-aws-red5pro/red5pro-server-0.0.0.b0-release.zip"
    }
  }
}

################################################################################################
# Red5 Pro autoscaling nodes create images - Origin/Edge/Transcoders/Relay (AWS Custom Images)
################################################################################################

# node - Create image (AWS EC2 AMI)
resource "aws_ami_from_instance" "red5pro_node_image" {
  count              = local.cluster_or_autoscale && var.node_image_create ? 1 : 0
  name               = local.red5pro_node_image_name
  source_instance_id = aws_instance.red5pro_node[0].id
  depends_on         = [aws_instance.red5pro_node[0]]
  lifecycle {
    ignore_changes = [name, tags]
  }

  tags = merge({ "Name" = local.red5pro_node_image_name }, var.tags, )
}

################################################################################
# Stop instances which used for create images (AWS CLI)
################################################################################

# AWS Stream Manager autoscaling - Stop Stream Manager instance using aws cli
resource "null_resource" "stop_stream_manager" {
  count = local.autoscale ? 1 : 0
  provisioner "local-exec" {
    command = "aws ec2 stop-instances --instance-ids ${aws_instance.red5pro_sm[0].id} --region ${var.aws_region}"
  }
  depends_on = [aws_ami_from_instance.red5pro_sm_image[0]]
}

# Stop Node instance using aws cli
resource "null_resource" "stop_node" {
  count = local.cluster_or_autoscale && var.node_image_create ? 1 : 0
  provisioner "local-exec" {
    command = "aws ec2 stop-instances --instance-ids ${aws_instance.red5pro_node[0].id} --region ${var.aws_region}"
  }
  depends_on = [aws_ami_from_instance.red5pro_node_image[0]]
}

################################################################################
# Create/Delete node group (Stream Manager API)
################################################################################
resource "time_sleep" "wait_for_delete_nodegroup" {
  count = local.cluster_or_autoscale && var.node_group_create ? 1 : 0
  depends_on = [
    aws_instance.red5pro_sm[0],
    aws_instance.red5pro_kafka[0],
    aws_security_group.red5pro_node_sg[0],
    aws_vpc_security_group_egress_rule.red5pro_node_egress_ipv4[0],
    aws_security_group.red5pro_kafka_sg[0],
    aws_vpc_security_group_ingress_rule.red5pro_kafka_ingress_ipv4[0],
    aws_vpc_security_group_ingress_rule.red5pro_kafka_ingress_kafka,
    aws_vpc_security_group_egress_rule.red5pro_kafka_egress_ipv4[0],
    aws_security_group.red5pro_sm_sg[0],
    aws_vpc_security_group_ingress_rule.red5pro_sm_ingress_ipv4[0],
    aws_vpc_security_group_ingress_rule.red5pro_sm_ingress_ipv4[1],
    aws_vpc_security_group_ingress_rule.red5pro_sm_ingress_ipv4[2],
    aws_vpc_security_group_ingress_rule.red5pro_sm_ingress_kafka[0],
    aws_vpc_security_group_egress_rule.red5pro_sm_egress_ipv4[0],
    aws_internet_gateway.red5pro_igw[0],
    aws_route.red5pro_route[0],
    aws_route_table_association.red5pro_subnets_association[0],
    aws_route_table_association.red5pro_subnets_association[1],
    aws_autoscaling_group.red5pro_sm_ag[0],
    aws_autoscaling_attachment.red5pro_sm_aa[0],
    aws_lb_listener.red5pro_sm_http[0],
    aws_lb_listener.red5pro_sm_https[0],
    aws_eip_association.elastic_ip_association_sm[0],
    # Stream Manager needs its EC2 permissions until the nodes are terminated
    aws_iam_role_policy_attachment.stream_manager_terraform_policy_attachment[0],
  ]
  destroy_duration = "120s"
}

# Terminate nodes that are still running after Stream Manager is removed, because they
# would block the destroy of the network. The Stream Manager instance and autoscaling
# group depend on this resource, so on destroy it runs after them (Stream Manager can't
# launch nodes again) and before the security group, subnets and internet gateway.
resource "null_resource" "orphan_nodes_cleanup" {
  count = local.cluster_or_autoscale ? 1 : 0
  triggers = {
    AWS_REGION = var.aws_region
    NODE_SG_ID = aws_security_group.red5pro_node_sg[0].id
  }
  provisioner "local-exec" {
    when    = destroy
    command = "bash ${abspath(path.module)}/red5pro-installer/r5p_delete_orphan_nodes.sh '${self.triggers.AWS_REGION}' '${self.triggers.NODE_SG_ID}'"
  }

  depends_on = [
    aws_internet_gateway.red5pro_igw,
    aws_subnet.red5pro_subnets,
  ]
}

# Terraform skips the destroy provisioner of a tainted resource. If the node group
# creation failed (for example nodes not ready in time), null_resource.node_group is
# tainted and destroy would leave its nodes running. This resource has no create
# step that can fail, so its destroy provisioner always runs. It does nothing if the
# node group is already deleted, and can't block the destroy of a broken deployment.
resource "null_resource" "node_group_cleanup" {
  count = local.cluster_or_autoscale && var.node_group_create ? 1 : 0
  triggers = {
    SM_IP          = local.stream_manager_ip
    R5AS_AUTH_USER = var.stream_manager_auth_user
    R5AS_AUTH_PASS = var.stream_manager_auth_password
  }
  provisioner "local-exec" {
    when       = destroy
    on_failure = continue
    command    = "bash ${abspath(path.module)}/red5pro-installer/r5p_delete_node_group.sh '${self.triggers.SM_IP}' '${self.triggers.R5AS_AUTH_USER}' '${self.triggers.R5AS_AUTH_PASS}'"
  }

  depends_on = [time_sleep.wait_for_delete_nodegroup[0]]
}

resource "null_resource" "node_group" {
  count = local.cluster_or_autoscale && var.node_group_create ? 1 : 0
  triggers = {
    trigger_name   = "node-group-trigger"
    SM_IP          = "${local.stream_manager_ip}"
    R5AS_AUTH_USER = "${var.stream_manager_auth_user}"
    R5AS_AUTH_PASS = "${var.stream_manager_auth_password}"
  }
  provisioner "local-exec" {
    when    = create
    command = "bash ${abspath(path.module)}/red5pro-installer/r5p_create_node_group.sh"
    environment = {
      SM_IP                                          = local.stream_manager_ip
      NODE_GROUP_NAME                                = local.node_group_name
      R5AS_AUTH_USER                                 = var.stream_manager_auth_user
      R5AS_AUTH_PASS                                 = var.stream_manager_auth_password
      NODE_GROUP_CLOUD_PLATFORM                      = "AWS"
      NODE_GROUP_REGIONS                             = var.aws_region
      NODE_GROUP_ENVIRONMENT                         = var.name
      NODE_GROUP_VPC_NAME                            = local.vpc_name
      NODE_GROUP_SUBNET_NAME                         = local.node_group_subnet
      NODE_GROUP_SECURITY_GROUP_NAME                 = aws_security_group.red5pro_node_sg[0].name
      NODE_GROUP_IMAGE_NAME                          = aws_ami_from_instance.red5pro_node_image[0].name
      NODE_GROUP_ORIGINS_MIN                         = var.node_group_origins_min
      NODE_GROUP_ORIGINS_MAX                         = var.node_group_origins_max
      NODE_GROUP_ORIGIN_INSTANCE_TYPE                = var.node_group_origins_instance_type
      NODE_GROUP_ORIGIN_VOLUME_SIZE                  = var.node_group_origins_volume_size
      NODE_GROUP_EDGES_MIN                           = var.node_group_edges_min
      NODE_GROUP_EDGES_MAX                           = var.node_group_edges_max
      NODE_GROUP_EDGE_INSTANCE_TYPE                  = var.node_group_edges_instance_type
      NODE_GROUP_EDGE_VOLUME_SIZE                    = var.node_group_edges_volume_size
      NODE_GROUP_TRANSCODERS_MIN                     = var.node_group_transcoders_min
      NODE_GROUP_TRANSCODERS_MAX                     = var.node_group_transcoders_max
      NODE_GROUP_TRANSCODER_INSTANCE_TYPE            = var.node_group_transcoders_instance_type
      NODE_GROUP_TRANSCODER_VOLUME_SIZE              = var.node_group_transcoders_volume_size
      NODE_GROUP_RELAYS_MIN                          = var.node_group_relays_min
      NODE_GROUP_RELAYS_MAX                          = var.node_group_relays_max
      NODE_GROUP_RELAY_INSTANCE_TYPE                 = var.node_group_relays_instance_type
      NODE_GROUP_RELAY_VOLUME_SIZE                   = var.node_group_relays_volume_size
      NODE_GROUP_ROUND_TRIP_AUTH_ENABLE              = var.node_config_round_trip_auth.enable
      NODE_GROUP_ROUNT_TRIP_AUTH_TARGET_NODES        = join(",", var.node_config_round_trip_auth.target_nodes)
      NODE_GROUP_ROUND_TRIP_AUTH_HOST                = var.node_config_round_trip_auth.auth_host
      NODE_GROUP_ROUND_TRIP_AUTH_PORT                = var.node_config_round_trip_auth.auth_port
      NODE_GROUP_ROUND_TRIP_AUTH_PROTOCOL            = var.node_config_round_trip_auth.auth_protocol
      NODE_GROUP_ROUND_TRIP_AUTH_ENDPOINT_VALIDATE   = var.node_config_round_trip_auth.auth_endpoint_validate
      NODE_GROUP_ROUND_TRIP_AUTH_ENDPOINT_INVALIDATE = var.node_config_round_trip_auth.auth_endpoint_invalidate
      NODE_GROUP_WEBHOOK_ENABLE                      = var.node_config_webhooks.enable
      NODE_GROUP_WEBHOOK_TARGET_NODES                = join(",", var.node_config_webhooks.target_nodes)
      NODE_GROUP_WEBHOOK_ENDPOINT                    = var.node_config_webhooks.webhook_endpoint
      NODE_GROUP_SOCIAL_PUSHER_ENABLE                = var.node_config_social_pusher.enable
      NODE_GROUP_SOCIAL_PUSHER_TARGET_NODES          = join(",", var.node_config_social_pusher.target_nodes)
    }
  }
  provisioner "local-exec" {
    when    = destroy
    command = "bash ${abspath(path.module)}/red5pro-installer/r5p_delete_node_group.sh '${self.triggers.SM_IP}' '${self.triggers.R5AS_AUTH_USER}' '${self.triggers.R5AS_AUTH_PASS}'"
  }

  depends_on = [time_sleep.wait_for_delete_nodegroup[0], null_resource.node_group_cleanup[0]]

  lifecycle {
    precondition {
      condition     = var.node_image_create == true
      error_message = "ERROR! Node group creation requires the creation of a Node image for the node group. Please set the 'node_image_create' variable to 'true' and re-run the Terraform apply."
    }
    # A node volume can't be smaller than the node image. Without this check it fails only
    # when Stream Manager launches the node. Roles with min = 0 are not in the node group.
    precondition {
      condition = !local.image_cis || alltrue([
        var.node_group_origins_min == 0 || var.node_group_origins_volume_size >= local.node_image_volume_size,
        var.node_group_edges_min == 0 || var.node_group_edges_volume_size >= local.node_image_volume_size,
        var.node_group_transcoders_min == 0 || var.node_group_transcoders_volume_size >= local.node_image_volume_size,
        var.node_group_relays_min == 0 || var.node_group_relays_volume_size >= local.node_image_volume_size,
      ])
      error_message = "ERROR! With image_type = cis_ubuntu the node_group_*_volume_size values must be at least ${local.node_image_volume_size} GB, the size of the node image volume."
    }
  }
}
