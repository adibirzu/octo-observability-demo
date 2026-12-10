# HANDOVER.md - adibirzu/octo-observability-demo

## 2026-12-07 status snapshot

Verified against origin/main at `278eb7d658d8` on 2026-12-07.

## Development workflow

Start from a fresh checkout of `main`. Follow the repository's validation instructions and submit changes for review. Use synthetic data for examples and live validation.

## Authoritative files

| File | Purpose |
| --- | --- |
| [README.md](README.md) | Project overview |
| [docs/GETTING-STARTED.md](docs/GETTING-STARTED.md) | Local setup |
| [docs/CONFIGURATION.md](docs/CONFIGURATION.md) | Runtime inputs |
| [docs/local-ci-gate.md](docs/local-ci-gate.md) | Local validation |
| [docs/ORM-AND-PIPELINE.md](docs/ORM-AND-PIPELINE.md) | Deployment and packaging |

## Recently landed on main

- #173 made Kubernetes and container deployment inputs portable.
- #159 added build identity and tightened dependency updates.
- #121 split readiness and liveness and redacted readiness errors.

## Currently open PRs

Open at verification time. The list shows recent dependency updates.

- [#175](https://github.com/adibirzu/octo-observability-demo/pull/175), [#174](https://github.com/adibirzu/octo-observability-demo/pull/174), [#172](https://github.com/adibirzu/octo-observability-demo/pull/172), [#171](https://github.com/adibirzu/octo-observability-demo/pull/171), [#170](https://github.com/adibirzu/octo-observability-demo/pull/170), [#169](https://github.com/adibirzu/octo-observability-demo/pull/169), [#166](https://github.com/adibirzu/octo-observability-demo/pull/166).

## What remains to be done

- Verify the container build and Kubernetes startup for the pinned release image.
- Check demo data and trace readback separately from service readiness.
- Review open dependency upgrades against each service's supported runtime.

## 2026-12-10 status snapshot

OCD-840 consolidation is based on `origin/main` at `7d502dc278eeadda8eebf10215ebfc25bb5d1210`.

- Integrated stateless Kubernetes security contexts and their local contract tests.
- Added optional OKE network and pool configuration, preserving main's portability and network defaults. Terraform state moves preserve existing network resource addresses; changing network mode or VCN ownership still requires an owner-reviewed plan. No live plan or deployment was performed.
- Main already contains the Go and browser package dependency changes. Added the gateway error regression test and updated GitHub Actions versions; the existing source SBOM remains current for unchanged package inputs.
- Locally verified: `make test` passed 1,032 tests with 10 skips in an isolated Python 3.12 environment; gateway Go tests and vet and browser-runner tests passed. `make sbom-check` passed. Provider behavior and release acceptance remain unverified.
- `make verify` passed with warnings for skipped Kubernetes API discovery and separate non-Python suites. Browser-runner tests passed; collector YAML and pipeline checks passed, but the collector binary was unavailable. Review a fresh secret scan before any release.

## 2026-12-10 AGY review follow-up

- Existing-network OKE accepts a null VCN CIDR and requires the applicable network IDs; creating a VCN requires a CIDR. VCN tags follow the configured cluster tags. CI checkout and Python actions use commit pins.
- Locally verified: a synthetic, refresh-disabled Terraform plan for the root stack succeeded in existing-network mode. Targeted plans rejected a missing CIDR for a new VCN and a blank native-CNI pod subnet. These plans do not verify real OCI resources or authorize deployment.
- The current host's `make verify` encounters an incompatible MkDocs dependency (`pymdownx.twemoji_db` import). Re-run the gate in the previously documented isolated environment before release.
