# tidemark

A deploy runs the old and the new code side by side, and leaves behind what the old code wrote: queued jobs, cache entries, cookies.
tidemark keeps what each version of a Rails app writes, and checks that the next version still reads it, and that the old version reads what the new one writes.

The invented bakery app in `test/fixtures/bakery`, its next version reading what its last version wrote:

```text
$ tidemark check .tidemark/base .tidemark/head
broken   cache   loaf/*                                   reading the entry raises TypeError: struct Loaf not compatible (struct size differs)
broken   job     BakeJob                                  perform does not take these arguments: keyword oven: missing
broken   job     CleanJob                                 no job class CleanJob: the job fails on every attempt
changed  cookie  customer_*                               the cookie reads, but this version writes {"Hash":{"since":"Integer","token":"String"}}, not "String"
miss     cache   crumb/*                                  the entry does not load (undefined class/module Crumb), so every old entry is computed again after the deploy
unread   cookie  theme                                    this version never reads this cookie
6 records: 3 broken, 1 changed, 1 miss, 1 unread
```

None of these fails in the tests of one version: each takes one version's write and the other version's read, as a deploy does.

## What it checks

| Store | Recorded from | Read with |
| --- | --- | --- |
| Active Job (any adapter) | `enqueue.active_job`, and `config/recurring.yml` | `ActiveJob::Base.deserialize`, `ActiveJob::Arguments.deserialize`, then `perform`'s parameters, without calling it; the queue has a worker in `config/queue.yml` |
| Cache | `ActiveSupport::Cache::Store#write`, dumped with the default coder of the app's cache format | the store's `deserialize_entry` and `Entry#value` |
| Cookies, the session included | the cookie jars, after signing or encryption | the request's cookie jar |

Each record gets one verdict:

- `broken`: reading it raises, or the job fails on every attempt.
- `changed`: it reads, but the reading version writes another shape, so old values reach code that expects the new one.
- `miss`: it does not read, and Rails drops it quietly. For the cache, every entry is computed again after the deploy. For a cookie, a person who has it is forgotten.
- `unread`: the reading version never reads that cache key or cookie.
- `ok`.

`broken`, `changed` and `miss` make the command exit 1.

A shape is the classes and keys of a value, never the value. Names lose their ids: `participant_K7Q2` is `participant_*`.

## Use

Add tidemark to the test group, and one line to the test helper:

```ruby
# Gemfile
gem "tidemark", group: :test, require: false
```

```ruby
# test/test_helper.rb, after require "rails/test_help"
require "tidemark/record" if ENV["TIDEMARK_RECORD"]
```

Record each version with its own suite, then check both ways:

```sh
git worktree add ../base origin/main
(cd ../base && TIDEMARK_RECORD=$PWD/../head/.tidemark/base bin/rails test)
TIDEMARK_RECORD=.tidemark/head bin/rails test

tidemark check .tidemark/base .tidemark/head                  # the new code reads what the old code wrote
(cd ../base && tidemark check ../head/.tidemark/head ../head/.tidemark/base)  # the old code reads what the new code writes
```

The second folder is optional. With it, tidemark compares shapes and knows which keys and cookies the reading version reads.
Signed and encrypted cookies need the same `secret_key_base` in both checkouts, as production has. In test, copy `tmp/local_secret.txt`.

## Limits

- A write that no test makes is not recorded.
- Native Sidekiq jobs (`include Sidekiq::Job`) are not recorded yet.
- The cache is read with the default coder of the app's cache format. A store configured with its own coder is not read with that coder yet.
- tidemark compares two versions. It does not yet keep the records of older versions for as long as jobs, cache entries and cookies live.

[日本語](README.ja.md)
