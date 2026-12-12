# Autoscaling Stream Managers 2.0 with Autoscaling Nodes (autoscale) - [Example](https://github.com/red5pro/terraform-aws-red5pro/tree/master/examples/autoscale)

This example Terraform module automates the infrastructure provisioning of Autoscale Stream Managers 2.0 with Red5 Pro (SM2.0) Autoscaling node groups (origins, edges, transcoders, relays) in AWS.

**`stream_manager_public_hostname`:** Set this to the DNS name clients use for Stream Manager (e.g. `sm.example.com`). It sets Traefik’s host, the admin UI API base, and outputs such as `stream_manager_url_https`. Use a concrete FQDN, not a wildcard. Point DNS at the load balancer hostname from outputs. TLS is terminated on the load balancer, so only `imported` and `existing` are supported here - `letsencrypt` is rejected by a precondition. With `existing`, `https_ssl_certificate_domain_name` is the domain used to look up the certificate in ACM and may be a wildcard.

## Terraform Deployed Resources (autoscale)

- VPC
- Public Subnet
- Internet Gateway
- Route Table
- Security Groups:
  - Stream Manager 2.0
  - Kafka
  - Red5 Pro (SM2.0) Autoscaling Nodes
- SSH key pair (use existing or create a new one)
- Standalone Kafka instance
- Stream Manager 2.0 instance image
- Instance pool for Stream Manager 2.0 instances
- Autoscaling configuration for Stream Manager 2.0 instances
- Application Load Balancer for Stream Manager 2.0 instances
- SSL certificate for Application Load Balancer. Options:
  - `none` - Load Balancer without HTTPS and SSL certificate. Only HTTP on port `80`
  - `imported` - Load Balancer with HTTPS and imported SSL certificate to the AWS Certificate Manager. HTTPS on port `443` (TLS 1.2 and 1.3), HTTP on port `80` redirects to HTTPS
  - `existing` - Load Balancer with HTTPS and existing SSL certificate in the AWS Certificate Manager. HTTPS on port `443` (TLS 1.2 and 1.3), HTTP on port `80` redirects to HTTPS
- Red5 Pro (SM2.0) Node instance image (origins, edges, transcoders, relays)
- Red5 Pro (SM2.0) Autoscaling Node group (origins, edges, transcoders, relays)

> Note: For autoscale deployments, this module also deploys an AWS IAM Role and IAM Policy. The role is attached to the initial Stream Manager instance and included in the Launch Template for autoscaled Stream Managers via an instance profile. This allows Terraform operations to run using IAM role credentials inside the Stream Manager containers, eliminating static access keys.

## Example main.tf (autoscale)

