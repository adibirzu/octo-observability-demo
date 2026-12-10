"""Contract tests for CI/CD readiness guide and OKE Terraform reconciliation HCL."""
from __future__ import annotations

import re
import shutil
import subprocess
from pathlib import Path

import pytest


REPO_ROOT = Path(__file__).resolve().parents[1]
GUIDE_PATH = REPO_ROOT / "docs/CICD_DEVELOPMENT_GUIDE.md"
TF_ROOT = REPO_ROOT / "deploy/terraform"
TF_MAIN = TF_ROOT / "main.tf"
TF_VARS = TF_ROOT / "variables.tf"
OKE_MAIN = TF_ROOT / "modules/oke/main.tf"

REAL_OCID_RE = re.compile(r"ocid1\.[a-z0-9_]+\.[a-z0-9_-]*\.[a-z0-9_-]*\.[a-z0-9]{20,}")


def _hcl_var_block(text: str, name: str) -> str:
    match = re.search(rf'variable\s+"{re.escape(name)}"\s*\{{', text)
    assert match, f"Missing Terraform variable {name!r}"
    depth = 1
    idx = match.end()
    while depth and idx < len(text):
        if text[idx] == "{":
            depth += 1
        elif text[idx] == "}":
            depth -= 1
        idx += 1
    assert depth == 0, f"Unclosed variable block {name!r}"
    return text[match.start() : idx]


def test_cicd_guide_exists_and_has_required_sections() -> None:
    assert GUIDE_PATH.is_file(), f"Missing CI/CD developer guide at {GUIDE_PATH}"
    text = GUIDE_PATH.read_text(encoding="utf-8")
    lower = text.lower()

    required_tokens = [
        ".no-mistakes.yaml",
        "scripts/local_ci_gate.py",
        "make test",
        "make verify",
        "deploy/verify.sh",
        "helm",
        "terraform",
        "sbom-check",
        "gitleaks",
        "linux/amd64",
        "ocir-publish.yml",
        "workflow_dispatch",
        "refs/heads/main",
        "demo-registry-publish",
        "workflow-gateway",
        "octo-drone-shop",
        "enterprise-crm-portal",
        "octo-apm-java-demo",
        "octo-workflow-gateway",
        "rollout undo",
        "OCIR_PUSH_TOKEN",
        "OCIR_PUBLISH_CONFIG",
        "<VAULT_OCID>",
        "<OCIR_NAMESPACE>",
        "<OCI_TENANCY>",
        "<OCI_COMPARTMENT_OCID>",
    ]
    for token in required_tokens:
        assert token in text, f"Missing required CI/CD guide token: {token}"

    for phrase in (
        "coverage gap",
        "human approval",
        "digest",
        "rollback",
        "qemu",
        "services/browser-runner",
    ):
        assert phrase in lower, f"Missing required CI/CD guide topic: {phrase}"


