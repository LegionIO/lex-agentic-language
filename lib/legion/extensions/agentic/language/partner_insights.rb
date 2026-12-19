# frozen_string_literal: true

require 'legion/json'
require 'legion/extensions/agentic/defense/epistemic_vigilance'
require 'legion/extensions/agentic/language/partner_signals'
require 'legion/extensions/agentic/language/partner_insights/grounding'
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
          include Legion::Extensions::Agentic::Language::PartnerInsights::Grounding
          include Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks

          MAX_INPUT_BYTES = 8192
          MAX_REQUEST_BYTES = 32_768
          MAX_PRIOR = 10
          MAX_CUES = 6
          MAX_ITEMS = 4
          SCHEMA_FIELDS = %i[domain topic cues relevant_ids preferences signals concepts].freeze
          CONCEPT_FIELDS = %i[kind action scope topic value ref cues source confidence evidence].freeze
          PRIOR_FIELDS = %i[id kind scope topic value].freeze

          def initialize(content:, prior: [], previous_response: nil, domain: nil, project_context: false, **provenance)
            return unless Legion::Extensions::Agentic::Language::PartnerSignals.direct_turn?(content: content, **provenance)
            return unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_text?(text: content, max_bytes: MAX_INPUT_BYTES)
            return unless direct_prose?(content)
            return unless [true, false].include?(project_context)

            @project_context = project_context
            @human = content.dup.freeze
            @reference_cues = {}
            @hint = Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.find { |id| id != 'general' && (id == domain || id.to_sym == domain) }
            @references = references(prior)
            return unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(text: previous_response, max_bytes: 2048)

            @previous = previous_response.dup.freeze
          end

          def request(**)
            return unless @human

            prior = @references.map { |ref, row| row.except(:id).merge(ref: ref) }
            input = { human: @human, domain: @hint || 'general', prior: prior, previous_response: @previous, project_context: @project_context }
            arguments = {
              system: Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SYSTEM,
              input:  input,
              schema: Legion::Extensions::Agentic::Language::PartnerInsights::Contract.schema
            }
            arguments if json_dump(arguments).bytesize <= MAX_REQUEST_BYTES
          end

          def inspect(**)
            "#<#{self.class.name}>"
          end

          # Results are proposals. Persist only the return from reviewed.
          def interpret(result:, **)
            @reviewer = nil
            @evidence = {}
            return neutral unless @human

            data = record(unwrap(result), SCHEMA_FIELDS)
            return neutral unless data && Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.include?(data[:domain])
            return neutral unless bounded_lists?(data)

            relevant = relevant_references(data[:relevant_ids])
            anchors = [@human, *relevant.flat_map { |row| row.values_at(:topic, :value) }]
            turn = {
              domain:       @hint || data[:domain],
              topic:        grounded_label(data[:topic], 120, anchors),
              cues:         cues(data[:cues], anchors),
              relevant_ids: relevant.map { |row| row[:id] },
              preferences:  consistent(data[:preferences].filter_map { |item| preference(item) }, :domain),
              signals:      consistent(data[:signals].filter_map { |item| signal(item) }, :kind),
              concepts:     consistent(data[:concepts].filter_map { |item| concept(item) }, :topic)
            }
            @reviewer = Legion::Extensions::Agentic::Language::PartnerReview.new(
              human: @human, turn: turn, evidence: @evidence, prior: @references.values, previous_response: @previous, project_context: @project_context
            )
            @evidence.clear
            # Reserve the actionable annotation for a successful second check.
            turn[:concepts].each { |row| row.delete(:approach) }
            turn
          end

          def review_request(**)
            @reviewer&.review_request
          end

          def reviewed(result: nil, **)
            @reviewer ? @reviewer.reviewed(result: result) : neutral
          end

          private

          def neutral
            { domain: 'general', topic: nil, cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] }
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
            %i[preferences signals concepts cues relevant_ids].all? do |name|
              limit = %i[cues relevant_ids].include?(name) ? MAX_CUES : MAX_ITEMS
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

          def consistent(rows, dimension)
            groups = rows.uniq.group_by do |row|
              row[:ref] || [row[dimension], row[:scope], row[:task], row[:kind], row[:domain]]
            end
            groups.values.filter_map { |group| group.first if group.one? }
          end

          def references(prior)
            return {} unless prior.is_a?(Array)

            candidates = prior.first(MAX_PRIOR).map do |row|
              next unless row.is_a?(Hash)

              item = PRIOR_FIELDS.to_h { |key| [key, field(row, key)] }
              item[:scope] = 'standing' unless row.key?(:scope) || row.key?('scope')
              source = field(row, :source)
              item[:source] = source if %w[explicit inferred].include?(source)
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
            return false if @project_context && item[:scope] != 'project'

            id = item[:id]
            id.is_a?(String) && id.bytesize <= 128 && id.ascii_only? && id.match?(/\A[a-zA-Z0-9][a-zA-Z0-9_.:-]*\z/) &&
              Legion::Extensions::Agentic::Language::PartnerInsights::Contract::KINDS.include?(item[:kind]) && %w[standing project].include?(item[:scope]) &&
              safe_label?(item[:topic], 120) && safe_label?(item[:value], 320)
          end

          def reference(ref)
            @references[ref] if ref.is_a?(String) && ref.bytesize <= 3
          end

          def preference(raw)
            item = record(raw, %i[domain value task operation scope evidence])
            return unless item && evidence?(item)
            return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SCOPES.include?(item[:scope])
            return unless item[:task] == '' || Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS.include?(item[:task])

            values = Legion::Extensions::Agentic::Language::PartnerSignals::STYLE[item[:domain]]
            return unless values

            case item[:operation]
            when 'set' then return unless values.key?(item[:value])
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

            grounded_reference?(prior, item[:evidence])
          end

          def concept(raw)
            item = concept_fields(raw)
            return unless item && valid_claim?(item)

            prior = reference(item[:ref])
            if item[:action] == 'support'
              return unless support?(item, prior)

              item.merge!(prior.slice(:kind, :scope, :topic, :value))
              item[:action] = 'assert'
              item[:source] = 'inferred'
            else
              return unless eligible_subject?(item, prior)
            end

            item[:scope] = prior[:scope] if prior

            if %w[assert correct].include?(item[:action])
              return unless (prior && item[:action] == 'assert') || grounded_fact?(item, prior)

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

            optional = raw.key?(:approach) || raw.key?('approach')
            item = record(raw, optional ? CONCEPT_FIELDS + [:approach] : CONCEPT_FIELDS)
            return unless item
            if optional && item[:approach] != '' && !Legion::Extensions::Agentic::Language::PartnerInsights::Contract::APPROACHES.include?(item[:approach])
              return
            end

            item.delete(:approach) unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.approach_candidate?(item: item)
            item[:scope] = 'project' if @project_context && item[:scope] == 'standing'
            item
          end

          def valid_claim?(item)
            return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::KINDS.include?(item[:kind])
            return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract::SCOPES.include?(item[:scope])
            return false unless %w[explicit inferred].include?(item[:source]) && evidence?(item)
            return false unless item[:cues].is_a?(Array) && item[:cues].size <= MAX_CUES
            return false unless valid_confidence?(item)
            return Legion::Extensions::Agentic::Language::PartnerInsights::Contract::GOAL_ACTIONS.include?(item[:action]) if item[:kind] == 'goal'
            return false if item[:action] == 'resolved' && !%w[need opportunity].include?(item[:kind])

            Legion::Extensions::Agentic::Language::PartnerInsights::Contract::FACT_ACTIONS.include?(item[:action])
          end

          def valid_confidence?(item)
            score = item[:confidence]
            return false unless (score.is_a?(Float) || score.is_a?(Integer)) && score.finite? && score.between?(0.0, 1.0)

            score >= (item[:action] == 'assert' ? 0.5 : 0.8)
          end
        end
      end
    end
  end
end
