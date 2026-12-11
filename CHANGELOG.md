# Changelog

## [Unreleased]

- Record the job payloads, cache entries and cookies a Rails app writes during its test suite, with the recurring jobs in `config/recurring.yml`.
- `tidemark check WRITTEN [CURRENT]` reads one version's record with another version's code and reports each record as `broken`, `changed`, `miss`, `unread` or `ok`.
