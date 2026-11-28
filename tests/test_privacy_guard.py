import importlib.util
from pathlib import Path


spec = importlib.util.spec_from_file_location(
    "privacy_guard", Path(__file__).resolve().parents[1] / "tools/privacy_guard.py"
)
privacy_guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(privacy_guard)
findings = privacy_guard.findings


def test_detects_sensitive_patterns_without_returning_values():
    sample = "\n".join([
        "ocid1.instance.oc1.." + "a" * 60,
        "-----BEGIN PRIVATE KEY-----",
        "/Users/alice/private/project.txt",
    ])
    assert findings(sample) == {"oci_identifier", "private_key", "local_path"}


def test_accepts_benign_examples():
    sample = "\n".join([
        "<COMPARTMENT_OCID>", "127.0.0.1", "0.0.0.0/0",
        "secretName: application-credentials", "https://docs.oracle.com/",
        "customer@example.invalid", "ocid1.instance.oc1..<example>",
    ])
    assert findings(sample) == set()
