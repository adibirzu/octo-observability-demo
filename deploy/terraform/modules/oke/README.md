# OKE module

Provisions an enhanced OKE cluster (default `OCI_VCN_IP_NATIVE` CNI, or optional `FLANNEL_OVERLAY`) sized for octo-apm-demo when the tenancy does not already have one, or imports/reconciles an existing shared-VCN cluster when `oke_create_vcn = false`. Opt-in via `create_oke = true` in the root `terraform.tfvars`.

## What it creates

| Resource | Notes |
|---|---|
| VCN `192.0.2.1/16` | Configurable via `vcn_cidr`; skipped when `create_vcn = false`. |
| Internet Gateway | Public egress for k8s API + LB subnets (when `create_vcn = true`). |
| NAT Gateway | Outbound egress for private worker subnet (when `create_vcn = true`). |
| Service Gateway | Private connectivity to OCI services (OCIR, ATP wallet, object storage; when `create_vcn = true`). |
| Subnets | `k8s-api` (public), `workers` (private), `lb` (public), and `pods` (private, /18, created only when `cni_type = "OCI_VCN_IP_NATIVE"`). |
| OKE cluster | Enhanced cluster (`ENHANCED_CLUSTER`), configurable `cni_type` (`OCI_VCN_IP_NATIVE` default or `FLANNEL_OVERLAY`). |
| Primary node pool | Default 3 × VM.Standard.E5.Flex · 2 OCPU · 16 GiB mem · 100 GB future-node default boot volume (override via `oke_node_boot_volume_gbs`), pool version defaults to the cluster version. |
| Secondary node pool (`pool-2`) | Opt-in via `create_secondary_node_pool = true` (`oke_create_secondary_node_pool = true`); off by default (`false`). |

The future-worker default changes from 93 GB to 100 GB. Existing boot disks are not shrunk.
Review all private input overrides and the authoritative saved plan before changing a live pool.
Image GC bootstrap is opt-in through `node_image_gc_bootstrap_enabled = true` in this module,
or `oke_node_image_gc_bootstrap_enabled = true` at the root. Both default to false.
When enabled, future-node user data passes image GC high/low thresholds of 75/60 percent through the OKE bootstrap.
The saved-plan run against the real stack needs separate operator GO.
See [storage hygiene](../../../../site/operations/storage-hygiene.md) for scope, validation, and approval steps.

## Inputs you must supply

```hcl
compartment_id            = "<OCI_COMPARTMENT_OCID>"
availability_domain_names = ["<AD_1>", "<AD_2>", "<AD_3>"]
node_image_id             = "<OKE_NODE_IMAGE_OCID>"   # OKE-managed image
```

Get the managed node image OCID matching your k8s version:

```bash
oci ce node-pool-options get --node-pool-option-id all --profile DEFAULT \
    | jq '.data.sources[] | select(."source-name" | test("OKE.*Oracle-Linux-8.*")) | {image_id: ."image-id", source_name: ."source-name"}' \
    | head -30
```

## Outputs consumed downstream

| Output | Downstream use |
|---|---|
| `cluster_id` | `oci ce cluster create-kubeconfig --cluster-id ...` |
| `lb_subnet_id` | `OCI_LB_SUBNET_OCID` env var on shop + crm deployments. |
| `vcn_id` | Peering, additional subnets, network policy debugging. |

## Post-apply steps

```bash
# 1. Kubeconfig
oci ce cluster create-kubeconfig \
    --cluster-id $(terraform output -raw cluster_id) \
    --file ~/.kube/config \
    --region $TF_VAR_region \
    --token-version 2.0.0 \
    --kube-endpoint PUBLIC_ENDPOINT \
    --profile DEFAULT

kubectl config rename-context $(kubectl config current-context) <OCI_PROFILE>-oke

# 2. Namespaces + imagePullSecret (if not using instance-principal OCIR pull)
kubectl create namespace octo-drone-shop
kubectl create namespace enterprise-crm
```
