# Issues and fixes

Problems hit while building and testing this lab, in the order they happened.

## Fixed

| # | Issue | Fix | What improved | Who caught it | How |
|---|---|---|---|---|---|
| 1 | The Oracle login settings were saved as `config.txt`, and the file was empty | Filled in the file and renamed it to `config` | Terraform could find the settings | Claude Code | Looked in the settings folder |
| 2 | Oracle rejected the login (`401-NotAuthenticated`) | Replaced the old key file with the one that matched the settings | Terraform could log in | Me; Claude Code found the cause | Terraform showed the error; comparing key fingerprints showed the mismatch |
| 3 | Oracle had no free Ampere A1 servers (`Out of host capacity`) | Switched to the smaller free server, E2.1.Micro | The lab could be built at no cost | Me | Terraform showed the error in all three data centers |
| 4 | The smaller server was refused too (`LimitExceeded`) | Only request it in AD-2, the one data center where this account allows it | The server was created | Me; Claude Code found the cause | The retry script stopped on the error; Oracle's limits list showed 0, 2 and 0 |
| 5 | Retrying each option by hand was slow | Wrote [`try_capacity.ps1`](../scripts/try_capacity.ps1), which tries every free option in a loop | No more editing settings between tries | Me | Kept hitting the same error by hand |
| 6 | 1 GB of memory might not be enough for the installs | Added 2 GB of swap on first boot | Installs finished without running out of memory | Claude Code | Spotted the risk before the server was built |
| 7 | Ansible's package step was stuck for over 10 minutes | Limited it to the 2 package lists it needs, instead of 6 | 6.5 minutes on the first full run, then about 37 seconds on re-runs | Claude Code | The server's `dnf.log` showed one unneeded list took 6.5 minutes |

## Found by testing, not fixed

These came from causing failures on purpose. Details are in [experiments.md](experiments.md).

| # | Issue | Fix | What improved | Who caught it | How |
|---|---|---|---|---|---|
| 8 | Port 8080 was blocked for 10 minutes and no alarm fired | Not fixed; needs a check from outside the server | The cause is known; see the [postmortem](postmortems/2026-12-08-port-block.md) | Failure test 3 | An outside check on the laptop saw the outage |
| 9 | With a full disk, the health check failed but the main page still worked | Not fixed | Known: "unhealthy" doesn't always mean users are affected | Failure test 2b | Compared the health check with the main page |
| 10 | An alarm fired again after the app had recovered | Not fixed | Known: it sent two extra emails | Failure test 2b | The alarm history showed it |
| 11 | The slow-response alarm fired once after testing ended | Not investigated | Nothing yet | The alarm itself | Alert email |
| 12 | A reboot took the app down for 3 minutes and no alarm fired | Not fixed; the missing-data alarm waits 5 minutes | Known: short full outages can go unnoticed | Failure test 4 | An outside check on the laptop saw the outage |
