# AGENTS.md

Context for agents that work in this repository.

## What this is

tidemark checks that a Rails app's next version can read what its last version wrote to the stores that outlive a deploy: job queues, the cache, and cookies.
During a deploy, old and new processes run together, and old jobs, cache entries and cookies stay after the old code is gone.
The test suite of each version records what that version writes, in the bytes a store would hold (`tidemark/record`). `tidemark check` reads one version's record with another version's code, the way Rails reads it, and says what happens to each record: `broken`, `changed`, `miss`, `unread`, or `ok`.
The design records are in `docs/decisions/`. Read them before you change the shape.

## Layout

- `lib/tidemark/record.rb` is loaded by the app's test helper. It watches `enqueue.active_job`, `ActiveSupport::Cache::Store#write`, and the cookie jars, and reads `config/recurring.yml`. It never changes a return value and never raises into the app.
- `lib/tidemark/archive.rb` keeps a test run's record as JSON lines in a folder, one file per process, and reads a run or a ledger.
- `lib/tidemark/ledger.rb` is `.tidemark/`, the ledger each pull request brings up to date (`tidemark keep`): one file per shape, retired when the suite stops writing it, removed when its lifetime has passed.
- `lib/tidemark/shape.rb` describes a value by its classes and names, never by its content.
- `lib/tidemark/check.rb` reads a record inside the booted app. `signature.rb` says whether `perform` takes the arguments without calling it. `stand_ins.rb` lets a job's arguments load when the rows they name are not in the database.
- `lib/tidemark/runner.rb` is the check's output under `bin/rails runner`, and `exe/tidemark` starts it.
- `sig-deps/rails.rbs` holds stubs for the parts of Rails that `lib/` calls. tidemark runs inside the app's own Rails and ships no Rails signatures.

## Visibility

This repository is private today and intended for public release.
Write all committed text in English: code, comments, docs, commit messages.
`README.ja.md` is the one Japanese file. It follows `README.md` in the same commit, in natural Japanese, one sentence per line, with no em dash.
Do not reference private tools, private repositories, or internal working documents in committed content. Examples use invented apps, never a real company's code or data.

## Rules

- No runtime dependency. Rails, Active Job and Action Dispatch are the host app's. The Gemfile pins the development versions exactly. Add a dependency only with the owner's approval, pinned exactly, at least 7 days past its release.
- A record holds the bytes a store holds, made from test data. A shape holds class names and keys, never values.
- The check reads the way Rails reads. When Rails treats a failure as a cache miss, the check says `miss`; when the error reaches the caller, the check says `broken`.
- `lib/` carries rbs-inline type comments. A change to `lib/` keeps `bundle exec steep check` clean and regenerates `sig/generated/` in the same commit.
- Write property tests wherever a property exists. `test/signature_test.rb` holds `Signature.refusal` to a real call.
- A change to what the check says, or to how a store is read, changes `test/bakery_test.rb` and the README's output in the same commit.
- Comments say why: the constraint, or the alternative that was refused. Each file starts with its responsibility.
- Every change a user can notice adds a line under `## [Unreleased]` in `CHANGELOG.md`.
- `main` is pushed directly.
- The license is MIT, in `LICENSE`. A release, a change of the license, or a change of the repository's visibility is the owner's to run.
- A commit that changes `lib/tidemark/version.rb` and lands on `main` starts `.github/workflows/release.yml`; `docs/releasing.md` has the steps.

## Commands

- `bundle exec bin/test` runs every test. `bundle exec bin/test test/signature_test.rb` runs one file.
- `test/fixtures/bakery` is an invented Rails app in two versions (`base/`, `head/`). `test/bakery_test.rb` records each in its own process and checks both ways; the README's output comes from it.
- `bundle exec rbs-inline --output=sig/generated lib` writes `sig/generated/`.
- `bundle exec steep check` checks `lib/` against `sig/` and `sig-deps/`.
- In an app: `TIDEMARK_RECORD=<folder> bin/rails test` records, and `<checkout>/exe/tidemark check <written> [<current>]` checks.
