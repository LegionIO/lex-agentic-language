# frozen_string_literal: true

require 'digest/sha2'
require 'legion/json'
require 'legion/json/helper'
require 'legion/settings/helper'
require 'legion/extensions/agentic/defense/epistemic_vigilance'
require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/narrator/helpers/constants'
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

            FIELDS = %i[observations open_goals questions outcomes conflicts next_checks memories preferences].freeze

            class << self
              def collect(tick_results:, evidence:, **)
                limits = settings[:narrator]
                validate!(limits: limits)
                agenda = completed(result: tick_results[:agenda_formation])
                conflict = completed(result: tick_results[:contradiction_resolution])
                questions = Array(agenda[:agenda]).grep(Hash).filter_map { |row| row[:summary] || row[:question] || row[:topic] }
                conflicts = Array(conflict[:conflicts]).grep(Hash).filter_map { |row| row[:description] }
                data = { questions: questions, conflicts: conflicts }.merge(evidence)
                FIELDS.each_with_object({}) do |key, result|
                  items = Array(data[key]).lazy.filter_map do |text|
                    next unless text.is_a?(String) && Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_text?(
                      text: text, max_bytes: limits[:dream_item_bytes]
                    )

                    text.strip if text.match?(/\p{L}/)
                  end.uniq.take(limits[:dream_item_limit]).to_a
                  result[key] = items unless items.empty?
                end
              end

              def narrate(tick_results:, evidence:, journal:, scope:, **)
                current = collect(tick_results: tick_results, evidence: evidence)
                return { status: :skipped, reason: :no_dream_content } if current.empty?

                limits = settings[:narrator]
                recent = journal.recent_dreams(scope: scope, limit: limits[:dream_history_limit])
                history = recent.filter_map { |entry| prose(text: entry[:narrative], limits: limits) }
                reflection = completed(result: tick_results[:dream_reflection])
                thought = prose(text: reflection[:reflection] || reflection[:insight], limits: limits) unless reflection[:source] == :mechanical
                data = pack(current: current, budget: limits[:dream_prompt_bytes])
                return { status: :skipped, reason: :dream_budget } if data[:current].empty?

                fingerprints = data[:current].transform_values { |items| Digest::SHA256.hexdigest(json_dump(items)) }
                prompt = compose(data: data, thought: thought, recent: recent.last, fingerprints: fingerprints, history: history,
                                 budget: limits[:dream_prompt_bytes])
                text = generate(prompt: prompt, history: history, limits: limits)
                fallback = fallback_text(current: data[:current], history: history, limits: limits) unless text
                return { status: :skipped, reason: :repeated_dream } unless text || fallback

                entry = { timestamp: Time.now.utc, mood: :reflective, sections: { dream: data[:current].keys },
                          narrative: (text || fallback).freeze, source: text ? :llm : :mechanical }
                # The host commits only after rechecking the owner and evidence.
                record = -> { journal.append(entry.merge(dream_scope: scope, fingerprints: fingerprints)) }
                block_given? ? yield(record) : record.call
                entry
              end

              private

              def validate!(limits:, **)
                raise ArgumentError, 'narrator must be a hash' unless limits.is_a?(Hash)

                history = limits[:dream_history_limit]
                capacity = Legion::Extensions::Agentic::Language::Narrator::Helpers::Constants::MAX_JOURNAL_SIZE
                raise ArgumentError, "dream_history_limit must be in 0..#{capacity}" unless history.is_a?(Integer) && history.between?(0, capacity)

                %i[dream_item_limit dream_item_bytes dream_narrative_bytes dream_prompt_bytes].each do |key|
                  raise ArgumentError, "#{key} must be a positive integer" unless limits[key].is_a?(Integer) && limits[key].positive?
                end
              end

              def completed(result:, **)
                return {} unless result.is_a?(Hash) && !result[:error] && result[:meaningful] != false && result[:success] != false

                result[:status].nil? || result[:status].to_s == 'completed' ? result : {}
              end

              # Give each category a chance before adding a second observation.
              # Budget encoded JSON, retaining whole statements in any script.
              def pack(current:, budget:, **)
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
                data
              end

              def compose(data:, thought:, recent:, fingerprints:, history:, budget:, **)
                if recent
                  data[:changed_since_last_dream] = fingerprints.keys.reject { |key| recent[:fingerprints][key] == fingerprints[key] }
                  data.delete(:changed_since_last_dream) if json_dump(data).bytesize > budget
                end
                data[:reflection] = thought if thought
                data.delete(:reflection) if json_dump(data).bytesize > budget
                history.reverse_each do |text|
                  data[:previous_narrations].unshift(text)
                  data[:previous_narrations].shift if json_dump(data).bytesize > budget
                end
                json_dump(data)
              end

              def generate(prompt:, history:, limits:, **)
                return unless Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.available?

                reply = Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer.narrate(dream_prompt: prompt)
                text = prose(text: reply, limits: limits)
                text if text && !repeat?(text: text, history: history)
              end

              def prose(text:, limits:, **)
                return unless text.is_a?(String) && Legion::Extensions::Agentic::Defense::EpistemicVigilance.eligible_result?(
                  text: text, max_bytes: limits[:dream_narrative_bytes]
                )

                text.strip if text.match?(/\p{L}/)
              end

              def fallback_text(current:, history:, limits:, **)
                question = current[:questions]&.first
                check = current[:next_checks]&.first
                anchor = current.values.first.first
                [[question, check].compact.join(' '), anchor].find do |text|
                  !text.empty? && prose(text: text, limits: limits) && !repeat?(text: text, history: history)
                end
              end

              def repeat?(text:, history:, **)
                words = text.unicode_normalize(:nfkc).downcase(:fold).scan(/[\p{L}\p{M}\p{N}]+/)
                history.any? { |last| last.unicode_normalize(:nfkc).downcase(:fold).scan(/[\p{L}\p{M}\p{N}]+/) == words }
              end
            end
          end
        end
      end
    end
  end
end
