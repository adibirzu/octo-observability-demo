###############################################################################
# OCI Kubernetes Engine (OKE) — Enhanced cluster + managed node pool(s)
# sized for the octo-apm-demo workload.
#
# Supports two modes via `create_vcn`:
#   - create_vcn = true (default): provisions VCN + subnets + IGW/NAT/SGW
#   - create_vcn = false: reuses existing VCN + subnet OCIDs supplied by caller
#
# Supports both FLANNEL_OVERLAY and
# OCI_VCN_IP_NATIVE (default; creating/using the dedicated /18 pods subnet).
#
# Secondary pool (`pool-2`) is opt-in via `create_secondary_node_pool = true`
# (default false).
# This module is opt-in. Leave create_oke = false to use a separately managed cluster.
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

variable "compartment_id" {
  type = string
}

variable "cluster_name" {
  type    = string
  default = "observability-lab-oke"
}

variable "kubernetes_version" {
  type    = string
  default = "v1.31.1"
  validation {
    condition     = can(regex("^v1\\.(2[89]|3[0-7])\\.", var.kubernetes_version))
    error_message = "kubernetes_version must be a supported OKE version (v1.28-v1.37)."
  }
}

variable "node_pool_kubernetes_version" {
  type        = string
  default     = ""
  description = "Kubernetes version for the primary node pool. Empty falls back to kubernetes_version."
  validation {
    condition     = var.node_pool_kubernetes_version == "" || can(regex("^v1\\.(2[89]|3[0-7])\\.", var.node_pool_kubernetes_version))
    error_message = "node_pool_kubernetes_version must be empty or a supported OKE version (v1.28-v1.37)."
  }
}

variable "cni_type" {
  type        = string
  default     = "OCI_VCN_IP_NATIVE"
  description = "OKE pod networking CNI type (FLANNEL_OVERLAY | OCI_VCN_IP_NATIVE)."
  validation {
    condition     = contains(["FLANNEL_OVERLAY", "OCI_VCN_IP_NATIVE"], var.cni_type)
    error_message = "cni_type must be FLANNEL_OVERLAY or OCI_VCN_IP_NATIVE."
  }
}

variable "pods_cidr" {
  type        = string
  default     = null
  description = "Cluster pods CIDR used when cni_type is FLANNEL_OVERLAY."
}

variable "services_cidr" {
  type        = string
  default     = null
  description = "Kubernetes services CIDR."
}

variable "create_vcn" {
  type        = bool
  default     = true
  description = "Create a dedicated VCN and subnets. Set false to reuse existing network IDs."
}

variable "existing_vcn_id" {
  type        = string
  default     = ""
  description = "Existing VCN OCID when create_vcn = false."
}

variable "existing_k8s_api_subnet_id" {
  type        = string
  default     = ""
  description = "Existing API endpoint subnet OCID when create_vcn = false."
}

variable "existing_workers_subnet_id" {
  type        = string
  default     = ""
  description = "Existing worker subnet OCID when create_vcn = false."
}

variable "existing_lb_subnet_id" {
  type        = string
  default     = ""
  description = "Existing service LB subnet OCID when create_vcn = false."
}

variable "existing_pods_subnet_id" {
  type        = string
  default     = ""
  description = "Existing pod subnet OCID when create_vcn = false and cni_type = OCI_VCN_IP_NATIVE."
}

variable "endpoint_nsg_ids" {
  type        = list(string)
  default     = []
  description = "Optional NSG OCIDs attached to the OKE Kubernetes API endpoint."
}

variable "vcn_cidr" {
  type = string
  validation {
    condition = var.vcn_cidr == null || try(
      cidrhost(var.vcn_cidr, 0) == split("/", var.vcn_cidr)[0] &&
      can(cidrnetmask(var.vcn_cidr)) && can(cidrsubnet(var.vcn_cidr, 8, 2)),
      false,
    )
    error_message = "Provide a canonical IPv4 network CIDR with room for the derived OKE subnets."
  }
}

variable "api_endpoint_public" {
  type    = bool
  default = true
}

variable "node_pool_name" {
  type        = string
  default     = ""
  description = "Primary node pool display name. Empty defaults to <cluster_name>-pool."
}

variable "node_pool_size" {
  type    = number
  default = 3
  validation {
    condition     = var.node_pool_size >= 1 && var.node_pool_size <= 12
    error_message = "node_pool_size must be 1-12."
  }
}

