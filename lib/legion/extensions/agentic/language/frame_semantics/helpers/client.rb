# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        module FrameSemantics
          module Helpers
            class Client
              include Legion::Extensions::Agentic::Language::FrameSemantics::Runners::FrameSemantics
              include Legion::Logging::Helper

              def engine
                @engine ||= Legion::Extensions::Agentic::Language::FrameSemantics::Helpers::FrameEngine.new
              end
            end
          end
        end
      end
    end
  end
end
