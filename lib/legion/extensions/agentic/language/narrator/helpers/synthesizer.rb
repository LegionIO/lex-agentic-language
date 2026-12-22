# frozen_string_literal: true

require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/narrator/helpers/prose'

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          module Helpers
            module Synthesizer
              module_function

              def narrate(tick_results: {}, cognitive_state: {}, **)
                sections = build_sections(tick_results, cognitive_state)
                narrative = Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.overall_narrative(sections.values)
                mood = infer_mood(tick_results, cognitive_state)

                {
                  timestamp: Time.now.utc,
                  narrative: narrative,
                  sections:  sections,
                  mood:      mood,
                  tick_seq:  tick_results[:tick_seq] || cognitive_state[:tick_seq]
                }
              end

              def build_sections(tick_results, cognitive_state)
                {
                  attention:  synthesize_attention(tick_results, cognitive_state),
                  emotion:    synthesize_emotion(tick_results, cognitive_state),
                  curiosity:  synthesize_curiosity(tick_results, cognitive_state),
                  prediction: synthesize_prediction(tick_results, cognitive_state),
                  memory:     synthesize_memory(tick_results, cognitive_state),
                  reflection: synthesize_reflection(cognitive_state)
                }
              end

              def synthesize_attention(tick_results, cognitive_state)
                attention = tick_results[:sensory_processing] || {}
                focus = cognitive_state[:attention_status] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.attention_phrase(
                  spotlight:       attention[:spotlight] || 0,
                  peripheral:      attention[:peripheral] || 0,
                  focused_domains: extract_focused_domains(focus)
                )
              end

              def synthesize_emotion(tick_results, cognitive_state)
                valence_data = tick_results[:emotional_evaluation] || {}
                gut_data = tick_results[:gut_instinct] || cognitive_state[:gut] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.emotion_phrase(
                  valence: valence_data[:valence] || cognitive_state.dig(:emotion, :valence),
                  arousal: valence_data[:arousal] || cognitive_state.dig(:emotion, :arousal),
                  gut:     gut_data
                )
              end

              def synthesize_curiosity(tick_results, cognitive_state)
                curiosity_data = cognitive_state[:curiosity] || {}
                wonder_data = tick_results[:working_memory_integration] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.curiosity_phrase(
                  intensity:    curiosity_data[:intensity] || wonder_data[:curiosity_intensity],
                  top_wonder:   extract_top_wonder(curiosity_data, wonder_data),
                  wonder_count: curiosity_data[:active_count] || wonder_data[:active_wonders] || 0
                )
              end

              def synthesize_prediction(tick_results, cognitive_state)
                pred_data = tick_results[:prediction_engine] || {}
                pred_state = cognitive_state[:prediction] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.prediction_phrase(
                  confidence: pred_data[:confidence] || pred_state[:confidence],
                  pending:    pred_state[:pending_count] || 0,
                  mode:       pred_data[:mode] || pred_state[:mode]
                )
              end

              def synthesize_memory(tick_results, cognitive_state)
                memory_data = cognitive_state[:memory] || {}
                consol = tick_results[:memory_consolidation] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.memory_phrase(
                  trace_count: memory_data[:trace_count] || consol[:remaining] || 0,
                  health:      memory_data[:health]
                )
              end

              def synthesize_reflection(cognitive_state)
                ref_data = cognitive_state[:reflection] || {}

                Legion::Extensions::Agentic::Language::Narrator::Helpers::Prose.reflection_phrase(
                  health:              ref_data[:health],
                  pending_adaptations: ref_data[:pending_adaptations] || 0,
                  recent_severity:     ref_data[:recent_severity]
                )
              end

              def infer_mood(tick_results, cognitive_state)
                missing = Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics]
                valence = tick_results.dig(:emotional_evaluation, :valence) ||
                          cognitive_state.dig(:emotion, :valence) || missing[:valence]
                arousal = tick_results.dig(:emotional_evaluation, :arousal) ||
                          cognitive_state.dig(:emotion, :arousal) || missing[:arousal]

                classify_mood(valence, arousal)
              end

              def classify_mood(valence, arousal)
                thresholds = Legion::Extensions::Agentic::Language.settings[:narrator][:mood_thresholds]
                active = arousal > thresholds[:active]
                return active ? :energized : :content if valence > thresholds[:valence]
                return active ? :anxious : :subdued if valence < -thresholds[:valence]
                return :alert if arousal > thresholds[:alert]
                return :dormant if arousal < thresholds[:dormant]

                :neutral
              end

              def extract_focused_domains(focus)
                manual = focus[:manual_focus]
                return [] unless manual.is_a?(Hash)

                manual.keys.map(&:to_s)
              end

              def extract_top_wonder(curiosity_data, wonder_data)
                curiosity_data[:top_question] || wonder_data[:top_question] ||
                  (wonder_data[:top_wonder].is_a?(Hash) ? wonder_data[:top_wonder][:question] : nil)
              end
            end
          end
        end
      end
    end
  end
end