variable "node_shape" {
  type    = string
  default = "VM.Standard.E5.Flex"
}

variable "node_ocpus" {
  type    = number
  default = 2
}

variable "node_memory_gbs" {
  type    = number
  default = 16
}

variable "node_image_gc_bootstrap_enabled" {
  type        = bool
  default     = false
  description = "Opt in to image GC bootstrap on future workers after saved-plan review."
}

variable "node_boot_volume_gbs" {
  type    = number
  default = 100
  validation {
    condition     = var.node_boot_volume_gbs >= 50
    error_message = "node_boot_volume_gbs must be >= 50 GiB. Use 100 GiB for future nodes; verify measured filesystem and image-cache headroom."
  }
}

variable "node_image_id" {
  type        = string
  description = "OKE-managed node image OCID (match node pool kubernetes_version). `oci ce node-pool-options get --node-pool-option-id all` -> sources."
}

variable "node_pool_nsg_ids" {
  type        = list(string)
  default     = []
  description = "Optional NSG OCIDs attached to primary node pool worker VNICs."
}

variable "initial_node_labels" {
  type        = map(string)
  default     = {}
  description = "Initial Kubernetes node labels applied to primary node pool nodes."
}

variable "cluster_freeform_tags" {
  type = map(string)
  default = {
    "project" = "octo-apm-demo"
  }
  description = "Freeform tags applied to the OKE cluster."
}

variable "node_pool_freeform_tags" {
  type = map(string)
  default = {
    "project" = "octo-apm-demo"
  }
  description = "Freeform tags applied to node pool resources."
}

variable "availability_domain_names" {
  type        = list(string)
  description = "Availability domain names returned for the target tenancy and region."
  validation {
    condition     = length(var.availability_domain_names) >= 1
    error_message = "Provide at least one AD name."
  }
}

variable "create_secondary_node_pool" {
  type        = bool
  default     = false
  description = "Opt-in toggle for an optional secondary node pool (pool-2)."
}

variable "secondary_node_pool_name" {
  type        = string
  default     = ""
  description = "Secondary node pool name. Empty defaults to <cluster_name>-pool-2."
}

variable "secondary_node_pool_kubernetes_version" {
  type        = string
  default     = ""
  description = "Kubernetes version for pool-2. Empty falls back to primary node pool version."
  validation {
    condition     = var.secondary_node_pool_kubernetes_version == "" || can(regex("^v1\\.(2[89]|3[0-7])\\.", var.secondary_node_pool_kubernetes_version))
    error_message = "secondary_node_pool_kubernetes_version must be empty or a supported OKE version (v1.28-v1.37)."
  }
}

variable "secondary_node_pool_size" {
  type    = number
  default = 1
  validation {
    condition     = var.secondary_node_pool_size >= 1 && var.secondary_node_pool_size <= 12
    error_message = "secondary_node_pool_size must be 1-12."
  }
}

variable "secondary_node_shape" {
  type    = string
  default = "VM.Standard.E5.Flex"
}

variable "secondary_node_ocpus" {
  type    = number
  default = 2
}

variable "secondary_node_memory_gbs" {
  type    = number
  default = 16
}

variable "secondary_node_boot_volume_gbs" {
  type    = number
  default = 100
  validation {
    condition     = var.secondary_node_boot_volume_gbs >= 50
    error_message = "secondary_node_boot_volume_gbs must be >= 50 GiB."
  }
}

variable "secondary_node_image_id" {
  type        = string
  default     = ""
  description = "Optional image OCID for pool-2. Empty reuses node_image_id."
}

variable "secondary_node_pool_nsg_ids" {
  type        = list(string)
  default     = []
  description = "Optional NSG OCIDs for pool-2. Empty reuses node_pool_nsg_ids."
}

variable "secondary_node_pool_labels" {
  type        = map(string)
  default     = {}
  description = "Initial Kubernetes node labels applied to pool-2."
}

variable "secondary_availability_domain_names" {
  type        = list(string)
  default     = []
  description = "Optional AD names for pool-2. Empty reuses availability_domain_names."
}

