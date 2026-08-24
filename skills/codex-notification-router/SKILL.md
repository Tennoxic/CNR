---
name: codex-notification-router
description: "Create, update, and deliver agent reminders through a QR-paired Android phone connected directly to the local CNR Router over a trusted LAN."
metadata:
  short-description: Operate CNR reminders through direct-LAN QR pairing.
---

# Codex Notification Router

Use this skill when an agent needs to create, update, repeat, cancel, or check
the delivery of a reminder through the CNR phone application.

## Transport contract

```text
Agent → CNR CLI → local Router → QR pairing → direct HTTP over trusted LAN → phone
```

CNR has no relay, WebSocket service, cloud account, Bluetooth transport, or
cross-network pairing. The phone and desktop must share a trusted LAN. The
phone stores imported tasks locally and schedules Android notifications, so
those notifications can continue while the Router or network is offline.

## Start or reuse one Router

Run these commands from the repository root:

```bash
./scripts/cnr-agent setup
./scripts/cnr-agent ensure
```

The helper detects one LAN IPv4 address, starts one managed Router, waits for
`/health`, and writes a short-lived QR to `.cnr/pairing.svg`. Never start an
untracked second Router with the same data path. If the helper reports
`router_already_running`, stop and report the unmanaged process; do not replace
it automatically.

The helper creates `.cnr/` as local state. Do not commit it or edit its files
directly.

## Pairing gate

After the helper reports `status=ready`, inspect the paired-device list through
the bounded CLI:

```bash
dart run apps/router/bin/cnr.dart device list --data .cnr/router.json
```

If there is no active device:

1. Render `.cnr/pairing.svg` in the response.
2. Tell the user to open **Devices → Scan pairing QR**.
3. Wait for the user to confirm the scan.
4. Run `device list` again; only an active device proves `phone_paired`.

Never print the raw pairing URI, pairing code, device token, or full local
state path in chat.

## Task workflow

Normalize each request into a title, body, priority, source `codex`, local
timezone, one or more valid schedules, and a deterministic `operation_id`.
Clarify only genuinely ambiguous date, time, weekday, timezone, or recurrence
details.

Create a task only through the bounded CLI:

```bash
dart run apps/router/bin/cnr.dart task create \
  --data .cnr/router.json \
  --json '<validated JSON payload>'
```

Use `task update` for an existing task and preserve its expected version. Do
not create a duplicate when the same operation already exists. Accept
`task_write_confirmed` only when the CLI returns `status: "success"`,
`success: true`, a task ID, and a non-empty confirmation.

`accepted` or `queued` proves Router persistence or queueing only. Report
`task_imported` only after the phone UI or a successful phone sync confirms
local import and rescheduling.

## Safety boundaries

- Use the user's local timezone unless they specify another one.
- Keep the Router on one LAN interface; never expose it to the public internet
  by default.
- Do not expose secrets, device credentials, full task bodies, or QR payloads.
- Keep local notification execution independent from Router availability.
- Do not send phone completion, snooze, edit, cancel, or delete lifecycle
  state back to the Router unless the protocol explicitly supports it.

## Operational states

- `bootstrap_ready`: dependency setup completed.
- `router_ready`: managed Router health probe succeeded.
- `router_unavailable`: startup or health probe failed.
- `router_already_running`: reachable Router is unmanaged.
- `phone_not_paired`: no active device is listed.
- `pairing_waiting_user`: QR is rendered and scan confirmation is pending.
- `phone_paired`: an active device is listed after the scan.
- `task_write_confirmed`: bounded task mutation returned terminal success.
- `task_queued`: Router has the task and an active device exists.
- `task_imported`: phone confirmed local import and scheduling.
- `task_failed`: a required operation failed.
