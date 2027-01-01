# frozen_string_literal: true

require 'time'
require 'legion/logging/helper'
require 'legion/extensions/agentic/language/helpers/dream'

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          module Runners
            module Narrator
              # The standalone client and GAIA load this nested runner
              # before host discovery can inject the Lex helpers.
              include Legion::Logging::Helper

              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)
              extend Legion::Extensions::Agentic::Language::Narrator::Runners::Narrator

              def narrate(tick_results: {}, cognitive_state: {}, identity: nil, dream_scope: nil, # rubocop:disable Metrics/ParameterLists
                          prior_fingerprints: nil, prior_narrations: nil, source_occurrences: nil,
                          prepared_narrative: Legion::Extensions::Agentic::Language::Helpers::Dream::NOT_PREPARED, **, &)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                scope = Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(identity: identity, dream_scope: dream_scope)
                if cognitive_state[:source] == :dream && cognitive_state.key?(:evidence)
                  Legion::Extensions::Agentic::Language::Helpers::Dream.narrate(
                    journal: journal, scope: scope, tick_results: tick_results, evidence: cognitive_state[:evidence],
                    prior_fingerprints: prior_fingerprints, prior_narrations: prior_narrations, prepared_narrative: prepared_narrative,
                    inquiry: cognitive_state[:inquiry], source_occurrences: source_occurrences, &
                  )
                elsif !prepared_narrative.equal?(Legion::Extensions::Agentic::Language::Helpers::Dream::NOT_PREPARED)
                  { success: false, status: :skipped, reason: :invalid_journal_context }
                else
                  Legion::Extensions::Agentic::Language.validate_narrator!(narrator: Legion::Extensions::Agentic::Language.settings[:narrator])
                  entry = Legion::Extensions::Agentic::Language::Narrator::Helpers::Synthesizer.narrate(
                    tick_results: tick_results, cognitive_state: cognitive_state
                  )
                  sections_data = Legion::Extensions::Agentic::Language::Narrator::Helpers::Synthesizer.build_llm_sections_data(tick_results, cognitive_state)
                  meaningful = Legion::Extensions::Agentic::Language::Narrator::Helpers::Synthesizer.meaningful_hash?(sections_data)
                  if meaningful && Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.available?
                    llm_result = Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.narrate(sections_data: sections_data)
                    unless llm_result
                      log.warn 'action=narrate status=deferred reason=unusable_narration'
                      return { success: false, status: :deferred, reason: :unusable_narration }
                    end

                    entry = entry.merge(narrative: llm_result, source: :llm)
                  elsif meaningful
                    entry[:source] = :mechanical
                  end

                  journal.append(entry.merge(scope: scope))
                  log.info { "action=narrate status=completed source=#{entry[:source] || :mechanical} mood=#{entry[:mood]} sections=#{entry[:sections].size}" }
                  entry.slice(:narrative, :mood, :timestamp, :sections, :source).merge(success: true)
                end
              end

              def recent_entries(identity: nil, dream_scope: nil,
                                 limit: Legion::Extensions::Agentic::Language.settings[:narrator][:recent_entries_limit], **)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                history = journal.entries(scope: Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(identity:    identity,
                                                                                                                         dream_scope: dream_scope))
                entries = history.last(limit)
                log.debug { "action=recent_entries returned=#{entries.size} total=#{history.size}" }
                {
                  success: true,
                  entries: entries.map { |e| Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.format_entry(e) },
                  count:   entries.size,
                  total:   history.size
                }
              end

              def entries_since(since:, identity: nil, dream_scope: nil, **)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                timestamp = since.is_a?(Time) ? since : Time.parse(since.to_s)
                entries = journal.entries(since: timestamp,
                                          scope: Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(
                                            identity: identity, dream_scope: dream_scope
                                          ))
                log.debug { "action=entries_since returned=#{entries.size}" }
                {
                  success: true,
                  entries: entries.map { |e| Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.format_entry(e) },
                  count:   entries.size,
                  since:   timestamp
                }
              end

              def mood_history(mood: nil, identity: nil, dream_scope: nil,
                               limit: Legion::Extensions::Agentic::Language.settings[:narrator][:mood_history_limit], **)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                scope = Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(identity: identity, dream_scope: dream_scope)
                recent = journal.entries(scope: scope, mood: mood&.to_sym).last(limit)
                log.debug { "action=mood_history filtered=#{!mood.nil?} returned=#{recent.size}" }
                {
                  success: true,
                  entries: recent.map { |e| { timestamp: e[:timestamp], mood: e[:mood], narrative: e[:narrative] } },
                  count:   recent.size,
                  mood:    mood
                }
              end

              def current_narrative(identity: nil, dream_scope: nil, **)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                entry = journal.entries(scope: Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(identity:    identity,
                                                                                                                       dream_scope: dream_scope)).last
                log.debug { "action=current_narrative available=#{!entry.nil?}" }
                return { success: true, narrative: 'No cognitive activity recorded yet.', mood: :dormant } unless entry

                {
                  success:     true,
                  narrative:   entry[:narrative],
                  mood:        entry[:mood],
                  timestamp:   entry[:timestamp],
                  age_seconds: (Time.now.utc - entry[:timestamp]).round(1)
                }
              end

              def narrator_stats(identity: nil, dream_scope: nil, **)
                journal = (@journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new)
                stats = journal.stats(scope: Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.scope(identity:    identity,
                                                                                                                     dream_scope: dream_scope))
                mood_summary = stats[:moods]
                dominant_mood = mood_summary.max_by { |_, count| count }&.first
                log.debug { "action=narrator_stats entries=#{stats[:total]} capacity=#{stats[:capacity]} moods=#{mood_summary.size}" }

                {
                  success:       true,
                  journal_size:  stats[:total],
                  capacity:      stats[:capacity],
                  dominant_mood: dominant_mood,
                  mood_counts:   mood_summary,
                  oldest:        stats[:oldest],
                  newest:        stats[:newest]
                }
              end
            end
          end
        end
      end
    end
  end
end
