# frozen_string_literal: true

require 'legion/extensions/agentic/language/grammar/version'
require 'legion/extensions/agentic/language/grammar/helpers/constants'
require 'legion/extensions/agentic/language/grammar/helpers/construction'
require 'legion/extensions/agentic/language/grammar/helpers/construal'
require 'legion/extensions/agentic/language/grammar/helpers/grammar_engine'
require 'legion/extensions/agentic/language/grammar/runners/cognitive_grammar'
require 'legion/extensions/agentic/language/grammar/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module Grammar
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
