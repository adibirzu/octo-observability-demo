import re
import shutil
import subprocess
from zipfile import ZipFile

import pytest

from test_sbom_orm_and_cp_pipeline import ROOT, STACKS, hcl_attributes, hcl_block_body


PRIVATE_TOPOLOGY = re.compile(
    r"\b(?:10\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])|192\.168)\.\d{1,3}\.\d{1,3}\b"
    r"|\b[\w-]+:[A-Z]{2}-[A-Z]+-\d+-AD-\d+\b"
    r"|\b[\w-]+(?:\.[\w-]+)*\.(?:internal|cluster\.local)\b",
    re.I,
)
OCID = re.compile(r"\bocid1\.[a-z0-9]+\.oc[0-9]+\.[a-z0-9-]*\.[a-z0-9-]+", re.I)
DOMAIN_INPUT = re.compile(
    r'^\s*(?:(?:\w*(?:domain|host|url|endpoint)|default)\s*=\s*["\']|default:\s*["\']?)'
    r'(?:https?://)?(?P<host>[\w-]+(?:\.[\w-]+)+)(?=[/"\':\s]|$)',
    re.M,
)
DOCKERFILES = subprocess.check_output(
    ["git", "ls-files", "-z", "*Dockerfile*"], cwd=ROOT, text=True,
).strip("\0").split("\0")


def identifier_findings(name, content):
    for lineno, line in enumerate(content.splitlines(), 1):
        if OCID.search(line):
            yield name, lineno, "literal OCID"
        match = DOMAIN_INPUT.search(line)
        if match and not match["host"].endswith((".test", ".invalid", ".example")):
            host = match["host"]
            if re.search(r"\.[a-z]{2,}$", host, re.I) and not host.startswith("VM."):
                yield name, lineno, "literal domain"


def portability_findings(name, content):
    yield from identifier_findings(name, content)
    for lineno, line in enumerate(content.splitlines(), 1):
        if PRIVATE_TOPOLOGY.search(line):
            yield name, lineno, "private topology"
        if re.search(r'\b192\.0\.2\.\d+/\d+\b', line):
            yield name, lineno, "literal lab CIDR"

    for variable in ("oke_cluster_name", "cluster_name"):
        header = f'variable "{variable}"'
        if header in content:
            attributes = hcl_attributes(hcl_block_body(content, header))
            if attributes.get("default") not in (None, '"observability-lab-oke"'):
                yield name, variable, "deployment-specific cluster default"


def test_oke_terraform_sources_are_portable():
    sources = (
        path for directory in ("deploy", "shop/deploy")
        for root in ("terraform", "resource-manager")
        for path in (ROOT / directory / root).rglob("*")
        if ".terraform" not in path.relative_to(ROOT).parts
        and (path.suffix == ".tf" or path.name in {"schema.yaml", "terraform.tfvars.example"})
    )
    assert not [
        finding for path in sources
        for finding in portability_findings(path.relative_to(ROOT), path.read_text())
    ]


def test_oke_network_uses_explicit_cidr_and_configurable_api_endpoint():
    terraform = ROOT / "deploy/terraform"
    variables = (terraform / "variables.tf").read_text()
    root = (terraform / "main.tf").read_text()
    module = (terraform / "modules/oke/main.tf").read_text()
    assert hcl_attributes(hcl_block_body(variables, 'variable "oke_vcn_cidr"'))["default"] == "null"
    assert "default" not in hcl_attributes(hcl_block_body(module, 'variable "vcn_cidr"'))
    inputs = hcl_attributes(hcl_block_body(root, 'module "oke"'))
    assert inputs["vcn_cidr"] == "var.oke_vcn_cidr"
    assert inputs["api_endpoint_public"] == "var.oke_api_endpoint_public"
    assert "is_public_ip_enabled = var.api_endpoint_public" in module
    assert "prohibit_public_ip_on_vnic = !var.api_endpoint_public" in module


def test_oke_null_cidr_is_allowed_only_when_reusing_network():
    module = (ROOT / "deploy/terraform/modules/oke/main.tf").read_text()
    cidr = hcl_block_body(module, 'variable "vcn_cidr"')
    vcn = hcl_block_body(module, 'resource "oci_core_vcn" "this"')
    assert hcl_attributes(cidr).get("nullable") != "false"
    assert re.search(r"var\.vcn_cidr\s*==\s*null\s*\|\|", cidr)
    assert re.search(r"var\.vcn_cidr\s*!=\s*null", vcn)


