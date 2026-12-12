# tidemark

A deploy runs the old and the new code side by side, and leaves behind what the old code wrote: queued jobs, cache entries, cookies.
tidemark keeps what each version of a Rails app writes, and checks that the next version still reads it, and that the old version reads what the new one writes.

The invented bakery app in `test/fixtures/bakery`, its next version reading what its last version wrote:

```text
$ tidemark check ../base/tmp/tidemark tmp/tidemark
broken   cache   loaf/*                                   reading the entry raises TypeError: struct Loaf not compatible (struct size differs)
broken   job     BakeJob                                  perform does not take these arguments: keyword oven: missing
broken   job     CleanJob                                 no job class CleanJob: the job fails on every attempt
broken   job     WrapJob                                  perform does not take these arguments: unknown keyword "gift"
changed  cache   order/*                                  the entry loads, but this version writes {"Hash":{},"ColonStrings":{":gift":"false"}}, not {"Hash":{":gift":"false"},"ColonStrings":{}}; old values reach code that expects the new shape
changed  cache   stock/*                                  the entry loads, but this version writes {"Hash":{"1":"false"},"IntegerKeys":{}}, not {"Hash":{},"IntegerKeys":{"1":"false"}}; old values reach code that expects the new shape
changed  cookie  customer_*                               the cookie reads, but this version writes {"Hash":{"since":"Integer","token":"String"}}, not "String"
changed  job     PackJob                                  perform takes them, but this version enqueues {"Array":[{"Hash":{},"ColonStrings":{":gift":"false"}}]}, not {"Array":[{"Hash":{":gift":"false"},"ColonStrings":{}}]}
miss     cache   crumb/*                                  the entry does not load (undefined class/module Crumb), so every old entry is computed again after the deploy
unread   cookie  theme                                    this version never reads this cookie
ok       cookie  newsletter                               the cookie reads with the shape this version writes
ok       cookie  pickup                                   the cookie reads with the shape this version writes
ok       cookie  wholesale                                the cookie reads with the shape this version writes
13 records: 4 broken, 4 changed, 1 miss, 1 unread, 3 ok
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

In a hash shape, the symbol `:gift` appears under `Hash`, and the string `":gift"` under `ColonStrings`.
Integer keys such as `1` appear under `IntegerKeys`. The string `"1"` stays under `Hash` with an empty `IntegerKeys` map when there are no integer keys.
After upgrading, record the current suite again before comparing it with a ledger.
The first `keep` retires older shapes with colon-prefixed keys or keys spelled like integers and adds their replacements.
The check can still read the keys from the saved bytes. If an older run merged distinct writes into one record, only recording that version again can recover the missing examples.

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

### The ledger, updated by each pull request

`.tidemark/` in the repository is the ledger: every shape the app has written, one file per shape.
Each pull request records its own test run, checks every shape in the ledger with its code, and keeps its run in the ledger:

```sh
TIDEMARK_RECORD=tmp/tidemark bin/rails test
tidemark check .tidemark tmp/tidemark   # this version reads every shape the app wrote before
tidemark keep tmp/tidemark              # then commit .tidemark/ with the pull request
```

In CI, `tidemark keep tmp/tidemark --frozen` fails when the pull request did not commit its ledger.

A shape the suite stops writing is not removed. `keep` marks it retired, and the check still reads it, because the code already deployed may have written it.
It is removed when its lifetime has passed since it was retired: 30 days for a job, 14 days for a cache entry (or its `expires_in`, when shorter), 400 days for a cookie (the longest a browser keeps one).
`--lifetime job=7,cache=1,cookie=30` sets other days.
To stop reading a shape on purpose, delete its file in the pull request, where a reviewer sees it.

The ledger moves with pull requests, not with deploys: a shape that a merged pull request wrote and the next one removed, before any deploy, is still checked. That is the price of a ledger that needs no deploy hook.

The ledger keeps a signed or encrypted cookie before it is signed, and the check signs it again with its own app's secret, so a ledger made on one machine reads on another.

### The old version reads what the new version writes

During a deploy, an old process can pick up a job or a cookie that a new process wrote.
Check that with the base version's code:

```sh
git worktree add ../base origin/main
(cd ../base && tidemark check ../head/tmp/tidemark)
```

The second folder of `check` is optional. With it, tidemark compares shapes and knows which keys and cookies the reading version reads.

## Limits

- A write that no test makes is not recorded.
- Native Sidekiq jobs (`include Sidekiq::Job`) are not recorded yet.
- The cache is read with the default coder of the app's cache format. A store configured with its own coder is not read with that coder yet.

---

[Japanese](README.ja.md)
