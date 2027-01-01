# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualMetaphor
          module Runners
            module ConceptualMetaphor
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def create_metaphor(source_domain:, target_domain:, metaphor_type:,
                                  mappings:, strength: nil, conventionality: nil, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                unless Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::METAPHOR_TYPES.include?(metaphor_type)
                  log.debug 'action=create_metaphor status=skipped reason=invalid_metaphor_type'
                  return { success: false, error: :invalid_metaphor_type,
                           valid_types: Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Constants::METAPHOR_TYPES }
                end

                result = engine.create_metaphor(
                  source_domain:   source_domain,
                  target_domain:   target_domain,
                  metaphor_type:   metaphor_type,
                  mappings:        mappings,
                  strength:        strength,
                  conventionality: conventionality
                )

                unless result.is_a?(Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::Metaphor)
                  log.warn 'action=create_metaphor status=failed reason=engine_rejected'
                  return { **result }
                end

                log.debug "[conceptual_metaphor] created source_bytes=#{source_domain.to_s.bytesize} target_bytes=#{target_domain.to_s.bytesize} " \
                          "type=#{metaphor_type} id=#{result.id[0..7]}"
                { success: true, metaphor_id: result.id, source_domain: source_domain,
                  target_domain: target_domain, metaphor_type: metaphor_type,
                  strength: result.strength, conventionality: result.conventionality }
              end

              def apply_metaphor(metaphor_id:, source_concept:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                result = engine.apply_metaphor(metaphor_id: metaphor_id, source_concept: source_concept)
                log.debug "[conceptual_metaphor] apply id=#{metaphor_id[0..7]} " \
                          "concept_bytes=#{source_concept.to_s.bytesize} mapped=#{result[:mapped]}"
                { success: true }.merge(result)
              end

              def add_metaphor_entailment(metaphor_id:, entailment:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                result = engine.add_entailment(metaphor_id: metaphor_id, entailment: entailment)
                log.debug "[conceptual_metaphor] entailment id=#{metaphor_id[0..7]} " \
                          "success=#{result[:success]}"
                result
              end

              def find_metaphors_for(domain:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                metaphors = engine.find_by_domain(domain: domain)
                log.debug "[conceptual_metaphor] find domain_bytes=#{domain.to_s.bytesize} count=#{metaphors.size}"
                { success: true, domain: domain, metaphors: metaphors.map(&:to_h), count: metaphors.size }
              end

              def conventional_metaphors(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                metaphors = engine.conventional_metaphors
                log.debug "[conceptual_metaphor] conventional count=#{metaphors.size}"
                { success: true, metaphors: metaphors.map(&:to_h), count: metaphors.size }
              end

              def novel_metaphors(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                metaphors = engine.novel_metaphors
                log.debug "[conceptual_metaphor] novel count=#{metaphors.size}"
                { success: true, metaphors: metaphors.map(&:to_h), count: metaphors.size }
              end

              def strongest_metaphors(limit: 5, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                metaphors = engine.strongest(limit: limit)
                log.debug "[conceptual_metaphor] strongest limit=#{limit} count=#{metaphors.size}"
                { success: true, metaphors: metaphors.map(&:to_h), count: metaphors.size }
              end

              def metaphors_by_type(metaphor_type:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                metaphors = engine.by_type(metaphor_type: metaphor_type)
                log.debug "[conceptual_metaphor] by_type=#{metaphor_type} count=#{metaphors.size}"
                { success: true, metaphor_type: metaphor_type, metaphors: metaphors.map(&:to_h),
                  count: metaphors.size }
              end

              def update_conceptual_metaphor(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                engine.decay_all
                pruned = engine.prune_weak
                log.debug "[conceptual_metaphor] decay+prune pruned=#{pruned}"
                { success: true, pruned: pruned }
              end

              def conceptual_metaphor_stats(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new)
                stats = engine.to_h
                log.debug "[conceptual_metaphor] stats total=#{stats[:total_metaphors]}"
                { success: true }.merge(stats)
              end
            end
          end
        end
      end
    end
  end
end
