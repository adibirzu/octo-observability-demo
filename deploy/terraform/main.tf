###############################################################################
# Root stack — wires the WAF module per frontend.
# This file is additive; it does not touch pre-existing stack components.
###############################################################################

terraform {
  required_version = ">= 1.5.0"
  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 5.0.0"
    }
  }
}

module "waf_shop" {
  source            = "./modules/waf"
  compartment_id    = var.compartment_id
  display_name      = "octo-waf-shop"
  domain            = var.shop_domain
  mode              = var.waf_mode
  log_group_id      = var.waf_log_group_id
  admin_allow_cidrs = [] # shop has no admin surface
}

module "waf_crm" {
  source            = "./modules/waf"
  compartment_id    = var.compartment_id
  display_name      = "octo-waf-crm"
  domain            = var.crm_domain
  mode              = var.waf_mode
  log_group_id      = var.waf_log_group_id
  admin_allow_cidrs = var.admin_allow_cidrs
}

module "waf_ops" {
  source            = "./modules/waf"
  compartment_id    = var.compartment_id
  display_name      = "octo-waf-ops"
  domain            = var.ops_domain
  mode              = var.waf_mode
  log_group_id      = var.waf_log_group_id
  admin_allow_cidrs = var.admin_allow_cidrs
}

module "waf_coordinator" {
  source            = "./modules/waf"
  compartment_id    = var.compartment_id
  display_name      = "octo-waf-coordinator"
  domain            = var.coordinator_domain
  mode              = var.waf_mode
  log_group_id      = var.waf_log_group_id
  admin_allow_cidrs = var.admin_allow_cidrs
}

###############################################################################
# WAF log pipelines — one service connector per frontend. Source log/group
# OCIDs are passed in via tfvars (they are created outside this module when
# WAF is enabled on the load balancer).
###############################################################################

variable "waf_log_id_shop" {
  type    = string
  default = ""
}
variable "waf_log_id_crm" {
  type    = string
  default = ""
}
variable "waf_log_id_ops" {
  type    = string
  default = ""
}
variable "waf_log_id_coordinator" {
  type    = string
  default = ""
}

module "la_pipeline_waf_shop" {
  source              = "./modules/log_pipeline"
  count               = var.waf_log_id_shop == "" ? 0 : 1
  compartment_id      = var.compartment_id
  display_name        = "la-pipeline-waf-shop"
  source_log_group_id = var.waf_log_group_id
  source_log_id       = var.waf_log_id_shop
  la_namespace        = var.la_namespace
  la_log_group_id     = var.la_log_group_id
  la_source_name      = "octo-waf"
}

module "la_pipeline_waf_crm" {
  source              = "./modules/log_pipeline"
  count               = var.waf_log_id_crm == "" ? 0 : 1
  compartment_id      = var.compartment_id
  display_name        = "la-pipeline-waf-crm"
  source_log_group_id = var.waf_log_group_id
  source_log_id       = var.waf_log_id_crm
  la_namespace        = var.la_namespace
  la_log_group_id     = var.la_log_group_id
  la_source_name      = "octo-waf"
}

module "la_pipeline_waf_ops" {
  source              = "./modules/log_pipeline"
  count               = var.waf_log_id_ops == "" ? 0 : 1
  compartment_id      = var.compartment_id
  display_name        = "la-pipeline-waf-ops"
  source_log_group_id = var.waf_log_group_id
  source_log_id       = var.waf_log_id_ops
  la_namespace        = var.la_namespace
  la_log_group_id     = var.la_log_group_id
  la_source_name      = "octo-waf"
}

module "la_pipeline_waf_coordinator" {
  source              = "./modules/log_pipeline"
  count               = var.waf_log_id_coordinator == "" ? 0 : 1
  compartment_id      = var.compartment_id
  display_name        = "la-pipeline-waf-coordinator"
  source_log_group_id = var.waf_log_group_id
  source_log_id       = var.waf_log_id_coordinator
  la_namespace        = var.la_namespace
  la_log_group_id     = var.la_log_group_id
  la_source_name      = "octo-waf"
}

