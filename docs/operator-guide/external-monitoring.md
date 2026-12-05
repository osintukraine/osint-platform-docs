# External Monitoring

The built-in monitoring (Prometheus, Alertmanager, Grafana and ntfy, `monitoring` profile) runs on the server it
watches. If that server, its disk or Docker fails, the monitoring fails with it and nobody is told. **External
monitoring** evaluates the alert rules, sends the alerts and serves the dashboards from another machine, which also
alerts when the platform stops sending anything.

You choose with one setting, `MONITORING_MODE` in `.env`.

| Mode | On the platform server | On the external stack |
|---|---|---|
| `unified` (default) | Prometheus with rules and storage, Alertmanager, Grafana, ntfy | nothing |
| `unified` + external URL | the same, and every series also pushed out | a copy: run both side by side before switching |
| `external` | Prometheus as an agent: scrapes and pushes, no rules, no local queries | Prometheus with the rules, Alertmanager, Grafana, notifications |

Nothing is tied to a provider: any Prometheus, Alertmanager and Grafana reachable over HTTPS will do.

## What the external stack needs

- **Prometheus 2.33 or later** with the remote-write receiver (`--web.enable-remote-write-receiver`), reachable over
  HTTPS from the platform server. Protect `/api/v1/write`, for example with Basic auth at its reverse proxy and a
  dedicated account that can do nothing else.
- **Memory**: about 30,000 series arrive (4,000 samples a second at most). Give that Prometheus **2 GB of memory**
  on a host with real headroom: a 256 MB default thrashes, and a host already short of memory can go into swap when
  the first push arrives.
- **Alertmanager**, reached by that Prometheus, routing to your notifications (ntfy, mail...).
- **Grafana**, with that Prometheus as a data source of **uid `prometheus`** (the dashboards use it), and the
  dashboards from the repository's `infrastructure/grafana/dashboards/`. Panels that read the platform's logs (Loki)
  stay empty: the logs remain on the platform server.
- **The platform's rules**, copied from the repository (see below), never edited on the external side.

!!! warning "CDN or WAF in front"
    If a CDN or a web application firewall fronts those hosts, let the platform server's addresses through for them:
    machine-to-machine requests fail bot challenges (an HTML challenge page, then HTTP 403/520).

## Platform settings

In the platform's `.env`:

```bash
MONITORING_MODE=unified                 # or external
EXTERNAL_PROMETHEUS_REMOTE_WRITE_URL=https://prometheus.example.org/api/v1/write
EXTERNAL_PROMETHEUS_USER=platform-metrics
EXTERNAL_PROMETHEUS_PASSWORD=...
# EXTERNAL_PROMETHEUS_MAX_SHARDS=4      # parallel senders; low = gentle on the receiving host
NTFY_EXTERNAL_URL=https://ntfy.example.org
NTFY_EXTERNAL_TOKEN=tk_...              # an ntfy user with write access to osint_*
```

Then `./scripts/deploy.sh`. The platform's Prometheus renders its configuration from these at start
(`infrastructure/prometheus/entrypoint.sh`): the push (the password stays in a private file inside the container),
and in `external` mode the agent mode. Recording-rule results are not pushed, because the external Prometheus
evaluates the same rules itself. Every pushed series carries the label `cluster="osint-platform"`.

Check after a change:

```bash
docker compose logs prometheus | grep -E "entrypoint:|remote_write|error"
# the push: samples sent, retried, failed (retried and failed should stay at 0)
curl -s 'http://localhost:9090/api/v1/query?query=rate(prometheus_remote_storage_samples_retried_total[5m])'
```

## Notifications

The platform's notifier publishes its topics (`osint_prometheus_alerts`, `osint_data_archived`,
`osint_telegram_discovery`, `osint_data_errors`...) to its own ntfy. With `NTFY_EXTERNAL_URL` and
`NTFY_EXTERNAL_TOKEN` it publishes the same topics to the external ntfy as well in `unified` mode, and only there in
`external` mode. The external Alertmanager sends alerts to that ntfy's `osint_prometheus_alerts` directly.

On phones, mute the busy topics: `osint_data_archived` and `osint_api_errors` carry thousands of messages a day.

## Rules

```bash
scripts/external-monitoring-rules.sh HOST:/path/to/rules [--sudo] [--dry-run]
```

The script checks every rule file with promtool, then copies `infrastructure/prometheus/rules/*.yml` (the same alert
and recording rules as the built-in stack) and `infrastructure/prometheus/external/*.yml` (rules that only make sense
outside). Files removed from the repository are removed there too. Reload or restart the external Prometheus
afterwards. Run it after every rule change.

Load the rules only once metrics arrive: rules built on `absent()` fire at once on an empty Prometheus.

**PlatformSilent** (critical) fires when no metric from the platform arrived for 5 minutes: the server, Docker or the
network is down, or the push stopped. This is the alert the built-in stack can never send.

## Switching

1. Set up the external stack; send a test alert through its Alertmanager and check it reaches your notifications.
2. **Mirror**: keep `unified`, set the `EXTERNAL_PROMETHEUS_*` and `NTFY_EXTERNAL_*` keys, deploy.
3. Copy the rules and compare both stacks for a few days: the same alerts should fire on both (you receive them
   twice meanwhile).
4. **Switch**: `MONITORING_MODE=external`, deploy. The platform's Prometheus becomes an agent and the notifier
   publishes externally only.
5. Test the dead-man alert: stop the platform's Prometheus for 6 minutes; **PlatformSilent** must arrive.

Back to the built-in stack: `MONITORING_MODE=unified`, deploy. The local history restarts from that moment.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| External Grafana or Prometheus pages time out | the external Prometheus is short of memory (check its limit) |
| `remote_write` retries, HTTP 520 or timeouts on the platform | the receiving host is overloaded, or a CDN challenge blocks the push |
| PlatformSilent firing while the platform runs | the push stopped: `docker compose logs prometheus`, then the path to the external host |
| An alert fires on one stack only | the rules differ: run `scripts/external-monitoring-rules.sh` again |
| The external Prometheus shows no targets | normal: it scrapes nothing, the platform pushes; query `up{cluster="osint-platform"}` |
