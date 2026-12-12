# 2. A ledger kept by each pull request

## Context

Decision 1 compares two versions: the base branch is recorded again for each check.
That finds what the last version wrote, not what versions before it wrote. A job scheduled a week ago, a cache entry with no expiry, or a permanent cookie can come from any older version still.
The owner had built a fixed record of Sidekiq arguments by hand before, and met Marshal cache entries that a later version could not load: the past has to be remembered, not recomputed.

## Decision

Keep a ledger in the repository, `.tidemark/`, one JSON file per shape. Each pull request brings it up to date from its own test run with `tidemark keep`, and commits it.
A shape the run no longer writes is retired, with the date, and stays until its lifetime has passed since then: 30 days for a job, 14 for a cache entry (or its `expires_in`, when shorter), 400 for a cookie, the longest a browser keeps one.
A shape written again is no longer retired. Removing a shape on purpose is deleting its file in a pull request, where a reviewer sees it.
`tidemark check` reads every shape in the ledger.

A signed or encrypted cookie is kept as the cookie serializer's output, before signing. The check signs it again with its own app's secret, because test secrets differ between machines and the ledger is read on all of them.

Rejected: a record per deploy. It needs a hook in each app's deploy and a store outside the repository, and a deploy that skips the hook loses its record. A pull request already has CI and a review.

## Consequences

The ledger moves with merged pull requests, not deploys. A shape that one merged pull request wrote and the next removed, with no deploy between them, is still checked until its lifetime passes. The owner accepted this extra detection.
One file per shape keeps two pull requests that add shapes from touching the same file. Two pull requests that retire the same shape on different days conflict on that file, and either date is right.
`tidemark keep --frozen` in CI fails when a pull request did not commit its ledger.
