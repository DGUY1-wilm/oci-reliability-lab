# Issues and fixes

Problems hit while building and running this lab, in the order they happened,
with what caused them and how each was fixed.

## Setup

### 1. OCI config file saved as `config.txt`
- **What went wrong:** Notepad appended `.txt`, so the file was `~/.oci/config.txt`.
  It was also empty, because the config lines had been typed into PowerShell
  (which tried to run them as commands) instead of into the file.
- **Fix:** pasted the config into the file, saved it, and renamed it to `config` with
  no extension (`Rename-Item`).
- **Lesson:** Terraform and the OCI SDK look for exactly `~/.oci/config`. Check with
  `Get-ChildItem $HOME\.oci`.

### 2. `401-NotAuthenticated, Failed to verify the HTTP(S) Signature`
- **What went wrong:** two API keys had been generated in the console. `~/.oci/config`
  had the fingerprint of the newer one, but `~/.oci/oci_api_key.pem` was the older,
  deleted key. The newer key was still in Downloads.
- **How it was diagnosed:** computed each key file's fingerprint locally and
  compared it with the config:
  ```bash
  openssl rsa -in key.pem -pubout -outform DER | openssl md5 -c
  ```
  The `.oci` key didn't match. The one in Downloads did.
- **Fix:** replaced the key file. The first `Move-Item` failed because the old file
  was read-only for the user (from the `icacls` lockdown). Granted full control, deleted
  the old file, moved the new one in, and locked it down again. `terraform plan`
  then succeeded.

## Deploy

### 3. `500-InternalError, Out of host capacity` (Ampere A1)
- **What went wrong:** Oracle had no free Ampere A1 capacity in Ashburn. AD-1
  failed, then AD-2, then AD-3.
- **Side effect:** the first apply had already created 11 of 17 resources (network,
  IAM, topic, subscription, budget) before the instance failed. Terraform's state
  kept track of them, so later applies only needed to add the remaining 6.
- **Fix:** see #4 and #5. Switching zones is one variable (`ad_index`).

### 4. `400-LimitExceeded` (E2.1.Micro fallback)
- **What went wrong:** the retry script fell back to the free AMD micro shape in
  AD-1 and got `LimitExceeded`.
- **How it was diagnosed:** queried the Limits API. The micro limit is **per AD**:
  `vm-standard-e2-1-micro-count` = 0 in AD-1, **2 in AD-2**, 0 in AD-3. A1 limits were
  fine; that failure was purely capacity.
- **Fix:** changed `scripts/try_capacity.ps1` to only try the micro shape in AD-2.

### 5. Manual retries were slow
- **What went wrong:** editing `terraform.tfvars` and re-running plan/apply for each
  zone and shape by hand was slow and error-prone.
- **Fix:** `scripts/try_capacity.ps1` loops through every valid free shape/AD
  combination. It:
  - pauses 3 minutes between rounds and backs off on rate limits,
  - stops immediately on any non-capacity error,
  - on success, writes the winning shape and AD into `terraform.tfvars` so later applies don't move the server.

  It got an E2.1.Micro in AD-2 on the first round.

### 6. 1 GB of RAM on the micro shape
- **Risk:** `dnf` and `pip install` (the OCI SDK is large) can get OOM-killed on 1 GB.
- **Fix:** a `bootcmd` in cloud-init creates a 2 GB swap file on any instance with
  less than 2 GB of RAM, before packages install. It's skipped on A1. Setup finished
  successfully in about 20 minutes.
- **Side effect:** the `cpu-high` alarm fired once during setup (22:53 UTC) while
  packages were installing, then cleared. This was expected load, not a fault.

### 7. Ansible's package step was very slow on the micro shape
- **What went wrong:** the first playbook run sat on "Install Python packaging tools"
  for more than 10 minutes.
- **How it was diagnosed:** `/var/log/dnf.log` on the VM showed dnf loading metadata for
  every enabled repo. `ol9_oci_included`, which the playbook doesn't need, took 6.5 minutes
  by itself. Only about 500 MB of RAM was usable, so dnf was working out of swap.
- **Fix:** stopped the run while it was still loading metadata, and limited the task to
  the two repos it needs (`ol9_baseos_latest`, `ol9_appstream`). That run took 6.5 minutes
  for the package step, and later runs took about 37 seconds using cached metadata.

## Found by the failure experiments

Details are in [experiments.md](experiments.md).

| Issue | Status |
|---|---|
| Blocking port 8080 caused a 10-minute outage that **no alarm detected**, because the health probe runs on the instance. | Documented; see the [postmortem](postmortems/2026-12-08-port-block.md) action items. |
| At 100% disk, `/health` failed (`ENOSPC`) while `GET /` still returned 200. The health check is stricter than the user path. | Documented. |
| `app-unhealthy` flapped (OK → FIRING → OK) after the disk was cleaned up, sending two extra emails. | Documented. |
| `latency-high` fired once at 23:43 UTC, after the experiments ended. | Cause not investigated. |
