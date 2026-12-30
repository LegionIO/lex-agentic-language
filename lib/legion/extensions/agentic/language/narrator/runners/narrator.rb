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
              extend self

              def narrate(tick_results: {}, cognitive_state: {}, identity: nil, dream_scope: nil, # rubocop:disable Metrics/ParameterLists
                          prior_fingerprints: nil, prior_narrations: nil, source_occurrences: nil,
                          prepared_narrative: Legion::Extensions::Agentic::Language::Helpers::Dream::NOT_PREPARED, **, &)
                scope = journal_scope(identity: identity, dream_scope: dream_scope)
                if cognitive_state[:source] == :dream && cognitive_state.key?(:evidence)
                  return Legion::Extensions::Agentic::Language::Helpers::Dream.narrate(
                    journal: journal, scope: scope, tick_results: tick_results, evidence: cognitive_state[:evidence],
                    prior_fingerprints: prior_fingerprints, prior_narrations: prior_narrations, prepared_narrative: prepared_narrative,
                    inquiry: cognitive_state[:inquiry], source_occurrences: source_occurrences, &
                  )
                end
                unless prepared_narrative.equal?(Legion::Extensions::Agentic::Language::Helpers::Dream::NOT_PREPARED)
                  return { success: false, status: :skipped, reason: :invalid_journal_context }
                end

                Legion::Extensions::Agentic::Language.validate_narrator!(narrator: Legion::Extensions::Agentic::Language.settings[:narrator])
                entry = Legion::Extensions::Agentic::Language::Narrator::Helpers::Synthesizer.narrate(
                  tick_results: tick_results, cognitive_state: cognitive_state
                )
                sections_data = build_llm_sections_data(tick_results, cognitive_state)
                if meaningful_hash?(sections_data)
                  if Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.available?
                    llm_result = Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.narrate(sections_data: sections_data)
                    unless llm_result
                      log.warn 'action=narrate status=deferred reason=unusable_narration'
                      return { success: false, status: :deferred, reason: :unusable_narration }
                    end

                    entry = entry.merge(narrative: llm_result, source: :llm)
                  else
                    entry[:source] = :mechanical
                  end
                end

                journal.append(entry.merge(scope: scope))
                log.debug "[narrator] mood=#{entry[:mood]} sections=#{entry[:sections].keys.size}"
                entry.slice(:narrative, :mood, :timestamp, :sections, :source).merge(success: true)
              end

              def recent_entries(identity: nil, dream_scope: nil,
                                 limit: Legion::Extensions::Agentic::Language.settings[:narrator][:recent_entries_limit], **)
                history = journal.entries(scope: journal_scope(identity: identity, dream_scope: dream_scope))
                entries = history.last(limit)
                log.debug { "action=recent_entries returned=#{entries.size} total=#{history.size}" }
                {
                  success: true,
                  entries: entries.map { |e| format_entry(e) },
                  count:   entries.size,
                  total:   history.size
                }
              end

              def entries_since(since:, identity: nil, dream_scope: nil, **)
                timestamp = since.is_a?(Time) ? since : Time.parse(since.to_s)
                entries = journal.entries(since: timestamp, scope: journal_scope(identity: identity, dream_scope: dream_scope))
                log.debug { "action=entries_since returned=#{entries.size}" }
                {
                  success: true,
                  entries: entries.map { |e| format_entry(e) },
                  count:   entries.size,
                  since:   timestamp
                }
              end

              def mood_history(mood: nil, identity: nil, dream_scope: nil,
                               limit: Legion::Extensions::Agentic::Language.settings[:narrator][:mood_history_limit], **)
                scope = journal_scope(identity: identity, dream_scope: dream_scope)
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
                entry = journal.entries(scope: journal_scope(identity: identity, dream_scope: dream_scope)).last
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
                stats = journal.stats(scope: journal_scope(identity: identity, dream_scope: dream_scope))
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

              private

              def journal_scope(identity:, dream_scope:, **)
                return if identity.nil? && dream_scope.nil?

                [identity.dup.freeze, dream_scope.dup.freeze].freeze
              end

              def journal
                @journal ||= Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal.new
              end

              def meaningful_hash?(value)
                return false unless value.is_a?(Hash)

                value.any? do |_, nested|
                  case nested
                  when Hash
                    meaningful_hash?(nested)
                  when Array
                    nested.any?
                  else
                    !nested.nil?
                  end
                end
              end

              def build_llm_sections_data(tick_results, cognitive_state)
                {
                  emotion:    llm_emotion_data(tick_results, cognitive_state),
                  curiosity:  llm_curiosity_data(tick_results, cognitive_state),
                  prediction: llm_prediction_data(tick_results, cognitive_state),
                  memory:     llm_memory_data(tick_results, cognitive_state),
                  attention:  llm_attention_data(tick_results, cognitive_state),
                  reflection: llm_reflection_data(cognitive_state)
                }
              end

              def llm_emotion_data(tick_results, cognitive_state)
                v = tick_results[:emotional_evaluation] || {}
                g = tick_results[:gut_instinct] || cognitive_state[:gut] || {}
                {
                  valence: v[:valence] || cognitive_state.dig(:emotion, :valence),
                  arousal: v[:arousal] || cognitive_state.dig(:emotion, :arousal),
                  gut:     g[:signal] || g[:gut_signal]
                }
              end

              def llm_curiosity_data(tick_results, cognitive_state)
                c = cognitive_state[:curiosity] || {}
                w = tick_results[:working_memory_integration] || {}
                {
                  intensity:    c[:intensity] || w[:curiosity_intensity],
                  wonder_count: c[:active_count] || w[:active_wonders],
                  top_wonder:   c[:top_question] || w[:top_question]
                }
              end

              def llm_prediction_data(tick_results, cognitive_state)
                p = tick_results[:prediction_engine] || {}
                s = cognitive_state[:prediction] || {}
                {
                  confidence: p[:confidence] || s[:confidence],
                  pending:    s[:pending_count],
                  mode:       p[:mode] || s[:mode]
                }
              end

              def llm_memory_data(tick_results, cognitive_state)
                m = cognitive_state[:memory] || {}
                c = tick_results[:memory_consolidation] || {}
                {
                  trace_count: m[:trace_count] || c[:remaining],
                  health:      m[:health]
                }
              end

              def llm_attention_data(tick_results, cognitive_state)
                a = tick_results[:sensory_processing] || {}
                f = cognitive_state[:attention_status] || {}
                {
                  spotlight:       a[:spotlight],
                  peripheral:      a[:peripheral],
                  focused_domains: extract_focused_domains_for_llm(f)
                }
              end

              def llm_reflection_data(cognitive_state)
                r = cognitive_state[:reflection] || {}
                {
                  health:              r[:health],
                  pending_adaptations: r[:pending_adaptations] || r[:unacted_count]
                }
              end

              def extract_focused_domains_for_llm(focus)
                manual = focus[:manual_focus]
                return [] unless manual.is_a?(Hash)

                manual.keys.map(&:to_s)
              end

              def format_entry(entry)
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
