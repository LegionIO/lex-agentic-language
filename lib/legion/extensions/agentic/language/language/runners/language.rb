# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module Language
          module Runners
            module Language
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def summarize(domain:, depth: :standard, traces: [], **)
                lexicon = (@lexicon ||= Legion::Extensions::Agentic::Language::Language::Helpers::Lexicon.new)
                traces = Legion::Extensions::Agentic::Language::Language::Helpers::Summarizer.filter_traces(traces, domain)
                summary = Legion::Extensions::Agentic::Language::Language::Helpers::Summarizer.summarize_domain(
                  traces, domain: domain.to_sym, depth: depth.to_sym
                ).merge(success: true)
                lexicon.store_summary(domain, summary)

                log.debug "[language] summarize domain_bytes=#{domain.to_s.bytesize} traces=#{traces.size} " \
                          "knowledge=#{summary[:knowledge_level]}"
                summary
              end

              def what_do_i_know(domain:, depth: :standard, traces: [], **)
                lexicon = (@lexicon ||= Legion::Extensions::Agentic::Language::Language::Helpers::Lexicon.new)
                stale = lexicon.stale?(domain)
                summary = if stale
                            summarize(domain: domain, depth: depth, traces: traces)
                          else
                            lexicon.get_summary(domain)
                          end

                prose = Legion::Extensions::Agentic::Language::Language::Helpers::Summarizer.generate_knowledge_prose(summary)
                log.debug { "action=what_do_i_know refreshed=#{stale} traces=#{summary[:trace_count]} prose_bytes=#{prose.bytesize}" }

                {
                  success:         true,
                  domain:          domain.to_sym,
                  knowledge_level: summary[:knowledge_level],
                  prose:           prose,
                  fact_count:      summary[:key_facts]&.size || 0,
                  summary:         summary
                }
              end

              def can_answer_wonder?(wonder:, traces: [], **)
                domain = wonder.is_a?(Hash) ? wonder[:domain] : :general
                relevant = Legion::Extensions::Agentic::Language::Language::Helpers::Summarizer.filter_traces(traces, domain)

                answerable = relevant.size >= Legion::Extensions::Agentic::Language::Language::Helpers::Constants::RESOLUTION_THRESHOLD
                confidence = answerable ? Legion::Extensions::Agentic::Language::Language::Helpers::Summarizer.compute_answer_confidence(relevant) : 0.0
                log.debug { "action=can_answer_wonder answerable=#{answerable} traces=#{relevant.size} confidence=#{confidence.round(3)}" }

                {
                  success:     true,
                  answerable:  answerable,
                  confidence:  confidence.round(3),
                  domain:      domain,
                  trace_count: relevant.size,
                  threshold:   Legion::Extensions::Agentic::Language::Language::Helpers::Constants::RESOLUTION_THRESHOLD
                }
              end

              def knowledge_map(**)
                lexicon = (@lexicon ||= Legion::Extensions::Agentic::Language::Language::Helpers::Lexicon.new)
                log.debug { "action=knowledge_map domains=#{lexicon.size}" }
                {
                  success:       true,
                  domains:       lexicon.knowledge_map,
                  known_domains: lexicon.known_domains,
                  total_domains: lexicon.size
                }
              end

              def language_stats(**)
                lexicon = (@lexicon ||= Legion::Extensions::Agentic::Language::Language::Helpers::Lexicon.new)
                log.debug { "action=language_stats cached_domains=#{lexicon.size}" }
                {
                  success:        true,
                  cached_domains: lexicon.size,
                  known_domains:  lexicon.known_domains,
                  knowledge_map:  lexicon.knowledge_map
                }
              end
            end
          end
        end
      end
    end
  end
end
