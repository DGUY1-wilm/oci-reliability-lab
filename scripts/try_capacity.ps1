# Keeps trying until Oracle has a free server available.

# Keeps trying every Always Free shape/AD combination until one has capacity.
#
# Run from the terraform folder:
#   powershell -ExecutionPolicy Bypass -File ..\scripts\try_capacity.ps1
# Options:
#   -MaxHours 10        give up after this many hours (default 10)
#   -PauseSeconds 180   wait between full rounds (default 180; don't go lower,
#                       OCI rate-limits API calls)
#   -A1Only             never fall back to the AMD micro shape
#
# Only ever uses the two Always Free shapes (variables.tf rejects anything else).
# On success it writes the winning shape/AD into terraform.tfvars and beeps.
# Stop anytime with Ctrl+C.

param(
    [double]$MaxHours = 10,
    [int]$PauseSeconds = 180,
    [switch]$A1Only
)

$attempts = @(
    @{ shape = "VM.Standard.A1.Flex"; ad = 0 },
    @{ shape = "VM.Standard.A1.Flex"; ad = 1 },
    @{ shape = "VM.Standard.A1.Flex"; ad = 2 }
)
if (-not $A1Only) {
    # Free-tier micro limit is per AD; in this tenancy it is 2 in AD-2 (index 1)
    # and 0 elsewhere (other ADs return 400 LimitExceeded).
    $attempts += @(
        @{ shape = "VM.Standard.E2.1.Micro"; ad = 1 }
    )
}

if (-not (Test-Path ".\terraform.tfvars")) {
    Write-Host "Run this from the terraform folder (terraform.tfvars not found)." -ForegroundColor Red
    exit 1
}

$deadline = (Get-Date).AddHours($MaxHours)
$round = 0

while ((Get-Date) -lt $deadline) {
    $round++
    foreach ($a in $attempts) {
        $stamp = Get-Date -Format "HH:mm:ss"
        Write-Host "[$stamp] round $round : $($a.shape) in AD index $($a.ad) ... " -NoNewline
        $out = terraform apply -auto-approve -input=false -no-color `
            -var "instance_shape=$($a.shape)" -var "ad_index=$($a.ad)" 2>&1 | Out-String

        if ($LASTEXITCODE -eq 0) {
            Write-Host "SUCCESS" -ForegroundColor Green
            Write-Host $out

            # Save the winning values so later applies don't try to move the server.
            $tf = Get-Content ".\terraform.tfvars"
            $tf = $tf | Where-Object { $_ -notmatch '^\s*#?\s*(ad_index|instance_shape)\s*=' }
            $tf += "instance_shape = `"$($a.shape)`""
            $tf += "ad_index       = $($a.ad)"
            Set-Content ".\terraform.tfvars" $tf -Encoding ascii
            Write-Host "Saved instance_shape and ad_index to terraform.tfvars." -ForegroundColor Green

            1..3 | ForEach-Object { [console]::Beep(880, 400); Start-Sleep -Milliseconds 200 }
            Write-Host "Next: confirm the Notifications email, wait ~5 min, then: terraform output"
            exit 0
        }

        if ($out -match "Out of host capacity|OutOfCapacity|InternalError") {
            Write-Host "no capacity" -ForegroundColor Yellow
            continue
        }
        if ($out -match "TooManyRequests|429") {
            Write-Host "rate limited, backing off 5 min" -ForegroundColor Yellow
            Start-Sleep -Seconds 300
            continue
        }

        # Anything else (auth, quota, config): stop and show it. Retrying won't fix it.
        Write-Host "UNEXPECTED ERROR" -ForegroundColor Red
        Write-Host $out
        Write-Host "Stopped. This is not a capacity problem. Paste the error above for help." -ForegroundColor Red
        exit 1
    }
    Write-Host "No capacity anywhere this round. Waiting $PauseSeconds s... (Ctrl+C to stop)" -ForegroundColor DarkGray
    Start-Sleep -Seconds $PauseSeconds
}

Write-Host "Gave up after $MaxHours hours. Try again later." -ForegroundColor Red
exit 1
