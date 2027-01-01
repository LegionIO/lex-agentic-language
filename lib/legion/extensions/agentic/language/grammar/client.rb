# frozen_string_literal: true

require 'legion/extensions/agentic/language/grammar/helpers/constants'
require 'legion/extensions/agentic/language/grammar/helpers/construction'
require 'legion/extensions/agentic/language/grammar/helpers/construal'
require 'legion/extensions/agentic/language/grammar/helpers/grammar_engine'
require 'legion/extensions/agentic/language/grammar/runners/cognitive_grammar'

module Legion
  module Extensions
    module Agentic
      module Language
        module Grammar
          class Client
            attr_reader :engine

            include Legion::Extensions::Agentic::Language::Grammar::Runners::CognitiveGrammar

            def initialize(**)
              @engine = Legion::Extensions::Agentic::Language::Grammar::Helpers::GrammarEngine.new
            end
          end
        end
      end
    end
  end
end
