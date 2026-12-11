# 1. Record the bytes a store holds, and read them the way Rails reads them

## Context

A deploy runs old and new processes together, and old job payloads, cache entries and cookies stay after the old code is gone.
Existing tools cover part of this. One compares the arity of Sidekiq's `perform` across two commits by reading source. Another keeps hand-written Active Job payloads and deserializes them with the new code.
Neither covers the cache or cookies, and neither checks that `perform` takes the arguments an old payload holds.

## Decision

Record from the app's own test suite, so no case is written by hand. Keep the bytes a store would hold: the job payload, the cache entry dumped with the default coder of the app's cache format, and the cookie after it is signed or encrypted.
Check by reading each record inside the booted app with the same calls Rails makes: `ActiveJob::Base.deserialize` and `ActiveJob::Arguments.deserialize`, the cache store's `deserialize_entry` and `Entry#value`, and the request's cookie jar.
Check `perform` against the arguments without calling it.
Compare shapes only, class names and keys, with the shapes the reading version writes itself.

Run the check in both directions: the new version reads the old record (what is left after the deploy), and the old version reads the new record (what an old process picks up during the deploy).

## Consequences

The check finds what Rails itself does with an old record. One case measured on Rails 8.1: a `Data` or `Struct` with a new member makes `Marshal.load` raise `TypeError`, which Rails does not treat as a cache miss, so the read raises in the request.
A record is only as wide as the suite: a write no test makes is not recorded.
Signed and encrypted cookies need the same `secret_key_base` in both versions, as production has.
