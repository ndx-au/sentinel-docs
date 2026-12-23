---
title: "Registration, occupy, and editions"
description: "NDX Sentinel editions, commercial eligibility, occupy leases, credentials, and license enforcement."
type: Guide
tags: [licensing]
status: stable
---

<!-- ndx-ste-mode: description -->

# Registration, occupy, and editions

NDX Sentinel is proprietary software of **NDX Pty Ltd** (GitHub organization [`ndx-au`](https://github.com/ndx-au)).
Production binaries require registration and a live occupy lease from `https://license.ndx.au`.
When an occupy lease expires past its TTL (~180 seconds), new flow executions do not start.

## Two-axis model

NDX Sentinel separates **commercial eligibility** from **product edition**:

### Axis 1: Commercial eligibility

| Tier | Eligibility | Capacity |
| --- | --- | --- |
| **Community Free** | Organizations attesting annual revenue below **USD $1M** | Uncapped concurrent online instances across Server and Companion while occupy succeeds |
| **Commercial Paid** | Organizations at or above **USD $1M**, or any cloudless on-premises deployment | Prepaid dated batches of concurrent slots per product |

Cloudless on-premises `org-license` deployments always use paid capacity.

### Axis 2: Product edition

Product identity is compiled into the binary and cannot change via flags or environment variables:

| Edition | Binaries | Trust domain | Typical use |
| --- | --- | --- | --- |
| **NDX Sentinel Server** | `snprod`, `sndev` | Server credential domain (`sk_ce_*`, `sk_ent_*`) | Shared servers, API gateway, dashboard, PostgreSQL, CMS planes, Docker, MCP, NDX-IP mesh |
| **NDX Sentinel Companion** | `snlite`, `snlitedev` | Dedicated Companion v2 trust domain (`ndx_cmp_v2_*`, `ndx_lease_v2_*`) | Personal workstations and AI agent partners such as Hermes over loopback or Unix socket |

Server and Companion capacity pools remain strictly separate.
A Server credential never unlocks Companion, and a Companion credential never unlocks Server.

## Occupy protocol

| Item | Value |
| --- | --- |
| License authority | `https://license.ndx.au` (`marketplace.license_url`) |
| Kit catalog | `https://kits.ndx.au` (`marketplace.url`) |
| Heartbeat interval | ~60 seconds |
| Lease TTL | ~180 seconds (protocol TTL, not a grace window) |
| Instance identity | `{sre}/.sentinel/marketplace-instance.json` Ed25519 key pair |

`POST /v1/occupy` grants or denies a Server slot lease.
Companion uses domain-separated signed registration (`NDX-SENTINEL-COMPANION-REG-V2`) and lease (`NDX-SENTINEL-COMPANION-LEASE-V2`) envelopes.
Offline instances free paid slots automatically when their lease expires.

## First-run commands

<!-- ndx-ste-mode: procedure -->

Register an NDX Sentinel Server instance and start the harness:

```bash
sentinel login
sentinel register
sentinel harness start -p ./my-sre
```

Install a Companion v2 credential and start `snlite`:

```bash
snlite register <ndx_cmp_v2_credential> -p ./my-sre
snlite harness start -p ./my-sre --socket ./my-sre/.sentinel/snlite.sock
```

## Enforcement states

<!-- ndx-ste-mode: description -->

| State | Flow execution |
| --- | --- |
| Unregistered production binary | Blocked (`REGISTRATION.REQUIRED`) |
| Registered with live occupy lease | Allowed |
| Expired credential | Blocked (`REGISTRATION.EXPIRED`) |
| Occupy denied or lease lapsed | Blocked (`LICENSE.NO_SLOT`) |

Development builds (`sndev`, `snlitedev` built with `-tags dev`) bypass production registration gates for local development and testing.

## Cloudless operation

Vetted paid organizations can run `org-license` from `ndx-au/ndxHQ` on a private network.
Local NDX Sentinel instances occupy the local broker only.
The broker syncs signed entitlement blobs with HQ over outbound HTTPS.

## Configuration

```json
{
  "marketplace": {
    "url": "https://kits.ndx.au",
    "license_url": "https://license.ndx.au",
    "license_key": "sk_ce_...",
    "registration_enabled": true,
    "telemetry_enabled": true
  }
}
```

Set `SENTINEL_LICENSE_URL` to override `marketplace.license_url`.
Set `SENTINEL_MARKETPLACE_URL` to override `marketplace.url`.
