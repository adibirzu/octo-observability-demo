# CI/CD Development Guide (`octo-observability-demo`)

Operational and engineering guide for local validation, native container builds, manual OCIR publishing, per-application digest rollouts/rollbacks, secret boundaries, human approval gates, and OKE Terraform reconciliation.

> **Safety & Privacy Rule:** Keep all real OCIDs, IP addresses, tenancy names, compartments, namespaces, and credentials out of Git, workflow logs, and shared reports. Use generic placeholders (`<VAULT_OCID>`, `<OCIR_NAMESPACE>`, `<OCI_TENANCY>`, `<OCI_COMPARTMENT_OCID>`) in all documentation and templates.

---

## 1. Local Validation Gates (`no-mistakes` + `make verify`)

Run local gates before pushing or opening a pull request. Every gate separates offline deterministic checks from network-dependent checks.

### 1.1 `no-mistakes` Local CI Gate (`.no-mistakes.yaml` + `scripts/local_ci_gate.py`)

On current main, `.no-mistakes.yaml` delegates `test` and `lint` commands to `scripts/local_ci_gate.py`:

```bash
# Offline default (runs inside macOS sandbox-exec with `(deny network*)`, isolated temporary HOME, and stripped env):
python3.11 scripts/local_ci_gate.py --mode lint --receipt .gate/local-ci-receipt.json
python3.11 scripts/local_ci_gate.py --mode test --receipt .gate/local-ci-receipt.json

# Explicit outbound-permitted mode (required for mkdocs --strict mermaid2 URL check, pip-audit-shop, pip-audit-crm):
python3.11 scripts/local_ci_gate.py --mode all --allow-online --receipt .gate/local-ci-receipt-online.json
```

Key invariants enforced by `scripts/local_ci_gate.py`:
- **Offline fail-closed default:** Online steps (`mkdocs-strict`, `pip-audit-shop`, `pip-audit-crm`) fail nonzero with `status: "unavailable"` unless `--allow-online` is explicitly passed.
- **Mode-scoped `--step` selection:** Passing a `lint` step under `--mode test` (or an empty selection) exits `2`.
- **Clean-worktree guard & private receipts:** Receipt and log outputs require `0600` regular files under `.gate/` (never symlinks, never committed).

### 1.2 Repository Gates (`make test`, `make verify`, SBOM, Helm, Terraform, `gitleaks`)

Run these directly on any branch (including before `lab-local-ci-gate` merges):

```bash
# 1. Full local Python & docs test gate (contract + docs strict + per-app isolated pytest)
make test

# 2. SBOM declaration freshness & public-output privacy guard
make sbom-check
python3 tools/public_sbom.py --check sbom/octo-observability-demo.cdx.json

# 3. Unified deployment dry-run (bash -n, --help, ORM zip packaging, YAML, Helm template/lint, Terraform fmt/validate, compose, mkdocs --strict, Python suites, template smoke)
make verify

# 4. Standalone Helm & Terraform checks
helm template octo-apm-demo deploy/helm/octo-apm-demo \
  --namespace octo-drone-shop \
  --set namespaces.create=false \
  --set global.dnsDomain=verify.example.invalid \
  --set global.image.tenancy=verify-placeholder \
  --set global.image.tag=verify \
  --set ingress.tls.secretName=verify-tls >/dev/null
helm lint deploy/helm/octo-apm-demo \
  --set namespaces.create=false \
  --set global.dnsDomain=verify.example.invalid \
  --set global.image.tenancy=verify-placeholder \
  --set global.image.tag=verify \
  --set ingress.tls.secretName=verify-tls

terraform fmt -check -recursive deploy/terraform
terraform -chdir=deploy/terraform init -backend=false -input=false -no-color
terraform -chdir=deploy/terraform validate -no-color

# 5. Secret scan (repository history/tree + staged index)
gitleaks detect --source . --redact --no-banner
gitleaks git --pre-commit --staged --redact --no-banner
```

### 1.3 Coverage Gap (`lab-local-ci-gate` vs `deploy/verify.sh`) & Follow-Up Wiring Plan

