# frozen_string_literal: true

require 'legion/extensions/agentic/language/dream_review'
require 'legion/logging/helper'
require 'legion/extensions/definitions' if Gem.loaded_specs.key?('legionio')

module Legion
  module Extensions
    module Agentic
      module Language
        module Runners
          module Dream
            include Legion::Logging::Helper
            extend self
            extend Legion::Extensions::Agentic::Language::DreamRoutes

            # A standalone host may load the runner before LEX discovery.
            if Legion::Extensions.const_defined?(:Definitions, false)
              extend Legion::Extensions::Definitions

              definition :review,
                         desc:             'Review one reserved local dream operation.',
                         remote_invocable: false,
                         mcp_exposed:      false,
                         inputs:           { operation_id: { type: :string, required: true } },
                         outputs:          { success: { type: :boolean }, status: { type: :symbol } }
            end

            def review(operation_id:, **metadata)
              unless operation_id.is_a?(String) && operation_id.bytesize == 64 && operation_id.ascii_only? && operation_id.match?(/\A[0-9a-f]{64}\z/)
                log.warn 'action=dream_review status=stale reason=invalid_operation_id'
                return { success: false, status: :stale }
              end

              task = metadata[:task_id]
              unless task.nil? || (task.is_a?(Integer) && task.positive?)
                log.warn 'action=dream_review status=stale reason=invalid_task_id'
                return { success: false, status: :stale }
              end

              args = { operation_id: operation_id.dup.freeze, task_id: task }.compact
              result = Legion::Extensions::Agentic::Language.with_dream_review do |handler, active|
                outcome = handler.call(**args) do |narrator:, context:, selection:, commit:|
                  next { success: false, status: :stale } unless active.call

                  narration = narrator.call(state: nil, signals: [], prior_results: selection, **context)
                  next { success: false, status: :stale } unless active.call

                  commit.call(narration: narration)
                end
                receipt(outcome: outcome)
              end
              case result[:status]
              when :reviewed then log.info('action=dream_review status=reviewed', task_id: task)
              when :failed then log.warn('action=dream_review status=failed', task_id: task)
              else log.debug("action=dream_review status=#{result[:status]}", task_id: task)
              end
              result
            end

            private

            # Private review data and exception details never become job results.
            def receipt(outcome:, **)
              return { success: false, status: :failed } unless outcome.is_a?(Hash)
              return { success: true, status: :reviewed } if outcome[:success] == true && outcome[:status] == :reviewed && !outcome[:error]

              status = outcome[:status]
              status = :failed unless outcome[:success] == false && %i[stale deferred expired inactive].include?(status)
              { success: false, status: status }
            end
          end
        end
      end
    end
  end
end
