###############################################################################
# Root-stack inputs — tenancy-portable. Fill via terraform.tfvars or
# environment variables (`TF_VAR_*`). No value is hardcoded.
###############################################################################

variable "compartment_id" {
  type        = string
  description = "Compartment OCID hosting the demo stack."
}

variable "shop_domain" {
  type        = string
  default     = "shop.example.test"
  description = "Public hostname for the drone shop frontend."
}

variable "crm_domain" {
  type        = string
  default     = "crm.example.test"
  description = "Public hostname for the CRM portal."
}

variable "ops_domain" {
  type        = string
  default     = "ops.example.test"
  description = "Public hostname for the internal ops/cp console."
}

variable "coordinator_domain" {
  type        = string
  default     = "coordinator.example.test"
  description = "Public hostname for the OCI Coordinator UI/API."
}

variable "waf_mode" {
  type        = string
  default     = "DETECTION"
  description = "WAF mode applied to every frontend (DETECTION | BLOCK)."
}

variable "waf_log_group_id" {
  type        = string
  description = "OCI Logging log group OCID for WAF events."
}

variable "admin_allow_cidrs" {
  type        = list(string)
  default     = []
  description = "CIDRs permitted to reach /api/admin/*. Leave empty to skip the admin guard."
}

variable "la_namespace" {
  type        = string
  description = "OCI Log Analytics namespace."
}

variable "la_log_group_id" {
  type        = string
  description = "OCI Log Analytics log group OCID receiving app + WAF logs."
}

###############################################################################
# ATP — application database. Off by default so an existing ATP can be
# reused via its OCID.
###############################################################################

variable "create_atp" {
  type    = bool
  default = false
}

variable "atp_admin_password" {
  type      = string
  sensitive = true
  default   = ""
}

variable "atp_wallet_password" {
  type      = string
  sensitive = true
  default   = ""
}

variable "atp_whitelisted_ips" {
  type    = list(string)
  default = []
}

###############################################################################
# Vault — secret storage for app + integrations. Off by default so an
# existing Vault can be reused.
###############################################################################

variable "create_vault" {
  type    = bool
  default = false
}

variable "vault_secrets" {
  type      = map(string)
  sensitive = true
  default   = {}
}

###############################################################################
# Object Storage — chaos state, wallet mirror, artifacts.
###############################################################################

variable "create_object_storage" {
  type    = bool
  default = false
}

variable "object_storage_namespace" {
  type    = string
  default = ""
}

###############################################################################
# Logging — log group + custom logs (app, chaos-audit, security).
###############################################################################

variable "create_logging" {
  type    = bool
  default = false
}

variable "logging_retention_days" {
  type    = number
  default = 30
}

###############################################################################
# Stack Monitoring — register the ATP DB as a monitored resource.
###############################################################################

variable "create_stack_monitoring" {
  type    = bool
  default = false
}

variable "stack_monitoring_atp_id" {
  type        = string
  default     = ""
  description = "ATP OCID to register. If create_atp=true this is auto-wired to the new DB."
}

###############################################################################
# OKE provisioning is opt-in. Leave create_oke = false to use a separately managed cluster.
###############################################################################

variable "create_oke" {
  type    = bool
  default = false
}

variable "oke_cluster_name" {
  type        = string
  default     = "observability-lab-oke"
  description = "Name of the OKE cluster. Set this to the existing cluster name before planning a managed stack upgrade."
}

variable "oke_kubernetes_version" {
  type    = string
  default = "v1.31.1"
}

variable "oke_node_pool_kubernetes_version" {
  type        = string
  default     = ""
  description = "Kubernetes version for the primary OKE node pool. Empty falls back to oke_kubernetes_version."
}

variable "oke_cni_type" {
  type        = string
  default     = "OCI_VCN_IP_NATIVE"
  description = "OKE pod networking CNI type (FLANNEL_OVERLAY | OCI_VCN_IP_NATIVE)."
}

variable "oke_pods_cidr" {
  type        = string
  default     = null
  description = "Pods CIDR when oke_cni_type is FLANNEL_OVERLAY."
}

variable "oke_services_cidr" {
  type        = string
  default     = null
  description = "Kubernetes services CIDR."
}

variable "oke_create_vcn" {
  type        = bool
  default     = true
  description = "Create a dedicated VCN for OKE. Set false when reusing existing shared VCN/subnets."
}

variable "oke_existing_vcn_id" {
  type    = string
  default = ""
}

variable "oke_existing_k8s_api_subnet_id" {
  type    = string
  default = ""
}

variable "oke_existing_workers_subnet_id" {
  type    = string
  default = ""
}

variable "oke_existing_lb_subnet_id" {
  type    = string
  default = ""
}

variable "oke_existing_pods_subnet_id" {
  type    = string
  default = ""
}

variable "oke_endpoint_nsg_ids" {
  type    = list(string)
  default = []
}

variable "oke_vcn_cidr" {
  type        = string
  default     = null
  description = "Non-overlapping IPv4 network CIDR for the OKE VCN. Required when create_oke=true."
}

