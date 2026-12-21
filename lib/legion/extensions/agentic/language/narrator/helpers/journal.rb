# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          module Helpers
            class Journal
              def initialize
                @entries = []
              end

              def append(entry)
                @entries << entry
                trim_to_capacity
                entry
              end

              # Unscoped readers may only see public entries, even when
              # a host shares this journal across projects.
              def entries(scope: nil, since: nil, mood: nil, **)
                @entries.select do |entry|
                  entry[:scope] == scope && (!since || entry[:timestamp] >= since) && (!mood || entry[:mood] == mood)
                end
              end

              def recent(limit: 10, scope: nil, **)
                entries(scope: scope).last(limit)
              end

              def recent_dreams(scope:, limit:, **)
                @entries.reverse_each.lazy.select do |entry|
                  entry.key?(:fingerprints) && entry[:scope] == scope
                end.take(limit).to_a.reverse
              end

              def since(timestamp)
                entries(since: timestamp)
              end

              def by_mood(mood)
                entries(mood: mood)
              end

              def size
                @entries.size
              end

              def clear
                @entries.clear
              end

              def stats(scope: nil, **)
                selected = entries(scope: scope)
                return { total: 0, moods: {} } if selected.empty?

                mood_counts = selected.each_with_object(Hash.new(0)) { |e, h| h[e[:mood]] += 1 }
                {
                  total:    selected.size,
                  moods:    mood_counts,
                  oldest:   selected.first[:timestamp],
                  newest:   selected.last[:timestamp],
                  capacity: Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::MAX_JOURNAL_SIZE
                }
              end

              private

              def trim_to_capacity
                return unless @entries.size > Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::MAX_JOURNAL_SIZE

                @entries.shift(@entries.size - Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::MAX_JOURNAL_SIZE)
              end
            end
          end
        end
      end
    end
  end
end
