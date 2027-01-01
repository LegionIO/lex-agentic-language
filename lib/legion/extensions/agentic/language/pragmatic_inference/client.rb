# frozen_string_literal: true

require 'legion/extensions/agentic/language/pragmatic_inference/helpers/constants'
require 'legion/extensions/agentic/language/pragmatic_inference/helpers/utterance'
require 'legion/extensions/agentic/language/pragmatic_inference/helpers/pragmatic_engine'
require 'legion/extensions/agentic/language/pragmatic_inference/runners/pragmatic_inference'

module Legion
  module Extensions
    module Agentic
      module Language
        module PragmaticInference
          class Client
            attr_reader :engine

            include Legion::Extensions::Agentic::Language::PragmaticInference::Runners::PragmaticInference

            def initialize(**)
              @engine = Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new
            end
          end
        end
      end
    end
  end
end
