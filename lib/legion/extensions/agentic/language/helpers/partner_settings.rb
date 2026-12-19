# frozen_string_literal: true

require 'legion/settings'
require 'legion/settings/helper'
require 'legion/settings/deep_merge'
require 'legion/extensions/agentic/language/settings'

module Legion
  module Extensions
    module Agentic
      module Language
        module Helpers
          module PartnerSettings
            extend Legion::Settings::Helper

            # Standalone readers can run before the host merges extension defaults.
            # A turn uses one immutable policy from extraction through review.
            def self.current(**)
              defaults = Legion::Extensions::Agentic::Language.default_settings
              configured = settings
              raise ArgumentError, 'language settings must be a hash' unless configured.is_a?(Hash)

              policy = Legion::Settings::DeepMerge.merge_defaults(defaults: defaults, settings: configured)[:partner]
              raise ArgumentError, 'partner must be a hash' unless policy.is_a?(Hash)

              defaults[:partner].to_h do |key, boundary|
                value = policy[key]
                if boundary.is_a?(Array)
                  value = words(key: key, value: value, required: boundary)
                elsif boundary.is_a?(Float)
                  unless (value.is_a?(Float) || value.is_a?(Integer)) && value.finite? && value.between?(boundary, 1.0)
                    raise ArgumentError, "partner.#{key} must be a fraction from #{boundary} to 1"
                  end
                else
                  range = bounds(key: key, boundary: boundary)
                  raise ArgumentError, "partner.#{key} must be an integer in #{range}" unless value.is_a?(Integer) && range.cover?(value)
                end
                [key, value]
              end.freeze
            end

            # Counts and byte budgets can only narrow. Confidence and grounding
            # requirements can only get stricter. Match strength has four ranks.
            def self.bounds(key:, boundary:, **)
              case key
              when :min_match_strength then boundary..4
              when :min_evidence_words, :min_restatement_terms then boundary..64
              when :max_prior, :max_cues, :max_previous_response_bytes, :max_reply_bytes, :max_continuation_references then 0..boundary
              else 1..boundary
              end
            end

            def self.words(key:, value:, required:, **)
              return required.freeze if value == required

              raise ArgumentError, "partner.#{key} must be an array of at most 512 words" unless value.is_a?(Array) && value.size <= 512

              normalized = value.map do |word|
                unless word.is_a?(String) && word.bytesize.between?(1, 64) && [Encoding::UTF_8, Encoding::US_ASCII].include?(word.encoding) &&
                       word.valid_encoding? && word.match?(/\A[\p{L}\p{N}\p{M}]+\z/)
                  raise ArgumentError, "partner.#{key} must contain single words of at most 64 bytes"
                end

                word.unicode_normalize(:nfkc).downcase(:fold).freeze
              end
              (required | normalized).freeze
            end

            private_class_method :bounds, :words
          end
        end
      end
    end
  end
end
