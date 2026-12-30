<!-- ABOUTME: README for the OCI Always Free ARM Terraform stack. -->
<!-- ABOUTME: Covers quick start, configuration, free-tier limits, and teardown. -->

# oci-alwaysfree-tf-stack

Terraform stack that provisions an Always Free ARM instance on Oracle Cloud, with VCN, subnet, and internet gateway. Auto-discovers the availability domain and latest image of the chosen Ubuntu release so you don't need to look up region-specific OCIDs.

---

## What this builds

* 1 VCN
* 1 Public Subnet
* 1 Internet Gateway
* A managed default security list with public Tailscale UDP and optional scoped Bootstrap SSH
* Up to 2 ARM Compute Instances (2 OCPUs total)
* Up to 12GB Memory
* Up to 200GB Block Storage

---

## Prerequisites

* An active OCI account ([sign up for Always Free](https://www.oracle.com/cloud/free/)).
* [Terraform](https://developer.hashicorp.com/terraform/install) installed.
* OCI CLI installed and configured with API keys — see Oracle's [Required Keys and OCIDs](https://docs.oracle.com/en-us/iaas/Content/API/Concepts/apisigningkey.htm) guide for the full walkthrough. Quick version:
  ```bash
  uv tool install oci-cli   # or: pipx install oci-cli
  oci setup config           # generates ~/.oci/config + API key pair
  # Then upload ~/.oci/oci_api_key_public.pem to:
  # OCI Console → Profile → My profile → API keys → Add API key
  ```
* An SSH key pair (`ssh-keygen -t ed25519` if you don't have one).

---

## Quick Start / How to Use

1. Copy the example variables file:
   ```bash
   cp terraform.tfvars.example terraform.tfvars
   ```

2. Edit `terraform.tfvars` — only two values are required:
   ```bash
   # Find your compartment (tenancy) OCID:
   oci iam compartment list --query 'data[0]."compartment-id"' --raw-output

   # List available regions:
   oci iam region list --query 'data[*].name' --raw-output
   ```

3. Run the preflight check to catch config issues before they become cryptic Terraform errors:
   ```bash
   ./preflight.sh
   ```

4. Deploy:
   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

---

## Managing Several Servers

`server.sh` runs several servers from one checkout, for example one per OCI
account. Each server keeps its settings and state in `servers/<name>/`, which
Git ignores. Back up that folder: losing the state means Terraform no longer
knows the server.

1. Add the account's API key to `~/.oci/config` as its own profile:
   ```ini
   [alice]
   user=ocid1.user.oc1..aaaa...
   fingerprint=...
   tenancy=ocid1.tenancy.oc1..aaaa...
   region=eu-frankfurt-1
   key_file=~/.oci/alice.pem
   ```

2. Create the settings and edit `servers/alice/terraform.tfvars`. The new file
   already selects the profile with the same name:
   ```bash
   ./server.sh new alice
   ```

3. Deploy:
   ```bash
   ./server.sh alice init
   ./server.sh alice plan
   ./server.sh alice apply
   ./server.sh alice output
   ```

To move an existing single-server setup, create `servers/<name>/` and move
`terraform.tfvars`, `terraform.tfstate` and `terraform.tfstate.backup` into it.
`preflight.sh` checks only the single-server setup in the project root.

---

## File Structure

```
oci-alwaysfree-tf-stack/
├── main.tf                  # Provider, data sources, networking, compute
├── variables.tf             # Input variables (2 required, 14 with defaults)
├── outputs.tf               # IPs, OCIDs for downstream use
├── terraform.tfvars.example # Copy to terraform.tfvars and fill in
├── preflight.sh             # Pre-deploy validation (OCI auth, keys, config)
├── server.sh                # Manages several servers, one folder each under servers/
├── tests/                   # terraform test + Bats preflight suites
└── .gitignore               # Ignores tfstate, .terraform/, and tfvars
```

---

## Configuration

Only `compartment_id` and `region` are required. Everything else has sensible defaults.

| Variable | Type | Default | Description |
|----------|------|---------|-------------|
| `compartment_id` | `string` | *required* | OCID of the compartment (usually your tenancy OCID) |
| `region` | `string` | *required* | OCI region identifier (e.g., `us-chicago-1`) |
| `availability_domain_index` | `number` | `0` | Index into the AD list. Change if your preferred AD is full. |
| `ssh_public_key` | `string` | `null` | SSH public key string. If null, reads from `ssh_public_key_path`. |
| `ssh_public_key_path` | `string` | `~/.ssh/id_ed25519.pub` | Path to SSH public key file (used when `ssh_public_key` is null) |
| `name_prefix` | `string` | `"oci-arm"` | Prefix for resource display names and DNS labels |
| `ocpus` | `number` | `2` | ARM OCPUs (Always Free max: 2 total) |
| `memory_in_gbs` | `number` | `12` | Memory in GB (Always Free max: 12 total) |
| `boot_volume_size_in_gbs` | `number` | `50` | Boot volume in GB (OCI minimum 50; Always Free max: 200 total) |
| `assign_public_ip` | `bool` | `true` | Keep a public IP for outbound Internet access through the Internet Gateway |
| `bootstrap_ssh_cidr` | `string` | `null` | Temporary workstation IPv4 `/32` allowed to reach public SSH; null allows no public SSH through this variable |
| `public_tcp_ports` | `set(number)` | `[]` | TCP ports open to any IPv4 address (e.g., `[22, 80, 443]`) |
| `public_udp_ports` | `set(number)` | `[]` | UDP ports open to any IPv4 address, in addition to Tailscale (41641) |
| `oci_profile` | `string` | `null` | Profile in `~/.oci/config` to authenticate with; null uses the provider default |
| `ubuntu_version` | `string` | `"24.04"` | Ubuntu release for new instances (e.g., `26.04`); existing instances keep their installed system |
| `dns_prefix` | `string` | `null` | Prefix for the DNS labels; null derives it from `name_prefix` |

**Renaming an existing server:** changing `name_prefix` alone also changes the DNS labels, which makes Terraform delete and recreate the network and the instance. Set `dns_prefix` to the old prefix without hyphens (e.g., `ociarm` for `oci-arm`) to change only the display names.

---

## Accessing the Instance

**SSH in** once the instance is running:
   ```bash
   terraform apply -var='bootstrap_ssh_cidr=198.51.100.42/32'
   ssh -i ~/.ssh/your-key ubuntu@$(terraform output -raw instance_public_ip)
   ```

Use only the workstation's current public IPv4 address with `/32`. After a
tested Tailscale handoff, close public SSH while retaining the public IP for
outbound traffic:

```bash
# Remove bootstrap_ssh_cidr from terraform.tfvars, or set it to null there.
terraform apply
terraform output -json bootstrap_ssh_access
```

The stack manages the VCN's default security list, so `terraform apply` replaces
any rules added there by hand. To keep services such as SSH or a web server
public, list their ports in `terraform.tfvars`:

```hcl
public_tcp_ports = [22, 80, 443]
public_udp_ports = [5520]
```

Including `22` opens SSH to the whole Internet, regardless of `bootstrap_ssh_cidr`.

---

## Always Free Guardrails

The defaults stay within free-tier limits. If you change them, make sure the totals across all your instances stay under these caps:

| Resource | This stack uses | Always Free limit |
|----------|----------------|-------------------|
| ARM OCPUs | 2 | 2 total |
| Memory | 12 GB | 12 GB total |
| Boot volume | 50 GB | 200 GB total |
| Instances | 1 | Up to 2 ARM + 2 AMD |
| VCN | 1 | Included |

**Cost Disclaimer: While this targets the Always Free tier, you are ultimately responsible for checking your OCI billing dashboard to ensure you haven't exceeded limits or selected the wrong region/shapes.**

---

## Tearing Down

```bash
terraform destroy
```

Removes the instance, VCN, subnet, and gateway. Terraform state tracks what was created, so the destroy is clean and complete.

---

## Troubleshooting

- **Intermittent 401-NotAuthenticated from Terraform**: Check that your PEM key file (`~/.oci/oci_api_key.pem`) ends cleanly with `-----END PRIVATE KEY-----` and nothing after it. The OCI CLI's Python SDK tolerates trailing junk, but the Terraform provider's Go SDK does not — it causes random auth failures where some API calls succeed and others don't. The `preflight.sh` script checks for this automatically.

- **"Python X.Y not found" from OCI CLI**: Install with `uv tool install oci-cli` or `pipx install oci-cli` to use an isolated Python environment instead of depending on the system Python.

## Notes

- **OCI authentication**: The provider uses `~/.oci/config` by default. See the [OCI Terraform provider docs](https://registry.terraform.io/providers/oracle/oci/latest/docs) for alternatives (env vars, instance principal, etc.).

- **Public IP lifecycle**: Keep `assign_public_ip = true` in this Internet Gateway topology so the instance retains outbound Internet access. Set `bootstrap_ssh_cidr = null` after Tailscale handoff to remove public SSH ingress.

- **Finding your OCIDs**:
  ```bash
  # Compartment (tenancy OCID)
  oci iam compartment list --query 'data[0]."compartment-id"' --raw-output

  # Available regions
  oci iam region list --query 'data[*].name' --raw-output
  ```
