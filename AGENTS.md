# garmin-client

Node library (TypeScript, ESM) for Garmin Connect: authentication, session renewal, reading health
and activity data. No server and no I/O of its own: the consumer injects token storage and decides
when to sync.

Garmin publishes no API for these endpoints; they change, get rate-limited or blocked without
notice. So every decision favours ease of repair over completeness. Open questions: the `todo`
issues on GitHub.

## Reference

Read the protocol from [python-garminconnect](https://github.com/cyberjunky/python-garminconnect)
(`garminconnect/client.py` for auth, `garminconnect/__init__.py` for endpoints), not from memory:
it changed in March 2026 (garth dropped, DI OAuth2 tokens). Port only what is needed. When behaviour
diverges, reread the upstream commit that introduced it before deciding. The upstream MIT notice
stays in `LICENSE`.

## Principles

- Zero runtime dependencies (native `fetch`): each one is a thing to repair when Garmin changes. A
  justified exception (e.g. TLS impersonation if Cloudflare blocks login) stays optional if possible.
- `fetch` is injectable so tests never call Garmin: they replay synthetic fixtures
  (`test/fixtures/README.md`).
- No secret stored or logged: the password only passes through, tokens leave only via the
  consumer's `TokenStore`. No token, cookie or health response body in an error message or log.
- Typed errors (`src/errors.ts`): the consumer decides what to show, the library does not guess.
- Read-only until a write use case exists.
- Measured data first (activities, heart rate, HRV, sleep, body composition, records). Garmin's
  opaque scores (Body Battery, stress, Training Readiness) are not ported on their own; those
  already in the daily summary stay.

## Conventions

- Everything in English (public library): code, comments, error messages, docs. Comments only for
  a non-obvious _why_.
- `pnpm build` · `pnpm typecheck` · `pnpm test` · `pnpm format:check` (all run in CI).
- Conventional Commits, one logical change per commit.
