# Setup: OCI account to running service

Technical walkthrough. Commands are for Windows PowerShell; macOS/Linux
equivalents are straightforward. For a plain-language overview, see
[GETTING_STARTED.md](../GETTING_STARTED.md). Rough time: 1.5–2 hours, mostly waiting.

## 0. Cost rules (read first)

| Rule | Why |
|---|---|
| **Do not click "Upgrade to Pay As You Go."** | A Free Tier account cannot bill your card. PAYG can. |
| Only create **Always Free-eligible** resources. | During the 30-day trial, anything else quietly spends the $300 credit, and is stopped/deleted when the trial ends. |
| A1: **≤ 4 OCPU / 24 GB total**. This lab uses 1 OCPU / 6 GB. | Free limit is account-wide, not per instance. |
| Block storage: **≤ 200 GB total, boot volumes included**. This lab uses 50 GB. | `preserve_boot_volume = false` stops orphaned boot volumes from piling up. |
| Notifications email: **1,000/month free**. | Alarms don't repeat, so a normal week sends maybe 20. |
| Don't use services you haven't checked against the [Always Free list](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm) (Health Checks, APM, Functions, OKE add-ons, etc.). | Some of these are free, some aren't, and the limits change. Check before you use one. |

Terraform also creates a $1 budget with an alert on **any** actual spend in the
lab compartment (`budget.tf`). It reacts slowly, so treat it as a backstop.

## 1. Account and home region

1. Sign up at oracle.com/cloud/free (you handle the card verification).
   **Do this early.** Account provisioning is sometimes delayed or flagged for review.
2. **Home region is permanent, and Always Free resources only exist in it.**
   Latency doesn't matter for this lab; free capacity does. Ashburn
   (`us-ashburn-1`) frequently has no Ampere A1 capacity (this lab hit that in
   all three ADs). If you can, pick a less busy region. If A1 is full, the
   AMD micro shape fallback works (see Troubleshooting).
3. After login, turn on MFA for your user (Profile → Security / My profile → MFA).

## 2. Compartment

Console → Identity & Security → Compartments → Create:
- Name `reliability-lab`, parent = root. Copy its **OCID**.

Grab the **tenancy OCID** too: Profile menu → Tenancy → OCID.

## 3. API signing key for Terraform (no CLI needed)

1. Console → Profile → **My profile** → **API keys** → **Add API key** →
   *Generate API key pair* → **Download private key** → **Add**.
2. Move the key out of Downloads:
   ```powershell
   New-Item -ItemType Directory -Force "$HOME\.oci"
   Move-Item "$HOME\Downloads\*.pem" "$HOME\.oci\oci_api_key.pem"
   ```
3. The console now shows a **Configuration file preview**. Paste it into
   `$HOME\.oci\config` and change `key_file` to the real path:
   ```ini
   [DEFAULT]
   user=ocid1.user.oc1..xxxx
   fingerprint=aa:bb:cc:...
   tenancy=ocid1.tenancy.oc1..xxxx
   region=us-chicago-1
   key_file=C:\Users\<you>\.oci\oci_api_key.pem
   ```
4. Lock down the key file to your user only:
   ```powershell
   icacls "$HOME\.oci\oci_api_key.pem" /inheritance:r /grant:r "$($env:USERNAME):(R)"
   ```

> **Never commit** `~/.oci/config`, any `.pem`, or `terraform.tfvars`.
> They live outside the repo and the `.gitignore` blocks them anyway.
> If a key ever leaks: delete it under My profile → API keys right away, then create a new one.

Optional but handy: OCI CLI for checking alarm state from the terminal:
`pip install oci-cli`, then `oci iam region list` to test auth.

## 4. SSH key and your IP

```powershell
ssh-keygen -t ed25519 -f "$HOME\.ssh\oci_lab" -C "oci-reliability-lab"
(Invoke-RestMethod https://ifconfig.me/ip) + "/32"   # -> admin_cidr
```
If your IP changes (different network), update `admin_cidr` and `terraform apply`.

## 5. Deploy

```powershell
cd terraform
Copy-Item terraform.tfvars.example terraform.tfvars   # then edit it
terraform init
terraform plan -out tfplan      # read it: 1 instance, A1.Flex, 1 OCPU, 6 GB, 50 GB boot
terraform apply tfplan
```

Then:
1. **Confirm the subscription email** from OCI Notifications. Without this, no alerts arrive.
2. Configure the server with Ansible (next section), then verify:
   ```powershell
   curl.exe -s http://<public_ip>:8080/health
   ssh -i $HOME\.ssh\oci_lab opc@<public_ip>
   ```
3. On the VM:
   ```bash
   systemctl status reliability-app health-reporter.timer
   journalctl -u health-reporter -n 5     # expect "failed_metrics=0"
   ```
4. Console → Observability → Monitoring → Metrics Explorer → compartment
   `reliability-lab`, namespace `reliability_lab`: `app_health` should be 1.
   Allow a few minutes for new IAM policies to take effect.
5. Console → Monitoring → Alarm definitions: 5 alarms, all **OK**.

## 6. Configure the server with Ansible

Terraform builds the infrastructure; Ansible installs and configures the app.
Ansible needs Linux, so on Windows run it from Ubuntu under WSL
(`wsl --install -d Ubuntu`). One-time setup, inside Ubuntu as root:

```bash
apt-get update && apt-get install -y python3-venv openssh-client
python3 -m venv /opt/ansible && /opt/ansible/bin/pip install ansible-core
ln -sf /opt/ansible/bin/ansible* /usr/local/bin/
ansible-galaxy collection install -r ansible/requirements.yml
# SSH rejects keys with open permissions, so copy the key out of /mnt/c
install -d -m 700 ~/.ssh
install -m 600 /mnt/c/Users/<you>/.ssh/oci_lab ~/.ssh/oci_lab
```

Copy `ansible/inventory.ini.example` to `ansible/inventory.ini` (gitignored), set
the IP from `terraform output -raw public_ip`, then from the repo root:

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbook.yml
```

Run it again and it should report `changed=0`. To ship an app or config change, edit
the file and re-run the playbook; the server is updated in place. Add
`--check --diff` to preview a change first.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `Out of host capacity` | Run `scripts\try_capacity.ps1` from the `terraform` folder. It retries every valid free shape/AD combination until one works. |
| `400 LimitExceeded` | The free micro shape is only allowed in some ADs. Console → Governance → Limits, Quotas and Usage → search `micro` to see which. |
| `401 NotAuthenticated` | Fingerprint/key mismatch or wrong `key_file` path in `~/.oci/config`. |
| `404 NotAuthorizedOrNotFound` on dynamic group | Identity Domains tenancy. Create the DG in the console (see `iam.tf` comment). |
| curl times out, SSH works | firewalld on VM (`sudo firewall-cmd --list-ports`) or the security list. |
| `journalctl -u health-reporter` shows 404/NotAuthorized | Policy not active yet (wait 5–10 min) or DG matching rule has the wrong compartment OCID. |
| `index out of range` on images | Image regex found nothing. Run `oci compute image list -c <compartment> --operating-system "Oracle Linux" --shape <shape>` and adjust the filter. |

## Teardown

```powershell
terraform destroy
```
Then check Console → Block Storage → Boot Volumes is empty. The compartment can stay; it costs nothing.
Oracle can reclaim Always Free compute that sits idle for 7 days.
