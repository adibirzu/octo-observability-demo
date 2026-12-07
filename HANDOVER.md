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
