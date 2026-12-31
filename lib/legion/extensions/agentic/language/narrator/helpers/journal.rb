# frozen_string_literal: true

require 'legion/extensions/agentic/language/settings'
require 'legion/logging/helper'

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          module Helpers
            class Journal
              include Legion::Logging::Helper

              def initialize(**)
                @entries = []
                @mutex = Mutex.new
              end

              def append(entry)
                narrator = Legion::Extensions::Agentic::Language.settings[:narrator]
                Legion::Extensions::Agentic::Language.validate_narrator!(narrator: narrator)
                capacity = narrator[:max_journal_size]
                return if capacity.zero?
                # Host persistence runs before this entry becomes visible.
                # Never acquire a host lock while holding the journal mutex.
                return if block_given? && !yield(entry).equal?(true)

                @mutex.synchronize do
                  @entries << entry
                  trim_to_capacity(scope: entry[:scope], capacity: capacity) if @entries.size > capacity
                  @entries.shift if @entries.size > Legion::Extensions::Agentic::Language::JOURNAL_SIZE_RANGE.end
                end
                log.info { "action=journal_append status=committed scoped=#{!entry[:scope].nil?} size=#{size}" }
                entry
              end

              # Scope and bound the view before filtering. A narrower overlay
              # must not surface an older entry just because its mood matches.
              def entries(scope: nil, since: nil, mood: nil, **)
                narrator = Legion::Extensions::Agentic::Language.settings[:narrator]
                Legion::Extensions::Agentic::Language.validate_narrator!(narrator: narrator)
                selected = @mutex.synchronize { @entries.select { |entry| entry[:scope] == scope } }
                selected.last(narrator[:max_journal_size]).select do |entry|
                  (!since || entry[:timestamp] >= since) && (!mood || entry[:mood] == mood)
                end
              end

              def recent(limit: Legion::Extensions::Agentic::Language.settings[:narrator][:recent_entries_limit], scope: nil, **)
                entries(scope: scope).last(limit)
              end

              def recent_dreams(scope:, limit:, **)
                recent = entries(scope: scope).select { |entry| entry.key?(:fingerprints) }.last(limit)
                # An authoritative empty or replaced history starts a new
                # sequence even if older local entries share this journal.
                boundary = recent.rindex { |entry| entry[:history_start] }
                boundary ? recent.drop(boundary) : recent
              end

              def since(timestamp)
                entries(since: timestamp)
              end

              def by_mood(mood)
                entries(mood: mood)
              end

              def size(**)
                @mutex.synchronize { @entries.size }
              end

              def clear(**)
                @mutex.synchronize { @entries.clear }
              end

              def stats(scope: nil, **)
                selected = entries(scope: scope)
                {
                  total:    selected.size,
                  moods:    selected.each_with_object(Hash.new(0)) { |entry, counts| counts[entry[:mood]] += 1 },
                  oldest:   selected.first&.fetch(:timestamp, nil),
                  newest:   selected.last&.fetch(:timestamp, nil),
                  capacity: Legion::Extensions::Agentic::Language.settings[:narrator][:max_journal_size]
                }
              end

              # A project-specific retention limit cannot evict other people's
              # entries. The global safety ceiling remains independent.
              def trim_to_capacity(scope:, capacity:, **)
                excess = @entries.count { |entry| entry[:scope] == scope } - capacity
                return unless excess.positive?

                @entries.delete_if do |entry|
                  next false unless excess.positive? && entry[:scope] == scope

                  excess -= 1
                  true
                end
              end

              def self.scope(identity:, dream_scope:, **)
                return if identity.nil? && dream_scope.nil?

                [identity.dup.freeze, dream_scope.dup.freeze].freeze
              end

              def self.format_entry(entry)
                {
                  timestamp: entry[:timestamp],
                  narrative: entry[:narrative],
                  mood:      entry[:mood],
                  sections:  entry[:sections]
                }
              end
            end
          end
        end
      end
    end
  end
end
