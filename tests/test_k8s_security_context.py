"""Security controls and frozen parsed contracts for stateless workloads."""

import copy
import hashlib
import json
from pathlib import Path

import pytest
import yaml

ROOT = Path(__file__).resolve().parents[1]
POD_SECURITY = {
    "runAsNonRoot": True,
    "runAsUser": 10001,
    "runAsGroup": 10001,
    "fsGroup": 10001,
    "seccompProfile": {"type": "RuntimeDefault"},
}
CONTAINER_SECURITY = {
    "allowPrivilegeEscalation": False,
    "readOnlyRootFilesystem": True,
    "capabilities": {"drop": ["ALL"]},
}


def pod_spec(document):
    if document.get("kind") == "Deployment":
        return document["spec"]["template"]["spec"]
    if document.get("kind") == "CronJob":
        return document["spec"]["jobTemplate"]["spec"]["template"]["spec"]
    return None


def original_contract(documents):
    documents = copy.deepcopy(documents)
    for document in documents:
        pod = pod_spec(document)
        if pod is None:
            continue
        for obj, fields in [(pod, POD_SECURITY)] + [
            (container, CONTAINER_SECURITY) for container in pod["containers"]
        ]:
            context = obj.get("securityContext", {})
            for field in fields:
                context.pop(field, None)
            if not context:
                obj.pop("securityContext", None)
        for container in pod["containers"]:
            mounts = container.get("volumeMounts", [])
            mounts[:] = [m for m in mounts if m.get("name") != "runtime-tmp"]
            if not mounts:
                container.pop("volumeMounts", None)
        volumes = pod.get("volumes", [])
        volumes[:] = [v for v in volumes if v.get("name") != "runtime-tmp"]
        if not volumes:
            pod.pop("volumes", None)
    return hashlib.sha256(
        json.dumps(documents, sort_keys=True, separators=(",", ":")).encode()
    ).hexdigest()


ORIGINAL_CONTRACTS = {
    "services/object-pipeline/k8s/deployment.yaml": "097a7d6e16f609784f02fe15a9fe2c1f4c0eeec506297c18794e27ad539c20c6",
    "services/async-worker/k8s/deployment.yaml": "10c321d702748067cc1609523e80034eb9f978015599d50857ca33fc4c5a552c",
    "services/otel-gateway/k8s/deployment.yaml": "d365a9b5ff5ab8da88d98afb5c7dabe756da5c6c34b7099bd1427b576b69585b",
    "services/remediator/k8s/deployment.yaml": "117385b9456af3bc828a6287a87c89968865a7abb75656bc753e47b9d1780bfb",
    "services/remediator/k8s/hpa-autorevert-cronjob.yaml": "0b8b020020c032e07526b855d6bcd38c6c9ebd297401941967bb2e6bc09b0448",
    "deploy/k8s/shop/workflow-gateway.yaml": "b49f637db375fa86cb95b5fe2cd957ccb843e59243990008a7c3d31b0a380991",
    "shop/deploy/k8s/workflow-gateway.yaml": "ab6db18eb9afd89ef7a93df274ff08743bf3f61cbd2a8ad7c38cd027ac7e765b",
    "deploy/k8s/oke/workflow-gateway/deployment.yaml": "a799dd0b018ad86f452cfce500a84d1de142a25ac30b26a2c12579bc0c2046b9",
    "deploy/k8s/oke/crm/invoice-reconcile-cronjob.yaml": "bfe5d9e20e7737ba3cd656d1e03c3ee4d08996d83d929860561c8f65d083f459",
}


@pytest.mark.parametrize("manifest", ORIGINAL_CONTRACTS)
def test_runtime_security_context(manifest):
    documents = list(yaml.safe_load_all((ROOT / manifest).read_text()))
    workloads = [pod_spec(doc) for doc in documents if pod_spec(doc) is not None]
    assert workloads, manifest
    for pod in workloads:
        for field, expected in POD_SECURITY.items():
            assert pod.get("securityContext", {}).get(field) == expected, field
        assert {"name": "runtime-tmp", "emptyDir": {}} in pod["volumes"]
        for container in pod["containers"]:
            for field, expected in CONTAINER_SECURITY.items():
                assert container.get("securityContext", {}).get(field) == expected, (
                    field
                )
            assert {"name": "runtime-tmp", "mountPath": "/tmp"} in container[
                "volumeMounts"
            ]


@pytest.mark.parametrize("manifest,expected", ORIGINAL_CONTRACTS.items())
def test_original_manifest_contract_is_preserved(manifest, expected):
    documents = list(yaml.safe_load_all((ROOT / manifest).read_text()))
    assert original_contract(documents) == expected