```yaml
provider "aws" {
  region = "us-east-1" # AWS region
}

module "red5pro" {
  source                = "../../"
  type                  = "autoscale"                             # Deployment type: standalone, cluster, autoscale
  name                  = "red5pro-auto"                          # Name to be used on all the resources as identifier
  path_to_red5pro_build = "./red5pro-server-0.0.0.b0-release.zip" # Absolute path or relative path to Red5 Pro server ZIP file
  ubuntu_version        = "22.04"                                 # Ubuntu version for Red5 Pro servers

  # AWS authetification variables it use for Stream Manager autoscaling configuration
  aws_region = "us-east-1" # AWS region 

  # SSH key configuration
  ssh_key_use_existing              = false                                               # Use existing SSH key pair or create a new one. true = use existing, false = create new SSH key pair
  ssh_key_name_existing             = "example_key"                                       # SSH key name existing in AWS
  ssh_key_private_key_path_existing = "/PATH/TO/EXISTING/SSH/PRIVATE/KEY/example_key.pem" # SSH private key path existing in local machine

  # VPC configuration
  vpc_use_existing        = false                             # true - use existing VPC and subnets, false - create new VPC and subnets automatically
  vpc_id_existing         = "vpc-12345"                       # VPC ID for existing VPC
  vpc_subnet_ids_existing = ["subnet-12345", "subnet-67890"] # Public subnet IDs of the existing VPC, minimum 2 in different availability zones. Empty list - use all subnets of the existing VPC

  # Kafka standalone instance configuration
  kafka_standalone_instance_type = "m5.xlarge" # Instance type for Kafka standalone instance
  kafka_standalone_volume_size   = 16          # Volume size in GB for Kafka standalone instance

  # Stream Manager configuration 
  stream_manager_instance_type                = "m5.xlarge"                # Instance type for Stream Manager
  stream_manager_volume_size                  = 16                         # Volume size for Stream Manager
  stream_manager_autoscaling_desired_capacity = 1                          # Desired capacity for Stream Manager autoscaling group
  stream_manager_autoscaling_minimum_capacity = 1                          # Minimum capacity for Stream Manager autoscaling group
  stream_manager_autoscaling_maximum_capacity = 2                          # Maximum capacity for Stream Manager autoscaling group
  stream_manager_auth_user                    = "example_user"             # Stream Manager 2.0 authentication user name
  stream_manager_auth_password                = "example_password"         # Stream Manager 2.0 authentication password
  stream_manager_proxy_user                   = "example_proxy_user"       # Stream Manager 2.0 proxy user name
  stream_manager_proxy_password               = "example_proxy_password"   # Stream Manager 2.0 proxy password
  stream_manager_spatial_user                 = "example_spatial_user"     # Stream Manager 2.0 spatial user name
  stream_manager_spatial_password             = "example_spatial_password" # Stream Manager 2.0 spatial password
  stream_manager_intent_user                  = "intent_admin"             # Stream Manager 2.0 intent API user name
  stream_manager_intent_password              = ""                         # Stream Manager 2.0 intent API password (generated when empty)
  stream_manager_version                      = "latest"                   # Stream Manager 2.0 docker images version (latest, 14.1.0, 14.1.1, etc.) - https://hub.docker.com/r/red5pro/as-admin/tags
  stream_manager_admin_ui_enable              = true                       # true - run the Stream Manager 2.0 admin UI, false - its pages return 404
  stream_manager_debug_ui_enable              = true                       # true - run the Stream Manager 2.0 debug UI, which serves the root path, false - the root path returns 404
  stream_manager_testbed_enable               = true                       # true - run the Stream Manager 2.0 testbed, false - its pages return 404
  stream_manager_swagger_enable               = true                       # true - serve the Swagger UI and the OpenAPI docs, false - turn them off
  stream_manager_dashboard_enable             = true                       # true - serve the Traefik dashboard (it has no login), false - it returns 404
  stream_manager_public_hostname             = "sm.example.com"           # Required: FQDN for Traefik / admin UI / HTTPS URLs; point DNS at load balancer DNS name from outputs

  # Stream Manager 2.0 Load Balancer HTTPS (SSL) certificate configuration
  https_ssl_certificate             = "existing"            # existing - use a certificate from AWS ACM, imported - import a local certificate to AWS ACM, none - HTTP only (not recommended)
  https_ssl_certificate_domain_name = "red5pro.example.com" # Domain used to look up the certificate in AWS ACM (may be *.example.com); must cover stream_manager_public_hostname

  # Example of imported HTTPS/SSL certificate configuration - please uncomment, provide your certificate and key paths and remove the existing certificate configuration above
  # https_ssl_certificate                = "imported"            # Import local HTTPS/SSL certificate to AWS ACM
  # https_ssl_certificate_cert_path      = "./cert.pem"          # Path to cert file
  # https_ssl_certificate_key_path       = "./privkey.pem"       # Path to privkey file
  # https_ssl_certificate_fullchain_path = "./fullchain.pem"     # Path to full chain file

  # Red5 Pro general configuration
  red5pro_license_key = "1111-2222-3333-4444" # Red5 Pro license key (https://account.red5.net/login)
  red5pro_api_enable  = true                  # true - enable Red5 Pro server API, false - disable Red5 Pro server API (https://www.red5.net/docs/development/api/overview/)
  red5pro_api_key     = "example_key"         # Red5 Pro server API key (https://www.red5.net/docs/development/api/overview/)

  # Red5 Pro autoscaling Node image configuration
  node_image_create        = true        # Default: true for Autoscaling and Cluster, true - create new Node image, false - not create new Node image
  node_image_instance_type = "t3.medium" # Instance type for Node image

  # Extra configuration for Red5 Pro autoscaling nodes
  # Webhooks configuration - (Optional) https://www.red5.net/docs/special/webhooks/overview/
  node_config_webhooks = {
    enable           = false,
    target_nodes     = ["origin", "edge", "transcoder"],
    webhook_endpoint = "https://test.webhook.app/api/v1/broadcast/webhook"
  }
  # Round trip authentication configuration - (Optional) https://www.red5.net/docs/special/authplugin/simple-auth/
  node_config_round_trip_auth = {
    enable                   = false,
    target_nodes             = ["origin", "edge", "transcoder"],
    auth_host                = "round-trip-auth.example.com",
    auth_port                = 443,
    auth_protocol            = "https://",
    auth_endpoint_validate   = "/validateCredentials",
    auth_endpoint_invalidate = "/invalidateCredentials"
  }
  # Social Pusher configuration - (Optional) https://www.red5.net/docs/development/social-media-plugin/rest-api/
  node_config_social_pusher = {
    enable       = false,
    target_nodes = ["origin", "edge", "transcoder"],
  }

  # Red5 Pro autoscaling Node group
  node_group_create                    = true        # Linux or Mac OS only. true - create new Node group, false - not create new Node group
  node_group_origins_min               = 1           # Number of minimum Origins
  node_group_origins_max               = 20          # Number of maximum Origins
  node_group_origins_instance_type     = "t3.medium" # Instance type for Origins
  node_group_origins_volume_size       = 16          # Volume size for Origins
  node_group_edges_min                 = 1           # Number of minimum Edges
  node_group_edges_max                 = 20          # Number of maximum Edges
  node_group_edges_instance_type       = "t3.medium" # Instance type for Edges
  node_group_edges_volume_size         = 16          # Volume size for Edges
  node_group_transcoders_min           = 0           # Number of minimum Transcoders
  node_group_transcoders_max           = 20          # Number of maximum Transcoders
  node_group_transcoders_instance_type = "t3.medium" # Instance type for Transcoders
  node_group_transcoders_volume_size   = 16          # Volume size for Transcoders
  node_group_relays_min                = 0           # Number of minimum Relays
  node_group_relays_max                = 20          # Number of maximum Relays
  node_group_relays_instance_type      = "t3.medium" # Instance type for Relays
  node_group_relays_volume_size        = 16          # Volume size for Relays

  ebs_encrypted          = false # Encrypt the root volumes of all instances and images. Set it before the first deployment, changing it later replaces the instances
  red5pro_web_pages_hide = false # true - remove the test and demo webapps and all web pages of the root and live webapps, the root path returns 404

  # Red5 Pro tags configuration - it will be added to all Red5 Pro resources
  tags = {
    Terraform   = "true"
    Environment = "dev"
    Project     = "red5pro"
  }
}

output "module_output" {
  value = module.red5pro
}
```
