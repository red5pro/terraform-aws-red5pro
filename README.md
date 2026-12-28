# Terraform Module for Deploying Red5 Pro Amazon Cloud Infrastructure (AWS) - Stream Manager 2.0

[Red5 Pro](https://www.red5.net/) is a real-time video streaming server plaform known for its low-latency streaming capabilities, making it ideal for interactive applications like online gaming, streaming events and video conferencing etc.

This is a reusable Terraform module that provisions infrastructure on [Amazon Cloud Infrastructure (AWS)](https://aws.amazon.com/console/).

## Preparation

### Install Terraform

- Visit the [Terraform download page](https://developer.hashicorp.com/terraform/downloads) and ensure you get version 1.7.5 or higher.
- Download the suitable version for your operating system.
- Extract the compressed file and copy the Terraform binary to a location within your system's PATH.
- Configure PATH for **Linux/macOS**:
  - Open a terminal and type the following command:

    ```sh
    sudo mv /path/to/terraform /usr/local/bin
    ```

- Configure PATH for **Windows**:
  - Click 'Start', search for 'Control Panel', and open it.
  - Navigate to `System > Advanced System Settings > Environment Variables`.
  - Under System variables, find 'PATH' and click 'Edit'.
  - Click 'New' and paste the directory location where you extracted the terraform.exe file.
  - Confirm changes by clicking 'OK' and close all open windows.
  - Open a new terminal and verify that Terraform has been successfully installed.

  ```sh
  terraform --version
  ```

### Install jq

- Install **jq** (Linux or Mac OS only) [Download](https://jqlang.github.io/jq/download/)
  - Linux: `apt install jq`
  - MacOS: `brew install jq`
  > It is used in bash scripts to create/delete Stream Manager node group using API

### Install bc

- Install **bc** (Linux or Mac OS only) [Download](https://www.gnu.org/software/bc/)
  - Linux: `apt install bc`
  - MacOS: `brew install bc`
  > It is used in bash scripts to create/delete Stream Manager node group using API

### Red5 Pro artifacts

- Download Red5 Pro server build in your [Red5 Pro Account](https://account.red5.net/downloads). Example: `red5pro-server-0.0.0.b0-release.zip`
- Get Red5 Pro License key in your [Red5 Pro Account](https://account.red5.net/downloads). Example: `1111-2222-3333-4444`

### Install Amazon Cloud Infrastructure (AWS) CLI

- [Installing the CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)

> Install the AWS CLI on the same machine/instance where you run this Terraform module and ensure it is configured:
> - If running on AWS EC2 with an IAM instance profile, no explicit credentials are required (the CLI and providers will use the instance role automatically).
> - If running outside AWS or without an instance profile, configure a profile:
>   - `aws configure --profile myprofile`
>   - Then set `AWS_PROFILE=myprofile` (or pass `profile` in your provider if using examples).

### Prepare AWS account

- Preferred: Use IAM roles (instance profile for EC2, task role for ECS) for all Terraform and runtime operations. This module supports running entirely with instance profiles and does not require static access keys when executed on AWS.

- If static AWS access keys must be used, they must comply with the following requirements (per AWS security guidance):
  - Must only be used by humans to access AWS services and stored securely.
  - If used by a service, ALL of the conditions below must be met:
    - Not feasible to use EC2 instance role, ECS task role, or a similar mechanism.
    - Keys must be rotated at least weekly.
    - IAM policies must be tightly scoped to the minimum required permissions.
    - Access must be restricted by source IPs (deny all except Partner-approved IP addresses).
  - We strongly recommend migrating to IAM roles wherever possible to remove static credentials.

- Minimum AWS permissions this module may require (depending on selected features):
  - VPC, Subnets, Route Tables, Internet Gateways
  - EC2 Instances, AMIs, Security Groups, Key Pairs, EBS Volumes/Snapshots, Placement Groups
  - IAM to create and attach Role/Policy for Stream Manager (instance profile), and the SSM instance profile with `ssm_agent_enable`
  - Autoscaling (if autoscale features are enabled)
  - Elastic Load Balancing and ACM (if HTTPS/ALB is enabled)
  - Route53 (if DNS automation is enabled)

## Base image, CIS hardening, SSM agent and landing page

### Base image (`image_type`, `image_id`)

All instances (standalone server, Stream Manager, Kafka, RabbitMQ and the node image instance) use the same base image:

- `image_type = "ubuntu"` (default) - the newest Canonical Ubuntu image for `ubuntu_version`.
- `image_type = "cis_ubuntu"` - the newest **CIS Hardened Image Level 1 on Ubuntu Linux Server 22.04 LTS** from the AWS Marketplace, matched by `image_cis_name_filter`. The AWS account must be subscribed to the Marketplace product before deployment, see [AWS Marketplace subscription](#aws-marketplace-subscription-cis_ubuntu).
- `image_id = "ami-..."` - use this AMI instead of the lookup, for example to pin a tested CIS image version. `image_type` still selects the host configuration, so set `image_type = "cis_ubuntu"` together with a CIS `image_id`.

The resolved AMI is in the `base_image_id` output. Existing instances are not replaced when a newer image is published (`ignore_changes = [ami]`).

The autoscaling node image (cluster, autoscale) and the Stream Manager image (autoscale) are built from the selected base image, so the nodes and Stream Managers launched by autoscaling run on it too.

### AWS Marketplace subscription (`cis_ubuntu`)

The CIS Hardened Image is a paid AWS Marketplace product. Subscribe the AWS account once, before the first deployment with `image_type = "cis_ubuntu"` (or a CIS `image_id`). Without a subscription, `terraform plan` succeeds but `terraform apply` fails when the first instance is created:

```text
Error: creating EC2 Instance: ... api error OptInRequired: In order to use this AWS Marketplace product
you need to accept terms and subscribe. To do so please visit https://aws.amazon.com/marketplace/pp?sku=...
```

To subscribe:

1. Sign in to the AWS console of the account you deploy to, as a user allowed to manage Marketplace subscriptions (`aws-marketplace:Subscribe`, `aws-marketplace:ViewSubscriptions`, `aws-marketplace:Unsubscribe`, or the `AWSMarketplaceManageSubscriptions` managed policy). This is usually an account administrator.
2. Open the product page: the link in the error above, or search the AWS Marketplace for **CIS Hardened Image Level 1 on Ubuntu Linux Server 22.04 LTS**. Check the product title and the hourly software price.
3. Select **View purchase options** (or **Continue to Subscribe**), then **Accept terms** (or **Subscribe**).
4. Wait until the subscription is active, usually 1-5 minutes. AWS sends a confirmation email, and the product is listed under **AWS Marketplace > Manage subscriptions**. Do not use **Continue to Configuration** or **Launch**: Terraform launches the instances.
5. Run `terraform apply` again with the same variables. It continues from where it stopped.

If the subscribe button is disabled, the AWS Organization may use a Private Marketplace: an administrator must first approve the product there.

If `OptInRequired` still appears after the subscription is active, the image found by `image_cis_name_filter` belongs to a different Marketplace listing than the one you subscribed to. Check which image the deployment uses:

```bash
aws ec2 describe-images --image-ids $(terraform output -raw base_image_id) \
  --query 'Images[0].[Name,ProductCodes[0].ProductCodeId]' --output text
```

Then subscribe to that listing, or set `image_id` to an AMI of the subscribed product.

To stop the charges after testing, terminate the instances, then cancel the subscription in **AWS Marketplace > Manage subscriptions > Actions > Cancel subscription**. After cancelling, the node and Stream Manager images built from the CIS image can no longer launch instances.

**Cost:** the Marketplace product adds an hourly software fee on top of the EC2 price. AMIs created from a Marketplace image keep its product code, so the fee also applies to the node image instance, the Stream Manager image (autoscale), and every node and Stream Manager launched by autoscaling.

### Volume sizes on CIS images

The CIS image needs a root volume of at least 15 GB. With `image_type = "cis_ubuntu"` the node image instance uses at least 16 GB, even if `node_image_volume_size` is smaller (default 8). Set all other volume sizes, including `node_group_*_volume_size`, to 16 GB or more (the defaults already are). A smaller volume fails with `InvalidBlockDeviceMapping`. For the node group, `terraform plan` already fails if a `node_group_*_volume_size` in use is smaller than the node image volume.

### Host firewall on CIS images (nftables)

The CIS image runs nftables with a default drop policy. With `image_type = "cis_ubuntu"`, `r5p_config_nftables.sh` opens the ports of each instance's security group in the host firewall:

| Instance | Ports |
|---|---|
| Standalone | `nftables_red5pro_ports`, plus `security_group_standalone_ingress` |
| Stream Manager | `security_group_stream_manager_ingress`, plus `security_group_stream_proxy_ingress` with `stream_proxy_enable`, and Kafka `9092` if Kafka runs on the Stream Manager |
| Node image (all autoscaling nodes) | `nftables_red5pro_ports`, plus `security_group_node_ingress` |
| Kafka | `security_group_kafka_ingress` and Kafka `9092` |
| RabbitMQ | `security_group_rabbitmq_ingress`, AMQP `5672` and the cluster ports with `rabbitmq_mode = "cluster"` |

`nftables_red5pro_ports` holds the default Red5 Pro ports: TCP 80, 443, 1935 (RTMP), 3478 (TURN/STUN), 5080, 8554 (RTSP) and UDP 3478, 40000-65535 (WebRTC). Override it to change them. Format: `protocol:port` or `protocol:from-to`.

Source CIDRs are enforced by the security group only. The rules are written to `/etc/nftables.d/red5pro.nft` and included from `/etc/nftables.conf`, so they survive reboots and are part of the node image. On Docker hosts (Stream Manager, RabbitMQ) the Docker bridge networks are also accepted in the `forward` chain and `net.ipv4.ip_forward = 1` is set, which Docker requires and the CIS benchmark disables.

### AWS SSM agent (`ssm_agent_enable`)

With `ssm_agent_enable = true` the SSM agent is installed and started on every instance, and the `AmazonSSMManagedInstanceCore` policy is attached:

- Stream Manager: to its existing role.
- Standalone, Kafka, RabbitMQ and node image instances: to a new `<name>-ssm-profile` instance profile, or set `ssm_iam_instance_profile_existing` to use your own.

Autoscaling nodes launched by the Stream Manager have the agent from the node image, but their instance profile is set by the Stream Manager, not by this module.

Set `ssm_agent_enable` before the first deployment. Enabling it later attaches the IAM permissions to the existing instances, but does not install the agent, because the install scripts only run when an instance is created. On existing instances, install the agent manually or recreate them.

### Default landing page (`red5pro_landing_page_hide`)

With `red5pro_landing_page_hide = true` the default Red5 Pro landing page (`webapps/root/index.jsp` or `index.html`) is replaced by an empty HTML page on the standalone server and the node image. The `root` webapp stays in place, other features use its configuration. The original page is kept in `/usr/local/red5pro/landing-page-backup/`.

### Hide the web pages

By default all pages stay available. These variables apply when the servers are deployed. Changing them later does not change existing instances.

**Red5 Pro server (`red5pro_web_pages_hide`).** With `true`, on the standalone server and the node image:

- These webapps are removed: `webrtcexamples`, `moqexamples`, `videobandwidth`, `testintegration`, `inspector` and all `truetime` webapps.
- In the `root` and `live` webapps only `WEB-INF` (and `live/streams`) stays. The landing page, the admin console and the testbed pages return 404, so `red5pro_landing_page_hide` is not needed.
- Streaming, the Red5 Pro API and recordings keep working.

`standalone_red5pro_inspector_enable = true` can't be combined with it. `standalone_red5pro_brew_mixer_enable = true` still adds the `brewmixer` webapp with its pages.

**Stream Manager.** Set these to `false` to hide all its web pages. The Stream Manager API keeps working:

| Variable | What `false` turns off |
|---|---|
| `stream_manager_admin_ui_enable` | Admin UI (`/as-admin-ui`) |
| `stream_manager_debug_ui_enable` | Debug UI, which serves the root path. The root path then returns 404 |
| `stream_manager_testbed_enable` | Testbed (`/red5`) |
| `stream_manager_swagger_enable` | Swagger UI (`/swagger-ui`) and the OpenAPI docs of the API (`/as/v1/*/v3/api-docs`) |
| `stream_manager_dashboard_enable` | Traefik dashboard (`/dashboard`) and Traefik API (`/api`), which have no login |

## Security defaults

- **Instance metadata:** all instances created by this module require IMDSv2.
- **Kafka:** port `9092` is open only for the security groups of the nodes and, with a standalone Kafka instance, the Stream Managers. Other clients need their own rule in `security_group_kafka_ingress` (standalone Kafka) or `security_group_stream_manager_ingress` (Kafka on the Stream Manager).
- **Load balancer (autoscale):** with `https_ssl_certificate` set to `imported` or `existing`, HTTP redirects to HTTPS and only TLS 1.2 and 1.3 are accepted. Headers with invalid names are dropped; valid characters are letters, digits and hyphens, so a header name with an underscore is dropped too.
- **Cloud storage (standalone):** `standalone_red5pro_cloudstorage_aws_bucket_acl_policy` is `private` by default.
- **Volume encryption:** `ebs_encrypted = true` encrypts the root volumes of all instances and the images made from them, including the autoscaling Stream Managers. Stream Manager 2.0 encrypts the volumes of the autoscaling nodes itself, with both values. `ebs_encrypted` uses the default EBS KMS key of the AWS account. If that is a customer managed key, its key policy must allow the Stream Manager role and, for autoscale, the `AWSServiceRoleForAutoScaling` role to use it. With `false` (default) the account setting "EBS encryption by default" applies.

> **WARNING:** set `ebs_encrypted` before the first deployment. Changing it later replaces the instances, and all data on their volumes is lost, including Kafka and local recordings. Don't change it on a running `cluster` or `autoscale` deployment: the new Stream Manager, Kafka and RabbitMQ instances would not be configured, because their install steps only run on the first deployment. Run `terraform destroy`, change the value and deploy again.

### Upgrading from 2.6.0 or older

The first `terraform apply` changes existing deployments in place, no instance is replaced by these changes. Check before you upgrade:

- **Kafka `9092` is closed for the internet.** Custom `security_group_*_ingress` lists are not changed, remove a `9092` rule for `0.0.0.0/0` from them yourself. Nodes that don't use the `<name>-node-sg` security group (for example, a node group created manually with another group) need their own rule.
- **Autoscale: HTTP clients are redirected (301).** Many HTTP clients turn a redirected `POST` into a `GET`, so API clients must use `https://` directly. Clients that only support TLS 1.0 or 1.1 can't connect anymore. Terraform can show the warning `Invalid Attribute Combination` for `aws_lb_listener.red5pro_sm_http` during this one apply, it can be ignored.
- **Standalone: new recordings in S3 are private** on servers deployed with the new default. To keep public recordings, set `standalone_red5pro_cloudstorage_aws_bucket_acl_policy = "public-read"`. Servers that already exist keep their setting.
- **Software that still uses IMDSv1** on the standalone, Kafka or RabbitMQ instances (for example, your own scripts or old AWS SDKs) must be updated to IMDSv2.

## Destroying a cluster or autoscale deployment

The autoscaling nodes (origins, edges, transcoders, relays) are created by Stream Manager, so they are not in the Terraform state. `terraform destroy` removes them in this order:

1. Stream Manager deletes the node groups and terminates their nodes.
2. Stream Manager itself is removed.
3. `r5p_delete_orphan_nodes.sh` uses the AWS CLI to find nodes that are still running, terminates them and waits. It only terminates instances in the `<name>-node-sg` security group that are named like a node (`<node group>-<region>-<role>-<node ID>`). Other instances in this security group are reported, not terminated.
4. The security groups, subnets and VPC are removed.

The AWS CLI must use the same AWS account as Terraform, with the permissions `ec2:DescribeSecurityGroups`, `ec2:DescribeInstances` and `ec2:TerminateInstances`, and the credentials must stay valid until the destroy finishes. If the AWS CLI can't be used, the check is skipped with a warning. If `terraform destroy` then fails with `DependencyViolation`, terminate the nodes in the AWS console and run it again.

Deployments created with an older module version need one `terraform apply` with the new version before the check is active.

## This module supports three variants of Red5 Pro deployments

- **standalone** - Standalone Red5 Pro server
- **cluster** - Stream Manager 2.0 cluster with autoscaling nodes
- **autoscale** - Autoscaling Stream Managers 2.0 with autoscaling nodes

### Standalone Red5 Pro server (standalone) - [Example](https://github.com/red5pro/terraform-aws-red5pro/tree/master/examples/standalone)

In the following example, Terraform module will automates the infrastructure provisioning of the [Red5 Pro standalone server](https://www.red5.net/docs/installation/).

**`stream_manager_public_hostname`** is only for **cluster** and **autoscale** deployments. Standalone uses **`https_ssl_certificate_domain_name`** when TLS is enabled.

#### Terraform Deployed Resources (standalone)

- VPC
- Public subnet
- Internet getaway
- Route table
- Security list
- Security group for Standalone Red5 Pro server
- SSH key pair (use existing or create a new one)
- IAM role and instance profile for the AWS SSM agent (only with `ssm_agent_enable = true` and empty `ssm_iam_instance_profile_existing`)
- Standalone Red5 Pro server instance
- SSL certificate for Standalone Red5 Pro server instance. Options:
  - `none` - Red5 Pro server without HTTPS and SSL certificate. Only HTTP on port `5080`
  - `letsencrypt` - Red5 Pro server with HTTPS and SSL certificate obtained by Let's Encrypt. HTTP on port `5080`, HTTPS on port `443`
  - `imported` - Red5 Pro server with HTTPS and imported SSL certificate. HTTP on port `5080`, HTTPS on port `443`

#### Example main.tf (standalone)

```yaml
provider "aws" {
  region     = "us-east-1" # AWS region
  access_key = ""          # AWS IAM Access key
  secret_key = ""          # AWS IAM Secret key
}

module "red5pro" {
  source = "red5pro/red5pro/aws"
  type   = "standalone"         # Deployment type: standalone, cluster, autoscale
  name   = "red5pro-standalone" # Name to be used on all the resources as identifier

  ubuntu_version        = "22.04"                                 # Ubuntu version for Red5 Pro servers
  path_to_red5pro_build = "./red5pro-server-0.0.0.b0-release.zip" # Absolute path or relative path to Red5 Pro server ZIP file

  # SSH key configuration
  ssh_key_use_existing              = false                                               # Use existing SSH key pair or create a new one. true = use existing, false = create new SSH key pair
  ssh_key_name_existing             = "example_key"                                       # SSH key name existing in AWS
  ssh_key_private_key_path_existing = "/PATH/TO/EXISTING/SSH/PRIVATE/KEY/example_key.pem" # SSH private key path existing in local machine

  # VPC configuration
  vpc_use_existing        = false            # true - use existing VPC and subnets, false - create new VPC and subnets automatically
  vpc_id_existing         = "vpc-12345"      # VPC ID for existing VPC
  vpc_subnet_ids_existing = ["subnet-12345"] # Public subnet IDs of the existing VPC, minimum 1. Empty list - use all subnets of the existing VPC

  # Elastic IP configuration
  standalone_elastic_ip_use_existing = false     # true - use existing elastic IP, false - create new elastic IP automatically
  standalone_elastic_ip_existing     = "1.2.3.4" # Existing Elastic IP

  # Standalone Red5 Pro server HTTPS (SSL) certificate configuration
  https_ssl_certificate = "none" # none - do not use HTTPS/SSL certificate, letsencrypt - create new Let's Encrypt HTTPS/SSL certificate, imported - use existing HTTPS/SSL certificate

  # Example of Let's Encrypt HTTPS/SSL certificate configuration - please uncomment and provide your domain name and email
  # https_ssl_certificate             = "letsencrypt"
  # https_ssl_certificate_domain_name = "red5pro.example.com" # FQDN on the certificate and in browser HTTPS URLs for this server
  # https_ssl_certificate_email       = "email@example.com"   # Replace with your email

  # Example of imported HTTPS/SSL certificate configuration - please uncomment and provide your domain name, certificate and key paths
  # https_ssl_certificate             = "imported"
  # https_ssl_certificate_domain_name = "red5pro.example.com"             # FQDN on the certificate and in browser HTTPS URLs for this server
  # https_ssl_certificate_cert_path   = "/PATH/TO/SSL/CERT/fullchain.pem" # Path to cert file or full chain file
  # https_ssl_certificate_key_path    = "/PATH/TO/SSL/KEY/privkey.pem"    # Path to privkey file

  # Standalone Red5 Pro server EC2 instance configuration
  standalone_instance_type = "t3.medium" # Instance type for Red5 Pro server. Example: t3.medium, c5.large, c5.xlarge, c5.2xlarge, c5.4xlarge
  standalone_volume_size   = 16          # Volume size for Red5 Pro server

  # Red5Pro general configuration
  red5pro_license_key = "1111-2222-3333-4444" # Red5 Pro license key (https://account.red5.net/login)
  red5pro_api_enable  = true                  # true - enable Red5 Pro server API, false - disable Red5 Pro server API (https://www.red5.net/docs/development/api/overview/)
  red5pro_api_key     = "example_key"         # Red5 Pro server API key (https://www.red5.net/docs/development/api/overview/)

  # Standalone Red5pro Server Configuration
  standalone_red5pro_inspector_enable                    = false                                     # true - enable Red5 Pro server inspector, false - disable Red5 Pro server inspector (https://www.red5.net/docs/troubleshooting/inspector/overview/)
  standalone_red5pro_restreamer_enable                   = false                                     # true - enable Red5 Pro server restreamer, false - disable Red5 Pro server restreamer (https://www.red5.net/docs/special/restreamer/overview/)
  standalone_red5pro_socialpusher_enable                 = false                                     # true - enable Red5 Pro server socialpusher, false - disable Red5 Pro server socialpusher (https://www.red5.net/docs/special/social-media-plugin/overview/)
  standalone_red5pro_suppressor_enable                   = false                                     # true - enable Red5 Pro server suppressor, false - disable Red5 Pro server suppressor
  standalone_red5pro_hls_enable                          = false                                     # true - enable Red5 Pro server HLS, false - disable Red5 Pro server HLS (https://www.red5.net/docs/protocols/hls-plugin/hls-vod/)
  standalone_red5pro_hls_output_format                   = "TS"                                      # HLS output format. Options: TS, FMP4, SMP4
  standalone_red5pro_hls_dvr_playlist                    = "false"                                   # HLS DVR playlist. Options: true, false
  standalone_red5pro_webhooks_enable                     = false                                     # true - enable Red5 Pro server webhooks, false - disable Red5 Pro server webhooks (https://www.red5.net/docs/special/webhooks/overview/)
  standalone_red5pro_webhooks_endpoint                   = "https://example.com/red5/status"         # Red5 Pro server webhooks endpoint
  standalone_red5pro_round_trip_auth_enable              = false                                     # true - enable Red5 Pro server round trip authentication, false - disable Red5 Pro server round trip authentication (https://www.red5.net/docs/special/round-trip-auth/overview/)
  standalone_red5pro_round_trip_auth_host                = "round-trip-auth.example.com"             # Round trip authentication server host
  standalone_red5pro_round_trip_auth_port                = 3000                                      # Round trip authentication server port
  standalone_red5pro_round_trip_auth_protocol            = "http"                                    # Round trip authentication server protocol
  standalone_red5pro_round_trip_auth_endpoint_validate   = "/validateCredentials"                    # Round trip authentication server endpoint for validate
  standalone_red5pro_round_trip_auth_endpoint_invalidate = "/invalidateCredentials"                  # Round trip authentication server endpoint for invalidate
  standalone_red5pro_cloudstorage_enable                 = false                                     # true - enable Red5 Pro server cloud storage, false - disable Red5 Pro server cloud storage (https://www.red5.net/docs/special/cloudstorage-plugin/aws-s3-cloud-storage/)
  standalone_red5pro_cloudstorage_aws_access_key         = ""                                        # AWS access key for Red5 Pro cloud storage (S3 Bucket)
  standalone_red5pro_cloudstorage_aws_secret_key         = ""                                        # AWS secret key for Red5 Pro cloud storage (S3 Bucket)
  standalone_red5pro_cloudstorage_aws_bucket_name        = "s3-bucket-example-name"                  # AWS bucket name for Red5 Pro cloud storage (S3 Bucket)
  standalone_red5pro_cloudstorage_aws_region             = "us-east-1"                               # AWS region for Red5 Pro cloud storage  (S3 Bucket)
  standalone_red5pro_cloudstorage_postprocessor_enable   = false                                     # true - enable Red5 Pro server postprocessor, false - disable Red5 Pro server postprocessor (https://www.red5.net/docs/special/cloudstorage-plugin/server-configuration/)
  standalone_red5pro_cloudstorage_aws_bucket_acl_policy  = "private"                                 # AWS bucket ACL policy for Red5 Pro cloud storage (S3 Bucket) Example: none, public-read, authenticated-read, private, public-read-write
  standalone_red5pro_stream_auto_record_enable           = false                                     # true - enable Red5 Pro server broadcast stream auto record, false - disable Red5 Pro server broadcast stream auto record
  standalone_red5pro_coturn_enable                       = false                                     # true - enable customized Coturn configuration for Red5Pro server, false - disable customized Coturn configuration for Red5Pro server (https://www.red5.net/docs/installation/turn-stun/turnstun/)
  standalone_red5pro_coturn_address                      = "stun:1.2.3.4:3478"                       # Customized coturn address for Red5Pro server (https://www.red5.net/docs/installation/turn-stun/turnstun/)
  standalone_red5pro_efs_enable                          = false                                     # enable/disable EFS mount to record streams
  standalone_red5pro_efs_dns_name                        = "example.efs.region.amazonaws.com"        # EFS DNS name
  standalone_red5pro_efs_mount_point                     = "/usr/local/red5pro/webapps/live/streams" # EFS mount point
  standalone_red5pro_brew_mixer_enable                   = false                                     # true - enable Red5 Pro server brew mixer, false - disable Red5 Pro server brew mixer

  # Base image and hardening configuration
  image_type                = "ubuntu" # Base image for all instances: ubuntu - Canonical Ubuntu (ubuntu_version), cis_ubuntu - CIS Hardened Image Level 1 on Ubuntu 22.04 LTS (AWS Marketplace subscription required)
  ebs_encrypted             = false    # Encrypt the root volumes of all instances and images. Set it before the first deployment, changing it later replaces the instances
  image_id                  = ""       # Optional AMI ID override for all instances. Example: ami-001f51a9ee429e2ac
  ssm_agent_enable          = false    # true - install the AWS SSM agent and attach the AmazonSSMManagedInstanceCore policy to the instance profiles
  red5pro_landing_page_hide = false    # true - replace the default Red5 Pro landing page with an empty page
  red5pro_web_pages_hide    = false    # true - remove the test and demo webapps and all web pages of the root and live webapps, the root path returns 404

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

### Stream Manager 2.0 cluster with autoscaling nodes (cluster) - [Example](https://github.com/red5pro/terraform-aws-red5pro/tree/master/examples/cluster)

In the following example, Terraform module will automates the infrastructure provisioning of the Stream Manager 2.0 cluster with Red5 Pro (SM2.0) Autoscaling node group (origins, edges, transcoders, relays)

Set **`stream_manager_public_hostname`** to the DNS name clients use for Stream Manager (e.g. `sm.example.com`). It configures Traefik, the admin UI API base URL, and outputs such as `stream_manager_url_https`. Use a real FQDN, not a wildcard. It is also the certificate subject: with `letsencrypt` the ACME challenge is issued for this hostname, and with `imported` the certificate you supply must cover it. **`https_ssl_certificate_domain_name`** is not used for cluster deployments.

#### Terraform Deployed Resources (cluster)

- VPC
- Public subnet
- Internet getaway
- Route table
- Security list
    - Security group for Stream Manager 2.0
    - Security group for Kafka
    - Security group for RabbitMQ (optional)
    - Security group for Red5 Pro (SM2.0) Autoscaling nodes
- SSH key pair (use existing or create a new one)
- IAM role and instance profile for the AWS SSM agent (only with `ssm_agent_enable = true` and empty `ssm_iam_instance_profile_existing`)
- Standalone Kafka instance (optional).
- RabbitMQ in Docker (optional): one instance (`rabbitmq_mode = "single"`) or a 3 node RabbitMQ cluster (`rabbitmq_mode = "cluster"`). AMQP port `5672` is open only for the VPC CIDR, nodes connect to the private IPs.
- Stream Manager 2.0 instance. Optionally include a Kafka server on the same instance.
- SSL certificate for Stream Manager 2.0 instance. Options:
  - `none` - Stream Manager 2.0 without HTTPS and SSL certificate. Only HTTP on port `80`
  - `letsencrypt` - Stream Manager 2.0 with HTTPS and SSL certificate obtained by Let's Encrypt. HTTP on port `80`, HTTPS on port `443`
  - `imported` - Stream Manager 2.0 with HTTPS and imported SSL certificate. HTTP on port `80`, HTTPS on port `443`
- Red5 Pro (SM2.0) node instance image (origins, edges, transcoders, relays)
- Red5 Pro (SM2.0) Autoscaling node group (origins, edges, transcoders, relays)
  
> Note: For cluster deployments, this module also deploys an AWS IAM Role and IAM Policy that are attached to the Stream Manager EC2 instance via an instance profile. This enables the Stream Manager to authenticate to AWS (without static keys) and run Terraform operations as needed.

#### Example main.tf (cluster)

```yaml
provider "aws" {
  region = "us-east-1" # AWS region
}

module "red5pro" {
  source                = "../../"
  type                  = "cluster"                               # Deployment type: standalone, cluster, autoscale
  name                  = "red5pro-cluster"                       # Name to be used on all the resources as identifier
  path_to_red5pro_build = "./red5pro-server-0.0.0.b0-release.zip" # Absolute path or relative path to Red5 Pro server ZIP file
  ubuntu_version        = "22.04"                                 # Ubuntu version for Red5 Pro servers

  # AWS authetification variables it use for Stream Manager autoscaling configuration
  aws_region = "us-east-1" # AWS region 

  # SSH key configuration
  ssh_key_use_existing              = false                                               # Use existing SSH key pair or create a new one. true = use existing, false = create new SSH key pair
  ssh_key_name_existing             = "example_key"                                       # SSH key name existing in AWS
  ssh_key_private_key_path_existing = "/PATH/TO/EXISTING/SSH/PRIVATE/KEY/example_key.pem" # SSH private key path existing in local machine

  # VPC configuration
  vpc_use_existing        = false            # true - use existing VPC and subnets, false - create new VPC and subnets automatically
  vpc_id_existing         = "vpc-12345"      # VPC ID for existing VPC
  vpc_subnet_ids_existing = ["subnet-12345"] # Public subnet IDs of the existing VPC, minimum 1. Empty list - use all subnets of the existing VPC

  # Kafka standalone instance configuration
  kafka_standalone_instance_create = false
  kafka_standalone_instance_type   = "m5.xlarge" # Instance type for Kafka standalone instance
  kafka_standalone_volume_size     = 16          # Volume size in GB for Kafka standalone instance

  # RabbitMQ configuration (optional)
  rabbitmq_create        = false
  rabbitmq_mode          = "single"                    # single - one instance, cluster - 3 instances in a RabbitMQ cluster
  rabbitmq_image         = "rabbitmq:4.3.6-management" # RabbitMQ Docker image
  rabbitmq_instance_type = "t3.medium"                 # Instance type for RabbitMQ instances
  rabbitmq_volume_size   = 16                          # Volume size in GB for RabbitMQ instances
  rabbitmq_user          = "red5pro"                   # RabbitMQ user name
  rabbitmq_password      = ""                          # RabbitMQ user password, empty value - generate a random password

  # Stream Manager configuration 
  stream_manager_instance_type    = "m5.xlarge"                # Instance type for Stream Manager
  stream_manager_volume_size      = 16                         # Volume size for Stream Manager
  stream_manager_auth_user        = "example_user"             # Stream Manager 2.0 authentication user name
  stream_manager_auth_password    = "example_password"         # Stream Manager 2.0 authentication password
  stream_manager_proxy_user       = "example_proxy_user"       # Stream Manager 2.0 proxy user name
  stream_manager_proxy_password   = "example_proxy_password"   # Stream Manager 2.0 proxy password
  stream_manager_spatial_user     = "example_spatial_user"     # Stream Manager 2.0 spatial user name
  stream_manager_spatial_password = "example_spatial_password" # Stream Manager 2.0 spatial password
  stream_manager_intent_user      = "intent_admin"             # Stream Manager 2.0 intent API user name
  stream_manager_intent_password  = ""                         # Stream Manager 2.0 intent API password (generated when empty)
  stream_manager_version          = "latest"                   # Stream Manager 2.0 docker images version (latest, 14.1.0, 14.1.1, etc.) - https://hub.docker.com/r/red5pro/as-admin/tags
  stream_manager_admin_ui_enable  = true                       # true - run the Stream Manager 2.0 admin UI, false - its pages return 404
  stream_manager_debug_ui_enable  = true                       # true - run the Stream Manager 2.0 debug UI, which serves the root path, false - the root path returns 404
  stream_manager_testbed_enable   = true                       # true - run the Stream Manager 2.0 testbed, false - its pages return 404
  stream_manager_swagger_enable   = true                       # true - serve the Swagger UI and the OpenAPI docs, false - turn them off
  stream_manager_dashboard_enable = true                       # true - serve the Traefik dashboard (it has no login), false - it returns 404
  stream_manager_public_hostname  = "sm.example.com"           # Required: FQDN for Traefik / admin UI / HTTPS URLs; point DNS at Stream Manager Elastic IP from outputs

  # Stream Manager Elastic IP configuration
  stream_manager_elastic_ip_use_existing = false     # true - use existing elastic IP, false - create new elastic IP automatically
  stream_manager_elastic_ip_existing     = "1.2.3.4" # Existing Elastic IP

  # Stream Manager 2.0 server HTTPS (SSL) certificate configuration
  https_ssl_certificate = "none" # none - do not use HTTPS/SSL certificate, letsencrypt - create new Let's Encrypt HTTPS/SSL certificate, imported - use existing HTTPS/SSL certificate

  # Example of Let's Encrypt HTTPS/SSL certificate configuration - please uncomment and provide your domain name and email
  # https_ssl_certificate             = "letsencrypt"
  # https_ssl_certificate_email       = "email@example.com"   # Replace with your email

  # Example of imported HTTPS/SSL certificate configuration - please uncomment and provide your domain name, certificate and key paths
  # https_ssl_certificate             = "imported"
  # https_ssl_certificate_cert_path   = "/PATH/TO/SSL/CERT/fullchain.pem" # Path to cert file or full chain file
  # https_ssl_certificate_key_path    = "/PATH/TO/SSL/KEY/privkey.pem"    # Path to privkey file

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

  # Base image and hardening configuration
  image_type                = "ubuntu" # Base image for all instances: ubuntu - Canonical Ubuntu (ubuntu_version), cis_ubuntu - CIS Hardened Image Level 1 on Ubuntu 22.04 LTS (AWS Marketplace subscription required)
  ebs_encrypted             = false    # Encrypt the root volumes of all instances and images. Set it before the first deployment, changing it later replaces the instances
  image_id                  = ""       # Optional AMI ID override for all instances. Example: ami-001f51a9ee429e2ac
  ssm_agent_enable          = false    # true - install the AWS SSM agent and attach the AmazonSSMManagedInstanceCore policy to the instance profiles
  red5pro_landing_page_hide = false    # true - replace the default Red5 Pro landing page with an empty page
  red5pro_web_pages_hide    = false    # true - remove the test and demo webapps and all web pages of the root and live webapps, the root path returns 404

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

### Autoscaling Stream Managers 2.0 with autoscaling nodes (autoscale) - [Example](https://github.com/red5pro/terraform-aws-red5pro/tree/master/examples/autoscale)

In the following example, Terraform module will automates the infrastructure provisioning of the Autoscale Stream Managers 2.0 with Red5 Pro (SM2.0) Autoscaling node group (origins, edges, transcoders, relays)

Set **`stream_manager_public_hostname`** to the DNS name clients use (e.g. `sm.example.com`); point DNS at the load balancer hostname from outputs. It configures Traefik, the admin UI, and `stream_manager_url_https`. Use a concrete FQDN, not a wildcard. TLS is terminated on the load balancer, so only `imported` and `existing` are supported here - `letsencrypt` is rejected by a precondition. With `existing`, **`https_ssl_certificate_domain_name`** is the domain used to look up the certificate in ACM and may be a wildcard.

#### Terraform Deployed Resources (autoscale)

- VPC
- Public subnet
- Internet getaway
- Route table
- Security list
    - Security group for Stream Manager 2.0
    - Security group for Kafka
    - Security group for RabbitMQ (optional)
    - Security group for Red5 Pro (SM2.0) Autoscaling nodes
- SSH key pair (use existing or create a new one)
- IAM role and instance profile for the AWS SSM agent (only with `ssm_agent_enable = true` and empty `ssm_iam_instance_profile_existing`)
- Standalone Kafka instance
- RabbitMQ in Docker (optional): one instance (`rabbitmq_mode = "single"`) or a 3 node RabbitMQ cluster (`rabbitmq_mode = "cluster"`). AMQP port `5672` is open only for the VPC CIDR, nodes connect to the private IPs.
- Stream Manager 2.0 instance image
- Instance poll for Stream Manager 2.0 instances
- Autoscaling configuration for Stream Manager 2.0 instances
- Application Load Balancer for Stream Manager 2.0 instances.
- SSL certificate for Application Load Balancer. Options:
  - `none` - Load Balancer without HTTPS and SSL certificate. Only HTTP on port `80`
  - `imported` - Load Balancer with HTTPS and imported SSL certificate to the AWS Certificate Manager. HTTPS on port `443` (TLS 1.2 and 1.3), HTTP on port `80` redirects to HTTPS
  - `existing` - Load Balancer with HTTPS and existing SSL certificate in the AWS Certificate Manager. HTTPS on port `443` (TLS 1.2 and 1.3), HTTP on port `80` redirects to HTTPS
- Red5 Pro (SM2.0) node instance image (origins, edges, transcoders, relays)
- Red5 Pro (SM2.0) Autoscaling node group (origins, edges, transcoders, relays)
  
> Note: For autoscale deployments, this module also deploys an AWS IAM Role and IAM Policy. The role is attached to the initial Stream Manager instance and included in the Launch Template for autoscaled Stream Managers via an instance profile. This allows Terraform operations to run using IAM role credentials inside the Stream Manager containers, eliminating static access keys.

#### Example main.tf (autoscale)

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

  # RabbitMQ configuration (optional)
  rabbitmq_create        = false
  rabbitmq_mode          = "single"                    # single - one instance, cluster - 3 instances in a RabbitMQ cluster
  rabbitmq_image         = "rabbitmq:4.3.6-management" # RabbitMQ Docker image
  rabbitmq_instance_type = "t3.medium"                 # Instance type for RabbitMQ instances
  rabbitmq_volume_size   = 16                          # Volume size in GB for RabbitMQ instances
  rabbitmq_user          = "red5pro"                   # RabbitMQ user name
  rabbitmq_password      = ""                          # RabbitMQ user password, empty value - generate a random password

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

  # Base image and hardening configuration
  image_type                = "ubuntu" # Base image for all instances: ubuntu - Canonical Ubuntu (ubuntu_version), cis_ubuntu - CIS Hardened Image Level 1 on Ubuntu 22.04 LTS (AWS Marketplace subscription required)
  ebs_encrypted             = false    # Encrypt the root volumes of all instances and images. Set it before the first deployment, changing it later replaces the instances
  image_id                  = ""       # Optional AMI ID override for all instances. Example: ami-001f51a9ee429e2ac
  ssm_agent_enable          = false    # true - install the AWS SSM agent and attach the AmazonSSMManagedInstanceCore policy to the instance profiles
  red5pro_landing_page_hide = false    # true - replace the default Red5 Pro landing page with an empty page
  red5pro_web_pages_hide    = false    # true - remove the test and demo webapps and all web pages of the root and live webapps, the root path returns 404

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

> - WebRTC broadcast does not work in WEB browsers without an HTTPS (SSL) certificate.
> - To activate HTTPS/SSL, you need to add a DNS A record for the public IP address of your Red5 Pro server or Stream Manager 2.0.

## Instance metadata protection

- Stream Manager instances and the autoscale launch template require IMDSv2 with a hop limit of `1`.
- The Stream Manager installs `red5-block-imds.service`. It adds a `DOCKER-USER` iptables rule that drops traffic from containers on Docker bridge networks to `169.254.169.254:80`. The host and `as-terraform`, which runs in the host network and uses the instance role, keep access. `sm.service` does not start without this rule.
- Existing deployments: the next `terraform apply` sets the hop limit in place on the `cluster` Stream Manager and creates a new launch template version for `autoscale`. The container rule applies only to Stream Managers created by a new deployment.

## Red5 AI Skills

Use the **Red5 AI skills** to help your AI coding assistant build real-time video applications with Red5 Pro and Red5 Cloud, with guidance grounded in Red5 documentation. [Download the skill from GitHub](https://github.com/red5pro/red5pro-skills) or install it by running `npx red5pro-skills` in your terminal.
