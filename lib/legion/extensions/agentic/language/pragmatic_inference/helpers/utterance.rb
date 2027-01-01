# frozen_string_literal: true

# PragmaticInference::Helpers::Utterance — represents a single communicative act
# evaluated through Gricean maxims (quantity, quality, relation, manner).
#
# Key fields: speaker, speech_act, literal_meaning, maxim_scores, implicatures, confidence.
# Maxim compliance is scored per-maxim and aggregated via #overall_compliance.
# Violations and implicatures are accumulated after construction via mutation methods.
#
# Compare with InnerSpeech::Helpers::Utterance, which models inner-voice tokens
# (mode, urgency, salience, decay) and carries NO maxim or implicature logic.

require 'securerandom'

module Legion
  module Extensions
    module Agentic
      module Language
        module PragmaticInference
          module Helpers
            class Utterance
              attr_reader :id, :content, :speaker, :speech_act, :literal_meaning,
                          :domain, :maxim_scores, :violations, :implicatures,
                          :confidence, :created_at

              def initialize(content:, speaker:, speech_act:, literal_meaning: nil,
                             domain: nil, maxim_scores: {},
                             confidence: Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::DEFAULT_CONFIDENCE, **)
                @id             = SecureRandom.uuid
                @content        = content
                @speaker        = speaker
                @speech_act     = speech_act
                @literal_meaning = literal_meaning
                @domain         = domain
                @maxim_scores   = build_maxim_scores(maxim_scores)
                @violations     = []
                @implicatures   = []
                @confidence     = confidence.clamp(Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_FLOOR, Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_CEILING)
                @created_at     = Time.now.utc
              end

              def overall_compliance
                return 0.0 if @maxim_scores.empty?

                @maxim_scores.values.sum / @maxim_scores.size.to_f
              end

              def violated_maxims
                @maxim_scores.select { |_maxim, score| score < 0.5 }.keys
              end

              def add_implicature(meaning:, **)
                return if @implicatures.size >= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::MAX_IMPLICATURES

                @implicatures << { meaning: meaning, added_at: Time.now.utc }
              end

              def update_confidence(delta)
                @confidence = (@confidence + delta).clamp(Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_FLOOR, Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_CEILING)
              end

              def to_h
                {
                  id:                 @id,
                  content:            @content,
                  speaker:            @speaker,
                  speech_act:         @speech_act,
                  literal_meaning:    @literal_meaning,
                  domain:             @domain,
                  maxim_scores:       @maxim_scores,
                  violations:         @violations,
                  implicatures:       @implicatures,
                  confidence:         @confidence,
                  overall_compliance: overall_compliance,
                  violated_maxims:    violated_maxims,
                  created_at:         @created_at
                }
              end

              def build_maxim_scores(scores)
                Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::MAXIMS.to_h do |maxim|
                  [maxim, (scores[maxim] || Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::DEFAULT_CONFIDENCE).clamp(
                    Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_FLOOR, Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::CONFIDENCE_CEILING
                  )]
                end
              end
            end
          end
        end
      end
    end
  end
end
