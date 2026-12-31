# frozen_string_literal: true

require 'legion/extensions/agentic/language/language/version'
require 'legion/extensions/agentic/language/language/helpers/constants'
require 'legion/extensions/agentic/language/language/helpers/summarizer'
require 'legion/extensions/agentic/language/language/helpers/lexicon'
require 'legion/extensions/agentic/language/language/runners/language'
require 'legion/extensions/agentic/language/language/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module Language
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