locals {
  vcn_id                    = var.create_vcn ? oci_core_vcn.this[0].id : var.existing_vcn_id
  k8s_api_subnet_id         = var.create_vcn ? oci_core_subnet.k8s_api[0].id : var.existing_k8s_api_subnet_id
  workers_subnet_id         = var.create_vcn ? oci_core_subnet.workers[0].id : var.existing_workers_subnet_id
  lb_subnet_id              = var.create_vcn ? oci_core_subnet.load_balancers[0].id : var.existing_lb_subnet_id
  pods_subnet_id            = var.cni_type == "OCI_VCN_IP_NATIVE" ? (var.create_vcn ? oci_core_subnet.pods[0].id : var.existing_pods_subnet_id) : ""
  primary_pool_name         = var.node_pool_name != "" ? var.node_pool_name : "${var.cluster_name}-pool"
  primary_pool_k8s_version  = var.node_pool_kubernetes_version != "" ? var.node_pool_kubernetes_version : var.kubernetes_version
  secondary_pool_name       = var.secondary_node_pool_name != "" ? var.secondary_node_pool_name : "${var.cluster_name}-pool-2"
  secondary_pool_k8s        = var.secondary_node_pool_kubernetes_version != "" ? var.secondary_node_pool_kubernetes_version : local.primary_pool_k8s_version
  secondary_pool_image_id   = var.secondary_node_image_id != "" ? var.secondary_node_image_id : var.node_image_id
  secondary_pool_nsg_ids    = length(var.secondary_node_pool_nsg_ids) > 0 ? var.secondary_node_pool_nsg_ids : var.node_pool_nsg_ids
  secondary_pool_ad_names   = length(var.secondary_availability_domain_names) > 0 ? var.secondary_availability_domain_names : var.availability_domain_names
  secondary_pool_subnet_ids = var.cni_type == "OCI_VCN_IP_NATIVE" && local.pods_subnet_id != "" ? [local.pods_subnet_id] : null
}

# ────────────────────────────────────────────────────────────────────────────
# Network (provisioned only when create_vcn = true)
# ────────────────────────────────────────────────────────────────────────────

resource "oci_core_vcn" "this" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "${var.cluster_name}-vcn"
  dns_label      = substr(replace(var.cluster_name, "-", ""), 0, 15)

  freeform_tags = var.cluster_freeform_tags

  lifecycle {
    precondition {
      condition     = var.vcn_cidr != null
      error_message = "Provide vcn_cidr when create_vcn is true."
    }
  }
}

resource "oci_core_internet_gateway" "this" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.this[0].id
  display_name   = "${var.cluster_name}-igw"
  enabled        = true
}

resource "oci_core_nat_gateway" "this" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.this[0].id
  display_name   = "${var.cluster_name}-nat"
}

data "oci_core_services" "all" {
  count = var.create_vcn ? 1 : 0
  filter {
    name   = "name"
    values = ["All .* Services In Oracle Services Network"]
    regex  = true
  }
}

resource "oci_core_service_gateway" "this" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.this[0].id
  display_name   = "${var.cluster_name}-sgw"
  services {
    service_id = data.oci_core_services.all[0].services[0].id
  }
}

# ── Public route table (for k8s API + LoadBalancer subnets) ─────────
resource "oci_core_route_table" "public" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.this[0].id
  display_name   = "${var.cluster_name}-rt-public"
  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.this[0].id
  }
}

# ── Private route table (for worker subnet — NAT + service GW only) ─
resource "oci_core_route_table" "private" {
  count          = var.create_vcn ? 1 : 0
  compartment_id = var.compartment_id
  vcn_id         = oci_core_vcn.this[0].id
  display_name   = "${var.cluster_name}-rt-private"
  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_nat_gateway.this[0].id
  }
  route_rules {
    destination       = data.oci_core_services.all[0].services[0].cidr_block
    destination_type  = "SERVICE_CIDR_BLOCK"
    network_entity_id = oci_core_service_gateway.this[0].id
  }
}

# ── Subnets ─────────────────────────────────────────────────────────
resource "oci_core_subnet" "k8s_api" {
  count                      = var.create_vcn ? 1 : 0
  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.this[0].id
  cidr_block                 = try(cidrsubnet(var.vcn_cidr, 8, 0), null)
  display_name               = "${var.cluster_name}-k8s-api"
  dns_label                  = "api"
  route_table_id             = var.api_endpoint_public ? oci_core_route_table.public[0].id : oci_core_route_table.private[0].id
  prohibit_public_ip_on_vnic = !var.api_endpoint_public
}

