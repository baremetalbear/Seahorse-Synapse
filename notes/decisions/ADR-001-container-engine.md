# ADR-001: Podman as the container engine for the POC

- Date: 2026-12-12
- Status: accepted

## Context

Both engines are installed on the development machine: Podman 4.9.3 and Docker 29.10.2 with
Compose v5.8.1. `scripts/engine.sh` detects either, and `compose.yaml` must work with whichever
is chosen, so the project does not force the decision.

The consideration that actually differs for this project is **how a rootless engine maps file
ownership and SELinux labels on bind mounts**. Seahorse bind-mounts two host paths into the
container:

- `container/conf/seahorse.conf`, which the PostgreSQL server must read at start
- `container/initdb/`, which the entrypoint runs on first boot

Under rootless Podman the container's `postgres` user is mapped through a user namespace to an
unprivileged host UID, so a file readable by the host user is not automatically readable inside
the container. On an SELinux host the mount also needs a `:Z` (private relabel) or `:z` (shared
relabel) suffix, or the server fails to read the config with a permission error that does not
mention SELinux. Docker running as a root daemon does not hit either problem, which is exactly
why the difference is worth recording: a `compose.yaml` that works under Docker can fail under
Podman, and the error message does not say why.

## Options

| Option | For | Against |
| --- | --- | --- |
| Podman | Rootless and daemonless, closer to the hardened enterprise posture; no root daemon on the laptop; the same image builds for the Nexus scan | Bind-mount ownership and SELinux labelling must be handled explicitly; `podman compose` shells out to an external provider and its behaviour varies by version |
| Docker | Root daemon makes bind mounts "just work"; Compose v5 is the reference implementation | A root daemon is a weaker security posture and is increasingly restricted on enterprise builds |

## Decision

Use **Podman**. `ENGINE=docker` remains supported as an override through `scripts/engine.sh`,
so the project is not locked in.

## Consequences

- Easier: matches the direction the enterprise is moving; no root daemon to run or trust.
- Harder: every bind mount in `compose.yaml` needs its ownership and, on SELinux hosts, its
  `:Z` or `:z` suffix reasoned about. Expect the first config-mount failure to look like an
  unexplained permission error.
- Revisit if: `podman compose` proves unstable against this `compose.yaml`, in which case switch
  with `ENGINE=docker` and record the reason here.