output "waf_policies" {
  value = {
    shop        = module.waf_shop.policy_ocid
    crm         = module.waf_crm.policy_ocid
    ops         = module.waf_ops.policy_ocid
    coordinator = module.waf_coordinator.policy_ocid
    mode        = upper(var.waf_mode)
  }
}

###############################################################################
# APM Domain + RUM web app. Opt-in: set create_apm_domain = true in tfvars.
# Resulting apm_endpoint, data keys, and RUM web application OCID are
# exported so they can be written to Kubernetes secrets (octo-apm).
###############################################################################

variable "create_apm_domain" {
  type        = bool
  default     = false
  description = "Provision an APM Domain + RUM web app in this tenancy."
}

variable "apm_domain_display_name" {
  type    = string
  default = "octo-apm"
}

module "apm_domain" {
  source                       = "./modules/apm_domain"
  count                        = var.create_apm_domain ? 1 : 0
  compartment_id               = var.compartment_id
  display_name                 = var.apm_domain_display_name
  web_application_display_name = "octo-drone-shop-web"
}

output "apm_domain" {
  value = var.create_apm_domain ? {
    apm_domain_id            = module.apm_domain[0].apm_domain_id
    apm_data_upload_endpoint = module.apm_domain[0].apm_data_upload_endpoint
    rum_web_application_id   = module.apm_domain[0].rum_web_application_id
    rum_endpoint             = module.apm_domain[0].rum_endpoint
  } : null
  description = "APM Domain + RUM coordinates for the app. Data keys are exported separately (sensitive)."
}

output "apm_public_datakey" {
  value       = var.create_apm_domain ? module.apm_domain[0].apm_public_datakey : ""
  sensitive   = true
  description = "Public data key for browser RUM (OCI_APM_PUBLIC_DATAKEY)."
}

output "apm_private_datakey" {
  value       = var.create_apm_domain ? module.apm_domain[0].apm_private_datakey : ""
  sensitive   = true
  description = "Private data key for OTel exporter (OCI_APM_PRIVATE_DATAKEY)."
}

###############################################################################
# App log pipeline — routes the app's OCI Logging log (OCI_LOG_ID) into
# Log Analytics so trace-correlated searches work alongside WAF logs.
###############################################################################

variable "app_log_id" {
  type        = string
  default     = ""
  description = "OCI Logging log OCID for the app (matches OCI_LOG_ID env var). Leave empty to skip."
}

variable "app_log_group_id" {
  type        = string
  default     = ""
  description = "OCI Logging log group OCID that owns app_log_id."
}

module "la_pipeline_app_logs" {
  source              = "./modules/log_pipeline"
  count               = var.app_log_id == "" ? 0 : 1
  compartment_id      = var.compartment_id
  display_name        = "la-pipeline-octo-shop-app"
  source_log_group_id = var.app_log_group_id
  source_log_id       = var.app_log_id
  la_namespace        = var.la_namespace
  la_log_group_id     = var.la_log_group_id
  la_source_name      = "octo-shop-app-json"
}

###############################################################################
# ATP + Vault + Object Storage + Logging + Stack Monitoring.
# Each is gated behind a `create_*` flag so operators can provision
# selectively (e.g. reuse an existing ATP while creating a fresh Vault).
###############################################################################

module "atp" {
  source          = "./modules/atp"
  count           = var.create_atp ? 1 : 0
  compartment_id  = var.compartment_id
  admin_password  = var.atp_admin_password
  wallet_password = var.atp_wallet_password
  whitelisted_ips = var.atp_whitelisted_ips
}

module "vault" {
  source         = "./modules/vault"
  count          = var.create_vault ? 1 : 0
  compartment_id = var.compartment_id
  secrets        = var.vault_secrets
}

module "object_storage" {
  source         = "./modules/object_storage"
  count          = var.create_object_storage ? 1 : 0
  compartment_id = var.compartment_id
  namespace      = var.object_storage_namespace
}

