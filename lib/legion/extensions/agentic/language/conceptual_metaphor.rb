# frozen_string_literal: true

require 'legion/extensions/agentic/language/conceptual_metaphor/version'
require 'legion/extensions/agentic/language/conceptual_metaphor/helpers/constants'
require 'legion/extensions/agentic/language/conceptual_metaphor/helpers/metaphor'
require 'legion/extensions/agentic/language/conceptual_metaphor/helpers/metaphor_engine'
require 'legion/extensions/agentic/language/conceptual_metaphor/runners/conceptual_metaphor'
require 'legion/extensions/agentic/language/conceptual_metaphor/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualMetaphor
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
