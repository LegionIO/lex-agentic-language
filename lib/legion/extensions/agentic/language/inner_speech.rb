# frozen_string_literal: true

require 'legion/extensions/agentic/language/inner_speech/version'
require 'legion/extensions/agentic/language/inner_speech/helpers/constants'
require 'legion/extensions/agentic/language/inner_speech/helpers/utterance'
require 'legion/extensions/agentic/language/inner_speech/helpers/inner_voice'
require 'legion/extensions/agentic/language/inner_speech/helpers/speech_stream'
require 'legion/extensions/agentic/language/inner_speech/runners/inner_speech'
require 'legion/extensions/agentic/language/inner_speech/client'

module Legion
  module Extensions
    module Agentic
      module Language
        module InnerSpeech
          def self.remote_invocable?(**) = false
          def self.mcp_tools?(**) = false
        end
      end
    end
  end
end
