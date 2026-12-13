# Changelog

## [Unreleased]

- The gem needs Ruby 3.4 or later. Ruby 3.3 is no longer supported.
- Cache records now distinguish integer keys from strings with the same spelling, even when both occur in one hash. Record the current suite again before comparing it with an older ledger. The first `keep` retires affected shapes and adds their replacements.

- The signatures for `Check::Finding` and `Ledger::Change` now give the finding fields the type `String` and the change counts the type `Integer`.
- `Record.cache_coder` now declares the `dump` method that produces a cache entry's bytes without requiring Rails signatures.

- Hash shapes distinguish symbols from strings beginning with a colon. Record the current suite again when upgrading. The first `keep` replaces affected shapes and retains the retired examples for their usual lifetime.

- Plain cookies now record the text that Rails reads on the next request. A plain `false` in an older recording no longer looks like a signed cookie.

- Signed and encrypted cookies written with `value: false` now keep that value in the recording and no longer appear to be missing.

- The job check distinguishes string keys from named keywords, ignores empty forwarded keywords when counting positional arguments, and checks whether `**nil` rejects a forwarded hash.

- The gem's RBS loads the date library for `Ledger#keep` and can be used without Rails signatures.
- `tidemark keep RUN` keeps a test run in the ledger, `.tidemark/`, one file per shape. A shape the suite stops writing is retired and still checked until its lifetime passes (30 days for a job, 14 for a cache entry or its `expires_in`, 400 for a cookie); `--lifetime` sets other days, and `--frozen` fails when the ledger is not up to date.
- `tidemark check` reads a ledger as well as a run, and says since when a retired shape is no longer written.
- A signed or encrypted cookie is kept before signing and signed again by the check, so a record made with one machine's test secret reads with another's.

## [0.1.0] - 2026-12-11

- Record the job payloads, cache entries and cookies a Rails app writes during its test suite, with the recurring jobs in `config/recurring.yml`.
- `tidemark check WRITTEN [CURRENT]` reads one version's record with another version's code and reports each record as `broken`, `changed`, `miss`, `unread` or `ok`.
