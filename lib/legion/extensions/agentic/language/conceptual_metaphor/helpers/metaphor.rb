# frozen_string_literal: true

require 'securerandom'

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualMetaphor
          module Helpers
            class Metaphor
              include Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants

              attr_reader :id, :source_domain, :target_domain, :metaphor_type,
                          :mappings, :entailments, :strength, :conventionality,
                          :use_count, :created_at, :last_used_at

              def initialize(source_domain:, target_domain:, metaphor_type:,
                             mappings:, strength: nil, conventionality: nil, **)
                @id              = SecureRandom.uuid
                @source_domain   = source_domain
                @target_domain   = target_domain
                @metaphor_type   = metaphor_type
                @mappings        = mappings
                @entailments     = []
                @strength        = (strength || Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::DEFAULT_STRENGTH).to_f.clamp(
                  Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_FLOOR, Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_CEILING
                )
                @conventionality = (conventionality || Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::DEFAULT_STRENGTH).to_f.clamp(
                  Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_FLOOR, Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_CEILING
                )
                @use_count       = 0
                @created_at      = Time.now.utc
                @last_used_at    = @created_at
              end

              def use!
                @use_count   += 1
                @last_used_at = Time.now.utc
                @strength     = (@strength + Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::REINFORCEMENT_BOOST).clamp(
                  Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_FLOOR, Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_CEILING
                )
                increase_conventionality
              end

              def add_entailment(entailment)
                @entailments << entailment
              end

              def map_concept(source_concept)
                @mappings[source_concept]
              end

              def coverage
                return 0.0 if @mappings.empty?

                @mappings.values.compact.size.to_f / @mappings.size
              end

              def conventional?
                @conventionality >= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::CONVENTIONALITY_THRESHOLD
              end

              def novel?
                @conventionality <= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::NOVELTY_THRESHOLD
              end

              def conventionality_label
                Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::CONVENTIONALITY_LABELS.find do |range, _|
                  range.cover?(@conventionality)
                end&.last || :unknown
              end

              def strength_label
                Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_LABELS.find do |range, _|
                  range.cover?(@strength)
                end&.last || :unknown
              end

              def decay!
                @strength = (@strength - Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::DECAY_RATE).clamp(
                  Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_FLOOR, Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_CEILING
                )
              end

              def stale?
                (Time.now.utc - @last_used_at) > Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STALE_THRESHOLD
              end

              def to_h
                {
                  id:                    @id,
                  source_domain:         @source_domain,
                  target_domain:         @target_domain,
                  metaphor_type:         @metaphor_type,
                  mappings:              @mappings,
                  entailments:           @entailments,
                  strength:              @strength,
                  conventionality:       @conventionality,
                  conventionality_label: conventionality_label,
                  strength_label:        strength_label,
                  use_count:             @use_count,
                  coverage:              coverage,
                  created_at:            @created_at,
                  last_used_at:          @last_used_at
                }
              end

              def increase_conventionality
                increment = Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::REINFORCEMENT_BOOST * 0.5
                @conventionality = (@conventionality + increment).clamp(
                  Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_FLOOR, Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::STRENGTH_CEILING
                )
              end
            end
          end
        end
      end
    end
  end
end
