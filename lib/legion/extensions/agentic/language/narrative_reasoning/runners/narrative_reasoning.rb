# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module NarrativeReasoning
          module Runners
            module NarrativeReasoning
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def create_narrative(title:, domain: nil, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                narrative = narrative_engine.create_narrative(title: title, domain: domain)
                log.debug "[narrative_reasoning] created narrative id=#{narrative.id[0..7]} title_bytes=#{title.to_s.bytesize}"
                { success: true, narrative_id: narrative.id, title: narrative.title, arc_stage: narrative.arc_stage }
              end

              def add_narrative_event(narrative_id:, content:, event_type:, characters: [], causes: [], **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                unless Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine::EVENT_TYPES.include?(event_type)
                  log.debug 'action=add_narrative_event status=skipped reason=invalid_event_type'
                  return { success: false, error: :invalid_event_type,
                           valid_types: Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine::EVENT_TYPES }
                end

                event = narrative_engine.add_narrative_event(
                  narrative_id: narrative_id,
                  content:      content,
                  event_type:   event_type,
                  characters:   characters,
                  causes:       causes
                )

                if event
                  log.debug "[narrative_reasoning] event added id=#{event.id[0..7]} type=#{event_type}"
                  { success: true, event_id: event.id, event_type: event_type, narrative_id: narrative_id }
                else
                  log.debug "[narrative_reasoning] add_event failed: narrative #{narrative_id[0..7]} not found"
                  { success: false, error: :narrative_not_found }
                end
              end

              def add_narrative_theme(narrative_id:, theme:, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                result = narrative_engine.add_narrative_theme(narrative_id: narrative_id, theme: theme)
                if result
                  log.debug "[narrative_reasoning] theme added theme_bytes=#{theme.to_s.bytesize} to #{narrative_id[0..7]}"
                  { success: true, narrative_id: narrative_id, theme: theme }
                else
                  log.debug 'action=add_narrative_theme status=skipped reason=narrative_not_found'
                  { success: false, error: :narrative_not_found }
                end
              end

              def advance_narrative_arc(narrative_id:, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                new_stage = narrative_engine.advance_narrative(narrative_id: narrative_id)
                if new_stage
                  log.debug "[narrative_reasoning] arc advanced to #{new_stage} for #{narrative_id[0..7]}"
                  { success: true, narrative_id: narrative_id, arc_stage: new_stage }
                else
                  log.debug 'action=advance_narrative_arc status=skipped reason=narrative_not_found'
                  { success: false, error: :narrative_not_found }
                end
              end

              def trace_narrative_causes(narrative_id:, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                chain = narrative_engine.trace_causal_chain(narrative_id: narrative_id)
                narrative = narrative_engine.get(narrative_id)
                unless narrative
                  log.debug 'action=trace_narrative_causes status=skipped reason=narrative_not_found'
                  return { success: false, error: :narrative_not_found }
                end

                log.debug "[narrative_reasoning] causal chain length=#{chain.size} for #{narrative_id[0..7]}"
                { success: true, narrative_id: narrative_id, chain: chain, link_count: chain.size }
              end

              def complete_narratives(**)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                narratives = narrative_engine.complete_narratives
                log.debug "[narrative_reasoning] complete narratives count=#{narratives.size}"
                { success: true, narratives: narratives.map(&:to_h), count: narratives.size }
              end

              def domain_narratives(domain:, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                narratives = narrative_engine.by_domain(domain: domain)
                log.debug "[narrative_reasoning] domain=#{domain} count=#{narratives.size}"
                { success: true, domain: domain, narratives: narratives.map(&:to_h), count: narratives.size }
              end

              def most_coherent_narratives(limit: 5, **)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                lim = limit.to_i.clamp(1, 50)
                narratives = narrative_engine.most_coherent(limit: lim)
                log.debug "[narrative_reasoning] most_coherent limit=#{lim} returned=#{narratives.size}"
                { success: true, narratives: narratives.map(&:to_h), count: narratives.size }
              end

              def update_narrative_reasoning(**)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                narrative_engine.decay_all
                count = narrative_engine.count
                log.debug "[narrative_reasoning] decay cycle complete narratives=#{count}"
                { success: true, narratives_updated: count }
              end

              def narrative_reasoning_stats(**)
                narrative_engine = (@narrative_engine ||= Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new)
                engine = narrative_engine
                complete = engine.complete_narratives.size
                most_coh = engine.most_coherent(limit: 1).first
                log.debug "[narrative_reasoning] stats count=#{engine.count} complete=#{complete}"
                {
                  success:             true,
                  total_narratives:    engine.count,
                  total_events:        engine.total_events,
                  complete_narratives: complete,
                  top_coherence:       most_coh&.coherence,
                  top_coherence_label: most_coh&.coherence_label
                }
              end
            end
          end
        end
      end
    end
  end
end
