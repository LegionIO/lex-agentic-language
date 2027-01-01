# frozen_string_literal: true

require 'legion/extensions/agentic/language/frame_semantics/version'
require 'legion/extensions/agentic/language/frame_semantics/helpers/constants'
require 'legion/extensions/agentic/language/frame_semantics/helpers/frame'
require 'legion/extensions/agentic/language/frame_semantics/helpers/frame_instance'
require 'legion/extensions/agentic/language/frame_semantics/helpers/frame_engine'
require 'legion/extensions/agentic/language/frame_semantics/runners/frame_semantics'
require 'legion/extensions/agentic/language/frame_semantics/helpers/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module FrameSemantics
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
