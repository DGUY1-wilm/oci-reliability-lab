# Experiment 3: block the app port at the network layer

This one is done from your laptop with Terraform, because the security list is
infrastructure, not something on the VM.

```powershell
# terminal 1 (leave running)
python scripts\watch.py http://<PUBLIC_IP>:8080/health --out results\exp3-port-block.csv

# terminal 2: inject (note the time Terraform prints "Apply complete")
cd terraform
terraform apply -var app_port_open=false

# wait ~10 minutes. Check your email and the Alarms page. Did anything fire?

# recover
terraform apply -var app_port_open=true
```

Expected: users see an outage, but none of the alarms fire, because the health
reporter runs on the instance and talks to 127.0.0.1. Results from the recorded
run are in `docs/experiments.md`.