| Gate Check | `deploy/verify.sh` (`make verify`) | `scripts/local_ci_gate.py` (`8a7f55b7`) | Follow-Up Wiring After `lab-local-ci-gate` Merges |
| --- | --- | --- | --- |
| Python contract + per-app suites (`shop`, `crm`, `services/*`, `tools/traffic-generator`, `deploy/wizard`) | Covered | Covered (offline `sandbox-exec`) | Keep in `local_ci_gate.py --mode test` |
| SBOM freshness & public check (`generate_sbom.py --check`, `public_sbom.py --check`) | `make verify` runs `sbom-check` prereq | Covered (`lint`) | Keep in `local_ci_gate.py --mode lint` |
| `gitleaks` (`detect` + staged + pre-commit) | Not run | Covered (`lint`) | Keep in `local_ci_gate.py --mode lint` |
| `mkdocs build --strict` & `pip-audit` | `mkdocs` covered (warns if offline) | Covered (`--allow-online`; `unavailable` offline) | Keep strict `--allow-online` classification |
| Go `workflow-gateway` (`go vet`, `go test -race`) | Not run | Covered (`lint` & `test`) | Fix lands via `o2a-lab-go-deps` |
| Shell `bash -n` & `--help` across `deploy/**/*.sh` | Covered | **GAP** | Add `deploy-shell-syntax` & `deploy-shell-help` offline `lint` steps |
| Helm `template` + `lint` + incomplete-secret rejection | Covered | **GAP** | Add `helm-lint-template` offline `lint` step |
| Terraform `fmt -check` + `init -backend=false` + `validate` | Covered (warns on registry offline) | **GAP** | Add `terraform-fmt-check` (offline `lint`) + `terraform-validate` (`--allow-online` unless local plugin mirror is configured) |
| ORM stack zip packaging (`deploy/resource-manager`, `deploy/compute`) & `deploy/compute/validate.sh` | Covered | **GAP** | Add `orm-package-check` and `compute-validate` offline `test` steps |
| Docker Compose config & FastAPI template smoke | Covered | **GAP** | Add `compose-config` (`lint`) and `template-smoke` (`test`) offline steps |
| `services/browser-runner` (Playwright/TS), `services/otel-gateway` (shell), `services/apm-java-demo` (`mvn test`) | Warns on non-Python runners | **GAP** | Wire `services/otel-gateway/tests/test_config_validates.sh`, `services/browser-runner` test list/spec check, and optional `mvn -B -f services/apm-java-demo/pom.xml test` |

---

## 2. Container Build Policy & Manual `ocir-publish.yml` Dispatch

### 2.1 Native `linux/amd64` Builder Policy (Never Local ARM QEMU)

- **Mandatory architecture:** Production and demo OKE nodes run `x86_64` (`linux/amd64`). All OCIR images **must** be built on a native `x86_64`/`linux/amd64` host or GitHub-hosted `ubuntu-latest` (`x86_64`) runner.
- **No ARM QEMU emulation:** Never use `docker/setup-qemu-action`, `binfmt`, or `docker buildx --platform linux/amd64` on an Apple Silicon (ARM64) workstation. `deploy/oke/build-push-images.sh` explicitly rejects `arm64`/`Darwin` hosts when targeting `linux/amd64`.

### 2.2 `ocir-publish.yml` Manual `main`-Only Workflow

`.github/workflows/ocir-publish.yml` is a strictly manual, approval-gated publisher:
- **Trigger & Branch Lock:** `workflow_dispatch` only (`inputs.source_sha`, 40 lowercase hex characters). Runs **only** when `github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'` and verifies `git merge-base --is-ancestor "$SOURCE_SHA" origin/main`.
- **Protected Environment:** Job targets `environment: demo-registry-publish` (configure required reviewers, prevent self-review, restrict branch to `main`).
- **Matrix Roles (`max-parallel: 1`):** `shop`, `crm`, `java-apm`, `workflow-gateway` (resolved exclusively from `deploy/cp-pipeline-manifest.json` — never from untrusted dispatch paths).
- **Security & Provenance Gates (before push):**
  1. Verifies runner architecture `uname -m == x86_64` and builds with `platforms: linux/amd64`, `load: true`, `push: false`, `provenance: false`, and `org.opencontainers.image.revision=<SOURCE_SHA>`.
  2. Generates CycloneDX SBOM (`image-raw.cdx.json`) and full vulnerability inventory (`image-vulns-raw.json`) via Trivy (`v0.76.2`).
  3. Runs blocking vulnerability gate: `severity: HIGH,CRITICAL`, `ignore-unfixed: "true"`, `exit-code: "1"`.
  4. Sanitizes public SBOM & vulnerability summary with `tools/public_sbom.py` (never uploads raw Trivy output).
  5. Only in the final `Publish the scanned image` step does `tools/publish_ocir_image.py` receive `0600` temp credential files, verify `linux/amd64`, UID `10001`, and `revision == source_sha`, push `sha-<SOURCE_SHA>-<GITHUB_RUN_ID>-<GITHUB_RUN_ATTEMPT>`, inspect remote digest via `docker buildx imagetools inspect`, and write `public/receipt.json` (`role`, `source_sha`, `digest`).
