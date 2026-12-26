# frozen_string_literal: true

require 'legion/extensions/agentic/language/dream_review'
require 'legion/logging'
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
                         outputs:          { success: { type: :boolean }, status: { type: %i[symbol string] }, reason: { type: :symbol } }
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
              outcome = Legion::Extensions::Agentic::Language.with_dream_review do |handler, active|
                handler.call(**args) do |narrator:, context:, selection:, commit:|
                  next { success: false, status: :stale } unless active.call

                  narration = narrator.call(state: nil, signals: [], prior_results: selection, **context)
                  next { success: false, status: :stale } unless active.call

                  commit.call(narration: narration)
                end
              end
              result = receipt(outcome: outcome, task_id: task)
              case result[:status]
              when :reviewed then log.info('action=dream_review status=reviewed', task_id: task)
              when :failed then log.warn('action=dream_review status=failed', task_id: task)
              when 'task.skipped', 'task.cancelled' then log.debug("action=dream_review status=#{result[:status]} reason=#{result[:reason]}", task_id: task)
              else log.debug("action=dream_review status=#{result[:status]}", task_id: task)
              end
              result
            end

            private

            # Private review data and exception details never become job results.
            def receipt(outcome:, task_id:, **)
              return { success: false, status: :failed } unless outcome.is_a?(Hash) && !outcome[:error]
              return { success: true, status: :reviewed } if outcome[:success] == true && outcome[:status] == :reviewed
              return { success: false, status: :failed } unless outcome[:success] == false

              status = outcome[:status]
              if status == :skipped && outcome[:reason] == :repeated_dream
                return { success: false, status: 'task.skipped', reason: :repeated_dream } if tracked?(task_id: task_id)

                return { success: false, status: :deferred }
              end
              if %i[stale inactive].include?(status) && tracked?(task_id: task_id)
                return { success: false, status: status == :inactive ? 'task.cancelled' : 'task.skipped', reason: status }
              end

              status = :failed unless %i[stale deferred expired inactive].include?(status)
              { success: false, status: status }
            end

            # The optional LegionIO host owns task status. A caller supplying
            # an ID outside its exact review keeps the standalone response.
            def tracked?(task_id:, **)
              return false unless task_id && Legion.const_defined?(:Context, false)

              task = Legion::Context.current_task_context
              task && task[:task_id] == task_id && task[:runner_class] == Legion::Extensions::Agentic::Language::Runners::Dream.name &&
                task[:function].to_s == 'review'
            end
          end
        end
      end
    end
  end
end
