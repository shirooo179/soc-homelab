# SOC Homelab

I built this lab to learn how a SOC actually works: getting logs off real machines, writing detections, then attacking my own hosts to see whether those detections fire. Everything runs on a small Google Cloud project that I start when I study and shut down afterwards.

## The setup

Three VMs on GCP, all on a private network:

- **elk-bots** (Ubuntu 22.04): Elasticsearch and Kibana 8.13, running in Docker Compose. This is the SIEM.
- **windows-testing** (Windows Server): the Windows victim. Sysmon (SwiftOnSecurity config) and Winlogbeat send its logs to Elasticsearch.
- **linux-victim** (Ubuntu 22.04): the Linux victim. auditd and Filebeat ship auth logs, syslog and audit events.

```mermaid
flowchart LR
    subgraph GCP["GCP private network"]
        W["windows-testing<br/>Sysmon + Winlogbeat"]
        L["linux-victim<br/>auditd + Filebeat"]
        E["elk-bots<br/>Elasticsearch + Kibana"]
        W --> E
        L --> E
    end
    A["My laptop"] -- "IAP tunnel" --> GCP
```

To generate attacks, I use Atomic Red Team on the Windows VM, so every test maps to a MITRE ATT&CK technique.

## Locking it down

My first version ran Elasticsearch with security turned off (which also meant Kibana's Detection Rules wouldn't work), and the default firewall rules left RDP open to the whole internet. So I rebuilt it:

- Turned on Elasticsearch authentication and kept Kibana on localhost only.
- Closed SSH and RDP to the internet. I now reach every VM through Google's Identity-Aware Proxy, so the lab has no open admin ports. It also fixed a practical problem: my home IP changes all the time, which kept breaking the old firewall rules.
- The Beats agents talk to Elasticsearch over the internal network only.
- Passwords and Kibana encryption keys stay in a `.env` file on the server and never go into this repo.

## Linux auditing

On `linux-victim` I wrote auditd rules and tagged each one with a key, which makes searching in Kibana much easier:

- `exec`: every command that runs
- `identity`: changes to `/etc/passwd` and `/etc/shadow`
- `sudoers`: changes to sudo permissions
- `sshd`: changes to the SSH server config

## Detections

| Rule | Source | ATT&CK | Status |
|---|---|---|---|
| [Whoami Execution](detections/whoami-execution.md) | Sysmon Event ID 1 | T1033 | Tested, fires |

I'm adding more as I work through the Atomic Red Team tests.

## Scripts

Starting three VMs and opening tunnels by hand got old fast, so I wrote a few PowerShell scripts (in [`scripts/`](scripts/)) around the `gcloud` CLI:

- `lab-start.ps1` starts the VMs, waits for them, opens a tunnel to Kibana and opens it in the browser.
- `lab-connect.ps1` opens RDP to the Windows box and SSH to the Linux box through IAP. It also resets the RDP password each time, because I kept forgetting it.
- `lab-stop.ps1` closes the tunnels and shuts everything down so I don't get a surprise bill.

## What's next

- Give Winlogbeat and Filebeat their own low-privilege users instead of `elastic`
- Write detections for credential access, persistence and lateral movement
- Document an investigation for each Atomic Red Team test I run
