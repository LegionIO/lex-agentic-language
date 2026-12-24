# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # The requirement belongs to one authenticated piece of work.
          # A reference is a label, never permission to open a source.
          module EvidenceRequirements
            EVIDENCE_FOCI = %w[sources evidence].freeze

            private

            def qualify_work!(item)
              requirement = record(item[:evidence_requirement], %i[source scope references evidence])
              return false unless requirement

              if requirement == { scope: 'none', source: '', evidence: '', references: [] }
                item.delete(:evidence_requirement)
                return true
              end
              return false unless %w[item work].include?(requirement[:scope])

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless explicit_work?(item, limits)
              return false unless evidence?(requirement.merge(kind: 'question'))
              return false if denied?(requirement[:evidence])
              return false unless admissible_name?(requirement[:source], limits[:max_topic_bytes])
              return false unless named_in?(requirement[:source], requirement[:evidence], phrase: true) && requirement[:evidence] != requirement[:source]
              return false unless grounded_sources?(requirement, limits)
              return false if source_revision?(item) && item[:evidence] != requirement[:evidence]

              item[:evidence_requirement] = requirement.except(:evidence)
              true
            end

            def explicit_work?(item, limits)
              confidence = item[:confidence]
              return false unless confidence.is_a?(Numeric) && confidence.real? && confidence >= limits[:min_action_confidence]

              item[:source] == 'explicit' && %w[standing project].include?(item[:scope]) &&
                %w[assert correct].include?(item[:action]) && %w[need opportunity].include?(item[:kind])
            end

            def admissible_name?(text, limit)
              return false unless text.is_a?(String) && text.bytesize.between?(1, limit) && text.valid_encoding?
              return false unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: limit)
              return false unless text == text.strip

              lexical = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding
              normalized = text.unicode_normalize(:nfkc)
              !normalized.match?(%r{[/\\:;?!#]|(?:\A\.|\.\.)}) && !normalized.match?(lexical::QUOTED) &&
                !normalized.match?(lexical::COMMAND) && !normalized.match?(lexical::REPORTED)
            end

            def grounded_sources?(requirement, limits)
              names = requirement[:references]
              return false unless names.is_a?(Array) && names.size <= limits[:max_cues]

              source = reference_terms(requirement[:source]) - @reference_ignored
              names.all? do |name|
                next false unless admissible_name?(name, limits[:max_cue_bytes])
                next true if named_in?(name, @human)
                next false unless reference_terms(name).intersect?(source)

                @recent&.human_match? { |text| named_in?(name, text) }
              end && names.uniq { |name| name.unicode_normalize(:nfkc).downcase(:fold) }.size == names.size
            end

            def named_in?(name, text, phrase: false, **)
              return false unless text.include?(name)

              name = name.unicode_normalize(:nfkc)
              text = text.unicode_normalize(:nfkc)
              if phrase && !name.include?('.') && name.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT)
                return text.match?(%r{(?<![/\\])#{Regexp.escape(name)}(?![/\\])})
              end

              text.match?(%r{(?<![\p{L}\p{M}\p{N}_./\\-])#{Regexp.escape(name)}(?![\p{L}\p{M}\p{N}_/\\-]|\.\p{L})})
            end

            # Only order is immaterial. Keep the selected proposal's own
            # order and exact evidence, and abstain on different source sets.
            def proposal_identity(candidate)
              requirement = candidate&.dig(:evidence_requirement)
              return candidate unless requirement

              candidate.merge(evidence_requirement: requirement.merge(references: requirement[:references].sort))
            end

            def source_revision?(item)
              item[:action] == 'correct' && item[:evidence_requirement] && item[:value] == ''
            end

            def claim_evidence?(item)
              source_revision?(item) ? evidence?(item.merge(kind: 'question')) : evidence?(item)
            end

            def grounded_work?(item, prior)
              return grounded_fact?(item, prior) unless source_revision?(item)
              return false unless prior && prior[:source] == 'explicit'

              item.merge!(prior.slice(:topic, :value))
              true
            end

            def linked_source_request?(item, prior)
              return false unless source_revision?(item) && prior[:same_thread]
              return false unless @recent&.human_match? { |text| supported?(prior[:topic], text) }

              @references.values.one? { |row| thread_work?(row) }
            end

            def thread_work?(row) = row[:same_thread] && %w[need opportunity].include?(row[:kind])

            # Resolve a change against actual prior work before answering.
            # Merely having previous messages does not make a reply synchronous.
            def source_follow_up?
              prior = @references.values.select { |row| row[:source] == 'explicit' && thread_work?(row) }
              return false if prior.empty?

              signals = Legion::Extensions::Agentic::Language::PartnerSignals.extract(content: @human)[:signals]
              return true if signals.any? { |row| EVIDENCE_FOCI.include?(row[:focus]) }

              document = /(?<![\p{L}\p{N}_-])[\p{L}\p{N}_-]+(?:\.[\p{L}\p{N}_-]+)+/
              return true if @human.match?(document) && best_matches(prior, @human, review: true).one?

              query = reference_terms(@human) - @reference_ignored
              @recent&.human_match? do |text|
                text.scan(document).any? { |label| reference_terms(label).intersect?(query) }
              end
            end
          end
        end
      end
    end
  end
end