module "logging" {
  source             = "./modules/logging"
  count              = var.create_logging ? 1 : 0
  compartment_id     = var.compartment_id
  retention_duration = var.logging_retention_days
}

locals {
  stack_monitoring_atp_ocid = var.create_atp ? module.atp[0].atp_id : var.stack_monitoring_atp_id
}

module "stack_monitoring_atp" {
  source           = "./modules/stack_monitoring"
  count            = var.create_stack_monitoring && local.stack_monitoring_atp_ocid != "" ? 1 : 0
  compartment_id   = var.compartment_id
  autonomous_db_id = local.stack_monitoring_atp_ocid
}

module "oke" {
  source         = "./modules/oke"
  count          = var.create_oke ? 1 : 0
  compartment_id = var.compartment_id
  cluster_name   = var.oke_cluster_name

  kubernetes_version              = var.oke_kubernetes_version
  vcn_cidr                        = var.oke_vcn_cidr
  api_endpoint_public             = var.oke_api_endpoint_public
  node_pool_size                  = var.oke_node_pool_size
  node_ocpus                      = var.oke_node_ocpus
  node_memory_gbs                 = var.oke_node_memory_gbs
  node_boot_volume_gbs            = var.oke_node_boot_volume_gbs
  node_image_id                   = var.oke_node_image_id
  node_image_gc_bootstrap_enabled = var.oke_node_image_gc_bootstrap_enabled
  availability_domain_names       = var.oke_availability_domain_names

  node_pool_kubernetes_version           = var.oke_node_pool_kubernetes_version
  cni_type                               = var.oke_cni_type
  pods_cidr                              = var.oke_pods_cidr
  services_cidr                          = var.oke_services_cidr
  create_vcn                             = var.oke_create_vcn
  existing_vcn_id                        = var.oke_existing_vcn_id
  existing_k8s_api_subnet_id             = var.oke_existing_k8s_api_subnet_id
  existing_workers_subnet_id             = var.oke_existing_workers_subnet_id
  existing_lb_subnet_id                  = var.oke_existing_lb_subnet_id
  existing_pods_subnet_id                = var.oke_existing_pods_subnet_id
  endpoint_nsg_ids                       = var.oke_endpoint_nsg_ids
  node_pool_name                         = var.oke_node_pool_name
  node_pool_nsg_ids                      = var.oke_node_pool_nsg_ids
  initial_node_labels                    = var.oke_node_pool_labels
  cluster_freeform_tags                  = var.oke_cluster_freeform_tags
  node_pool_freeform_tags                = var.oke_node_pool_freeform_tags
  create_secondary_node_pool             = var.oke_create_secondary_node_pool
  secondary_node_pool_name               = var.oke_secondary_node_pool_name
  secondary_node_pool_kubernetes_version = var.oke_secondary_node_pool_kubernetes_version
  secondary_node_pool_size               = var.oke_secondary_node_pool_size
  secondary_node_shape                   = var.oke_secondary_node_shape
  secondary_node_ocpus                   = var.oke_secondary_node_ocpus
  secondary_node_memory_gbs              = var.oke_secondary_node_memory_gbs
  secondary_node_boot_volume_gbs         = var.oke_secondary_node_boot_volume_gbs
  secondary_node_image_id                = var.oke_secondary_node_image_id
  secondary_node_pool_nsg_ids            = var.oke_secondary_node_pool_nsg_ids
  secondary_node_pool_labels             = var.oke_secondary_node_pool_labels
  secondary_availability_domain_names    = var.oke_secondary_availability_domain_names
}

output "atp" {
  value = var.create_atp ? {
    atp_id                  = module.atp[0].atp_id
    atp_db_name             = module.atp[0].atp_db_name
    atp_service_console_url = module.atp[0].atp_service_console_url
  } : null
  description = "ATP coordinates (non-sensitive). DSN + wallet exported separately."
}

output "atp_wallet_b64" {
  value       = var.create_atp ? module.atp[0].atp_wallet_content_base64 : ""
  sensitive   = true
  description = "Base64 ATP wallet zip — land in Vault/K8s secret octo-atp-wallet."
}

