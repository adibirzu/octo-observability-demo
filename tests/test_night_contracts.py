from pathlib import Path
import subprocess

import yaml

ROOT = Path(__file__).resolve().parents[1]


def test_helm_probes_split():
    output = subprocess.check_output(["helm", "template", "test", "deploy/helm/octo-apm-demo", "--set", "global.image.tenancy=synthetic", "--set", "secrets.create=false"], cwd=ROOT, text=True)
    docs = list(yaml.safe_load_all(output))
    deployments = [d for d in docs if d and d.get("kind") == "Deployment"]
    containers = [c for d in deployments if d["metadata"]["name"] in {"octo-drone-shop", "enterprise-crm-portal", "octo-workflow-gateway"} for c in d["spec"]["template"]["spec"]["containers"]]
    found = 0
    for c in containers:
        assert c["livenessProbe"]["httpGet"]["path"] == "/health"
        assert c["readinessProbe"]["httpGet"]["path"] == "/ready"
        found += 1
    assert found == 3


def test_go_ci_job():
    workflow = yaml.safe_load((ROOT / ".github/workflows/tests.yml").read_text())
    jobs = workflow["jobs"].values()
    assert any("go vet ./..." in str(job) and "go test ./..." in str(job) and "shop/services/workflow-gateway" in str(job) for job in jobs)


def test_dependabot_covers_manifests():
    updates = yaml.safe_load((ROOT / ".github/dependabot.yml").read_text())["updates"]
    coverage = {(u["package-ecosystem"], u["directory"]) for u in updates}
    expected = {("npm", "/services/browser-runner"), ("maven", "/services/apm-java-demo")}
    expected |= {("pip", "/" + str(p.parent.relative_to(ROOT))) for p in ROOT.glob("**/pyproject.toml") if not any(part.startswith(".") for part in p.relative_to(ROOT).parts)}
    expected |= {("docker", "/" + str(p.parent.relative_to(ROOT))) for p in ROOT.glob("**/Dockerfile") if not any(part.startswith(".") for part in p.relative_to(ROOT).parts)}
    assert expected <= coverage
