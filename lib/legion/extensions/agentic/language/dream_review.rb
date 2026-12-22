# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        @dream_review_lock = Mutex.new

        # Keep the host hooks local even during a lightweight boot before
        # discovery loads the complete extension.
        def self.remote_invocable?(**) = false
        def self.mcp_tools?(**) = false

        # Only the local host installs a handler. It owns the operation's
        # deadline, claim, evidence and final authorization to write.
        def self.bind_dream_review!(handler:, **)
          raise ArgumentError, 'expected a local dream handler' unless handler.nil? || handler.is_a?(Method) || handler.is_a?(Proc)

          @dream_review_lock.synchronize { @dream_review = handler && { handler: handler }.freeze }
          nil
        end

        def self.with_dream_review(**)
          current = @dream_review_lock.synchronize { @dream_review }
          return { success: false, status: :inactive } unless current

          # Never hold the lifecycle lock during inference. A restarted host
          # cannot acknowledge the old operation, even with the same handler.
          result = yield(current.fetch(:handler))
          return { success: false, status: :stale } unless @dream_review_lock.synchronize { @dream_review.equal?(current) }

          result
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
