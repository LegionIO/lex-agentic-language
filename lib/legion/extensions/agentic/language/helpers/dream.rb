# frozen_string_literal: true

require 'digest/sha2'
require 'legion/json'
require 'legion/json/helper'
require 'legion/logging/helper'
require 'legion/settings/helper'
require 'legion/extensions/agentic/defense/epistemic_vigilance'
require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/partner_signals'
require 'legion/extensions/agentic/language/narrator/helpers/llm_enhancer'

module Legion
  module Extensions
    module Agentic
      module Language
        module Helpers
          # Current observations and old prose have separate roles. Never turn
          # a journal entry into evidence about the person.
          module Dream
            extend Legion::Settings::Helper
            extend Legion::JSON::Helper
            extend Legion::Logging::Helper

            FIELDS = %i[observations open_goals questions outcomes conflicts next_checks memories preferences tool_observations hypotheses].freeze
            # A supplied but empty journal reply is a failed preparation. Only
            # callers omitting the keyword are asking for a new inference.
            NOT_PREPARED = Object.new.freeze

            class << self
              def collect(tick_results:, evidence:, source_occurrences: nil, **)
                current, = collect_with_sources(tick_results: tick_results, evidence: evidence, source_occurrences: source_occurrences)
                current
              end

              # Reproduce the exact current fields used for the journal digests
              # without consulting history, generating prose or recording it.
              def project(tick_results:, evidence:, source_occurrences: nil, include_sources: false, **)
                _, data, sources = pack(tick_results: tick_results, evidence: evidence, source_occurrences: source_occurrences)
                include_sources ? { current: data.fetch(:current), source_occurrences: sources } : data.fetch(:current)
              end

              # The owner rechecks the same live admission rules before showing
              # an earlier proposal. This validates text, never a human choice.
              def valid_inquiry?(inquiry:, **)
                return false unless inquiry.is_a?(Hash) && inquiry.size == 3

                limits = settings[:narrator]
                Legion::Extensions::Agentic::Language.validate_narrator!(narrator: limits)
                limit = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.inquiry_bytes(limits: limits)
                return false unless limit.positive?

                return false unless Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.inquiry_question?(text: inquiry[:question])
                return false unless inquiry.values_at(:objective, :countercheck).all? do |text|
                  text.is_a?(String) && Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: limit) &&
                  text == text.strip && text.match?(/\p{L}/)
                end

                marks = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS
                return false if inquiry[:objective].match?(marks) || inquiry[:countercheck].match?(marks)

                inquiry.values.map { |text| words(text: text) }.uniq.size == inquiry.size
              end

              def narrate(tick_results:, evidence:, journal:, scope:, prior_fingerprints: nil, prior_narrations: nil, # rubocop:disable Metrics/ParameterLists
                          prepared_narrative: NOT_PREPARED, source_occurrences: nil, **context, &)
                prepared = !prepared_narrative.equal?(NOT_PREPARED)
                return { success: false, status: :skipped, reason: :invalid_journal_context } if prepared && scope

                current, data, _sources = pack(tick_results: tick_results, evidence: evidence, source_occurrences: source_occurrences)
                if data[:current].empty?
                  reason = current.empty? ? :no_dream_content : :dream_budget
                  log.debug { "action=dream_narration status=skipped reason=#{reason} screened_fields=#{current.size}" }
                  return { success: false, status: :skipped, reason: reason }
                end

                limits = settings[:narrator]
                capacity = limits[:max_journal_size]
                limit = [limits[:dream_history_limit], capacity].min
                recent, previous = history_for(journal: journal, scope: scope, limit: limit, prior: prior_fingerprints, narrations: prior_narrations)
                history = recent.filter_map { |text| prose(text: text) }
                fingerprints = data[:current].transform_values { |items| Digest::SHA256.hexdigest(json_dump(items)).freeze }.freeze
                result = if prepared
                           log.debug { "action=dream_narration source=journal fields=#{data[:current].size} history_candidates=#{history.size}" }
                           screened_reply(text: prepared_narrative, history: history, source: :journal)
                         else
                           thought = reflection_input(result: tick_results[:dream_reflection], evidence: evidence, packed: data[:current])
                           changes = changed_fields(previous: previous, fingerprints: fingerprints, current: current) if previous
                           prompt = compose(data: data, thought: thought, changes: changes, history: history, budget: limits[:dream_prompt_bytes])
                           bytes = inquiry_budget(cue: context[:inquiry], scope: scope, evidence: evidence, packed: data[:current], limits: limits)
                           generate(prompt: prompt, history: history, current: data[:current], capacity: capacity, inquiry_bytes: bytes)
                         end
                unless result[:success]
                  log.debug { "action=dream_narration status=#{result[:status]} reason=#{result[:reason]}" }
                  return result
                end

                start = !prior_narrations.nil? || (!prior_fingerprints.nil? && recent.empty?)
                journal_entry(result: result, journal: journal, scope: scope, capacity: capacity, fingerprints: fingerprints, history_start: start, &)
              end

              private

              def collect_with_sources(tick_results:, evidence:, source_occurrences: nil, **)
                limits = settings[:narrator]
                Legion::Extensions::Agentic::Language.validate_narrator!(narrator: limits)
                return [{}, {}] unless tick_results.is_a?(Hash) && evidence.is_a?(Hash)

                data = dream_fields(tick_results: tick_results, evidence: evidence)
                records = occurrence_index(records: source_occurrences)
                sources = {}
                current = FIELDS.each_with_object({}) do |key, result|
                  items, retained = collect_field(field: key, values: Array(data[key]), records: evidence.key?(key) ? records : {}, limits: limits)
                  sources.merge!(retained)
                  result[key] = items unless items.empty?
                end
                [current, sources]
              end

              def collect_field(field:, values:, records:, limits:, **)
                items = {}
                sources = {}
                screening = { max_bytes: limits[:dream_item_bytes] }.compact
                values.each do |text|
                  full = items.size >= limits[:dream_item_limit]
                  break if full && records.empty?
                  next if full && (!text.is_a?(String) || !text.valid_encoding? || !items.key?(text.strip))

                  stripped = screened_item(text: text, field: field, screening: screening)
                  next unless stripped

                  items[stripped] = true
                  origins = records[[field, text]]
                  sources[[field, stripped]] = sources.fetch([field, stripped], []) | origins if origins && !origins.empty?
                end
                [items.keys, sources]
              end

              def dream_fields(tick_results:, evidence:, **)
                agenda = completed(result: tick_results[:agenda_formation])
                conflict = completed(result: tick_results[:contradiction_resolution])
                questions = Array(agenda[:agenda]).grep(Hash).filter_map { |row| row[:summary] || row[:question] || row[:topic] }
                conflicts = Array(conflict[:conflicts]).grep(Hash).filter_map { |row| row[:description] }
                { questions: questions, conflicts: conflicts }.merge(evidence)
              end

              def screened_item(text:, field:, screening:, **)
                return unless text.is_a?(String)

                eligible = if field == :tool_observations
                             Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(text: text, **screening)
                           else
                             Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_text?(text: text, **screening)
                           end
                text.strip if eligible && text.match?(/\p{L}/)
              end

              def occurrence_index(records:, **)
                return {} unless records.is_a?(Array)

                records.grep(Hash).each_with_object({}) do |row, index|
                  next unless FIELDS.include?(row[:field]) && row[:text].is_a?(String) && row[:origins].is_a?(Array)

                  origins = row[:origins].grep(Hash).select { |origin| origin.keys.all?(Symbol) }
                  next if origins.empty?

                  key = [row[:field], row[:text]]
                  index[key] = index.fetch(key, []) | origins
                end
              end

              def retained_sources(current:, sources:, **)
                current.flat_map do |field, items|
                  items.filter_map do |text|
                    origins = sources[[field, text]]
                    { field: field, text: text, origins: origins } if origins && !origins.empty?
                  end
                end
              end

              # The cue never adds material to the prompt. Both the raw and
              # final projections must designate exactly the same hypothesis.
              def inquiry_budget(cue:, scope:, evidence:, packed:, limits:, **)
                return unless cue.is_a?(String) && valid_scope?(scope: scope) && limits[:max_journal_size].positive?
                return unless evidence[:hypotheses] == [cue] && packed[:hypotheses] == [cue]

                bytes = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.inquiry_bytes(limits: limits)
                bytes if bytes.positive?
              end

              def journal_entry(result:, journal:, scope:, capacity:, fingerprints:, history_start:, **)
                entry = result.except(:inquiry).merge(timestamp: Time.now.utc.freeze, mood: :reflective, sections: { dream: fingerprints.keys.freeze }.freeze)
                # The host commits only after rechecking the owner and evidence.
                stored = entry.merge(scope: scope, fingerprints: fingerprints)
                stored[:inquiry] = result[:inquiry] if result[:inquiry]
                stored[:history_start] = true if history_start
                stored.freeze
                record = ->(&commit) { journal.append(stored, &commit) if capacity.positive? }
                block_given? ? yield(record) : record.call
                entry
              end

              def reflection_input(result:, evidence:, packed:, **)
                reflection = completed(result: result)
                if [:mechanical, 'mechanical'].include?(reflection[:source])
                  return if reflection.values_at(:withdrawn, :invalidated, :revoked, :stale, :skip, :skipped).any?

                  return tentative_check(proposal: reflection[:proposal], evidence: evidence, packed: packed)
                end
                return if reflection.key?(:proposal)

                prose(text: reflection[:reflection] || reflection[:insight])
              end

              def tentative_check(proposal:, evidence:, packed:, **)
                return unless proposal.is_a?(Hash) && proposal.size == 2

                field, index = proposal.values_at(:field, :index)
                return unless %i[next_checks questions].include?(field) && index.is_a?(Integer) && index >= 0

                items = packed[field]
                return unless items && index < items.size && evidence[field].is_a?(Array)
                return unless evidence[field][index] == items[index]

                { tentative: true, field: field, index: index }
              end

              # A host-provided sequence replaces the local one, even when
              # empty. A personal sequence also needs its scoped receipt.
              def history_for(journal:, scope:, limit:, prior:, narrations:, **)
                return [[], nil] if limit.zero?
                return [[], nil] unless prior.nil? || scoped_fingerprints?(scope: scope, prior: prior)

                unless narrations.nil?
                  return [[], nil] if scope && prior.nil?

                  return [narrations.is_a?(Array) ? narrations.last(limit) : [], prior]
                end

                recent = journal.recent_dreams(scope: scope, limit: limit)
                latest = recent.last&.fetch(:fingerprints)
                return [[], prior] if prior && latest != prior

                [recent.map { |entry| entry[:narrative] }, latest]
              end

              def valid_scope?(scope:, **)
                scope.is_a?(Array) && scope.size == 2 && scope.all? { |id| id.is_a?(String) && id.valid_encoding? && !id.strip.empty? }
              end

              def scoped_fingerprints?(scope:, prior:, **)
                return false unless valid_scope?(scope: scope)
                return false unless prior.is_a?(Hash) && prior.size.between?(1, FIELDS.size)

                prior.all? do |field, digest|
                  FIELDS.include?(field) && digest.is_a?(String) && digest.bytesize == 64 && digest.ascii_only? && digest.match?(/\A[0-9a-f]{64}\z/)
                end
              end

              def changed_fields(previous:, fingerprints:, current:, **)
                FIELDS.select do |field|
                  # A prompt budget can omit a whole category that still exists.
                  next false if current.key?(field) && !fingerprints.key?(field)

                  previous[field] != fingerprints[field]
                end
              end

              def completed(result:, **)
                return {} unless result.is_a?(Hash) && !result[:error] && result[:meaningful] != false && result[:success] != false

                result[:status].nil? || result[:status].to_s == 'completed' ? result : {}
              end

              # Give each category a chance before adding a second observation.
              # Budget encoded JSON, retaining whole statements in any script.
              # Keep screened fields separate so a budget omission never
              # looks like a category removed from the authorized evidence.
              def pack(tick_results:, evidence:, source_occurrences: nil, **)
                current, sources = collect_with_sources(tick_results: tick_results, evidence: evidence, source_occurrences: source_occurrences)
                budget = settings[:narrator][:dream_prompt_bytes]
                if current.empty? || budget.nil?
                  return [current, { current: current, previous_narrations: [] }, retained_sources(current: current, sources: sources)]
                end

                data = { current: {}, previous_narrations: [] }
                current.values.map(&:length).max.times do |index|
                  current.each do |field, items|
                    next unless items[index]

                    values = (data[:current][field] ||= [])
                    values << items[index]
                    values.pop if json_dump(data).bytesize > budget
                    data[:current].delete(field) if values.empty?
                  end
                end
                [current, data, retained_sources(current: data[:current], sources: sources)]
              end

              def compose(data:, thought:, changes:, history:, budget:, **)
                if changes
                  data[:changed_since_last_dream] = changes
                  data.delete(:changed_since_last_dream) if budget && json_dump(data).bytesize > budget
                end
                data[:reflection] = thought if thought
                return json_dump(data.merge(previous_narrations: history)) if budget.nil?

                data.delete(:reflection) if json_dump(data).bytesize > budget
                history.reverse_each do |text|
                  data[:previous_narrations].unshift(text)
                  data[:previous_narrations].shift if json_dump(data).bytesize > budget
                end
                json_dump(data)
              end

              def generate(prompt:, history:, current:, capacity:, inquiry_bytes:, **)
                log.debug do
                  "action=dream_narration status=prepared fields=#{current.size} items=#{current.values.sum(&:size)} " \
                    "history_candidates=#{history.size} prompt_bytes=#{prompt.bytesize} retention=#{capacity} inquiry=#{!inquiry_bytes.nil?}"
                end
                if Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.available?
                  reply = Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.narrate(
                    dream_prompt: prompt, inquiry_bytes: inquiry_bytes
                  )
                  return screened_reply(text: reply, history: history, source: :llm) unless inquiry_bytes

                  text, proposal = inquiry_response(text: reply, requested_limit: inquiry_bytes)
                  result = screened_reply(text: text, history: history, source: :llm)
                  result[:inquiry] = proposal if result[:success] && proposal
                  log.debug { "action=dream_inquiry status=#{result[:inquiry] ? :proposed : :withheld}" }
                  return result
                end

                log.debug 'action=dream_narration source=mechanical reason=model_offline'
                text = fallback_text(current: current, history: history)
                return { success: true, narrative: text.freeze, source: :mechanical } if text

                { success: false, status: :skipped, reason: :repeated_dream }
              end

              # A provider can return ordinary prose even when a schema was
              # requested. Keep that prose without inferring a question from it.
              def inquiry_response(text:, requested_limit:, **)
                return [text, nil] unless text.is_a?(String) && serialized?(text: text)

                body = text.sub(/\A```(?:json)?\s*/i, '').sub(/\s*```\z/, '')
                value = json_load(body)
                return [nil, nil] unless value.is_a?(Hash)

                narrative = value[:narrative]
                return [nil, nil] unless narrative.is_a?(String) && !serialized?(text: narrative.strip)

                proposal = value.except(:narrative)
                return [narrative, nil] unless valid_inquiry?(inquiry: proposal)
                return [narrative, nil] if proposal.values.any? { |item| item.bytesize > requested_limit }

                [narrative, proposal.transform_values(&:freeze).freeze]
              rescue Legion::JSON::ParseError => e
                # The parser copies the offending input into its message.
                # Report the parse failure without retaining model text.
                safe = StandardError.new("dream inquiry parse failure (#{e.class.name})")
                handle_exception(safe, level: :warn, operation: :parse_dream_inquiry)
                [nil, nil]
              end

              def serialized?(text:, **)
                text.start_with?('{', '[', '"', '```') || %w[true false null].include?(text) ||
                  text.match?(/"(?:narrative|objective|question|countercheck)"\s*:/)
              end

              def screened_reply(text:, history:, source:, **)
                narrative = prose(text: text)
                return { success: false, status: :deferred, reason: :unusable_narration } unless narrative
                return { success: false, status: :skipped, reason: :repeated_dream } if repeat?(text: narrative, history: history)

                { success: true, narrative: narrative.freeze, source: source }
              end

              def prose(text:, **)
                screening = { max_bytes: settings[:narrator][:dream_narrative_bytes] }.compact
                return unless text.is_a?(String) && Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(text: text, **screening)

                text.strip if text.match?(/\p{L}/)
              end

              def fallback_text(current:, history:, **)
                question = current[:questions]&.first
                check = current[:next_checks]&.first
                anchor = current.values.first.first
                [[question, check].compact.join(' '), anchor].find do |text|
                  !text.empty? && prose(text: text) && !repeat?(text: text, history: history)
                end
              end

              def repeat?(text:, history:, **)
                current = repetition_key(text: text)
                history.any? { |last| repetition_key(text: last) == current }
              end

              # Reuse the signs, comparisons and units recognized in a delivered
              # question. Keep backtick literals verbatim in their original position.
              def repetition_key(text:, **)
                terms = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::INQUIRY_TERMS
                text.split(/(`[^`\r\n]+`)/).each_with_index.flat_map do |part, index|
                  index.odd? ? part : part.unicode_normalize(:nfkc).downcase(:fold).scan(terms)
                end
              end

              def words(text:, **)
                text.unicode_normalize(:nfkc).downcase(:fold).scan(/[\p{L}\p{M}\p{N}]+/)
              end
            end
          end
        end
      end
    end
  end
end
