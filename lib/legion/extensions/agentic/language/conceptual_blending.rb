# frozen_string_literal: true

require 'securerandom'
require 'legion/extensions/agentic/language/conceptual_blending/version'
require 'legion/extensions/agentic/language/conceptual_blending/helpers/constants'
require 'legion/extensions/agentic/language/conceptual_blending/helpers/mental_space'
require 'legion/extensions/agentic/language/conceptual_blending/helpers/blend'
require 'legion/extensions/agentic/language/conceptual_blending/helpers/blending_engine'
require 'legion/extensions/agentic/language/conceptual_blending/runners/conceptual_blending'

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualBlending
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
