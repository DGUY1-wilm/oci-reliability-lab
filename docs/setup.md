# Setup

How to build the lab from an empty Oracle Cloud account. Allow 1.5 to 2 hours, mostly waiting.

Commands are for Windows PowerShell unless a step says otherwise. For a plain overview first, see
[GETTING_STARTED.md](../GETTING_STARTED.md).

| Step | What you do |
|---|---|
| [1](#1-create-the-account) | Create the Oracle account |
| [2](#2-create-a-compartment) | Create a compartment (a folder for the lab) |
| [3](#3-give-terraform-access) | Give Terraform access to your account |
| [4](#4-create-a-login-key-for-the-server) | Create a login key for the server |
| [5](#5-build-the-server-with-terraform) | Build the server with Terraform |
| [6](#6-install-the-app-with-ansible) | Install the app with Ansible |
| [7](#7-check-that-it-works) | Check that it works |

## Stay free

- **Don't click "Upgrade to Pay As You Go".** A Free Tier account can't charge your card. A paid one can.
- **Only use [Always Free](https://docs.oracle.com/en-us/iaas/Content/FreeTier/freetier_topic-Always_Free_Resources.htm) resources.**
  This lab uses one small server and a 50 GB disk, within the free limits.
- **There's a backup warning.** Terraform creates a $1 budget that emails you about any spending, but it can be slow to react.

## 1. Create the account

1. Sign up at oracle.com/cloud/free. Do this early, because approval can be delayed.
2. Choose your home region carefully. **It's permanent, and free resources only work there.** Busy regions
   such as Ashburn often run out of free servers.
3. Turn on MFA under Profile → Security.

## 2. Create a compartment

1. Go to Identity & Security → Compartments → Create. Name it `reliability-lab`.
2. Copy its **OCID** (Oracle's ID for it).
3. Copy your **tenancy OCID** from Profile → Tenancy.

## 3. Give Terraform access

1. Go to Profile → My profile → API keys → Add API key. Download the private key, then click **Add**.
2. Move the key out of Downloads:

   ```powershell
   New-Item -ItemType Directory -Force "$HOME\.oci"
   Move-Item "$HOME\Downloads\*.pem" "$HOME\.oci\oci_api_key.pem"
   ```

3. Oracle shows a configuration preview. Paste it into `$HOME\.oci\config` and set `key_file` to the key's real path:

   ```ini
   [DEFAULT]
   user=ocid1.user.oc1..xxxx
   fingerprint=aa:bb:cc:...
   tenancy=ocid1.tenancy.oc1..xxxx
   region=us-chicago-1
   key_file=C:\Users\<you>\.oci\oci_api_key.pem
   ```

4. Make the key readable only by you:

   ```powershell
   icacls "$HOME\.oci\oci_api_key.pem" /inheritance:r /grant:r "$($env:USERNAME):(R)"
   ```

> **Never commit** the `.pem` key, `~/.oci/config` or `terraform.tfvars`. If a key ever leaks, delete it in the
> console right away and create a new one.

## 4. Create a login key for the server

```powershell
ssh-keygen -t ed25519 -f "$HOME\.ssh\oci_lab" -C "oci-reliability-lab"
(Invoke-RestMethod https://ifconfig.me/ip) + "/32"
```

The second command prints your IP address. You need it in step 5, because only that address can log in to the server.

## 5. Build the server with Terraform

1. Create your settings file, then fill in the OCIDs, region, IP address (`admin_cidr`) and email:

   ```powershell
   cd terraform
   Copy-Item terraform.tfvars.example terraform.tfvars
   ```

2. Preview the changes, then build:

   ```powershell
   terraform init
   terraform plan -out tfplan
   terraform apply tfplan
   ```

3. **Click the confirmation link in the email from OCI Notifications.** Without this, no alerts arrive.

If your IP address changes later, update `admin_cidr` and run `terraform apply` again.

## 6. Install the app with Ansible

Ansible needs Linux. On Windows, install Ubuntu with `wsl --install -d Ubuntu`.

1. **One-time setup.** In Ubuntu, as root, from the repo folder:

   ```bash
   apt-get update && apt-get install -y python3-venv openssh-client
   python3 -m venv /opt/ansible && /opt/ansible/bin/pip install ansible-core
   ln -sf /opt/ansible/bin/ansible* /usr/local/bin/
   ansible-galaxy collection install -r ansible/requirements.yml

   # Copy the login key into Ubuntu, because SSH rejects keys that other users can read
   install -d -m 700 ~/.ssh
   install -m 600 /mnt/c/Users/<you>/.ssh/oci_lab ~/.ssh/oci_lab
   ```

2. **Set the server's address.** Copy `ansible/inventory.ini.example` to `ansible/inventory.ini` and put in the IP
   from `terraform output -raw public_ip`.

3. **Install the app:**

   ```bash
   ansible-playbook -i ansible/inventory.ini ansible/playbook.yml
   ```

To update the app later, edit the files and run the same command. If nothing was edited, it reports `changed=0`.
Add `--check --diff` to preview changes first.

## 7. Check that it works

1. **The app answers:** `curl.exe -s http://<public_ip>:8080/health` says `"status":"ok"`.
2. **The health reporter is sending data.** Log in with `ssh -i $HOME\.ssh\oci_lab opc@<public_ip>`, then run
   `journalctl -u health-reporter -n 5`. Look for `failed_metrics=0`.
3. **The alarms are ready.** In the console, go to Monitoring → Alarm definitions. All 5 should say **OK**.

New permissions can take 5 to 10 minutes to start working.

## If something goes wrong

| Problem | What to do |
|---|---|
| `Out of host capacity` | No free servers are available right now. From the `terraform` folder, run `powershell -ExecutionPolicy Bypass -File ..\scripts\try_capacity.ps1`. It keeps trying until one is free |
| `400 LimitExceeded` | The small free server isn't allowed in that data center. Search `micro` under Governance → Limits, Quotas and Usage to see which ones allow it, then change `ad_index` |
| `401 NotAuthenticated` | Check the fingerprint and `key_file` path in `~/.oci/config` |
| `404 NotAuthorizedOrNotFound` on the dynamic group | Create the group in the console. See the comment in [`iam.tf`](../terraform/iam.tf) |
| `index out of range` on images | No matching server image was found. Adjust the image filter in [`compute.tf`](../terraform/compute.tf) |
| You can log in, but the app's page times out | Port 8080 is blocked. Check `sudo firewall-cmd --list-ports` on the server, then the security list |
| The health reporter's log shows `404` or `NotAuthorized` | Wait 10 minutes. If it continues, check the compartment OCID |

## Remove everything

From the `terraform` folder:

```powershell
terraform destroy
```

Then check in the console that Block Storage → Boot Volumes is empty. Oracle may also reclaim free servers that sit
idle for 7 days.
