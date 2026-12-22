# Getting Started (plain-language guide)

This guide explains, without jargon, what this lab is and how you could do it
yourself. When you're ready for the exact commands, use [docs/setup.md](docs/setup.md).

## What is this lab?

You'll rent a small computer in Oracle's cloud for free, run a tiny website on it,
and practice what reliability engineers do every day:

1. **Decide what "working" means.** For example: "the site answers 99.5% of the time,
   and almost always within a third of a second."
2. **Watch it.** The server checks itself every minute and reports to Oracle's
   monitoring service.
3. **Get warned.** If something looks wrong, you get an email.
4. **Break it on purpose.** Crash the website, fill up its storage, block its door
   to the internet, and see what happens.
5. **Fix it and write it up.** Time how long it took to notice and to recover, then
   write a short, no-blame report on what you learned.

The surprising part is usually step 4. Some problems fix themselves before anyone
notices, and some go completely unnoticed by the monitoring. Finding those gaps is
the point of the lab.

## What you need

- **A computer** (these instructions use Windows).
- **About 3–5 hours** spread over a day or two. A lot of it is waiting.
- **A free Oracle Cloud account.** Signing up needs a credit or debit card for identity
  checks, but a Free Tier account can't charge you.
- **Free tools:** Terraform (builds the cloud setup from files), Ansible (sets up the
  server; on Windows it runs inside Ubuntu), Python, and Git.
- **No cloud experience required.** Basic comfort typing commands helps.

## Will it cost money?

It's designed to cost **$0**. Three rules keep it that way:

1. **Never click "Upgrade to Pay As You Go"** in the Oracle console. That's the switch
   that allows charges.
2. **Only use what the lab creates.** It only uses Oracle's "Always Free" options, and the
   setup files refuse to create anything bigger.
3. **Delete everything when you're done.** One command removes it all.

As a safety net, the lab also sets up a $1 budget alert that emails you if any
spending ever shows up.

## The big steps

### 1. Create your Oracle Cloud account
Sign up at oracle.com/cloud/free. You'll pick a **home region** (the data center
location). This can't be changed later, and free resources only exist there. Busy
regions sometimes run out of free servers, so a less popular one can save you trouble.

### 2. Give your computer permission to build things
You create a **key**, a special file that proves to Oracle it's really you. It stays
on your computer, and you **never share it, email it, or upload it anywhere**. If it
ever leaks, delete it in the Oracle console and make a new one.

### 3. Fill in your settings
Copy the example settings file and fill in a few values: which account and folder to
use, your email for alerts, and your home internet address (so only you can log in to
the server).

### 4. Build the cloud setup with one command
Terraform reads the setup files and creates the network, the server, the monitoring,
and the email alerts, in a few minutes. If Oracle says it's out of free servers, a
helper script keeps retrying different options until one works.

### 5. Confirm the alert email
Oracle sends a confirmation email. Click the link, or you won't get any alerts.

### 6. Set up the server with one command
Ansible logs in to the new server, installs the website, starts it, and checks that
it's healthy. If you change something later, run the same command again.

### 7. Check that it works
Once Ansible finishes, the website answers "ok" at the address Terraform prints. In
the Oracle console you'll see a health chart sitting at 1 (healthy) and five
alarms all saying OK.

### 8. Break it on purpose
Ready-made scripts let you:
- **Crash the website.** Does it restart itself?
- **Stop the website.** Does an alarm email you, and how fast?
- **Fill the storage.** Do you get an early warning before things fail?
- **Block the internet door.** Does anything notice at all?

While you do this, a small program on your own computer checks the site every 2
seconds, like a real visitor would, and records exactly when it went down and came back.

### 9. Write it up
Fill in a results table and write a short report (a "postmortem") for the most
interesting failure: what happened, when, why monitoring did or didn't catch it, and
what you'd change. This repo's results and report are in [docs/](docs/) as an example.

### 10. Clean up
Run one command to delete everything. Then check the Oracle console to make sure
nothing is left.

## Keeping your information safe

- **Never upload** your key file, your settings file, or Terraform's record of what it
  built (the "state" file). This project's `.gitignore` file blocks all three from
  being uploaded to GitHub automatically, but double-check before you publish.
- Your account IDs aren't passwords, but there's no reason to post them publicly.
- If you share screenshots, hide your email and IP addresses.

## Where to go next

| If you want to... | Read |
|---|---|
| Follow the exact steps and commands | [docs/setup.md](docs/setup.md) |
| See what to do when an alarm fires | [docs/runbook.md](docs/runbook.md) |
| See the recorded results | [docs/experiments.md](docs/experiments.md) |
| Read an example failure report | [docs/postmortems/](docs/postmortems/) |
| Understand the design and its limits | [README.md](README.md) |
