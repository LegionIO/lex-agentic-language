# frozen_string_literal: true

require 'legion/logging/helper'
require 'legion/extensions/agentic/language/version'
require 'legion/extensions/agentic/language/grammar'
require 'legion/extensions/agentic/language/conceptual_blending'
require 'legion/extensions/agentic/language/conceptual_metaphor'
require 'legion/extensions/agentic/language/language'
require 'legion/extensions/agentic/language/inner_speech'
require 'legion/extensions/agentic/language/narrator'
require 'legion/extensions/agentic/language/narrative_reasoning'
require 'legion/extensions/agentic/language/frame_semantics'
require 'legion/extensions/agentic/language/pragmatic_inference'
require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/partner_signals'

module Legion
  module Extensions
    module Agentic
      module Language
        extend Legion::Extensions::Core if Legion::Extensions.const_defined? :Core, false

        def self.transport_required?(**) = false
        def self.skills_required?(**) = false
        def self.remote_invocable?(**) = false
        def self.mcp_tools?(**) = false
        def self.mcp_tools_deferred?(**) = false
        def self.sticky_tools?(**) = false
      end
    end
  end
end
