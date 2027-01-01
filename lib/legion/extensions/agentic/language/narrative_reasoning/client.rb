# frozen_string_literal: true

require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative_event'
require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative'
require 'legion/extensions/agentic/language/narrative_reasoning/helpers/narrative_engine'
require 'legion/extensions/agentic/language/narrative_reasoning/runners/narrative_reasoning'

module Legion
  module Extensions
    module Agentic
      module Language
        module NarrativeReasoning
          class Client
            attr_reader :narrative_engine

            include Legion::Extensions::Agentic::Language::NarrativeReasoning::Runners::NarrativeReasoning

            def initialize(**)
              @narrative_engine = Legion::Extensions::Agentic::Language::NarrativeReasoning::Helpers::NarrativeEngine.new
            end
          end
        end
      end
    end
  end
end