- **Release Workflow Distinction:** `.github/workflows/orm-and-sbom-release.yml` runs on `release: [published]` (or package-only `workflow_dispatch`) to publish ORM archives (`octo-stack.zip`, `octo-compute-stack.zip`), source/image SBOMs, and GHCR digest attestations. It does **not** touch private OCIR credentials or deploy to OKE.

---

## 3. Per-App Digest Rollout & Rollback Flow

Never deploy `:latest` to OKE. Promote images per application using the immutable `sha256` digest (or verified immutable `sha-<SOURCE_SHA>-<RUN_ID>-<ATTEMPT>` tag mapped to that digest) from each `demo-image-<role>` workflow artifact's `public/receipt.json`.

### 3.1 Image Mapping

| Role (`ocir-publish.yml`) | Repository Name | Namespace | Kubernetes Deployment | Readiness Endpoint |
| --- | --- | --- | --- | --- |
| `shop` | `octo-drone-shop` | `octo-drone-shop` | `deployment/octo-drone-shop` | `/ready` (port `8080`) |
| `crm` | `enterprise-crm-portal` | `enterprise-crm` | `deployment/enterprise-crm-portal` | `/ready` (port `8080`) |
| `java-apm` | `octo-apm-java-demo` | `octo-drone-shop` | `deployment/octo-apm-java-demo` | `/actuator/health/readiness` (port `8080`) |
| `workflow-gateway` | `octo-workflow-gateway` | `octo-drone-shop` | `deployment/octo-workflow-gateway` | `/health` (port `8090`) |

### 3.2 Per-App Digest Rollout Procedure (After Explicit Human Approval)

1. **Verify receipt & context (read-only):**
   - Extract `digest` (`sha256:<64-hex>`) and `source_sha` from `public/receipt.json` in artifact `demo-image-<role>`.
   - Confirm active `kubectl config current-context` matches `<OKE_CLUSTER_NAME>`.
   - Inspect current image digest: `kubectl get deploy/<deployment> -n <namespace> -o jsonpath='{.spec.template.spec.containers[0].image}'`.
2. **Dry-run before apply:**
   - **Manifest path (`deploy/oke/deploy-oke.sh`):** run with `APPLY=false SERVER_DRY_RUN=true` first (`IMAGE_TAG=<VERIFIED_TAG>`).
   - **Helm path (`deploy/helm/octo-apm-demo`):** render with `helm template` and diff (`helm upgrade --dry-run`) targeting the component's `.image.tag` (or digest-pinned image reference).
   - **Targeted per-app digest pin (`kubectl set image`):**
     ```bash
     # Example for Shop (repeat for crm, java-apm, workflow-gateway only after per-app approval):
     kubectl set image deployment/octo-drone-shop \
       app="<OCIR_REGION>.ocir.io/<OCIR_NAMESPACE>/octo-drone-shop@<SHA256_DIGEST>" \
       -n octo-drone-shop --dry-run=server
     ```
3. **Apply approved rollout & monitor:**
   ```bash
   kubectl set image deployment/<DEPLOYMENT_NAME> \
     app="<OCIR_REGION>.ocir.io/<OCIR_NAMESPACE>/<REPO>@<SHA256_DIGEST>" \
     -n <NAMESPACE>
   kubectl rollout status deployment/<DEPLOYMENT_NAME> -n <NAMESPACE> --timeout=240s
   ```
   Confirm `READY` pods, `GET /ready` (or `/actuator/health/readiness` / `/health`), and `/api/observability/melts` before proceeding to the next service.

### 3.3 Per-App Rollback Procedure

```bash
# Inspect deployment revision history
kubectl rollout history deployment/<DEPLOYMENT_NAME> -n <NAMESPACE>

# Immediate rollback to previous ReplicaSet (or specify --to-revision=<N>)
kubectl rollout undo deployment/<DEPLOYMENT_NAME> -n <NAMESPACE>
kubectl rollout status deployment/<DEPLOYMENT_NAME> -n <NAMESPACE> --timeout=240s

# If managed via Helm release:
helm history octo-apm-demo -n octo-drone-shop
helm rollback octo-apm-demo <REVISION> -n octo-drone-shop
```

Keep previous OCIR digests and pull credentials intact until the post-rollout observation window passes.

---

## 4. Secret & Configuration Locations (Generic Placeholders Only)

