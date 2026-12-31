# frozen_string_literal: true

require 'legion/extensions/agentic/language/narrator/version'
require 'legion/extensions/agentic/language/narrator/helpers/constants'
require 'legion/extensions/agentic/language/narrator/helpers/prose'
require 'legion/extensions/agentic/language/narrator/helpers/journal'
require 'legion/extensions/agentic/language/narrator/helpers/synthesizer'
require 'legion/extensions/agentic/language/narrator/helpers/llm_enhancer'
require 'legion/extensions/agentic/language/narrator/runners/narrator'
require 'legion/extensions/agentic/language/narrator/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module Narrator
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
