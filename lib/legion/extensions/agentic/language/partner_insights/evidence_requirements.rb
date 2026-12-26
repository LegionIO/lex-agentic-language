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
            COVERAGE = { 'whole_work' => 'work', 'each_item' => 'item', 'none' => 'none' }.freeze
            QUOTED_COVERAGE = COVERAGE.merge('quoted_each_item' => 'item').freeze
            DOCUMENT = /(?<![\p{L}\p{N}_-])[\p{L}\p{M}\p{N}_-]+(?:\.[\p{L}\p{M}\p{N}_-]+)+/

            private

            # Document coverage and the actual source label are distinct
            # from the concept's retention scope and human provenance.
            # Keep accepting the earlier closed shape on existing readers.
            def document_requirement(raw)
              legacy = record(raw, %i[source scope references evidence])
              return legacy if legacy

              item = record(raw, %i[source_phrase coverage references evidence])
              options = @quoted_checklists ? QUOTED_COVERAGE : COVERAGE
              return unless item && options.key?(item[:coverage])

              scope = options.fetch(item[:coverage])
              quote = item[:evidence]
              names = item[:references]
              source = item[:source_phrase]
              if source == '' && scope != 'none'
                quote = document_evidence(item, names)
                return unless quote

                source = document_span(names, quote, Legion::Extensions::Agentic::Language.settings[:partner])
                return unless source
              end
              requirement = { source: source, scope: scope, evidence: quote, references: names }
              requirement[:display] = 'verbatim' if item[:coverage] == 'quoted_each_item'
              requirement
            end

            def document_evidence(item, names)
              return unless names.is_a?(Array) && names.any? && evidence?(item.merge(kind: 'question'))

              document = Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT
              quote = item[:evidence]
              return quote if quote.scan(document) == names
              return unless item[:coverage] == 'quoted_each_item' && !quote.match?(document) && sufficient_words?(quote)

              clause = checklist_clause(quote, names)
              clause if clause && clause.scan(document) == names
            end

            # A citation can name the documents before or after the request
            # for passages. Keep the entire human clause, including qualifiers.
            # A partial list, a second occurrence or another task is ambiguous.
            def checklist_clause(quote, names)
              return unless @single_concept && !assistant_echo? && !control_turn?

              document = Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT
              return unless @human.scan(document) == names && @human.index(quote) == @human.rindex(quote)

              boundary = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
              clauses = @human.split(/\R/).flat_map { |line| line.split(boundary) }
              clause = clauses.find { |part| part.include?(quote) }&.strip
              return unless clause && named_in?(quote, clause, phrase: true)

              prose = clause.gsub(document, ' ')
              return if prose.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)
              return if prose.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)
              return if prose[...-1].match?(/\p{Sentence_Terminal}/)

              clause if prose.split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::CLAUSE_BREAK).one?
            end

            # A second summary cannot discard the request for passages
            # when the product or source labels on the first one fail.
            # Separate work still needs its own evidence and review.
            def preserve_quoted_work!(turn, rows)
              return unless @quoted_checklists && rows.size > 1

              quotes = rows.grep(Hash).filter_map do |row|
                source = field(row, :evidence_requirement)
                next unless source.is_a?(Hash) && field(source, :coverage) == 'quoted_each_item'

                text = field(row, :evidence)
                text if evidence?(kind: 'question', evidence: text)
              end
              return if quotes.empty?

              @qualified_work = true
              turn[:concepts].reject! do |item|
                item[:action] == 'assert' && Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks::NEEDS.include?(item[:kind]) &&
                  !item.dig(:evidence_requirement, :display) && quotes.include?(@evidence[item])
              end
            end

            def valid_display?(item, requirement)
              return true unless requirement[:display]
              return false unless item[:action] == 'assert' && item[:ref] == ''
              return false unless item[:scope] == 'standing' || (@project_context && item[:scope] == 'project') || current_product?(item)

              product = item[:deliverable_requirement]
              product.is_a?(Hash) && field(product, :format) == 'checklist'
            end

            # Keep the legacy whole-work object on its original ballot.
            def review_coverage?(item, raw)
              item[:deliverable_requirement] && item.dig(:evidence_requirement, :scope) == 'work' &&
                field(field(raw, :evidence_requirement), :coverage) == 'whole_work'
            end

            def qualify_work!(item)
              requirement = document_requirement(item[:evidence_requirement])
              return false unless requirement

              if requirement == { scope: 'none', source: '', evidence: '', references: [] }
                item.delete(:evidence_requirement)
                return true
              end
              return false unless %w[item work none].include?(requirement[:scope])
              return false unless valid_display?(item, requirement)

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless explicit_work?(item, limits)

              # A detail of this task must not silently become an independent
              # need, especially when the proof request itself is malformed.
              @qualified_work = true
              return false unless evidence?(requirement.merge(kind: 'question'))
              return false unless align_source!(item, requirement, limits)
              return false if denied?(requirement[:evidence])
              return false unless admissible_name?(requirement[:source], limits[:max_topic_bytes])
              return false unless cited_source!(requirement, limits) || quoted_document_request!(item, requirement, limits)
              return false unless grounded_sources?(requirement, limits)
              return false if source_revision?(item) && item[:evidence] != requirement[:evidence]

              bind_requirement(item, :evidence_requirement, requirement.except(:evidence), requirement[:evidence])
            end

            # The review can see each exact span. The enduring requirement
            # never carries quotations, instructions or evidence metadata.
            def bind_requirement(item, field, condition, quote)
              item[field] = condition
              @evidence[condition] = quote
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
              return false if item[:scope] == 'turn'
              return false unless source_revision?(item) || (item[:action] == 'assert' && item[:ref] == '')
              return false unless evidence?(item.merge(kind: 'question'))

              names = requirement[:references]
              quote = requirement[:evidence]
              return false unless names.is_a?(Array) && names.any?
              return false unless proposed_names?(item, requirement[:source], names, limits)
              return false unless quote.scan(DOCUMENT) == names && @human.scan(DOCUMENT) == names

              return false unless overlapping_task?(item[:evidence], quote)

              source = document_span(names, quote, limits)
              return false unless source

              requirement[:scope] = 'work'
              requirement[:source] = source
              item[:pending_source_scope] = true
            end

            def proposed_names?(item, source, names, limits)
              return true if names.include?(source)

              if source == '' || source == item[:source]
                return true if source == '' && source_revision?(item)

                product = item[:deliverable_requirement]
                return product.is_a?(Hash) && Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(field(product, :format))
              end
              return false unless source.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(source.encoding)
              return false unless source.bytesize <= limits[:max_topic_bytes] && source.valid_encoding?

              source.scan(DOCUMENT) == names && source.gsub(DOCUMENT, '').match?(/\A[[:space:],;،、；]+\z/)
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

              return false unless %w[standing project].include?(item[:scope]) && %w[assert correct].include?(item[:action])

              item[:kind] == 'opportunity' || proposed_need?(item)
            end

            def proposed_need?(item)
              item[:kind] == 'need' || item[:review_intent] == true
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

            # A complete citation request is not a source label. When all
            # labels were also supplied, use their exact contiguous span
            # only on work which must undergo an independent review.
            def quoted_document_request!(item, requirement, limits)
              requested = requirement[:evidence]
              redundant = requirement[:source]
              return false unless named_in?(redundant.downcase(:fold), requested.downcase(:fold), phrase: true)
              return false unless @human.scan(requested).one?
              return false if requested.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)

              names = requirement[:references]
              return false unless names.is_a?(Array) && names.size.between?(1, limits[:max_cues])
              return false unless redundant.scan(DOCUMENT) == names && requested.scan(DOCUMENT) == names && @human.scan(DOCUMENT) == names

              source = document_span(names, requested, limits)
              return false unless source && requested.sub(source, '').match?(/\p{L}/)
              return false unless require_document_review!(item, requested)

              requirement[:source] = source
              cited_source!(requirement, limits)
            end

            # The same complete task can be supplied by the interpreter.
            # Require an exact match and the same independent timing check.
            # The supplied criteria still undergo normal qualification.
            def require_document_review!(item, requested)
              return true if item[:review_recurrence]

              product = record(item[:deliverable_requirement], %i[format criteria evidence])
              return false unless product

              return false unless quoted_product(item, supplied: product)

              challenge = record(item[:review_requirement], %i[kind claim evidence])
              return false unless challenge && evidence?(challenge.merge(kind: 'question'))

              complete_request?(product[:evidence], requested, challenge[:evidence])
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
              clause_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::CLAUSE_BREAK
              return unless prose.split(clause_break).one? && !prose.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)

              requirement.merge!(source: source, evidence: clause)
            end

            # An immediate check can use a one-off source. A product keeps
            # its sources together for the independent retention decision.
            def take_turn_work!(turn)
              work, rest = turn[:concepts].partition do |row|
                row[:scope] == 'turn' && row[:evidence_requirement] && !row[:deliverable_requirement]
              end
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
              text if safe_label?(text, limits[:max_evidence_bytes], check: true)
            end

            def admissible_name?(text, limit)
              return false unless text.is_a?(String) && text.bytesize.between?(1, limit) && text.valid_encoding?
              return false unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: limit)
              return false unless text == text.strip

              quoted = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUOTED
              command = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMMAND
              reported = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::REPORTED
              normalized = text.unicode_normalize(:nfkc)
              !normalized.match?(%r{[/\\:;?!#]|(?:\A\.|\.\.)}) && !normalized.match?(quoted) &&
                !normalized.match?(command) && !normalized.match?(reported)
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
              item[:action] == 'correct' && (item[:evidence_requirement] || item[:review_requirement] || item[:deliverable_requirement]) && item[:value] == ''
            end

            def claim_evidence?(item)
              # A request in interrogative form still needs its full human
              # wording. Do not apply this exception to ordinary assertions.
              if current_product?(item)
                return false unless evidence?(item.merge(kind: 'question')) && sufficient_words?(item[:evidence])
                return false unless @human.scan(item[:evidence]).one?
                return false unless item[:evidence].include?(@evidence.fetch(item[:deliverable_requirement]))

                names = @human.scan(DOCUMENT).grep(/\.\p{L}[\p{L}\p{M}\p{N}_-]*\z/)
                return false unless names.empty? || names == item.dig(:evidence_requirement, :references)

                return true
              end

              source_revision?(item) ? evidence?(item.merge(kind: 'question')) : evidence?(item)
            end

            def grounded_work?(item, prior)
              return grounded_fact?(item, prior) && new_work_subject?(item) && product_context?(item) if current_product?(item)
              return grounded_fact?(item, prior) unless source_revision?(item)
              return false unless prior && prior[:source] == 'explicit'
              return false unless prior[:scope] == (@project_context ? 'project' : 'standing')

              item.merge!(prior.slice(:topic, :value))
              true
            end

            # Editing a known task requires its own prior-bound decision.
            def new_work_subject?(item)
              subject = reference_terms(item[:topic]).sort
              return false if subject.empty?

              # Naming the same work differently cannot retire the earlier
              # source or authorize a second draft of an identical request.
              description = work_description(item[:value])
              @references.values.none? do |row|
                work = row[:kind] == 'goal' || Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks::NEEDS.include?(row[:kind])
                work && (reference_terms(row[:topic]).sort == subject || work_description(row[:value]) == description)
              end
            end

            def work_description(text)
              text.unicode_normalize(:nfkc).downcase(:fold).gsub(/[[:space:]]+/, ' ').strip
            end

            def linked_source_request?(item, prior)
              return false unless source_revision?(item)
              return true if item[:evidence_requirement] && named_source_prior?(item, prior)
              return false unless prior[:same_thread]
              return false unless @recent&.human_match? { |text| supported?(prior[:topic], text) }

              @references.values.one? { |row| thread_work?(row) }
            end

            # Two file labels can each mention a common project. Only a
            # tied, explicit work description covering every named source
            # can be proposed for a separate, prior-bound decision.
            def named_source_prior?(item, prior)
              return false unless prior[:source] == 'explicit'

              names = item[:evidence_requirement][:references]
              return false unless names.any? && item[:evidence].scan(DOCUMENT) == names && @human.scan(DOCUMENT) == names

              peers = @references.values.select { |row| row[:kind] == prior[:kind] && row[:scope] == prior[:scope] }
              query = reference_terms(item[:evidence]) - @reference_ignored
              groups = peers.group_by { |row| match_strength(row, query, true, false) }
              leaders = groups.fetch(groups.keys.max)
              return false unless leaders.size > 1 && leaders.include?(prior)

              labels = names.map { |name| reference_terms(name) }
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              found = leaders.select do |row|
                words = reference_terms(row[:value]) - @reference_ignored
                labels.all? { |label| words.intersect?(label) } && (words & labels.flatten).size >= limits[:min_restatement_terms]
              end
              found == [prior]
            end

            def thread_work?(row) = row[:same_thread] && %w[need opportunity].include?(row[:kind])

            # Resolve a change against actual prior work before answering.
            # Merely having previous messages does not make a reply synchronous.
            def source_follow_up?
              scope = @project_context ? 'project' : 'standing'
              prior = @references.values.select do |row|
                row[:source] == 'explicit' && row[:scope] == scope &&
                  Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks::NEEDS.include?(row[:kind])
              end
              return true if documented_amendment?(prior)

              prior.select! { |row| thread_work?(row) }
              return false if prior.empty?
              return true if current_work_statement?(prior)

              signals = Legion::Extensions::Agentic::Language::PartnerSignals.extract(content: @human)[:signals]
              return true if signals.any? { |row| EVIDENCE_FOCI.include?(row[:focus]) }

              return true if @human.match?(DOCUMENT) && best_matches(prior, @human, review: true).one?

              query = reference_terms(@human) - @reference_ignored
              @recent&.human_match? do |text|
                text.scan(DOCUMENT).any? { |label| reference_terms(label).intersect?(query) }
              end
            end

            # A person may cite the sources of a known need in a new thread.
            # Match both the document set and the work independently before
            # reserving the normal review. This cannot assign either one.
            def documented_amendment?(prior)
              return false if prior.empty? || @incomplete_prior || @human.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              names = @human.scan(DOCUMENT)
              return false unless names.size.between?(1, limits[:max_cues])
              return false unless names.all? { |name| admissible_name?(name, limits[:max_cue_bytes]) && named_in?(name, @human) }

              terms = prior.map { |row| reference_terms(row[:value]) - @reference_ignored }
              labels = names.map { |name| reference_terms(name) }
              return false unless terms.one? { |words| labels.all? { |label| words.intersect?(label) } }

              request = reference_terms(@human.gsub(DOCUMENT, ' '))
              terms.any? { |words| (words & request).size >= limits[:min_restatement_terms] }
            end

            # A queued worker cannot revise existing work. Reserve this
            # path for a statement naming both its subject and its product.
            # The reader still needs exact evidence and an independent vote.
            def current_work_statement?(prior)
              return false if @incomplete_prior || @human.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)

              matches = best_matches(prior, @human)
              return false unless matches.one?

              subject = reference_terms(matches.first[:topic])
              query = reference_terms(@human) - @reference_ignored
              return false if subject.empty? || (subject - query).any?

              (reference_terms(matches.first[:value]) - subject).intersect?(query)
            end
          end
        end
      end
    end
  end
end
