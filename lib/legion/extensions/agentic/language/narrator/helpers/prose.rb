# frozen_string_literal: true

require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/narrator/helpers/constants'

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          module Helpers
            module Prose
              class << self
                def emotion_phrase(valence: nil, arousal: nil, gut: nil, **)
                  missing = Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics]
                  emotion_label = emotion_label_for(valence || missing[:valence])
                  arousal_label = arousal_label_for(arousal || missing[:arousal])
                  base = "I am #{arousal_label} and #{emotion_label}"
                  gut_note = gut_phrase(gut)
                  gut_note ? "#{base}. #{gut_note}" : base
                end

                def curiosity_phrase(intensity: nil, top_wonder: nil, wonder_count: 0, **)
                  label = curiosity_label_for(intensity || Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics][:curiosity])
                  base = "I am #{label}"
                  if top_wonder && wonder_count.positive?
                    "#{base}, with #{wonder_count} open #{'question' if wonder_count == 1}#{'questions' if wonder_count != 1}. " \
                      "Most pressing: \"#{top_wonder}\""
                  else
                    base
                  end
                end

                def prediction_phrase(confidence: nil, pending: 0, mode: nil, **)
                  label = confidence_label_for(confidence || Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics][:confidence])
                  base = "I am #{label}"
                  base += " (#{mode} reasoning)" if mode
                  base += ", with #{pending} pending predictions" if pending.positive?
                  base
                end

                def attention_phrase(spotlight: 0, peripheral: 0, focused_domains: [], **)
                  parts = ["#{spotlight} signals in spotlight focus, #{peripheral} in peripheral awareness"]
                  parts << "manually focused on: #{focused_domains.join(', ')}" if focused_domains.any?
                  parts.join('. ')
                end

                def memory_phrase(trace_count: 0, health: nil, **)
                  health_label = health_label_for(health || Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics][:memory_health])
                  "Memory system #{health_label} with #{trace_count} active traces"
                end

                def reflection_phrase(health: nil, pending_adaptations: 0, recent_severity: nil, **)
                  label = health_label_for(health || Legion::Extensions::Agentic::Language.settings[:narrator][:missing_metrics][:reflection_health])
                  base = "Cognitive health: #{label}"
                  base += ". #{pending_adaptations} pending adaptation recommendations" if pending_adaptations.positive?
                  base += ". Most recent concern: #{recent_severity}" if recent_severity
                  base
                end

                def overall_narrative(sections)
                  "#{sections.compact.reject(&:empty?).join('. ')}."
                end

                def gut_phrase(gut)
                  return nil unless gut.is_a?(Hash)

                  signal = gut[:signal] || gut[:gut_signal]
                  return nil unless signal

                  threshold = Legion::Extensions::Agentic::Language.settings[:narrator][:prose_thresholds][:gut]
                  if signal > threshold
                    'My gut says something important is happening'
                  elsif signal < -threshold
                    'I have an uneasy feeling about the current situation'
                  end
                end

                def emotion_label_for(valence)
                  thresholds = Legion::Extensions::Agentic::Language.settings[:narrator][:prose_thresholds]
                  labels = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::EMOTION_LABELS
                  return labels[:high_positive] if valence > thresholds[:high_valence]
                  return labels[:low_positive] if valence > thresholds[:low_valence]
                  return labels[:neutral] if valence.zero? || valence > -thresholds[:low_valence]
                  return labels[:low_negative] if valence > -thresholds[:high_valence]

                  labels[:high_negative]
                end

                def arousal_label_for(arousal)
                  labels = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::AROUSAL_LABELS
                  labels.fetch(intensity_band(value: arousal, lowest: :dormant))
                end

                def curiosity_label_for(intensity)
                  labels = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::CURIOSITY_LABELS
                  labels.fetch(intensity_band(value: intensity, lowest: :none))
                end

                def confidence_label_for(confidence)
                  labels = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::CONFIDENCE_LABELS
                  labels.fetch(intensity_band(value: confidence, lowest: :none))
                end

                def intensity_band(value:, lowest:, **)
                  thresholds = Legion::Extensions::Agentic::Language.settings[:narrator][:prose_thresholds][:intensity]
                  return :high if value > thresholds[:high]
                  return :medium if value > thresholds[:medium]
                  return :low if value > thresholds[:low]

                  lowest
                end

                def health_label_for(health)
                  thresholds = Legion::Extensions::Agentic::Language.settings[:narrator][:prose_thresholds][:health]
                  labels = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::HEALTH_LABELS
                  return labels[:excellent] if health > thresholds[:excellent]
                  return labels[:good] if health > thresholds[:good]
                  return labels[:fair] if health > thresholds[:fair]
                  return labels[:poor] if health > thresholds[:poor]

                  labels[:critical]
                end
              end
            end
          end
        end
      end
    end
  end
end
