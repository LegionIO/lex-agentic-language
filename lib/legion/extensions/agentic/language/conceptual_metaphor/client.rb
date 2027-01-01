# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualMetaphor
          class Client
            include Legion::Extensions::Agentic::Language::ConceptualMetaphor::Runners::ConceptualMetaphor

            def initialize(engine: nil, **)
              @engine = engine || Legion::Extensions::Agentic::Language::ConceptualMetaphor::Helpers::MetaphorEngine.new
            end
          end
        end
      end
    end
  end
end