resource "oci_core_subnet" "workers" {
  count                      = var.create_vcn ? 1 : 0
  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.this[0].id
  cidr_block                 = try(cidrsubnet(var.vcn_cidr, 8, 1), null)
  display_name               = "${var.cluster_name}-workers"
  dns_label                  = "workers"
  route_table_id             = oci_core_route_table.private[0].id
  prohibit_public_ip_on_vnic = true
}

resource "oci_core_subnet" "load_balancers" {
  count                      = var.create_vcn ? 1 : 0
  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.this[0].id
  cidr_block                 = try(cidrsubnet(var.vcn_cidr, 8, 2), null)
  display_name               = "${var.cluster_name}-lb"
  dns_label                  = "lb"
  route_table_id             = oci_core_route_table.public[0].id
  prohibit_public_ip_on_vnic = false
}

resource "oci_core_subnet" "pods" {
  count                      = var.create_vcn && var.cni_type == "OCI_VCN_IP_NATIVE" ? 1 : 0
  compartment_id             = var.compartment_id
  vcn_id                     = oci_core_vcn.this[0].id
  cidr_block                 = try(cidrsubnet(var.vcn_cidr, 6, 1), null)
  display_name               = "${var.cluster_name}-pods"
  dns_label                  = "pods"
  route_table_id             = oci_core_route_table.private[0].id
  prohibit_public_ip_on_vnic = true
}

# ────────────────────────────────────────────────────────────────────────────
# OKE cluster (enhanced, configurable CNI)
# ────────────────────────────────────────────────────────────────────────────

resource "oci_containerengine_cluster" "this" {
  compartment_id     = var.compartment_id
  name               = var.cluster_name
  vcn_id             = local.vcn_id
  kubernetes_version = var.kubernetes_version
  type               = "ENHANCED_CLUSTER"

  lifecycle {
    precondition {
      condition     = var.create_vcn || try(length(trimspace(var.existing_vcn_id)) > 0, false)
      error_message = "Provide existing_vcn_id when create_vcn is false."
    }
    precondition {
      condition     = var.create_vcn || try(length(trimspace(var.existing_k8s_api_subnet_id)) > 0, false)
      error_message = "Provide existing_k8s_api_subnet_id when create_vcn is false."
    }
    precondition {
      condition     = var.create_vcn || try(length(trimspace(var.existing_workers_subnet_id)) > 0, false)
      error_message = "Provide existing_workers_subnet_id when create_vcn is false."
    }
    precondition {
      condition     = var.create_vcn || try(length(trimspace(var.existing_lb_subnet_id)) > 0, false)
      error_message = "Provide existing_lb_subnet_id when create_vcn is false."
    }
    precondition {
      condition     = var.create_vcn || var.cni_type != "OCI_VCN_IP_NATIVE" || try(length(trimspace(var.existing_pods_subnet_id)) > 0, false)
      error_message = "Provide existing_pods_subnet_id when create_vcn is false and cni_type is OCI_VCN_IP_NATIVE."
    }
  }

  endpoint_config {
    subnet_id            = local.k8s_api_subnet_id
    is_public_ip_enabled = var.api_endpoint_public
    nsg_ids              = length(var.endpoint_nsg_ids) > 0 ? var.endpoint_nsg_ids : null
  }

  cluster_pod_network_options {
    cni_type = var.cni_type
  }

  options {
    service_lb_subnet_ids = [local.lb_subnet_id]

    dynamic "kubernetes_network_config" {
      for_each = var.cni_type == "FLANNEL_OVERLAY" ? [1] : []
      content {
        pods_cidr     = var.pods_cidr
        services_cidr = var.services_cidr
      }
    }
  }

  freeform_tags = var.cluster_freeform_tags
}

resource "oci_containerengine_node_pool" "this" {
  cluster_id         = oci_containerengine_cluster.this.id
  compartment_id     = var.compartment_id
  name               = local.primary_pool_name
  kubernetes_version = local.primary_pool_k8s_version
  node_shape         = var.node_shape

  node_shape_config {
    ocpus         = var.node_ocpus
    memory_in_gbs = var.node_memory_gbs
  }

  node_metadata = var.node_image_gc_bootstrap_enabled ? {
    user_data = base64encode(file("${path.module}/cloud-init.sh"))
  } : null

  node_source_details {
    image_id                = var.node_image_id
    source_type             = "IMAGE"
    boot_volume_size_in_gbs = var.node_boot_volume_gbs
  }

  node_config_details {
    size    = var.node_pool_size
    nsg_ids = length(var.node_pool_nsg_ids) > 0 ? var.node_pool_nsg_ids : null
    dynamic "placement_configs" {
      for_each = var.availability_domain_names
      content {
        availability_domain = placement_configs.value
        subnet_id           = local.workers_subnet_id
      }
    }
    node_pool_pod_network_option_details {
      cni_type       = var.cni_type
      pod_subnet_ids = var.cni_type == "OCI_VCN_IP_NATIVE" && local.pods_subnet_id != "" ? [local.pods_subnet_id] : null
    }
  }

  dynamic "initial_node_labels" {
    for_each = var.initial_node_labels
    content {
      key   = initial_node_labels.key
      value = initial_node_labels.value
    }
  }

  freeform_tags = var.node_pool_freeform_tags
}

