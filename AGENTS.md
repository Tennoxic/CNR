# CNR Agent Instructions

These instructions apply to work inside this repository.

## Language and code quality

- Write repository artifacts in English: source, tests, comments, CLI output,
  application copy, skills, and documentation.
- Use intention-revealing names and small focused functions.
- Keep domain logic independent from Flutter widgets, HTTP, and platform APIs.
- Prefer the smallest design that preserves a clear, testable boundary.
- Do not add speculative services, frameworks, or infrastructure.

## Project boundary

CNR is a local-first direct-LAN notification bridge:

```text
Codex or another agent → bounded CLI → desktop Router → Android phone
```

The Router is not a relay or public service. Do not add cloud accounts,
WebSockets, Bluetooth services, Kubernetes, or public exposure without an
explicit design decision.

Use `skills/codex-notification-router/SKILL.md` for agent-driven pairing and
notification work. Use `scripts/cnr-agent` to start, inspect, refresh, and
stop the managed Router.

## Safe data handling

- Never commit `.cnr/`; it contains local tasks, device metadata, QR files, and
  runtime state.
- Never print or store pairing codes, device tokens, private keys, credentials,
  or personal task data in source, tests, logs, or documentation.
- Use the bounded CLI/API for Router mutations. Never edit `.cnr/router.json`
  directly.
- Bind the Router to one detected LAN address, not all interfaces.
- Treat a QR pairing payload as sensitive while it is valid.

## Before changing behavior

1. Read `README.md` and the relevant source and tests.
2. Read the CNR skill for Router or agent integration changes.
3. Inspect the existing implementation; do not infer undocumented behavior.
4. Add or update a focused test before changing externally visible behavior.

## Verification

Run the checks relevant to the change:

```bash
(cd packages/protocol && dart analyze && dart test)
(cd apps/router && dart analyze && dart test)
(cd apps/phone && dart analyze && flutter test)
```

For release-sensitive changes, also run a release APK build and report any
real-device, closed-app, reboot, offline, or Router-restart checks that could
not run in the available environment. Never describe an unexecuted check as
passing.