output "vault" {
  value = var.create_vault ? {
    vault_id      = module.vault[0].vault_id
    master_key_id = module.vault[0].master_key_id
    secret_ids    = module.vault[0].secret_ids
  } : null
}

output "object_storage" {
  value = var.create_object_storage ? {
    chaos_state_bucket = module.object_storage[0].chaos_state_bucket
    wallet_bucket      = module.object_storage[0].wallet_bucket
    artifacts_bucket   = module.object_storage[0].artifacts_bucket
  } : null
}

output "logging" {
  value = var.create_logging ? {
    log_group_id       = module.logging[0].log_group_id
    log_app_id         = module.logging[0].log_app_id
    log_chaos_audit_id = module.logging[0].log_chaos_audit_id
    log_security_id    = module.logging[0].log_security_id
  } : null
}

output "stack_monitoring_atp_id" {
  value = length(module.stack_monitoring_atp) > 0 ? module.stack_monitoring_atp[0].monitored_resource_id : ""
}

output "oke" {
  value = var.create_oke ? {
    cluster_id             = module.oke[0].cluster_id
    cluster_name           = module.oke[0].cluster_name
    node_pool_id           = module.oke[0].node_pool_id
    secondary_node_pool_id = module.oke[0].secondary_node_pool_id
    vcn_id                 = module.oke[0].vcn_id
    lb_subnet_id           = module.oke[0].lb_subnet_id
  } : null
  description = "OKE coordinates. Use cluster_id with `oci ce cluster create-kubeconfig`."
}

###############################################################################
# Security posture expansion — OCI Data Safe + Cloud Guard.
# Additive, feature-flagged, OFF by default. Because both create_* flags
# default to false, `terraform plan` on an existing deploy shows ZERO changes
# until an operator opts in. Validate in a staging tenancy before promotion.
# See docs/security-expansion-data-safe-cloud-guard.md.
###############################################################################

locals {
  # Reuse the new ATP when create_atp=true, else the passed-in OCID — exactly
  # like stack_monitoring_atp_ocid above.
  data_safe_atp_ocid = var.create_atp ? module.atp[0].atp_id : var.data_safe_atp_id
}

module "data_safe" {
  source         = "./modules/security/data_safe"
  count          = var.create_data_safe && local.data_safe_atp_ocid != "" ? 1 : 0
  compartment_id = var.compartment_id
  atp_id         = local.data_safe_atp_ocid

  # Private-endpoint registration — only needed for a VCN-bound (private) ATP
  # such as a privately-networked OCTOATP. Public-access databases leave this off.
  enable_private_endpoint      = var.data_safe_enable_private_endpoint
  datasafe_private_endpoint_id = var.data_safe_private_endpoint_id
  private_endpoint_vcn_id      = var.data_safe_private_endpoint_vcn_id
  private_endpoint_subnet_id   = var.data_safe_private_endpoint_subnet_id
}

module "cloud_guard" {
  source                = "./modules/security/cloud_guard"
  count                 = var.create_cloud_guard ? 1 : 0
  compartment_id        = var.compartment_id
  reporting_region      = var.cloud_guard_reporting_region
  target_compartment_id = var.cloud_guard_target_compartment_id
  remediation_topic_id  = var.cloud_guard_topic_id
  auto_remediate        = var.cloud_guard_auto_remediate
}

output "data_safe" {
  value = length(module.data_safe) > 0 ? {
    target_database_id = module.data_safe[0].target_database_id
    target_name        = module.data_safe[0].target_display_name
  } : null
  description = "Data Safe target coordinates for OCTOATP (null when create_data_safe=false)."
}

output "cloud_guard" {
  value = length(module.cloud_guard) > 0 ? {
    target_id            = module.cloud_guard[0].target_id
    responder_recipe_id  = module.cloud_guard[0].responder_recipe_id
    responder_rule_state = module.cloud_guard[0].responder_rule_state
  } : null
  description = "Cloud Guard target/recipe coordinates (null when create_cloud_guard=false)."
}
