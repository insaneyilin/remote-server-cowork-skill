# Provider Notes

## Cloud Notebook / DSW / Managed Workspace

- Confirm whether the workspace path persists across image save, restart, and instance replacement.
- Keep task artifacts under a single directory so they can be pulled back before rebuilding the instance.
- Saving a custom image may preserve installed packages but not necessarily every mounted workspace path; verify provider behavior.
- Managed notebooks may expose SSH through a port mapping, NLB, DNAT, or EIP. Prefer the narrowest access that satisfies the task.

## GPU VM Provider

- Record instance type, GPU model, disk type, image name, driver/CUDA stack, and region.
- If provisioning is manual, ask the user before starting/stopping instances or changing instance size.
- If provisioning is automated, require a teardown or cost-control plan.

## Jump Host / VPC

- Prefer SSH config with `ProxyJump` or `ProxyCommand` so task commands remain simple.
- Keep the local private key local; use agent forwarding only if the user explicitly accepts the risk.
- Do not assume the agent can reach private network endpoints directly.

## Containers

- If the remote task runs inside Docker, record image tag/digest, mounted directories, GPU runtime flags, and UID/GID behavior.
- Sync files to the host path that is actually mounted into the container.
- Pull artifacts from the container or mounted volume before deleting containers.

## Public Access

- Opening public SSH or service ports is a security decision, not a routine implementation detail.
- Prefer IP allowlists, short-lived access, and minimal exposed ports.
- Document port mappings and close them when no longer needed.
