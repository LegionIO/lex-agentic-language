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
              class << self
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
              end
            end
          end
        end
      end
    end
  end
end
