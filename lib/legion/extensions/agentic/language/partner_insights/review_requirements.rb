# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # A proposed challenge is a constraint on one request. Only a
          # separate vote can admit it. It never grants access to a reviewer.
          module ReviewRequirements
            EMPTY_PRODUCT = { format: 'none', criteria: [].freeze, evidence: '' }.freeze

            # Two proposed edits are not evidence of a shared assignment.
            # Offer a joint vote only for a product named in both the model
            # topic and the person's current task. Never infer a synonym.
            def joint_work(turn, limits)
              return unless turn[:topic]

              edits = turn[:concepts].select { |row| row[:kind] == 'need' && row[:action] == 'correct' && row[:ref] }
              return unless edits.size == 2 && edits.map { |row| row[:scope] }.uniq.one?

              source, challenge = separate_requirements(edits)
              return unless source

              proof = source_statement(@evidence.fetch(source))
              format = requested_format(turn[:topic], proof)
              reviewed_assignment(source, challenge, proof, format, limits) if format
            end

            def separate_requirements(edits)
              documents, challenge = edits.partition { |row| row[:evidence_requirement] }
              return unless documents.one? && challenge.one? && challenge.first[:review_requirement]
              return if documents.first[:review_requirement] || edits.any? { |row| row[:deliverable_requirement] }

              [documents.first, challenge.first]
            end

            def requested_format(topic, proof)
              terms = Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.select do |format|
                named_in?(format, topic.downcase(:fold)) && named_in?(format, proof.downcase(:fold))
              end
              terms.first if terms.one?
            end

            def reviewed_assignment(documents, challenge, proof, format, limits)
              subjects = review_subjects(challenge, proof, limits)
              return if subjects.empty?

              members = { members: [documents[:ref], challenge[:ref]] }
              return members unless subjects.one? && subjects.first[:id] == challenge[:ref] && subjects.first[:source] == 'explicit'

              product = { format: format, criteria: [] }
              candidate = challenge.merge(evidence_requirement: documents[:evidence_requirement])
              bind_requirement(candidate, :deliverable_requirement, product, proof)
              members.merge(claim: candidate, evidence: proof)
            end

            def review_subjects(item, proof, limits)
              requested = reference_terms(proof) - @reference_ignored
              claim = reference_terms(item.dig(:review_requirement, :claim)) - @reference_ignored
              @references.values.select do |row|
                next unless row[:kind] == 'need' && row[:scope] == item[:scope]

                words = reference_terms(row[:value])
                (words & requested).size >= limits[:min_restatement_terms] && (words & claim).size >= limits[:min_restatement_terms]
              end
            end

            # A terse summary may omit the subject. The quoted request for a
            # single new product can supply it without rewriting the claim.
            def supported_challenge?(item)
              return true if supported?(item[:review_requirement][:claim], item[:value])
              # A recovered format cannot itself supply a missing subject.
              return false if item[:review_recurrence]
              return false if @incomplete_prior || item[:action] != 'assert' || item[:ref] != ''
              return true if current_product_subject?(item)
              return false unless item[:deliverable_requirement] && item[:evidence_requirement]

              subjects = review_subjects(item, item[:value], Legion::Extensions::Agentic::Language.settings[:partner])
              subjects.one? && subjects.first[:source] == 'explicit'
            end

            def current_product_subject?(item)
              return false unless @single_concept && @references.empty? && item[:deliverable_requirement]
              return false unless item[:scope] == (@project_context ? 'project' : 'standing')

              product = @evidence[item[:deliverable_requirement]]
              challenge = @evidence[item[:review_requirement]]
              return false unless product && challenge && item[:evidence].include?(product)
              return false unless @human.scan(product).one? && @human.scan(challenge).one?
              return false if overlapping_task?(product, challenge)

              subject = reference_terms(product) & reference_terms(item[:topic]) & reference_terms(item[:review_requirement][:claim])
              (subject - @reference_ignored).any?
            end

            def screen_work!(item)
              item[:review_intent] = true if disputed_kind?(item)
              source = item[:evidence_requirement]
              return false if item[:scope] == 'turn' && !current_request?(item)
              return false unless unpack_product!(item) && qualify_requirements!(item)

              review_criterion!(item, source) if @single_concept && !item[:review_intent] && item.dig(:evidence_requirement, :display)
              true
            end

            # Ask about one literal criterion exclusive to the original
            # citation quote. Expanding that quote cannot nominate a condition.
            def review_criterion!(item, source)
              quote = field(source, :evidence)
              product = item.fetch(:deliverable_requirement)
              matches = product[:criteria].select { |text| named_in?(text, quote, phrase: true) }
              return unless matches.one?

              text = matches.first
              return if text.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY)
              return unless sufficient_words?(text) && @human.index(text) == @human.rindex(text)
              return if [item[:evidence], @evidence[product], @evidence[item[:review_requirement]]].compact.any? { |part| part.include?(text) }

              item[:review_criterion] = text
            end

            # A proposed personal preference cannot carry work requirements.
            # Screen one explicit project assignment for independent review
            # while preserving the original proposed kind.
            def disputed_kind?(item)
              return false unless @project_context && @no_prior && @single_concept
              return false unless item.values_at(:kind, :action, :scope, :source, :ref) == ['preference', 'assert', 'project', 'explicit', '']
              return false unless [nil, ''].include?(item[:approach])

              proposed = item[:deliverable_requirement]
              proposed.is_a?(Array) && proposed.size == 1 && named_review_request?(item) && !assistant_echo? && !control_turn?
            end

            def challenge_candidate?(item, raw)
              return !item[:review_requirement] || supported_challenge?(item) unless item[:review_intent]
              return false unless item[:deliverable_requirement] && item[:evidence_requirement] && item[:review_requirement]
              return false if item[:pending_condition] || item[:pending_source_scope]

              request = @evidence.fetch(item[:deliverable_requirement])
              statement = task_statement(item[:evidence]) { |part| part.include?(request) }
              return false unless statement && @human.scan(request).one? && statement == item[:evidence]
              return false unless complete_assignment?(item, statement, request, field(raw, :deliverable_requirement).first)

              terms = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::TERMS
              subjects = recurring_subjects(item, statement) & statement.sub(request, '').scan(terms)
              return false if subjects.empty?

              item[:review_intent] = statement
              item[:review_recurrence] = subjects
              true
            end

            def complete_assignment?(item, statement, request, supplied)
              criteria = item[:deliverable_requirement][:criteria]
              return false unless field(supplied, :criteria) == criteria

              labels = item[:evidence_requirement][:references]
              return false unless @human.scan(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT) == labels

              source = @evidence.fetch(item[:evidence_requirement])
              challenge = @evidence.fetch(item[:review_requirement])
              return false unless criteria.all? { |text| statement.include?(text) || source.include?(text) }
              return false unless complete_request?(statement, source, challenge)
              return false unless @human.scan(challenge).one? && @human.scan(source).one?

              subject = reference_terms(request) & reference_terms(item[:topic]) & reference_terms(item[:value])
              (subject - @reference_ignored).size >= Legion::Extensions::Agentic::Language.settings[:partner][:min_restatement_terms]
            end

            # New proposals either abstain or name one product. Keep the
            # earlier object shape for callers already holding a proposal.
            def unpack_product!(item)
              proposed = item[:deliverable_requirement]
              return true unless proposed.is_a?(Array)

              unless proposed.empty?
                return false unless proposed.size == 1 && proposed.first.is_a?(Hash)
                return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(field(proposed.first, :format))
              end

              item[:deliverable_requirement] = proposed.first || quoted_product(item) || EMPTY_PRODUCT
              true
            end

            # An empty array sometimes accompanies an explicit request for
            # a named product. Offer only the existing format that appears
            # in both the task and its summary. The reviewer decides it.
            def quoted_product(item, supplied: nil, **)
              return unless fresh_documented_work?(item)
              return unless evidence?(item.merge(kind: 'question')) && !denied?(item[:evidence])

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return unless safe_label?(item[:topic], limits[:max_topic_bytes]) && safe_label?(item[:value], limits[:max_value_bytes])

              quote = item[:evidence]
              format = requested_format(quote, quote)
              summary = "#{item[:topic]} #{item[:value]}".downcase(:fold)
              return unless format && named_in?(format, summary)

              proof = task_statement(quote) { |part| named_in?(format, part.downcase(:fold)) }
              return unless proof
              return if supplied && supplied.values_at(:format, :evidence) != [format, proof]

              item[:review_recurrence] = recurring_subjects(item, proof)
              { format: format, criteria: [], evidence: proof }
            end

            def recurring_subjects(item, proof)
              context = [item[:topic], item[:value], @human.sub(proof, '')]
              subject = context.flat_map { |text| reference_terms(text) } - @reference_ignored
              words = proof.scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::TERMS)
              words.select { |word| reference_terms(word).intersect?(subject) }.uniq
            end

            def task_statement(quote, &)
              intervals = quote.split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK)
              matches = intervals.select(&)
              return unless matches.one?

              proof = matches.first.strip
              return unless @human.scan(proof).one?
              return if proof.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)
              return if proof.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)
              return if proof.downcase(:fold).squeeze(' ').match?(Legion::Extensions::Agentic::Language::PartnerSignals::TEMPORARY)

              proof
            end

            def fresh_documented_work?(item)
              return false unless @no_prior && @single_concept
              return false unless item.values_at(:kind, :action, :ref, :source) == ['need', 'assert', '', 'explicit']
              return false unless item[:scope] == 'standing' || (@project_context && item[:scope] == 'project')
              return false unless [nil, ''].include?(item[:approach]) && named_review_request?(item)

              !assistant_echo? && !control_turn?
            end

            def named_review_request?(item)
              proof = record(item[:evidence_requirement], %i[source_phrase coverage references evidence])
              challenge = record(item[:review_requirement], %i[kind claim evidence])
              return false unless challenge && challenge[:kind] == 'independent_challenge'
              return false unless proof && %w[whole_work each_item quoted_each_item].include?(proof[:coverage])
              return false unless evidence?(proof.merge(kind: 'question'))

              names = proof[:references]
              names.is_a?(Array) && names.any? &&
                proof[:evidence].scan(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT) == names
            end

            # A plan for this reply and a second product may share a topic.
            # Keep both proposals only when each has its own exact evidence.
            def proposed_concepts(rows)
              @separate_requests = separate_requests?(rows)
              return consistent(rows, :topic) { |item| concept(item) } unless @separate_requests

              tasks, support = rows.partition { |row| field(row, :scope) == 'turn' }
              tasks.filter_map { |item| concept(item) } + consistent(support, :topic) { |item| concept(item) }
            end

            def separate_requests?(rows)
              return false unless rows.size > 1 && rows.all?(Hash)
              return false unless rows.any? { |row| field(row, :deliverable_requirement) in [Hash] }

              quotes = rows.map do |raw|
                return false unless independent_request?(raw)

                text = field(raw, :evidence)
                return false unless evidence?(kind: 'question', evidence: text) && @human.scan(text).one?

                start = @human.index(text)
                start...(start + text.length)
              end
              quotes.combination(2).none? { |first, second| first.overlap?(second) }
            end

            # Fresh support for an existing need needs its own vote. It
            # cannot supply the proof for retaining a neighboring product.
            def independent_request?(raw)
              if field(raw, :action) == 'support'
                prior = reference(field(raw, :ref))
                return prior && prior[:scope] == field(raw, :scope) && field(raw, :source) == 'inferred'
              end

              field(raw, :scope) == 'turn' && field(raw, :kind) == 'need' &&
                field(raw, :action) == 'assert' && field(raw, :source) == 'explicit' && field(raw, :ref) == ''
            end

            def preserve_product_scope!(turn)
              tasks = turn[:concepts].filter_map { |row| @evidence.fetch(row) if current_product?(row) }
              return if tasks.empty?

              %i[preferences signals].each do |key|
                turn[key].reject! do |row|
                  row[:scope] != 'turn' && tasks.any? { |quote| overlapping_task?(quote, @evidence.fetch(row)) }
                end
              end
            end

            # Require the full, current extraction shape. A format alone
            # cannot authorize storage. Only the second reader can decide.
            def current_request?(item)
              products = item[:deliverable_requirement]
              return true if products.nil? || products == [] || products == EMPTY_PRODUCT
              return false unless products.is_a?(Array) && products.size == 1
              return false unless item[:evidence_requirement] && item[:review_requirement]
              return false unless (@single_concept || @separate_requests) && !@incomplete_prior
              return false unless item.values_at(:kind, :action, :scope, :source, :ref) == ['need', 'assert', 'turn', 'explicit', '']
              return false unless [nil, ''].include?(item[:approach])

              !assistant_echo? && !control_turn?
            end

            def current_product?(item)
              product = item[:deliverable_requirement]
              return false unless item[:scope] == 'turn' && product.is_a?(Hash)

              Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(field(product, :format))
            end

            # The work request and the facts supporting it have separate
            # quotes. A supporting clause needs a distinct anchor in the
            # description. Only review can decide whether its meaning survived.
            def product_context?(item)
              text = item.fetch(:evidence)
              value = item.fetch(:value)
              return false unless product_codes(text) == product_codes(value)

              request = @evidence.fetch(item.fetch(:deliverable_requirement))
              earlier = text.partition(request).first
              return true if earlier.empty?

              task = reference_terms(request)
              retained = reference_terms(value)
              earlier.split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK).all? do |clause|
                details = reference_terms(clause) - task
                details.empty? || details.intersect?(retained)
              end
            end

            # The same digits can belong to different references.
            def product_codes(text)
              compact_script = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT
              subject_word = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::SUBJECT_WORD
              words = text.gsub(compact_script, ' ').scan(subject_word)
              words.select { |word| word.match?(/\p{L}/) && word.match?(/\p{N}/) }
            end

            def complete_criteria?(item)
              current_product?(item) || item.dig(:evidence_requirement, :display) == 'verbatim'
            end

            # A requested product belongs to one durable need. It cannot set
            # a style choice or authorize an action on the person's behalf.
            def qualify_deliverable!(item)
              proposed = record(item[:deliverable_requirement], %i[format criteria evidence])
              return false unless proposed

              return omit_unrequested_product(item, proposed) if proposed[:format] == 'none'

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless proposed_need?(item) && explicit_work?(item, limits)

              @qualified_work = true
              return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(proposed[:format])
              return false unless evidence?(proposed.merge(kind: 'question')) && !denied?(proposed[:evidence])

              criteria = current_criteria(proposed[:criteria], limits, complete: complete_criteria?(item))
              return false unless criteria && product_evidence?(item, proposed[:evidence])
              return false if source_revision?(item) && !item[:evidence_requirement] && !item[:review_requirement] && item[:evidence] != proposed[:evidence]

              product = { format: proposed[:format], criteria: criteria }
              bind_requirement(item, :deliverable_requirement, product, proposed[:evidence])
            end

            # A person can describe what to include without choosing a
            # format. Only offer the same work without a format when its
            # value preserves the whole description and every criterion.
            def review_description!(item, raw)
              return unless separate_format?(item, raw)

              proof = @evidence.fetch(item[:deliverable_requirement])
              return unless complete_description?(item, proof, field(raw, :deliverable_requirement))

              task = task_statement(item[:evidence]) { |part| part.include?(proof) }
              return unless task && task != proof && @human.scan(proof).one?
              return unless complete_request?(task, @evidence.fetch(item[:evidence_requirement]))

              subjects = recurring_subjects(item, task) & task.sub(proof, '').scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::TERMS)
              return if subjects.empty?

              item[:review_recurrence] = subjects
              item[:review_description] = task
            end

            def separate_format?(item, raw)
              return false unless @no_prior && @single_concept && item[:review_coverage]
              return false unless item[:scope] == (@project_context ? 'project' : 'standing')
              return false if item[:review_requirement] || item[:pending_condition] || assistant_echo? || control_turn?
              return false unless [nil, ''].include?(field(raw, :approach))

              names = item[:evidence_requirement][:references]
              names.any? && @human.scan(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT) == names
            end

            # Keep supplementary statements out of a recovered assignment.
            # A separate question about the cited work may accompany it.
            def complete_request?(task, citation, challenge = nil)
              remaining = @human.sub(task, '')
              [citation, challenge].compact.each do |quote|
                return false unless remaining.scan(quote).one?

                remaining = remaining.sub(quote, '')
              end
              assistant_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
              terms = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::TERMS
              questions = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS
              remaining.split(assistant_break).all? do |clause|
                !clause.match?(terms) || (challenge && clause.match?(questions))
              end
            end

            def complete_description?(item, proof, proposed)
              return false unless proposed.is_a?(Array) && proposed.one?

              criteria = item[:deliverable_requirement][:criteria]
              return false unless criteria.any? && criteria == field(proposed.first, :criteria)
              return false unless criteria.all? { |part| named_in?(part, proof, phrase: true) && named_in?(part, item[:value], phrase: true) }

              wording = [@human, item[:topic], item[:value]].join(' ').downcase(:fold)
              return false if Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.any? { |format| named_in?(format, wording) }

              words = terms(proof)
              return false if (words - terms(criteria.join(' '))).empty?

              terms(item[:value]).each_cons(words.size).include?(words)
            end

            def product_evidence?(item, proof)
              return false unless evidence?(item.merge(kind: 'question'))
              return true if item[:evidence] == proof || overlapping_task?(item[:evidence], proof)

              prior = reference(item[:ref]) if source_revision?(item)
              return true if prior && item[:evidence_requirement] && adjacent_request?(prior, item[:evidence], proof)

              topic = prior ? prior[:topic] : item[:topic]
              return false unless topic.is_a?(String) && safe_label?(topic, Legion::Extensions::Agentic::Language.settings[:partner][:max_topic_bytes])

              (reference_terms(topic) - @reference_ignored).intersect?(reference_terms(proof))
            end

            # Earlier interpreters sometimes echoed the statement into an
            # unused format field. An actual product or a named requirement
            # can never be dropped by treating that field as an abstention.
            def omit_unrequested_product(item, proposed)
              return false unless proposed == EMPTY_PRODUCT || redundant_product?(
                item, proposed
              )

              item.delete(:deliverable_requirement)
              true
            end

            def redundant_product?(item, proposed)
              return false unless item[:source] == 'explicit' && %w[standing project].include?(item[:scope])
              return false if item[:evidence_requirement] || item[:review_requirement] || ![nil, ''].include?(item[:approach])

              if %w[preference interest].include?(item[:kind])
                return false unless item[:action] == 'assert' || current_condition_target?(reference(item[:ref]))

                return %w[assert correct forget].include?(item[:action]) && proposed[:criteria] == [] && proposed[:evidence] == item[:evidence]
              end

              redundant_criteria?(item, proposed)
            end

            def redundant_criteria?(item, proposed)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless item[:kind] == 'need' && item[:action] == 'assert' && item[:ref] == '' && explicit_work?(item, limits)

              @qualified_work = true
              return false unless evidence?(item.merge(kind: 'question')) && evidence?(proposed.merge(kind: 'question'))
              return false if denied?(proposed[:evidence])
              return false unless source_statement(item[:evidence]).include?(proposed[:evidence])

              criteria = current_criteria(proposed[:criteria], limits)
              return false unless criteria&.any? && criteria == proposed[:criteria]
              return false unless criteria.all? { |part| named_in?(part, item[:evidence], phrase: true) }

              item[:pending_condition] = proposed
              true
            end

            # If the summary lacks support, a single literal criterion can
            # still describe the person's own condition. Offer only that
            # narrower statement. The disputed format is evidence for the
            # reviewer, never an instruction or an approved product.
            def offer_stated_condition!(item, limits)
              return false unless @single_concept && item[:pending_condition] == true && item[:action] == 'assert' && item[:ref] == ''
              return false if item[:evidence_requirement] || item[:review_requirement] || assistant_echo?

              product = item[:deliverable_requirement]
              return false unless product && product[:criteria].size == 1

              clause = product[:criteria].first
              proof = @evidence.fetch(product)
              return false unless nested_condition?(clause, proof, item[:evidence])
              return false unless safe_label?(clause, limits[:max_value_bytes]) && enough_support?(clause)

              subject = reference_terms(item[:topic])
              return false unless subject.any? && (subject - reference_terms(item[:evidence])).empty?

              item[:pending_condition] = { format: product[:format], evidence: proof }
              item[:value] = clause
              item.delete(:deliverable_requirement)
              true
            end

            def nested_condition?(clause, proof, statement)
              return false unless named_in?(clause, proof, phrase: true) && named_in?(proof, statement, phrase: true)
              return false unless proof.sub(clause, '').match?(/\p{L}/) && statement.sub(proof, '').match?(/\p{L}/)
              return false unless @human.scan(clause).one? && clause.match?(/\p{L}/) && sufficient_words?(clause)

              quantity = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY
              clause.scan(quantity) == statement.scan(quantity)
            end

            def adjacent_request?(prior, citation, proof)
              source_statement(citation).include?(proof) && (reference_terms(prior[:value]) - @reference_ignored).intersect?(reference_terms(proof))
            end

            # Earlier proposals could nominate the product under approach.
            # Only a literal product named on this need may enter that same
            # review. It is never recorded as a general preference.
            def proposed_product!(item)
              return if item.key?(:deliverable_requirement) || item[:kind] != 'need'
              return unless item[:pending_source_scope] || item[:review_requirement]

              format = item[:approach]
              quote = item[:evidence]
              unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(format) && evidence?(item.merge(kind: 'question'))
                return
              end
              return unless named_in?(format, quote.downcase(:fold))

              item[:deliverable_requirement] = { format: format, criteria: [], evidence: quote }
            end

            def current_criteria(items, limits, complete: false, **)
              return unless items.is_a?(Array) && items.size <= limits[:max_items]
              return unless items.all? { |text| safe_label?(text, limits[:max_value_bytes], check: true) && text == text.strip }
              return unless items.uniq { |text| text.unicode_normalize(:nfkc).downcase(:fold).gsub(/[[:space:]]+/, ' ') }.size == items.size

              criteria = items.select { |text| named_in?(text, @human, phrase: true) && !denied?(text) }
              log.debug { "action=partner_interpretation reason=unsupported_criterion withheld=#{items.size - criteria.size}" } if criteria.size < items.size
              return if complete && criteria.size != items.size

              criteria
            end

            def qualify_review!(item)
              review = record(item[:review_requirement], %i[kind claim evidence])
              return false unless review

              if review == { kind: 'none', claim: '', evidence: '' }
                item.delete(:review_requirement)
                return true
              end

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless review[:kind] == 'independent_challenge' && explicit_work?(item, limits)
              return false if item[:scope] == 'turn' && !current_product?(item)

              @qualified_work = true
              return false unless evidence?(review.merge(kind: 'question')) && !denied?(review[:evidence])
              return false unless linked_challenge?(item, review)

              claim = review[:claim]
              return false unless safe_label?(claim, limits[:max_value_bytes]) && claim == claim.strip
              return false unless named_in?(claim, review[:evidence], phrase: true) && sufficient_words?(review[:evidence].sub(claim, ''))

              bind_requirement(item, :review_requirement, review.except(:evidence), review[:evidence])
            end

            def linked_challenge?(item, review)
              !source_revision?(item) || item[:evidence_requirement] || item[:evidence] == review[:evidence]
            end

            # Older proposals sometimes cite documents as support for a
            # previous need and describe the challenge as new work. Neither
            # can transfer authority. Offer one independently reviewed
            # candidate only when the current task ties both together.
            def propose_combined_work!(turn, proposals, limits)
              return if @qualified_work || !turn[:topic]

              work = turn[:concepts].select { |row| row[:ref].nil? && row[:scope] != 'turn' && explicit_work?(row, limits) }
              return unless work.one?

              item = work.first
              subject = reference_terms(turn[:topic]) & reference_terms(item[:value])
              sources = proposals.grep(Hash).filter_map do |raw|
                proof = document_proposal(raw, item[:scope])
                next unless proof

                sentence = source_statement(proof[:evidence])
                [proof, sentence] if (reference_terms(sentence) & (subject - @reference_ignored)).size >= limits[:min_restatement_terms]
              end
              return if sources.empty?

              # Never retain a bare task because the attached conditions
              # were ambiguous, stale or unsupported.
              turn[:concepts].delete(item)
              return unless sources.one?

              proof, sentence = sources.first
              return unless authorized_labels?(proof)

              reviewed = combined_work(item, turn[:topic], proof, limits)
              return unless reviewed

              @evidence[reviewed] = sentence
              turn[:concepts] << reviewed
            end

            def document_proposal(raw, scope)
              return unless field(raw, :action) == 'support'

              item = concept_fields(raw)
              return unless item && item.values_at(:scope, :source, :topic, :value) == [scope, 'inferred', '', '']
              return unless Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks::NEEDS.include?(item[:kind])
              return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.valid_confidence?(item: item)

              return unless evidence?(item.merge(kind: 'question'))

              item if item[:evidence].match?(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT)
            end

            def authorized_labels?(item)
              prior = reference(item[:ref])
              return false unless prior && prior[:source] == 'explicit' && prior[:kind] == item[:kind] && prior[:scope] == item[:scope]

              document = Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT
              names = item[:evidence].scan(document)
              names == item[:cues] && @human.scan(document) == names
            end

            def source_statement(quote)
              prefix = @human[0...@human.index(quote)].split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::CLAUSE_BREAK, -1).last
              "#{prefix}#{quote}".strip
            end

            def combined_work(item, topic, proof, limits)
              names = proof[:cues]
              source = document_span(names, proof[:evidence], limits)
              return unless source

              quote = @evidence.fetch(item)
              subject = reference_terms(item[:value]) - @reference_ignored
              clauses = item[:cues].select do |cue|
                quote.include?(cue) && (reference_terms(cue) & subject).size >= limits[:min_restatement_terms]
              end
              return unless clauses.one?

              proposal = item.merge(topic: topic, evidence: quote,
                                    evidence_requirement: { source: source, scope: 'work', references: names, evidence: proof[:evidence] },
                                    review_requirement: { kind: 'independent_challenge', claim: clauses.first, evidence: quote })
              return unless qualify_work!(proposal) && qualify_review!(proposal) && grounded_fact?(proposal, nil)

              proposal.except(:evidence)
            end
          end
        end
      end
    end
  end
end
