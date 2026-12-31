# frozen_string_literal: true

# InnerSpeech::Helpers::Utterance — represents a single token of inner-voice activity.
#
# Key fields: mode (narrating/planning/questioning/…), voice (rational/bold/cautious/…),
# urgency (0–1), salience (0–1, subject to temporal decay via #decay_salience!).
# Salience decays over time via the InnerSpeech decay actor (every 60 s), which calls
# Runners::InnerSpeech#update_inner_speech → InnerVoice#tick → SpeechStream#decay_all.
#
# Compare with PragmaticInference::Helpers::Utterance, which models an external
# communicative act scored against Gricean maxims with implicature accumulation.
# That class carries NO urgency, salience, or decay logic.

module Legion
  module Extensions
    module Agentic
      module Language
        module InnerSpeech
          module Helpers
            class Utterance
              include Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants

              attr_reader :id, :content, :mode, :voice, :topic,
                          :urgency, :salience, :source_subsystem, :created_at

              def initialize(id:, content:, mode: :narrating, **opts)
                @id               = id
                @content          = content
                @mode             = resolve_mode(mode)
                apply_opts(opts)
                @created_at = Time.now.utc
              end

              def condensed_content
                words = @content.split
                keep = [(words.size * Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::CONDENSATION_RATIO).ceil, 1].max
                words.first(keep).join(' ')
              end

              def urgent?
                @urgency >= 0.6
              end

              def background?
                @urgency < 0.2
              end

              def decay_salience!
                @salience = [@salience - Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::SALIENCE_DECAY, Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::SALIENCE_FLOOR].max
              end

              def salient?
                @salience >= 0.3
              end

              def urgency_label
                Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::URGENCY_LABELS.each do |range, lbl|
                  return lbl if range.cover?(@urgency)
                end
                :background
              end

              def to_h
                {
                  id:               @id,
                  content:          @content,
                  condensed:        condensed_content,
                  mode:             @mode,
                  voice:            @voice,
                  topic:            @topic,
                  urgency:          @urgency.round(4),
                  salience:         @salience.round(4),
                  source_subsystem: @source_subsystem,
                  urgency_label:    urgency_label
                }
              end

              def apply_opts(opts)
                @voice            = resolve_voice(opts.fetch(:voice, :rational))
                @topic            = opts.fetch(:topic, :general)
                @urgency          = opts.fetch(:urgency, 0.5).to_f.clamp(0.0, 1.0)
                @salience         = opts.fetch(:salience, 0.5).to_f.clamp(0.0, 1.0)
                @source_subsystem = opts.fetch(:source_subsystem, :unknown)
              end

              def resolve_mode(mode)
                return mode if mode.is_a?(Symbol) && Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::SPEECH_MODES.include?(mode)

                mode_str = mode.to_s
                index = Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::SPEECH_MODES.map(&:to_s).index(mode_str)
                index ? Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::SPEECH_MODES[index] : :narrating
              end

              def resolve_voice(voice)
                return voice if voice.is_a?(Symbol) && Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::VOICE_TYPES.include?(voice)

                voice_str = voice.to_s
                index = Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::VOICE_TYPES.map(&:to_s).index(voice_str)
                index ? Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::VOICE_TYPES[index] : :rational
              end
            end
          end
        end
      end
    end
  end
end
