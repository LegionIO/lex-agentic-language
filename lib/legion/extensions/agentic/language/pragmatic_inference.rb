# frozen_string_literal: true

require 'legion/extensions/agentic/language/pragmatic_inference/version'
require 'legion/extensions/agentic/language/pragmatic_inference/helpers/constants'
require 'legion/extensions/agentic/language/pragmatic_inference/helpers/utterance'
require 'legion/extensions/agentic/language/pragmatic_inference/helpers/pragmatic_engine'
require 'legion/extensions/agentic/language/pragmatic_inference/runners/pragmatic_inference'

module Legion
  module Extensions
    module Agentic
      module Language
        module PragmaticInference
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
