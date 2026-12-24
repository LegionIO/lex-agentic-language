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
            DOCUMENT = /(?<![\p{L}\p{N}_-])[\p{L}\p{M}\p{N}_-]+(?:\.[\p{L}\p{M}\p{N}_-]+)+/

            private

            def qualify_work!(item)
              requirement = record(item[:evidence_requirement], %i[source scope references evidence])
              return false unless requirement

              if requirement == { scope: 'none', source: '', evidence: '', references: [] }
                item.delete(:evidence_requirement)
                return true
              end
              return false unless %w[item work none].include?(requirement[:scope])

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless explicit_work?(item, limits)

              # A detail of this task must not silently become an independent
              # need, especially when the proof request itself is malformed.
              @qualified_work = true
              return false unless evidence?(requirement.merge(kind: 'question'))
              return false unless align_source!(item, requirement, limits)
              return false if denied?(requirement[:evidence])
              return false unless admissible_name?(requirement[:source], limits[:max_topic_bytes])
              return false unless cited_source!(requirement, limits)
              return false unless grounded_sources?(requirement, limits)
              return false if source_revision?(item) && item[:evidence] != requirement[:evidence]

              item[:evidence_requirement] = requirement.except(:evidence)
              true
            end

            def align_source!(item, requirement, limits)
              return propose_source_scope!(item, requirement, limits) if requirement[:scope] == 'none'
              return true unless item[:scope] == 'turn' && requirement[:source] == item[:source]

              document_clause!(requirement, limits)
            end

            # A nonempty quotation with a contradictory abstention cannot
            # qualify work directly. The task and citation must overlap,
            # with a single complete document list in the current turn.
            def propose_source_scope!(item, requirement, limits)
              return false unless item[:scope] != 'turn' && item[:action] == 'assert' && item[:ref] == ''
              return false unless evidence?(item.merge(kind: 'question'))

              names = requirement[:references]
              quote = requirement[:evidence]
              return false unless names.is_a?(Array) && names.include?(requirement[:source])
              return false unless quote.scan(DOCUMENT) == names && @human.scan(DOCUMENT) == names

              return false unless overlapping_task?(item[:evidence], quote)

              source = document_span(names, quote, limits)
              return false unless source

              requirement[:scope] = 'work'
              requirement[:source] = source
              item[:pending_source_scope] = true
            end

            def overlapping_task?(task, quote)
              return false unless @human.scan(task).one?

              left = @human.index(task)
              right = @human.index(quote)
              first = [left, right].max
              last = [left + task.length, right + quote.length].min
              first < last && reference_terms(@human[first...last]).any?
            end

            def explicit_work?(item, limits)
              confidence = item[:confidence]
              return false unless confidence.is_a?(Numeric) && confidence.real? && confidence >= limits[:min_action_confidence]

              return false unless item[:source] == 'explicit'
              return item[:kind] == 'need' && item[:action] == 'assert' && item[:ref] == '' if item[:scope] == 'turn'

              %w[standing project].include?(item[:scope]) && %w[assert correct].include?(item[:action]) && %w[need opportunity].include?(item[:kind])
            end

            # A formatter may replace the connective between filenames with
            # a comma. Retain only the original contiguous human wording.
            def cited_source!(requirement, limits)
              source = requirement[:source]
              proof = requirement[:evidence]
              names = source.scan(DOCUMENT).grep(/\.\p{L}[\p{L}\p{M}\p{N}_-]*\z/)
              unless named_in?(source, proof, phrase: true)
                source = literal_list(source, names, proof, limits)
                return false unless source

                requirement[:source] = source
              end
              return false if proof == source
              return true if names.empty?

              separators = source.gsub(DOCUMENT, ' ')
              return false if separators.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)

              labels = requirement[:references]
              return false unless labels.is_a?(Array) && (labels.empty? || (names - labels).empty?)
              return false if labels.empty? && reference_terms(separators).any?

              requirement[:references] = names if labels.empty?
              names.all? { |name| named_in?(name, proof) }
            end

            def literal_list(source, names, proof, limits)
              return unless names.size >= 2 && source.gsub(DOCUMENT, '').match?(/\A[[:space:],،、]+\z/)
              return unless proof.scan(DOCUMENT) == names

              document_span(names, proof, limits)
            end

            def document_span(names, proof, limits)
              literal = proof[proof.index(names.first)...(proof.rindex(names.last) + names.last.length)]
              return unless admissible_name?(literal, limits[:max_topic_bytes]) && named_in?(literal, proof, phrase: true)

              literal if reference_terms(literal.gsub(DOCUMENT, ' ')).empty?
            end

            # A provenance label is not a source. For an optional current
            # check only, the explicitly named files and citation must form
            # one continuous, unambiguous clause subject to a separate vote.
            def document_clause!(requirement, limits)
              names = requirement[:references]
              quote = requirement[:evidence]
              return unless names.is_a?(Array) && names.any? && @human.scan(DOCUMENT) == names && @human.scan(quote).one?

              source = document_span(names, @human, limits)
              return unless source && @human.index(source) < @human.index(quote)

              clause = @human[@human.index(source)...(@human.index(quote) + quote.length)]
              return unless clause.include?(source) && clause.bytesize <= limits[:max_evidence_bytes]

              prose = clause.gsub(DOCUMENT, ' ')
              return unless prose.split(Grounding::CLAUSE_BREAK).one? && !prose.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)

              requirement.merge!(source: source, evidence: clause)
            end

            # One-off requirements can qualify an independently reviewed
            # check, but never cross the boundary into partner knowledge.
            def take_turn_work!(turn)
              work, rest = turn[:concepts].partition { |row| row[:scope] == 'turn' && row[:evidence_requirement] }
              turn[:concepts] = rest
              work
            end

            def sourced_check(check, quote, work, limits)
              return unless work.one?

              subject = reference_terms(@evidence.fetch(work.first)) & reference_terms(quote)
              return unless (subject - @reference_ignored).intersect?(reference_terms(check))

              names = work.first.dig(:evidence_requirement, :references)
              return unless names.any? && names.all? { |name| name.scan(DOCUMENT) == [name] && named_in?(name, @human) }

              text = "(#{names.join(', ')}) #{check}"
              text if safe_label?(text, limits[:max_value_bytes], check: true)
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
              item[:action] == 'correct' && (item[:evidence_requirement] || item[:review_requirement]) && item[:value] == ''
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

              return true if @human.match?(DOCUMENT) && best_matches(prior, @human, review: true).one?

              query = reference_terms(@human) - @reference_ignored
              @recent&.human_match? do |text|
                text.scan(DOCUMENT).any? { |label| reference_terms(label).intersect?(query) }
              end
            end
          end
        end
      end
    end
  end
end
