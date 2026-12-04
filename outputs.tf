
################################################################################
# OUTPUTS
################################################################################

output "ssh_key_name" {
  description = "SSH key name"
  value       = local.ssh_key_name
}
output "ssh_private_key_path" {
  description = "SSH private key path"
  value       = local.ssh_private_key_path
}
output "vpc_id" {
  description = "VPC ID"
  value       = local.vpc_id
}
output "vpc_name" {
  description = "VPC Name"
  value       = local.vpc_name
}
output "subnet_ids" {
  description = "Subnets IDs"
  value       = local.subnet_ids
}
output "stream_manager_ip" {
  description = "Stream Manager 2.0 Public IP or Load Balancer Public IP"
  value       = local.cluster_or_autoscale ? local.stream_manager_ip : ""
}
output "stream_manager_url_http" {
  description = "Stream Manager HTTP URL"
  value       = local.cluster_or_autoscale ? "http://${local.stream_manager_ip}:80" : ""
}
output "stream_manager_url_https" {
  description = "Stream Manager HTTPS URL (hostname from stream_manager_public_hostname, which is also the certificate subject for cluster/autoscale)"
  value       = local.cluster_or_autoscale && var.https_ssl_certificate != "none" && var.stream_manager_public_hostname != "" ? "https://${var.stream_manager_public_hostname}:443" : ""
}
output "stream_manager_red5pro_node_image" {
  description = "Stream Manager 2.0 Red5 Pro Node Image (AWS AMI)"
  value       = try(aws_ami_from_instance.red5pro_node_image[0].name, "")
}
output "standalone_red5pro_server_ip" {
  description = "Standalone Red5 Pro Server IP"
  value       = local.standalone ? local.standalone_elastic_ip : ""
}
output "standalone_red5pro_server_http_url" {
  description = "Standalone Red5 Pro Server HTTP URL"
  value       = local.standalone ? "http://${local.standalone_elastic_ip}:5080" : ""
}
output "standalone_red5pro_server_https_url" {
  description = "Standalone Red5 Pro Server HTTPS URL"
  value       = local.standalone && var.https_ssl_certificate != "none" ? "https://${var.https_ssl_certificate_domain_name}:443" : ""
}
output "manual_dns_record" {
  description = "DNS hint for TLS: cluster/autoscale uses stream_manager_public_hostname; standalone uses https_ssl_certificate_domain_name"
  value = var.https_ssl_certificate != "none" ? (
    local.cluster_or_autoscale ? "Please create DNS A record for Stream Manager 2.0: '${var.stream_manager_public_hostname}' -> '${local.stream_manager_ip}'"
    : "Please create DNS A record for Standalone Red5 Pro: '${var.https_ssl_certificate_domain_name}' -> '${local.standalone_elastic_ip}'"
  ) : ""
}
output "standalone_red5pro_server_brew_mixer_controller_page_url" {
  description = "Standalone Red5 Pro Server Brew Mixer Controller Page URL"
  value       = local.standalone && var.standalone_red5pro_brew_mixer_enable ? var.https_ssl_certificate == "none" ? "http://${local.standalone_elastic_ip}:5080/brewmixer/rtController.html" : "https://${var.https_ssl_certificate_domain_name}/brewmixer/rtController.html" : null
}
output "security_group_name_node" {
  description = "Security group name Red5 Pro (SM2.0) Autoscaling nodes"
  value       = try(aws_security_group.red5pro_node_sg[0].name, "")
}
output "security_group_name_kafka" {
  description = "Security group name standalone Kafka instance"
  value       = try(aws_security_group.red5pro_kafka_sg[0].name, "")
}
output "security_group_name_sm" {
  description = "Security group name Stream Manager 2.0"
  value       = try(aws_security_group.red5pro_sm_sg[0].name, "")
}
output "security_group_name_standalone" {
  description = "Security group name Standalone Red5 Pro server"
  value       = try(aws_security_group.red5pro_standalone_sg[0].name, "")
}
output "security_group_name_rabbitmq" {
  description = "Security group name RabbitMQ instances"
  value       = try(aws_security_group.red5pro_rabbitmq_sg[0].name, "")
}
output "rabbitmq_private_ips" {
  description = "RabbitMQ instances private IPs (use as rmq1.address, rmq2.address for nodes in the same VPC)"
  value       = aws_instance.red5pro_rabbitmq[*].private_ip
}
output "rabbitmq_public_ips" {
  description = "RabbitMQ instances public IPs"
  value       = aws_instance.red5pro_rabbitmq[*].public_ip
}
output "rabbitmq_user" {
  description = "RabbitMQ user name"
  value       = local.rabbitmq_create ? var.rabbitmq_user : ""
}
output "rabbitmq_password" {
  description = "RabbitMQ user password"
  value       = local.rabbitmq_password
  sensitive   = true
}
output "stream_manager_intent_user" {
  description = "Stream Manager 2.0 intent API user name"
  value       = local.cluster_or_autoscale ? var.stream_manager_intent_user : ""
}
output "stream_manager_intent_password" {
  description = "Stream Manager 2.0 intent API user password"
  value       = local.stream_manager_intent_password
  sensitive   = true
}
output "r5as_conference_secret" {
  description = "Auto-generated R5AS Conference secret (hex)"
  value       = try(random_id.r5as_conference_secret[0].hex, "")
}
output "base_image_id" {
  description = "AMI ID used for all instances (image_type / image_id)"
  value       = local.base_image_id
}