variable "oke_api_endpoint_public" {
  type        = bool
  default     = true
  description = "Assign a public IP to the Kubernetes API endpoint. Set false when operators can reach the private API subnet."
}

variable "oke_node_pool_name" {
  type    = string
  default = ""
}

variable "oke_node_pool_size" {
  type    = number
  default = 3
}

variable "oke_node_ocpus" {
  type    = number
  default = 2
}

variable "oke_node_memory_gbs" {
  type    = number
  default = 16
}

variable "oke_node_image_gc_bootstrap_enabled" {
  type        = bool
  default     = false
  description = "Opt in to future-node image GC user data after saved-plan review."
}

variable "oke_node_boot_volume_gbs" {
  type    = number
  default = 100
}

variable "oke_node_image_id" {
  type        = string
  default     = ""
  description = "OKE-managed node image OCID. Required when create_oke=true."
}

variable "oke_node_pool_nsg_ids" {
  type    = list(string)
  default = []
}

variable "oke_node_pool_labels" {
  type    = map(string)
  default = {}
}

variable "oke_cluster_freeform_tags" {
  type = map(string)
  default = {
    "project" = "octo-apm-demo"
  }
}

variable "oke_node_pool_freeform_tags" {
  type = map(string)
  default = {
    "project" = "octo-apm-demo"
  }
}

variable "oke_availability_domain_names" {
  type    = list(string)
  default = []
}

variable "oke_create_secondary_node_pool" {
  type        = bool
  default     = false
  description = "Opt-in toggle for a secondary OKE node pool (pool-2)."
}

variable "oke_secondary_node_pool_name" {
  type    = string
  default = ""
}

variable "oke_secondary_node_pool_kubernetes_version" {
  type    = string
  default = ""
}

variable "oke_secondary_node_pool_size" {
  type    = number
  default = 1
}

variable "oke_secondary_node_shape" {
  type    = string
  default = "VM.Standard.E5.Flex"
}

variable "oke_secondary_node_ocpus" {
  type    = number
  default = 2
}

variable "oke_secondary_node_memory_gbs" {
  type    = number
  default = 16
}

variable "oke_secondary_node_boot_volume_gbs" {
  type    = number
  default = 100
}

variable "oke_secondary_node_image_id" {
  type    = string
  default = ""
}

variable "oke_secondary_node_pool_nsg_ids" {
  type    = list(string)
  default = []
}

variable "oke_secondary_node_pool_labels" {
  type    = map(string)
  default = {}
}

variable "oke_secondary_availability_domain_names" {
  type    = list(string)
  default = []
}

###############################################################################
# Security posture expansion — OCI Data Safe + Cloud Guard.
# Additive + off by default so existing deploys see zero diff until an
# operator opts in. Mirrors the create_atp / create_vault / create_logging
# pattern. See docs/security-expansion-data-safe-cloud-guard.md.
###############################################################################

variable "create_data_safe" {
  type        = bool
  default     = false
  description = "Register OCTOATP as a Data Safe target (+ optional audit/assessment scaffold)."
}

variable "data_safe_atp_id" {
  type        = string
  default     = ""
  description = "Autonomous DB OCID to register in Data Safe. If create_atp=true this auto-wires to the new DB; otherwise pass a reused ATP OCID."
}

# Data Safe private-endpoint registration — only for a VCN-bound (private) ATP.
# Leave these off for public-access databases. Enable for a VCN-bound database.
variable "data_safe_enable_private_endpoint" {
  type        = bool
  default     = false
  description = "Create a Data Safe private endpoint in the ATP's VCN. Required to register a private/VCN-bound Autonomous DB."
}

variable "data_safe_private_endpoint_id" {
  type        = string
  default     = ""
  description = "OCID of an existing Data Safe private endpoint to reuse instead of creating one."
}

variable "data_safe_private_endpoint_vcn_id" {
  type        = string
  default     = ""
  description = "VCN OCID for the Data Safe private endpoint (required when data_safe_enable_private_endpoint = true)."
}

variable "data_safe_private_endpoint_subnet_id" {
  type        = string
  default     = ""
  description = "Subnet OCID for the Data Safe private endpoint (required when data_safe_enable_private_endpoint = true)."
}

variable "create_cloud_guard" {
  type        = bool
  default     = false
  description = "Provision the Cloud Guard target + cloned detector/responder recipes for the project compartment."
}

variable "cloud_guard_reporting_region" {
  type        = string
  default     = ""
  description = "Cloud Guard reporting region for the target tenancy. Required when create_cloud_guard=true."
}

variable "cloud_guard_target_compartment_id" {
  type        = string
  default     = ""
  description = "Compartment the Cloud Guard target watches. Empty defaults to compartment_id."
}

variable "cloud_guard_topic_id" {
  type        = string
  default     = ""
  description = "ONS notification topic OCID used as the responder/notify target (reuse modules/security oci_ons_notification_topic.remediation)."
}

variable "cloud_guard_auto_remediate" {
  type        = bool
  default     = false
  description = "Phase 3 toggle. When true, selected responder rules switch from notify-only (DETECT) to auto-remediation (ENABLED)."
}
