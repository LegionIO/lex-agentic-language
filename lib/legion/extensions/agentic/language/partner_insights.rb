# frozen_string_literal: true

require 'legion/json'
require 'legion/logging/helper'
require 'legion/extensions/agentic/defense/epistemic_vigilance'
require 'legion/extensions/agentic/language/partner_signals'
require 'legion/extensions/agentic/language/partner_insights/grounding'
require 'legion/extensions/agentic/language/partner_insights/evidence_requirements'
require 'legion/extensions/agentic/language/partner_insights/review_requirements'
require 'legion/extensions/agentic/language/partner_insights/recent_turns'
require 'legion/extensions/agentic/language/partner_insights/reference_links'

module Legion
  module Extensions
    module Agentic
      module Language
        # An ephemeral view of exactly one authenticated input. No model, store,
        # transcript or fallback identity lives in this extension.
        class PartnerInsights
          autoload :Contract, 'legion/extensions/agentic/language/partner_insights/contract'

          include Legion::JSON::Helper
          include Legion::Logging::Helper
          include Legion::Extensions::Agentic::Language::PartnerInsights::Grounding
          include Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements
          include Legion::Extensions::Agentic::Language::PartnerInsights::ReviewRequirements
          include Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks

          SCHEMA_FIELDS = %i[domain topic cues relevant_ids preferences signals concepts].freeze
          CONCEPT_FIELDS = %i[kind action scope topic value ref cues source confidence evidence].freeze
          PRIOR_FIELDS = %i[id kind scope topic value].freeze
          HUMAN_QUOTES = { '"' => '"', "'" => "'", '“' => '”', '„' => '“', '«' => '»', '「' => '」', '『' => '』', '‘' => '’', '`' => '`' }.freeze
          HUMAN_CONDITION = /\A\s*(?:except|unless|but(?:\s+only|\s+not)?|only(?:\s+if|\s+when)?|if|when|provided|as\s+long\s+as|so\s+long\s+as)\b/i

          # Both stages consume text screened under the same conversation limits.
          def self.settings_revision(limits:, question: nil, **)
            parts = [limits, Legion::Extensions::Agentic::Defense::EpistemicVigilance.conversation_revision]
            if question
              narrator = Legion::Extensions::Agentic::Language.settings[:narrator]
              parts << narrator.values_at(:dream_inquiry_bytes, :dream_narrative_bytes, :dream_item_bytes)
            end
            parts.hash
          end

          def initialize(content:, prior: [], previous_response: nil, recent_turns: [], domain: nil,
                         project_context: false, clarification: nil, **provenance)
            unless Legion::Extensions::Agentic::Language::PartnerSignals.direct_turn?(content: content, **provenance)
              log.debug 'action=partner_interpretation status=skipped reason=not_direct_turn'
              return
            end

            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            Legion::Extensions::Agentic::Language.validate_partner!(partner: limits)
            # Track changes through review without keeping a second configuration.
            @question_supplied = clarification.is_a?(Hash) && !field(clarification, :question).nil?
            @settings_revision = self.class.settings_revision(limits: limits, question: @question_supplied)
            unless [true, false].include?(project_context)
              log.debug 'action=partner_interpretation status=skipped reason=invalid_project_context'
              return
            end

            return unless prepare_human(content: content, limits: limits)

            @project_context = project_context
            prepare_host_context(provenance: provenance)
            @reference_cues = {}
            prepare_vocabulary
            @hint = Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.find { |id| id != 'general' && (id == domain || id.to_sym == domain) }
            @no_prior = prior.is_a?(Array) && prior.empty? && clarification.nil?
            @references = references(prior)
            @clarification = delivered_question(clarification, prior) if limits[:clarifications_enabled]
            match_requested_titles(prior, limits)
            prepare_dialogue(recent_turns, previous_response, limits) unless @clarification
          end

          def prepare_human(content:, limits:, **)
            unless content.valid_encoding? && content.bytesize <= limits[:max_input_bytes]
              log.debug { "action=partner_interpretation status=skipped reason=input_budget human_bytes=#{content.bytesize}" }
              return false
            end
            @original_human = content.dup.freeze
            whole = Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_text?(text: content, max_bytes: limits[:max_input_bytes]) &&
                    direct_prose?(content)
            clauses = if whole
                        spans = []
                        each_human_clause(content: @original_human, limit: content.length) { |span, _| spans << span }
                        spans
                      else
                        admitted_clauses(content: @original_human, limits: limits)
                      end
            @admitted_clauses = clauses.map(&:freeze).freeze
            if @admitted_clauses.empty?
              log.debug 'action=partner_interpretation status=skipped reason=screened_input'
              return false
            end
            @human = whole ? @original_human : @admitted_clauses.map { |clause| clause[:text] }.join(' ').freeze
            true
          end
          private :prepare_human

          # Keep original offsets. A report or rejected command owns the rest
          # of its paragraph; an open enclosure owns the rest of the turn.
          def admitted_clauses(content:, limits:, **)
            admitted = []
            tainted = false
            related = []
            incomplete = each_human_clause(content: content) do |span, paragraph|
              tainted = false if paragraph
              text = span[:text]
              eligible = Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_text?(text: text, max_bytes: limits[:max_input_bytes])
              direct = direct_prose?(text)
              comparison = text.unicode_normalize(:nfkc)
              dependent = comparison.match?(HUMAN_CONDITION)
              related = [] unless dependent
              # A discarded exception cannot leave its preceding statement
              # stronger than the original. Independent clauses stay admitted.
              admitted -= related if dependent && (!eligible || !direct)
              tainted ||= comparison.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::SOURCE_REPORT) ||
                          comparison.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::REPORTED) ||
                          (!eligible && comparison.strip.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMMAND))
              admitted << span if !tainted && eligible && direct
              related << span
            end
            # An open enclosure supplies no candidate, but its leading
            # condition can still veto the statement it would qualify.
            admitted -= related if incomplete.to_s.unicode_normalize(:nfkc).match?(HUMAN_CONDITION)
            admitted
          end
          private :admitted_clauses

          def each_human_clause(content:, limit: 64, **)
            index = 0
            start = 0
            count = 0
            closing = nil
            paragraph = true
            while index < content.length && count < limit
              enclosure = human_enclosure(content: content, index: index, closing: closing)
              if enclosure
                closing = enclosure[:closing]
                index += enclosure[:advance]
                next
              end
              if (boundary = human_delimiter(content: content, index: index))
                span = human_span(content: content, start: start, finish: boundary[:finish])
                yield(span, paragraph) if span
                count += 1 if span
                paragraph = boundary[:paragraph] || (paragraph && span.nil?)
                index += boundary[:advance]
                start = index
                next
              end
              index += 1
            end
            return if count >= limit
            return content[start...index] if closing

            span = human_span(content: content, start: start, finish: index)
            yield(span, paragraph) if span
            nil
          end
          private :each_human_clause

          def human_enclosure(content:, index:, closing:, **)
            apostrophe = human_apostrophe?(content: content, index: index, closing: closing)
            if closing
              return { closing: nil, advance: closing.length } if content[index, closing.length] == closing && !apostrophe

              return { closing: closing, advance: 1 }
            end
            token = content[index, 3]
            return { closing: token, advance: 3 } if ['```', '~~~'].include?(token)
            return if apostrophe

            char = content[index]
            return unless HUMAN_QUOTES.key?(char) || HUMAN_QUOTES.value?(char)

            { closing: HUMAN_QUOTES.fetch(char, char), advance: 1 }
          end
          private :human_enclosure

          def human_apostrophe?(content:, index:, closing:, **)
            index.positive? && ["'", '’'].include?(content[index]) &&
              content[index - 1].match?(/[\p{L}\p{M}]/) && (closing.nil? || content[index + 1]&.match?(/[\p{L}\p{M}]/))
          end
          private :human_apostrophe?

          def human_delimiter(content:, index:, **)
            char = content[index]
            blank = /\A\r?\n[\t ]*\r?\n/.match(content[index..]) if ["\n", "\r"].include?(char)
            return { finish: index, advance: blank[0].length, paragraph: true } if blank

            terminal = char.match?(/[!?;。！？؟؛；]/) ||
                       (char == '.' && (index + 1 == content.length || content[index + 1].match?(/[[:space:]]/)))
            return { finish: index + 1, advance: 1, paragraph: false } if terminal

            return unless char.match?(/[—–]/) && index.positive? && content[index - 1].match?(/[[:space:]]/)
            return unless content[(index + 1)..]&.match?(/\A[[:space:]]+\p{L}/)

            { finish: index, advance: 1, paragraph: false }
          end
          private :human_delimiter

          def human_span(content:, start:, finish:, **)
            raw = content[start...finish]
            text = raw.strip
            return if text.empty?

            { text: text.freeze, start: start + raw.index(/\S/), length: text.length }
          end
          private :human_span

          # Only the host can announce this shape and compare an earlier
          # statement. An extracted flag or a constructor block cannot do so.
          def prepare_host_context(provenance:, **)
            @quoted_checklists = provenance[:quoted_checklists].equal?(true)
            match = provenance[:statement_match]
            @verified_restatement = match if match.is_a?(Proc) && match.lambda?
          end
          private :prepare_host_context

          # A host can decline a screened turn before dispatch. The worker
          # still checks the serialized request budget when building it.
          def eligible?(**)
            !eligible_limits.nil?
          end

          # Only controls which decisions must precede the answer. A match
          # cannot change memory, grade a response or authorize an operation.
          def requires_current_reply?(**)
            return false unless @human

            control_turn? || source_follow_up? == true || quantity_contrast?
          end

          # A deferred interpretation cannot revise existing facts. Reserve
          # a statement comparing one exact known quantity with another for
          # the ordinary current-turn check. This cannot authorize an edit.
          def quantity_contrast?
            quantity = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY
            return false if @references.empty? || @incomplete_prior || !@human.match?(quantity)

            assistant_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
            questions = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS
            @human.each_line.any? do |line|
              line.split(assistant_break).any? { |clause| !clause.match?(questions) && contrasts_value?(clause) }
            end
          end
          private :quantity_contrast?

          def contrasts_value?(clause, target: nil)
            quantities = clause.scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY)
            return false if quantities.empty? || quantities.size.odd?

            first, second = quantities.each_slice(quantities.size / 2).to_a
            return false if first == second

            # Names outside the comparison establish the subject. A unit
            # repeated between two figures is not a second subject cue.
            fragments = clause.split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY, -1)
            text = [fragments.first, fragments.last].join(' ')
            return false unless text.match?(/\p{L}/)

            candidates = @references.values.reject { |row| row[:kind] == 'goal' }
            matches = best_matches(candidates, text, review: true)
            return false unless matches.one?

            previous = matches.first
            return false if target && target != previous
            return false unless current_condition_target?(previous) && previous[:source] == 'explicit'
            return false unless [first, second].include?(previous[:value].scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUANTITY))

            quantity_subject?(previous, text, fragments.last)
          end
          private :contrasts_value?

          def quantity_subject?(row, text, tail)
            topic = reference_terms(row[:topic])
            query = reference_terms(text) - @reference_ignored
            minimum = Legion::Extensions::Agentic::Language.settings[:partner][:min_restatement_terms]
            return false if topic.empty? || (topic & query).size < [topic.size, minimum].min

            # A separate report can attach a different subject or period
            # to the second observation. Reserve only a restated measure.
            return false if (terms(tail) - terms(row[:topic]) - terms(row[:value])).any?

            (reference_terms(row[:value]) - topic).intersect?(query)
          end
          private :quantity_subject?

          def control_turn?
            return true if @clarification || work_requested?

            text = @original_human.unicode_normalize(:nfkc).downcase.tr('’', "'").squeeze(' ').strip
            denied = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::DENIAL
            withdrawn = Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks::WITHDRAWN
            amendment = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::AMENDMENT
            retracted = Legion::Extensions::Agentic::Language::PartnerSignals::RETRACTED
            return true if text.match?(denied) || text.match?(withdrawn) || text.match?(amendment) || text.match?(retracted)

            controls = [
              Legion::Extensions::Agentic::Language::PartnerSignals::REVISION,
              Legion::Extensions::Agentic::Language::PartnerSignals::REVOKE,
              Legion::Extensions::Agentic::Language::PartnerSignals::REJECT,
              Legion::Extensions::Agentic::Language::PartnerSignals::RENEW,
              Legion::Extensions::Agentic::Language::PartnerSignals::RESOLVED
            ]
            if @previous || @references.any?
              controls.push(Legion::Extensions::Agentic::Language::PartnerSignals::CHOICE,
                            Legion::Extensions::Agentic::Language::PartnerSignals::DECLINED,
                            Legion::Extensions::Agentic::Language::PartnerSignals::HELPFUL,
                            Legion::Extensions::Agentic::Language::PartnerSignals::UNHELPFUL)
            end
            text.split(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::CLAUSE_BREAK).any? do |part|
              clause = part.strip.sub(/[.!?。！？؟]\z/, '')
              controls.any? { |pattern| clause.match?(pattern) }
            end
          end
          private :control_turn?

          def mixed_control_turn?(**)
            @human != @original_human && control_turn?
          end
          private :mixed_control_turn?

          def request(**)
            limits = eligible_limits
            return unless limits

            prior = @references.map { |ref, row| row.except(:id).merge(ref: ref) }
            input = { human: @human, domain: @hint || 'general', prior: prior, previous_response: @previous, project_context: @project_context }
            input[:clarification] = @clarification.dup if @clarification
            arguments = {
              system: Legion::Extensions::Agentic::Language::PartnerInsights::Contract.system(
                prior: prior, clarification: @clarification, quoted_checklists: @quoted_checklists
              ),
              input:  input,
              schema: Legion::Extensions::Agentic::Language::PartnerInsights::Contract.schema(
                clarification: @clarification, quoted_checklists: @quoted_checklists
              )
            }
            bytes = @recent ? @recent.attach!(request: arguments, limits: limits) : json_dump(arguments).bytesize
            @request_fits = bytes <= limits[:max_request_bytes]
            unless @request_fits
              log.warn "action=partner_interpretation status=skipped reason=request_budget request_bytes=#{bytes} limit=#{limits[:max_request_bytes]}"
              return
            end
            bytes = offer_guidance!(request: arguments, bytes: bytes, limit: limits[:max_request_bytes])
            log.debug do
              offered = arguments.fetch(:schema).fetch(:properties)
              "action=partner_interpretation status=prepared request_bytes=#{bytes} human_bytes=#{@human.bytesize} " \
                "prior=#{prior.size} prior_incomplete=#{@incomplete_prior == true} reply_bytes=#{@previous&.bytesize || 0} " \
                "reply_omitted=#{@reply_omitted == true} project_context=#{@project_context} direction_offered=#{offered.key?(:direction)} " \
                "work_request_offered=#{offered.key?(:work_request)} clarification=#{@clarification&.fetch(:decision) || :none} " \
                "recent_messages=#{arguments.dig(:input, :recent_turns)&.size || 0}"
            end
            arguments
          end

          def inspect(**)
            "#<#{self.class.name}>"
          end

          # Only reviewed observations may be learned. A direction, when
          # returned, belongs to the answering model on this turn alone.
          def interpret(result:, **)
            @reviewer = nil
            @question_task = nil
            # Equal conditions on separate needs may have different witnesses.
            @evidence = {}.compare_by_identity
            @qualified_work = false
            limits = eligible_limits
            return neutral unless limits
            return neutral unless @request_fits || request

            data = interpretation(result)
            unless data
              log.warn 'action=partner_interpretation status=rejected reason=invalid_response'
              return neutral
            end

            answer = clarification_answer(data[:clarification])
            if answer && !data.values_at(:preferences, :signals, :concepts).all?(&:empty?)
              log.warn 'action=partner_interpretation status=rejected reason=conflicting_clarification'
              return neutral
            end

            turn = answer ? neutral : grounded_turn(data, limits)
            @question_task = complete_question_task(turn) unless @hint || answer
            preserve_quoted_work!(turn, data[:concepts])
            propose_combined_work!(turn, data[:concepts], limits)
            current = take_turn_work!(turn)
            direction = grounded_direction(data[:direction], limits, work: current, concepts: turn[:concepts], nominated: data[:relevant_ids])
            mark_discontinued_need!(turn)
            reviewer = Legion::Extensions::Agentic::Language::PartnerReview.new(
              human: @human, turn: turn, evidence: @evidence, prior: @references.values, previous_response: @previous,
              project_context: @project_context, clarification: answer, delivered_question: @clarification&.dig(:question),
              direction: direction, work_request: requested_work(data[:work_request], turn), qualified_work: @qualified_work,
              joint_work: joint_work(turn, limits), quoted_checklists: @quoted_checklists
            )
            @evidence.clear
            return neutral unless current_settings?(Legion::Extensions::Agentic::Language.settings[:partner])

            @reviewer = reviewer
            # Reserve these proposals for a successful second check. Do
            # not return the underlying work without its required review.
            turn[:concepts].reject! do |row|
              row.keys.intersect?(%i[pending_resolution pending_condition review_requirement pending_source_scope deliverable_requirement])
            end
            turn[:concepts].each { |row| row.delete(:approach) }
            log.info { interpretation_summary(data:, turn:, answer:, direction:) }
            turn
          end

          def review_request(**)
            @reviewer&.review_request(recent_context: @recent)
          end

          def reviewed(result: nil, include_task_source: false, **)
            turn = @reviewer ? @reviewer.reviewed(result: result) : neutral
            turn[:reviewed_task] = turn[:domain] if include_task_source && @question_task && turn[:signals] == [@question_task]
            turn
          end

          private

          # An independent vote on one complete human question can disambiguate
          # its task. A partial quote or a predicted topic alone cannot.
          def complete_question_task(turn)
            return unless turn[:signals].one? && turn[:preferences].empty? && turn[:domain] != 'general'

            row = turn[:signals].first
            return unless row.values_at(:kind, :scope, :domain) == ['question', 'turn', turn[:domain]]

            assistant_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
            marks = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS
            spans = @human.each_line.flat_map { |line| line.split(assistant_break) }
            questions = spans.map(&:strip).grep(marks)
            row if questions == [@evidence.fetch(row)]
          end

          # Reserve the full original input and its admitted dialogue first.
          # A model cannot return a check that was omitted from its schema.
          def offer_guidance!(request:, bytes:, limit:, **)
            @offered = nil
            @recall_offered = false
            return bytes if @clarification

            contract = Legion::Extensions::Agentic::Language::PartnerInsights::Contract
            work_request_prompt = Legion::Extensions::Agentic::Language::PartnerInsights::Contract::WORK_REQUEST
            direction_prompt = Legion::Extensions::Agentic::Language::PartnerInsights::Contract::DIRECTION
            field, spec, prompt = if work_requested?
                                    [:work_request, contract.work_request, work_request_prompt]
                                  else
                                    [:direction, contract.direction, direction_prompt]
                                  end
            schema = request[:schema]
            extended = schema.merge(properties: schema[:properties].merge(field => spec))
            extended[:required] = schema[:required] + ['direction'] if field == :direction
            proposal = request.merge(system: request[:system] + prompt, schema: extended)
            total = json_dump(proposal).bytesize
            return bytes if total > limit

            request.replace(proposal)
            @offered = field
            return offer_objective_recall!(request: request, bytes: total, limit: limit) if field == :direction

            total
          end

          # Retain the ordinary diagnostic. A second optional interpretation
          # field can only nominate existing work for the same independent vote.
          def offer_objective_recall!(request:, bytes:, limit:, **)
            return bytes unless objective_recall_candidate?

            schema = request[:schema]
            work_request_prompt = Legion::Extensions::Agentic::Language::PartnerInsights::Contract::WORK_REQUEST
            work_request = Legion::Extensions::Agentic::Language::PartnerInsights::Contract.work_request
            expanded = schema.merge(properties: schema[:properties].merge(work_request: work_request))
            proposal = request.merge(system: request[:system] + work_request_prompt, schema: expanded)
            total = json_dump(proposal).bytesize
            return bytes if total > limit

            request.replace(proposal)
            @recall_offered = true
            total
          end

          def interpretation_summary(data:, turn:, answer:, direction:, **)
            proposed = data[:preferences].size + data[:signals].size + data[:concepts].size
            retained = turn[:preferences].size + turn[:signals].size + turn[:concepts].size
            "action=partner_interpretation status=grounded domain=#{turn[:domain]} proposed=#{proposed} " \
              "retained=#{retained} rejected=#{proposed - retained} " \
              "preferences=#{turn[:preferences].size} signals=#{turn[:signals].size} concepts=#{turn[:concepts].size} " \
              "references=#{turn[:relevant_ids].size} clarification=#{!answer.nil?} " \
              "direction_proposed=#{data.key?(:direction)} direction_grounded=#{!direction.nil?} " \
              "direction_review_required=#{direction&.dig(:review_only) == true} work_proposed=#{data.key?(:work_request)}"
          end

          def prepare_dialogue(turns, previous, limits)
            unless previous.nil?
              if previous.is_a?(String) && previous.bytesize > limits[:max_previous_response_bytes]
                @reply_omitted = true
                return
              end
              return unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(
                text: previous, max_bytes: limits[:max_previous_response_bytes]
              )

              @previous = previous.dup.freeze
            end
            return unless turns.is_a?(Array) && !turns.empty?

            @recent = Legion::Extensions::Agentic::Language::PartnerInsights::RecentTurns.new(
              turns: turns, limits: limits, previous_response: @previous
            )
          end

          def eligible_limits
            return unless @human

            if @clarification&.key?(:question) && repeated_question?(question: @clarification[:question])
              log.debug 'action=partner_interpretation status=skipped reason=repeated_question'
              return
            end

            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            limits if current_settings?(limits)
          end

          def current_settings?(limits)
            return true if @settings_revision == self.class.settings_revision(limits: limits, question: @question_supplied)

            log.debug 'action=partner_interpretation status=skipped reason=settings_changed'
            false
          end

          def neutral
            { domain: 'general', topic: nil, cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] }
          end

          def interpretation(result)
            fields = @clarification ? SCHEMA_FIELDS + [:clarification] : SCHEMA_FIELDS
            raw = unwrap(result)
            if !@clarification && raw.is_a?(Hash)
              suggestion = field(raw, @offered) if @offered
              recall = field(raw, :work_request) if @recall_offered
              raw = raw.except(:direction, 'direction', :work_request, 'work_request')
            end
            data = record(raw, fields)
            return unless data && Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.include?(data[:domain])

            data[@offered] = suggestion if suggestion
            data[:work_request] = recall if recall
            data if bounded_lists?(data)
          end

          def grounded_turn(data, limits)
            @single_concept = data[:concepts].size == 1
            relevant = relevant_references(data[:relevant_ids])
            anchors = [@human, *relevant.flat_map { |row| row.values_at(:topic, :value) }]
            turn = {
              domain:       @hint || data[:domain],
              topic:        grounded_label(data[:topic], limits[:max_topic_bytes], anchors),
              cues:         cues(data[:cues], anchors),
              relevant_ids: relevant.map { |row| row[:id] },
              preferences:  consistent(data[:preferences], :domain) { |item| preference(item) },
              signals:      consistent(data[:signals], :kind) { |item| signal(item) },
              concepts:     proposed_concepts(data[:concepts])
            }
            preserve_product_scope!(turn)
            preserve_scope!(turn: turn) if @clarification&.key?(:question)
            turn
          end

          # A narrower condition on a preference cannot also establish a
          # task-wide setting from the same words. Separate instructions can.
          def preserve_scope!(turn:, **)
            changes = turn[:concepts].filter_map do |claim|
              @evidence.fetch(claim) if claim[:kind] == 'preference' && claim[:action] == 'correct'
            end
            turn[:preferences].reject! do |setting|
              quote = @evidence.fetch(setting)
              changes.any? { |text| text.include?(quote) || quote.include?(text) }
            end
          end

          # The host verifies delivery and correlation. Only its one retained
          # antecedent can be named, using a temporary alias in both requests.
          def delivered_question(raw, records)
            item = record(raw, %i[delivered fact_id decision]) || record(raw, %i[delivered fact_id decision question])
            return unless item && item[:delivered] == true && %w[reference hypothesis].include?(item[:decision])
            return unless item[:fact_id].is_a?(String) && item[:fact_id].ascii_only? && item[:fact_id].match?(/\A[0-9a-f]{64}\z/)

            ref = question_reference(records, item[:fact_id], inquiry: item.key?(:question))
            prior = reference(ref)
            return unless valid_subject?(item: item, prior: prior)

            context = { ref: ref, decision: item[:decision].dup.freeze }
            context[:question] = item[:question].dup.freeze if item.key?(:question)
            context.freeze
          end

          def valid_subject?(item:, prior:, **)
            return false unless prior && prior[:same_thread] == true
            return false if prior[:kind] == 'goal' || (item[:decision] == 'reference' && !%w[need opportunity].include?(prior[:kind]))
            return true unless item.key?(:question)

            item[:decision] == 'hypothesis' &&
              Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.inquiry_question?(text: item[:question])
          end

          def question_reference(records, id, inquiry: false, **)
            return unless records.is_a?(Array) && !@incomplete_prior

            rows = records.select { |row| row.is_a?(Hash) && field(row, :id) == id }
            return unless rows.one? && field(rows.first, :scope) == (@project_context ? 'project' : 'standing')

            return unless current_human_source?(row: rows.first, inquiry: inquiry)

            @references.find { |_, row| row[:id] == id }&.first
          end

          def current_human_source?(row:, inquiry:, **)
            return false if %i[revoked withdrawn held generated replayed stale paused forget_pending].any? { |key| row[key] || row[key.to_s] }

            source = field(row, :source)
            return false unless %w[explicit inferred].include?(source)
            return true unless inquiry
            return true if source == 'inferred' && !row.key?(:reason) && !row.key?('reason')

            # Memory decides which direct statements still need clarification.
            field(row, :reason) == 'needs_confirmation'
          end

          def clarification_answer(raw)
            return unless @clarification

            item = record(raw, %i[ref answer evidence confidence])
            return unless item && item[:ref] == @clarification[:ref]
            return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::ANSWERS.include?(item[:answer])
            return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.valid_confidence?(item: item)
            return unless evidence?(item) && item[:evidence] == @human
            return if @clarification[:question] && item[:answer] == 'confirmed' && !substantive_reply?

            target = reference(item[:ref])
            target.slice(:kind, :scope).merge(ref: target[:id], answer: item[:answer], decision: @clarification[:decision], evidence: item[:evidence])
          end

          def repeated_question?(question:, **)
            [question, @human].map do |text|
              text.unicode_normalize(:nfkc).downcase(:fold).scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::INQUIRY_TERMS)
            end.uniq.one?
          end

          # A simple affirmation can answer a binary offer. An open question
          # needs a substantive reply. The person can still decline briefly.
          def substantive_reply?(text: @human, **)
            return false if text.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)

            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            if text.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT)
              return terms(text).uniq.size >= limits[:min_restatement_terms]
            end

            text.downcase(:fold).scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::TERMS).uniq.size >= limits[:min_evidence_words]
          end

          def proposal(item)
            normalized = item.except(:evidence)
            normalized[:scope] = 'project' if @project_context && normalized[:scope] == 'standing'
            @evidence[normalized] = item[:evidence]
            normalized
          end

          def unwrap(result)
            return unless result.is_a?(Hash)
            return result unless result.key?(:success) || result.key?('success')
            return unless field(result, :success) == true

            field(result, :data)
          end

          def bounded_lists?(data)
            Legion::Extensions::Agentic::Language::PartnerInsights::Contract.list_limits.all? do |name, limit|
              data[name].is_a?(Array) && data[name].size <= limit
            end
          end

          # Read only declared keys. Never intern model text or accept duplicate
          # string/symbol keys pointing to conflicting values.
          def field(row, key)
            return if row.key?(key) && row.key?(key.to_s)

            row.fetch(key) { row.fetch(key.to_s, nil) }
          end

          def record(raw, keys)
            return unless raw.is_a?(Hash) && raw.size == keys.length

            item = keys.to_h { |key| [key, field(raw, key)] }
            item unless item.value?(nil)
          end

          # Dropping a longer or lower-confidence counterclaim must never
          # turn its competing proposal into the sole supported observation.
          def consistent(raw, dimension, &)
            candidates = raw.grep(Hash).group_by { |row| subject(row, dimension) }
            rows = candidates.values.filter_map do |items|
              validated = items.map(&).uniq { |candidate| proposal_identity(candidate) }
              validated.first if validated.size == 1
            end
            groups = rows.uniq.group_by do |row|
              row[:ref] || [row[dimension], row[:scope], row[:task], row[:kind], row[:domain]]
            end
            groups.values.filter_map { |group| group.first if group.one? }
          end

          def subject(row, dimension)
            ref = field(row, :ref)
            return ref if ref.is_a?(String) && !ref.empty?

            scope = field(row, :scope)
            scope = 'project' if @project_context && scope == 'standing'
            [field(row, dimension), scope, field(row, :task), field(row, :kind), field(row, :domain)]
          end

          def references(prior)
            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            return {} unless prior.is_a?(Array)

            @incomplete_prior = prior.size > limits[:max_prior]
            candidates = prior.first(limits[:max_prior]).map do |row|
              next unless row.is_a?(Hash)

              item = PRIOR_FIELDS.to_h { |key| [key, field(row, key)] }
              item[:scope] = 'standing' unless row.key?(:scope) || row.key?('scope')
              item[:source] = field(row, :source) if current_human_source?(row: row, inquiry: false)
              item[:same_thread] = true if field(row, :same_thread) == true
              item if valid_reference?(item)
            end
            counts = candidates.compact.map { |item| item[:id] }.tally
            retained = {}
            candidates.each_with_index do |item, index|
              next unless item && counts[item[:id]] == 1

              remember_cues(item[:id], field(prior[index], :cues))
              retained["p#{index + 1}"] = item.transform_values { |value| value.dup.freeze }
            end
            retained
          end

          def valid_reference?(item)
            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            return false if @project_context && item[:scope] != 'project'

            if (item[:topic].is_a?(String) && item[:topic].bytesize > limits[:max_topic_bytes]) ||
               (item[:value].is_a?(String) && item[:value].bytesize > limits[:max_value_bytes])
              @incomplete_prior = true
              return false
            end

            id = item[:id]
            id.is_a?(String) && id.bytesize <= 128 && id.ascii_only? && id.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_.:-]*\z/) &&
              Legion::Extensions::Agentic::Language::PartnerInsights::Contract::KINDS.include?(item[:kind]) && %w[standing project].include?(item[:scope]) &&
              safe_label?(item[:topic], limits[:max_topic_bytes]) && safe_label?(item[:value], limits[:max_value_bytes])
          end

          def reference(ref)
            @references[ref] if !@incomplete_prior && ref.is_a?(String) && ref.bytesize <= 3
          end

          def preference(raw)
            item = record(raw, %i[domain value task operation scope evidence])
            return unless item && evidence?(item)
            return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SCOPES.include?(item[:scope])
            return unless item[:task] == '' || Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.include?(item[:task])

            values = Legion::Extensions::Agentic::Language::PartnerSignals::STYLE[item[:domain]]
            return unless values

            case item[:operation]
            when 'set'
              return unless values.key?(item[:value])

              item[:scope] = 'turn' if temporary_evidence?(item[:evidence], preference: true)
            when 'revoke'
              return unless item[:value] == ''

              item[:value] = nil
            else return
            end
            item.delete(:task) if item[:task] == ''
            proposal(item)
          end

          def signal(raw)
            item = record(raw, %i[kind domain focus alternative scope evidence])
            return unless item && Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SIGNALS.include?(item[:kind])
            return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SCOPES.include?(item[:scope])
            return unless evidence?(item) && Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.include?(item[:domain])
            return unless Legion::Extensions::Agentic::Language::PartnerSignals::FOCI.key?(item[:focus])

            item.delete(:alternative) if item[:alternative] == ''
            return unless valid_pair?(item)

            if item[:kind] == 'veto'
              return if item[:scope] == 'turn'

              item[:kind] = 'rejected'
              item[:veto] = true
            end
            return if item[:kind] == 'exclude' && item[:scope] != 'turn'

            item[:temporary] = true if item[:kind] == 'question' && temporary_evidence?(item[:evidence])
            proposal(item)
          end

          def valid_pair?(item)
            return true unless item.key?(:alternative)

            return false unless %w[accepted preference].include?(item[:kind]) && item[:alternative] != item[:focus]

            Legion::Extensions::Agentic::Language::PartnerSignals::FOCI.key?(item[:alternative])
          end

          def eligible_subject?(item, prior)
            return item[:ref] == '' && item[:kind] != 'goal' if item[:action] == 'assert'
            return false unless prior && prior[:kind] == item[:kind] && item[:source] == 'explicit'
            return false if item[:scope] == 'turn' || (item[:scope] == 'project' && prior[:scope] != 'project')

            grounded_reference?(prior, item[:evidence]) || linked_revision?(item: item, prior: prior) ||
              linked_source_request?(item, prior)
          end

          def concept(raw)
            item = concept_fields(raw)
            return unless item && valid_claim?(item)

            item = repeated_assertion(item: item)
            return unless item

            prior = reference(item[:ref])
            if item[:action] == 'support'
              return if mixed_control_turn?
              return unless support?(item, prior)

              item.merge!(prior.slice(:kind, :scope, :topic, :value))
              item[:action] = 'assert'
              item[:source] = 'inferred'
            else
              return unless eligible_subject?(item, prior)
            end

            item[:scope] = prior[:scope] if prior

            if %w[assert correct].include?(item[:action])
              return unless (prior && item[:action] == 'assert') || grounded_work?(item, prior)
              return unless challenge_candidate?(item, raw)

              review_description!(item, raw)
              item[:cues] = cues(item[:cues], [item[:evidence], item[:topic], item[:value]])
            else
              # The existing record defines the target. A model cannot change a
              # fact while confirming, forgetting or closing it.
              item.merge!(topic: prior[:topic], value: prior[:value], cues: [])
            end
            proposal(item.merge(ref: prior&.fetch(:id), confidence: item[:confidence].to_f))
          end

          def concept_fields(raw)
            return unless raw.is_a?(Hash)

            optional = %i[approach evidence_requirement review_requirement deliverable_requirement].select { |name| raw.key?(name) || raw.key?(name.to_s) }
            item = record(raw, CONCEPT_FIELDS + optional)
            return unless item && screen_work!(item)

            if optional.include?(:approach) && item[:approach] != '' && !Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(item[:approach])
              return
            end

            item[:review_coverage] = true if review_coverage?(item, raw)
            item.delete(:approach) unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.approach_candidate?(item: item)
            item[:scope] = 'project' if @project_context && item[:scope] == 'standing'
            item
          end

          def qualify_requirements!(item)
            if item.key?(:evidence_requirement) && !qualify_work!(item)
              log.debug 'action=partner_interpretation status=withheld reason=invalid_evidence_requirement'
            elsif item.key?(:review_requirement) && !qualify_review!(item)
              log.debug 'action=partner_interpretation status=withheld reason=invalid_review_requirement'
            else
              proposed_product!(item)
              return true unless item.key?(:deliverable_requirement) && !qualify_deliverable!(item)

              log.debug 'action=partner_interpretation status=withheld reason=invalid_deliverable_requirement'
            end
            false
          end

          def valid_claim?(item)
            limits = Legion::Extensions::Agentic::Language.settings[:partner]
            return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::KINDS.include?(item[:kind])
            return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SCOPES.include?(item[:scope])
            return false unless %w[explicit inferred].include?(item[:source]) && claim_evidence?(item)
            return false unless item[:cues].is_a?(Array) && item[:cues].size <= limits[:max_cues]
            return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.valid_confidence?(item: item)

            if item[:kind] == 'goal'
              return false if %w[helpful unhelpful].include?(item[:action]) && assistant_echo?

              return Legion::Extensions::Agentic::Language::PartnerInsights::Contract::GOAL_ACTIONS.include?(item[:action])
            end
            return false if item[:action] == 'resolved' && !%w[need opportunity].include?(item[:kind])

            Legion::Extensions::Agentic::Language::PartnerInsights::Contract::FACT_ACTIONS.include?(item[:action])
          end
        end
      end
    end
  end
end
