# frozen_string_literal: true

require 'concurrent/atomic/atomic_reference'

module Legion
  module Extensions
    module Agentic
      module Language
        @dream_review = Concurrent::AtomicReference.new

        class << self
          attr_reader :dream_review
        end

        # Keep the host hooks local even during a lightweight boot before
        # discovery loads the complete extension.
        def self.remote_invocable?(**) = false
        def self.mcp_tools?(**) = false

        # Only the local host installs a handler. It owns the operation's
        # deadline, claim, evidence and final authorization to write.
        def self.bind_dream_review!(handler:, **)
          raise ArgumentError, 'expected a local dream handler' unless handler.nil? || handler.is_a?(Method) || handler.is_a?(Proc)

          # Each binding identifies one host lifetime, even when the same
          # callback is reinstalled after a restart.
          dream_review.set(handler && { handler: handler }.freeze)
          nil
        end

        def self.unbind_dream_review!(handler:, **)
          current = dream_review.get
          return false unless current && current[:handler].equal?(handler)

          dream_review.compare_and_set(current, nil)
        end

        def self.with_dream_review(**)
          current = dream_review.get
          return { success: false, status: :inactive } unless current

          active = -> { dream_review.get.equal?(current) }
          result = yield(current.fetch(:handler), active)
          return { success: false, status: :stale } unless active.call

          result
        end

        # Private review data and exception details never become job results.
        def self.dream_receipt(outcome:, task_id:, **)
          return { success: false, status: :failed } unless outcome.is_a?(Hash) && !outcome[:error]
          return { success: true, status: :reviewed } if outcome[:success] == true && outcome[:status] == :reviewed
          return { success: false, status: :failed } unless outcome[:success] == false

          status = outcome[:status]
          if status == :skipped && outcome[:reason] == :repeated_dream
            return { success: false, status: 'task.skipped', reason: :repeated_dream } if tracked_dream_review?(task_id: task_id)

            return { success: false, status: :deferred }
          end
          if %i[stale inactive].include?(status) && tracked_dream_review?(task_id: task_id)
            return { success: false, status: status == :inactive ? 'task.cancelled' : 'task.skipped', reason: status }
          end

          status = :failed unless %i[stale deferred expired inactive].include?(status)
          { success: false, status: status }
        end

        # The optional LegionIO host owns task status. A caller supplying
        # an ID outside its exact review keeps the standalone response.
        def self.tracked_dream_review?(task_id:, **)
          return false unless task_id && Legion.const_defined?(:Context, false)

          task = Legion::Context.current_task_context
          task && task[:task_id] == task_id && task[:runner_class] == Legion::Extensions::Agentic::Language::Runners::Dream.name &&
            task[:function].to_s == 'review'
        end

        # Inherit this hook. The runner builder lists directly defined
        # singleton methods as callable operations.
        module DreamRoutes
          def skip_routes(**) = [:review]
        end
      end
    end
  end
end
