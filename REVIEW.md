# Review

## Worst failure (always Important)

A password, token, cookie or health response body that ends up in a log, an error message or anywhere
but the consumer's `TokenStore`: this repository is public and holds someone's Garmin session. Same
rank: a test that reaches Garmin or a fixture made from real data, a runtime dependency added without
its reason, and a breaking change to the exported API or to the shape of stored tokens.

## Format

One file and one line per finding, five at most. A repeated pattern is one finding naming the files.

## Skip

- `pnpm-lock.yaml`, `dist/`.
- What the CI already checks: Prettier, types, tests, build.

## Nit

Style, naming, wording of comments.