| Secret / Config | Store / Location | Keys / Contents (Placeholders Only) |
| --- | --- | --- |
| OCIR publish credentials | GitHub Environment `demo-registry-publish` | `OCIR_PUSH_TOKEN` (dedicated service user auth token), `OCIR_PUBLISH_CONFIG` (`{"registry":"<OCIR_REGION>.ocir.io","namespace":"<OCIR_NAMESPACE>","username":"<OCIR_NAMESPACE>/<OCI_SERVICE_USER>","repositories":{"shop":"<SHOP_REPO>","crm":"<CRM_REPO>","java-apm":"<JAVA_REPO>","workflow-gateway":"<WG_REPO>"}}`) |
| OCI Vault & CSI binding | OCI Vault (`<VAULT_OCID>`) + `deploy/k8s/oke/common/secret-provider-class.yaml` | `<VAULT_SECRET_OCID_AUTH_TOKEN>`, `<VAULT_SECRET_OCID_ORACLE_PASSWORD>`, `<VAULT_SECRET_OCID_APM_PRIVATE_DATAKEY>`, etc. |
| OKE runtime Secrets | K8s namespaces `octo-drone-shop` & `enterprise-crm` | `octo-auth`, `octo-atp`, `octo-atp-wallet`, `octo-oci-config` (`<OCI_COMPARTMENT_OCID>`), `octo-apm`, `octo-logging`, `ocir-pull-secret`, optional `octo-sso`, `octo-llmetry` |
| Terraform inputs & remote state | Local gitignored `deploy/terraform/terraform.tfvars` (`chmod 0600`) + OCI Object Storage `backend.tf` | `<OCI_COMPARTMENT_OCID>`, `<OCI_TENANCY>`, `<OCIR_NAMESPACE>`, `<TF_STATE_BUCKET>`, `<EXISTING_VCN_OCID>`, `<OKE_CLUSTER_OCID>` |
| Local gate & audit artifacts | Gitignored `.gate/` (`chmod 0700`, files `chmod 0600`) | Private OCI/K8s readbacks (`*-private.json`), gate receipts, RED/GREEN logs |

---

## 5. Explicit Human Approval Gates

Automated agents and CI workflows **must stop for explicit human approval** before any of the following actions:

| Gate | Scope & Pre-Checks Required |
| --- | --- |
| **1. IAM & OCIR Registry Setup** | Creating/modifying OCI compartment policies, dedicated push service user, auth tokens (`OCIR_PUSH_TOKEN`), or private OCIR repositories. |
| **2. Cluster Pull & App Secrets** | Creating or rotating `ocir-pull-secret`, `octo-auth`, `octo-atp`, `octo-atp-wallet`, `octo-apm`, or Vault secret bindings on OKE. |
| **3. GitHub Protected Environment Secrets** | Configuring `demo-registry-publish` reviewers, branch protection (`main` only), and setting `OCIR_PUSH_TOKEN` / `OCIR_PUBLISH_CONFIG`. |
| **4. First & Every `ocir-publish.yml` Dispatch** | Verifying reviewed 40-char `source_sha` on `main`, confirming `demo-registry-publish` rules, and approving the GitHub Environment deployment gate. |
| **5. Per-App Digest Rollouts & LB Cutovers** | Approving each `kubectl set image` / `helm upgrade` / `deploy-oke.sh` / `wire-existing-lb-backends.sh` rollout after `APPLY=false` dry-run review. |
| **6. Infrastructure / Terraform / Destructive Changes** | Running `terraform apply`, creating optional `pool-2` (`oke_create_secondary_node_pool = true`), upgrading cluster/node-pool K8s versions, or deleting images/resources — only after reviewing saved `terraform show` plan output. |
| **7. Git Merge, Push & Release** | Merging PRs, pushing branches, or publishing GitHub Releases (`orm-and-sbom-release.yml`). |

---

## 6. OKE Terraform Reconciliation Reference

`deploy/terraform/modules/oke/main.tf` and `deploy/terraform/variables.tf` support parameterized reconciliation against existing OKE clusters without hardcoding OCIDs, AD names, or tenancy values:
- Control-plane default `v1.31.1` is unchanged; the optional node-pool Kubernetes version falls back to the control-plane version.
- `oke_cni_type` defaults to `OCI_VCN_IP_NATIVE`. For `FLANNEL_OVERLAY`, provide pod and service CIDRs explicitly.
- `oke_create_vcn = false` + `oke_existing_*` subnet/VCN inputs and `oke_endpoint_nsg_ids` / `oke_node_pool_nsg_ids` / `oke_node_pool_labels` support importing an existing shared-VCN cluster.
- `oke_create_secondary_node_pool = false` gates an optional secondary `pool-2` (`unverified` until an approved plan/apply window).
- Changing network mode or VCN ownership can replace or destroy resources; moved blocks only preserve addresses for existing counted resources. Review a saved plan and state migration with the owner before any apply. Wait for any active live node pool transition (`UPDATING` -> `ACTIVE`) before running `terraform import` and a read-only `terraform plan`. Never run `terraform apply` without explicit human approval.
