# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        module InnerSpeech
          class Client
            include Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech

            def initialize(voice: nil, **)
              @voice = voice || Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new
            end
          end
        end
      end
    end
  end
end
