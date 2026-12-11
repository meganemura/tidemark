# rbs_inline: enabled

# Responsibility: the entry. `require "tidemark/record"` in a test helper
# records what the app writes; `tidemark check` reads it with another version.
require_relative "tidemark/version"
require_relative "tidemark/shape"
require_relative "tidemark/archive"
