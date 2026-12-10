# Whoami Execution

My first custom rule in Kibana. Simple, but it's how I learned the whole flow: find the right field in Sysmon logs, write the query, schedule the rule, trigger it, and check the alert.

**Query** (index `winlogbeat-*`, runs every 5 minutes):

```
winlog.event_id: 1 and process.name: "whoami.exe"
```

Sysmon Event ID 1 logs every new process, so this catches any time `whoami.exe` runs.

**ATT&CK:** T1033, System Owner/User Discovery

**Why bother:** one of the first things an attacker does after landing on a machine is check which account they are and what privileges they have. Admins run `whoami` too, so I set it to low severity (risk 21). It's more useful as context alongside other discovery activity than as an alert on its own.

**Tested:** ran `whoami` on `windows-testing` on 30 Nov 2026, and the alert showed up in Kibana Security.

**How I'd improve it:**
- Raise severity when the parent process is Word, Excel, a web server or a script host.
- Exclude known admin accounts if it gets noisy.
