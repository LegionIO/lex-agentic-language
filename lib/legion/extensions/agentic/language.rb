# frozen_string_literal: true

require 'legion/logging/helper'
require_relative 'language/version'
require_relative 'language/grammar'
require_relative 'language/conceptual_blending'
require_relative 'language/conceptual_metaphor'
require_relative 'language/language'
require_relative 'language/inner_speech'
require_relative 'language/narrator'
require_relative 'language/narrative_reasoning'
require_relative 'language/frame_semantics'
require_relative 'language/pragmatic_inference'
require 'legion/extensions/agentic/language/settings'
require 'legion/extensions/agentic/language/partner_signals'

module Legion
  module Extensions
    module Agentic
      module Language
        extend Legion::Extensions::Core if Legion::Extensions.const_defined? :Core, false

        def self.transport_required? = false
        def self.skills_required? = false
        def self.remote_invocable? = false
        def self.mcp_tools? = false
        def self.mcp_tools_deferred? = false
        def self.sticky_tools? = false

        # Sub-modules are required here as extensions are consolidated.
      end
    end
  end
end