def test_oke_null_cidr_plan_modes(tmp_path):
    terraform = shutil.which("terraform")
    openssl = shutil.which("openssl")
    source = ROOT / "deploy/terraform"
    if not terraform or not openssl or not (source / ".terraform/providers").is_dir():
        pytest.skip("Terraform, OpenSSL and an initialized OCI provider are required")
    stack = tmp_path / "terraform"
    shutil.copytree(source, stack, ignore=shutil.ignore_patterns(".terraform", "*.tfstate*", "*.tfvars"))
    (stack / ".terraform").symlink_to(source / ".terraform", target_is_directory=True)
    key = tmp_path / "synthetic-key.pem"
    subprocess.run([openssl, "genrsa", "-out", str(key), "2048"], check=True, capture_output=True)
    (stack / "test-provider.tf").write_text(f'''provider "oci" {{
  tenancy_ocid = "synthetic-tenancy"
  user_ocid = "synthetic-user"
  fingerprint = "00:00:00:00:00:00:00:00:00:00:00:00:00:00:00:00"
  private_key_path = "{key}"
  region = "us-phoenix-1"
}}
''')
    (stack / "test.tfvars").write_text('''
compartment_id = "synthetic-compartment"
waf_log_group_id = "synthetic-log"
la_namespace = "synthetic"
la_log_group_id = "synthetic-log"
create_oke = true
oke_create_vcn = false
oke_vcn_cidr = null
oke_node_image_id = "synthetic-image"
oke_availability_domain_names = ["synthetic-ad"]
oke_existing_vcn_id = "synthetic-vcn"
oke_existing_k8s_api_subnet_id = "synthetic-api"
oke_existing_workers_subnet_id = "synthetic-workers"
oke_existing_lb_subnet_id = "synthetic-lb"
oke_existing_pods_subnet_id = "synthetic-pods"
''')
    command = [terraform, f"-chdir={stack}", "plan", "-refresh=false", "-input=false", "-no-color", "-var-file=test.tfvars"]
    reuse = subprocess.run(command, capture_output=True, text=True, timeout=60)
    assert reuse.returncode == 0, reuse.stdout + reuse.stderr
    create = subprocess.run(
        [*command, "-target=module.oke[0].oci_core_vcn.this", "-var=oke_create_vcn=true"],
        capture_output=True, text=True, timeout=60,
    )
    assert create.returncode != 0
    assert "Provide vcn_cidr when create_vcn is true." in create.stderr


@pytest.mark.parametrize(("source", "packager", "filename"), STACKS)
def test_generated_orm_archives_are_portable(source, packager, filename, tmp_path):
    subprocess.run(
        ["bash", str(ROOT / packager / "stack-package.sh"), "--output-dir", str(tmp_path)],
        cwd=ROOT, check=True, capture_output=True,
    )
    with ZipFile(tmp_path / filename) as archive:
        assert archive.testzip() is None
        assert not [name for name in archive.namelist() if OCID.search(name)]
        repository_defaults = set()
        if source == "deploy/compute/terraform":
            repo_url = re.search(r"^repo_url: (\S+)$", (ROOT / "mkdocs.yml").read_text(), re.M)[1]
            repository_defaults = {f'default = "{repo_url}.git"', f'default: "{repo_url}.git"'}
        findings = []
        for name in archive.namelist():
            if name.endswith("/"):
                continue
            content = archive.read(name).decode()
            if repository_defaults and name in {"schema.yaml", "variables.tf"}:
                # The Compute bootstrap clones this project's public source repository.
                content = "\n".join(
                    "" if line.strip() in repository_defaults else line for line in content.splitlines()
                )
            findings.extend(portability_findings(name, content))
        assert not findings


@pytest.mark.parametrize("dockerfile", DOCKERFILES)
def test_dockerfile_uses_https_apt_sources_and_readable_runtime_assets(dockerfile):
    lines = (ROOT / dockerfile).read_text().replace("\\\n", " ").splitlines()
    stage = []
    findings = []
    readable_mode = re.compile(r"--chmod=0?[4567][4567][4567]\s")
    for line in (line.strip() for line in lines):
        if line.startswith("FROM "):
            stage.clear()
        if line.startswith("RUN ") and re.search(r"\bapt(?:-get)?\s+update\b", line):
            before_update = re.split(r"\bapt(?:-get)?\s+update\b", line, maxsplit=1)[0]
            if not any("/etc/apt" in step and "https:" in step for step in [*stage, before_update]):
                findings.append("APT update without HTTPS source setup")
        if line.startswith("USER ") and line.split()[1] not in {"root", "0", "0:0"}:
            copies = [
                i for i, step in enumerate(stage)
                if step.startswith("COPY ") and not readable_mode.search(step)
            ]
            if copies and not any("chmod -R a+rX" in step for step in stage[copies[-1] + 1:]):
                findings.append("runtime COPY has no recursive read/traverse permission step")
        if line.startswith("COPY ") and any(step.startswith("USER ") for step in stage):
            if not readable_mode.search(line):
                findings.append("COPY after USER has no explicit readable mode")
        stage.append(line)
    assert not findings
