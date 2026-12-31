# frozen_string_literal: true

require 'legion/extensions/agentic/language/narrative_reasoning/version'
require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative_event'
require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative'
require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative_engine'
require 'legion/extensions/agentic/language/narrative_reasoning/runners/narrative_reasoning'

module Legion
  module Extensions
    module Agentic
      module Language
        module NarrativeReasoning
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