def test_cicd_guide_contains_only_generic_placeholders() -> None:
    assert GUIDE_PATH.is_file(), f"Missing CI/CD developer guide at {GUIDE_PATH}"
    text = GUIDE_PATH.read_text(encoding="utf-8")

    assert not REAL_OCID_RE.search(text), "Real OCID leaked into CI/CD developer guide"
    # Disallow IPv4 addresses other than loopback, unspecified, and documentation addresses.
    allowed_prefixes = ("127.0.0.", "0.0.0.", "192.0.2.")
    for ip in re.findall(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", text):
        assert ip.startswith(allowed_prefixes), f"Unexpected literal IPv4 in guide: {ip}"


def test_terraform_reconciliation_hcl_defaults_and_secondary_pool() -> None:
    tf_main = TF_MAIN.read_text(encoding="utf-8")
    tf_vars = TF_VARS.read_text(encoding="utf-8")
    oke_main = OKE_MAIN.read_text(encoding="utf-8")

    # Aligned Kubernetes defaults + expanded version validation supporting v1.35.x / v1.36.x
    assert 'default     = "v1.31.1"' in _hcl_var_block(tf_vars, "oke_kubernetes_version") or (
        'default = "v1.31.1"' in _hcl_var_block(tf_vars, "oke_kubernetes_version")
    )
    k8s_block = _hcl_var_block(oke_main, "kubernetes_version")
    assert '"v1.31.1"' in k8s_block
    assert "3[0-7]" in k8s_block or "3[5-7]" in k8s_block, (
        "OKE kubernetes_version validation must allow v1.35.x and v1.36.x"
    )

    # Separate node pool k8s version aligned to v1.35.2 template
    pool_k8s_root = _hcl_var_block(tf_vars, "oke_node_pool_kubernetes_version")
    pool_k8s_mod = _hcl_var_block(oke_main, "node_pool_kubernetes_version")
    assert 'default     = ""' in pool_k8s_root
    assert 'default     = ""' in pool_k8s_mod

    # Aligned CNI defaults: FLANNEL_OVERLAY parameterized alongside OCI_VCN_IP_NATIVE
    cni_root = _hcl_var_block(tf_vars, "oke_cni_type")
    cni_mod = _hcl_var_block(oke_main, "cni_type")
    assert '"OCI_VCN_IP_NATIVE"' in cni_root
    assert '"OCI_VCN_IP_NATIVE"' in cni_mod
    assert "OCI_VCN_IP_NATIVE" in oke_main
    assert 'default     = null' in _hcl_var_block(tf_vars, "oke_pods_cidr")
    assert 'default     = null' in _hcl_var_block(tf_vars, "oke_services_cidr")

    # Parameterized existing-VCN reuse + NSGs + node labels
    for var_name in (
        "oke_create_vcn",
        "oke_existing_vcn_id",
        "oke_existing_k8s_api_subnet_id",
        "oke_existing_workers_subnet_id",
        "oke_existing_lb_subnet_id",
        "oke_endpoint_nsg_ids",
        "oke_node_pool_nsg_ids",
        "oke_node_pool_name",
        "oke_node_pool_labels",
    ):
        _hcl_var_block(tf_vars, var_name)
    assert "nsg_ids" in oke_main
    assert "initial_node_labels" in oke_main

    # Optional secondary node pool (pool-2) toggle defaulted to false
    sec_root = _hcl_var_block(tf_vars, "oke_create_secondary_node_pool")
    sec_mod = _hcl_var_block(oke_main, "create_secondary_node_pool")
    assert "default     = false" in sec_root or "default = false" in sec_root
    assert "default     = false" in sec_mod or "default = false" in sec_mod
    assert 'resource "oci_containerengine_node_pool" "secondary"' in oke_main
    assert "count              = var.create_secondary_node_pool ? 1 : 0" in oke_main or (
        "count = var.create_secondary_node_pool ? 1 : 0" in oke_main
    )

    # Root wiring forwards CNI, pool k8s version, reuse, NSGs, and pool-2 inputs
    for wired_attr in (
        "node_pool_kubernetes_version",
        "cni_type",
        "create_vcn",
        "endpoint_nsg_ids",
        "node_pool_nsg_ids",
        "create_secondary_node_pool",
    ):
        assert wired_attr in tf_main, f"Root module 'oke' missing attribute {wired_attr}"


def test_terraform_hcl_contains_no_hardcoded_ocids_ads_or_tenancy_literals() -> None:
    for tf_file in sorted(TF_ROOT.rglob("*.tf")):
        text = tf_file.read_text(encoding="utf-8")
        assert not REAL_OCID_RE.search(text), f"Hardcoded OCID in {tf_file}"
        assert not re.search(r"\b[\w-]+:[A-Z]{2}-[A-Z]+-\d+-AD-\d+\b", text), f"Hardcoded availability domain in {tf_file}"


def test_terraform_fmt_check_passes() -> None:
    terraform = shutil.which("terraform")
    if terraform is None:
        pytest.skip("terraform CLI not installed")
    res = subprocess.run(
        [terraform, "fmt", "-check", "-recursive", str(TF_ROOT)],
        capture_output=True,
        text=True,
        check=False,
    )
    assert res.returncode == 0, f"terraform fmt -check failed:\n{res.stdout}\n{res.stderr}"


def test_existing_network_resource_addresses_are_migrated():
    text = OKE_MAIN.read_text(encoding="utf-8")
    for address in ("oci_core_vcn.this", "oci_core_internet_gateway.this", "oci_core_nat_gateway.this", "oci_core_service_gateway.this", "oci_core_route_table.public", "oci_core_route_table.private", "oci_core_subnet.k8s_api", "oci_core_subnet.workers", "oci_core_subnet.load_balancers", "oci_core_subnet.pods"):
        assert re.search(r"moved\s*\{\s*from\s*=\s*" + re.escape(address) + r"\s+to\s*=\s*" + re.escape(address) + r"\[0\]\s*\}", text), address