resource "oci_containerengine_node_pool" "secondary" {
  count              = var.create_secondary_node_pool ? 1 : 0
  cluster_id         = oci_containerengine_cluster.this.id
  compartment_id     = var.compartment_id
  name               = local.secondary_pool_name
  kubernetes_version = local.secondary_pool_k8s
  node_shape         = var.secondary_node_shape

  node_shape_config {
    ocpus         = var.secondary_node_ocpus
    memory_in_gbs = var.secondary_node_memory_gbs
  }

  node_metadata = var.node_image_gc_bootstrap_enabled ? {
    user_data = base64encode(file("${path.module}/cloud-init.sh"))
  } : null

  node_source_details {
    image_id                = local.secondary_pool_image_id
    source_type             = "IMAGE"
    boot_volume_size_in_gbs = var.secondary_node_boot_volume_gbs
  }

  node_config_details {
    size    = var.secondary_node_pool_size
    nsg_ids = length(local.secondary_pool_nsg_ids) > 0 ? local.secondary_pool_nsg_ids : null
    dynamic "placement_configs" {
      for_each = local.secondary_pool_ad_names
      content {
        availability_domain = placement_configs.value
        subnet_id           = local.workers_subnet_id
      }
    }
    node_pool_pod_network_option_details {
      cni_type       = var.cni_type
      pod_subnet_ids = local.secondary_pool_subnet_ids
    }
  }

  dynamic "initial_node_labels" {
    for_each = var.secondary_node_pool_labels
    content {
      key   = initial_node_labels.key
      value = initial_node_labels.value
    }
  }

  freeform_tags = var.node_pool_freeform_tags
}

output "cluster_id" {
  value = oci_containerengine_cluster.this.id
}

output "cluster_name" {
  value = oci_containerengine_cluster.this.name
}

output "node_pool_id" {
  value = oci_containerengine_node_pool.this.id
}

output "secondary_node_pool_id" {
  value = length(oci_containerengine_node_pool.secondary) > 0 ? oci_containerengine_node_pool.secondary[0].id : ""
}

output "vcn_id" {
  value = local.vcn_id
}

output "lb_subnet_id" {
  value       = local.lb_subnet_id
  description = "Use for OCI_LB_SUBNET_OCID in deploy/k8s manifests."
}

output "kubeconfig_hint" {
  value = "oci ce cluster create-kubeconfig --cluster-id ${oci_containerengine_cluster.this.id} --file $HOME/.kube/config --region <region> --token-version 2.0.0 --kube-endpoint ${var.api_endpoint_public ? "PUBLIC_ENDPOINT" : "PRIVATE_ENDPOINT"}"
}

moved {
  from = oci_core_vcn.this
  to   = oci_core_vcn.this[0]
}

moved {
  from = oci_core_internet_gateway.this
  to   = oci_core_internet_gateway.this[0]
}

moved {
  from = oci_core_nat_gateway.this
  to   = oci_core_nat_gateway.this[0]
}

moved {
  from = oci_core_service_gateway.this
  to   = oci_core_service_gateway.this[0]
}

moved {
  from = oci_core_route_table.public
  to   = oci_core_route_table.public[0]
}

moved {
  from = oci_core_route_table.private
  to   = oci_core_route_table.private[0]
}

moved {
  from = oci_core_subnet.k8s_api
  to   = oci_core_subnet.k8s_api[0]
}

moved {
  from = oci_core_subnet.workers
  to   = oci_core_subnet.workers[0]
}

moved {
  from = oci_core_subnet.load_balancers
  to   = oci_core_subnet.load_balancers[0]
}

moved {
  from = oci_core_subnet.pods
  to   = oci_core_subnet.pods[0]
}
