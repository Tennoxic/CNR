# Codex Notification Router

Codex Notification Router (CNR) is a local-first reminder bridge for AI
agents. A desktop Router accepts bounded task commands, pairs with an Android
phone through a short-lived QR code, and lets the phone schedule native local
notifications.

The project is intentionally small and direct:

```text
Agent → CNR CLI → desktop Router → QR pairing → trusted LAN → Android phone
                                                     ↓
                                      native local notifications
```

## What it includes

- A Dart desktop Router with a local JSON task store.
- A bounded CLI for pairing, task creation, task updates, and status checks.
- A Flutter Android application with QR pairing and native local reminders.
- Direct HTTP synchronization over one detected LAN IPv4 address.
- A Codex skill that teaches agents how to operate the Router safely.

## Transport and security boundaries

CNR does not use a relay, WebSocket service, cloud account, Bluetooth
transport, or public endpoint. The desktop and phone must be on the same
trusted LAN. The Router uses plain HTTP on that LAN, so do not port-forward the
Router or use it on an untrusted network.

The phone stores imported tasks locally and schedules them on Android. After a
successful import, reminders continue to run when the Router, agent, or LAN
connection is offline.

### Sequential learning queues

Tasks can be placed in a sequential queue with `queue_id` and a positive
`queue_position`. The phone schedules only the first non-terminal task whose
predecessors are completed. A queue task repeats its enabled daily schedules
until completion; completing it disables its schedules and unlocks the next
position on the next local calendar day. Locked tasks remain stored on the
Router but do not produce notifications. Cancelled or archived queue tasks
block progression and must be resolved explicitly.

Queue completion is supported from both the Router CLI and the paired phone.
Phone completion is written to a small local outbox first, then uploaded on
the next available Router synchronization. This keeps a completion safe across
temporary LAN interruptions without silently advancing the queue.

The `.cnr/` directory is generated local state. It can contain personal tasks,
paired-device metadata, pairing QR files, and runtime logs. It is ignored by
Git and must never be committed.

## Requirements

- Dart SDK 3.13 or newer.
- Flutter with Android SDK and a working Android toolchain.
- Bash on a POSIX-like desktop host.
- A trusted Wi-Fi/LAN shared by the desktop and Android phone.

On Windows, use Git Bash to run the lifecycle helper. It detects the active
LAN IPv4 address through the Windows network tools and manages the Router
process tree so Dart child processes do not remain orphaned.

Check the local toolchain before building:

```bash
flutter doctor
dart --version
```

## Quick start

From the repository root:

```bash
./scripts/cnr-agent setup
./scripts/cnr-agent ensure
```

`cnr-agent ensure` detects one LAN IPv4 address, starts one managed Router on
port `39271`, and writes a five-minute pairing QR to:

```text
.cnr/pairing.svg
```

Build the Android application:

```bash
cd apps/phone
flutter pub get
flutter build apk --release
```

The APK is generated at:

```text
apps/phone/build/app/outputs/flutter-apk/app-release.apk
```

Install the APK without uninstalling an existing CNR installation when you
want to preserve its local pairing and reminder data. Open **Devices → Scan
pairing QR** and scan the QR shown on the desktop. The phone and desktop must
remain on the same LAN while pairing and synchronizing.

## Agent integration

Install or copy the repository skill folder into the agent's skills directory:

```text
skills/codex-notification-router/
```

The agent should run the following from the CNR repository root before its
first notification workflow:

```bash
./scripts/cnr-agent setup
./scripts/cnr-agent ensure
```

The skill requires an active paired device before a task is treated as
delivered to the phone. Agents must use the bounded CLI instead of editing
`.cnr/router.json` directly.

Example task creation:

```bash
dart run apps/router/bin/cnr.dart task create \
  --data .cnr/router.json \
  --json '{
    "operation_id": "daily-check-in-v1",
    "title": "Daily check-in",
    "body": "Review the plan and report blockers.",
    "source": "codex",
    "schedules": [
      {
        "id": "daily-check-in-0900",
        "kind": "daily",
        "time_of_day": "09:00",
        "timezone": "Europe/Istanbul",
        "enabled": true
      }
    ]
  }'
```

For a queue task, add fields such as:

```json
{
  "queue_id": "learning-week-1",
  "queue_position": 1,
  "schedules": [
    {"id": "learning-week-1-day-1-0900", "kind": "daily", "time_of_day": "09:00", "timezone": "Europe/Istanbul", "enabled": true},
    {"id": "learning-week-1-day-1-1300", "kind": "daily", "time_of_day": "13:00", "timezone": "Europe/Istanbul", "enabled": true},
    {"id": "learning-week-1-day-1-1800", "kind": "daily", "time_of_day": "18:00", "timezone": "Europe/Istanbul", "enabled": true},
    {"id": "learning-week-1-day-1-2300", "kind": "daily", "time_of_day": "23:00", "timezone": "Europe/Istanbul", "enabled": true}
  ]
}
```

The Router also exposes `POST /v1/tasks/<task_id>/complete` for an already
paired phone. The request must contain `device_id`, `device_token`, a stable
`operation_id`, and the task `expected_version`.

Use a stable `operation_id` so retries do not create duplicate tasks. A
successful Router response proves persistence or queueing; it does not by
itself prove that Android scheduled the notification. The phone UI or a
successful sync must provide that evidence.

## Repository layout

```text
apps/phone/       Flutter Android application
apps/router/      Dart Router daemon and bounded CLI
packages/protocol Shared task, schedule, pairing, and sync models
scripts/          Router lifecycle helper
skills/           Agent integration skill
```

## Development checks

Run the relevant checks after changes:

```bash
(cd packages/protocol && dart analyze && dart test)
(cd apps/router && dart analyze && dart test)
(cd apps/phone && dart analyze && flutter test)
```

The real-device checks are important before a release: QR scanning, Android
notification permission, notification delivery with the app closed, reboot
rescheduling, Router restart, and synchronization after a LAN interruption.

Run the lifecycle helper regression check from Git Bash with:

    bash scripts/cnr-agent-test.sh

## Known limitations

- The current phone client targets Android.
- Pairing and synchronization are limited to the trusted local network.
- The Router is intentionally not hardened for public-internet exposure.
- There is no cloud backup or multi-user account system.
- A phone must be paired before an agent can claim phone delivery.

## Publishing checklist

Before publishing a public repository:

1. Add an open-source license chosen by the project owner.
2. Confirm that `.cnr/`, build output, local SDK paths, IDE metadata, and
   credentials are absent from the commit.
3. Run the full development checks and a real Android-device test.
4. Review the generated APK and Android signing configuration separately from
   the source repository.

## Contributing

Keep changes small and testable. Preserve the direct-LAN boundary, avoid
adding cloud or relay infrastructure without an explicit design decision, and
keep secrets and personal task data out of source control.
