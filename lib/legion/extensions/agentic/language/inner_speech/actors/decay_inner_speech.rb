# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/language/settings'

module Legion
  module Extensions
    module Agentic
      module Language
        module InnerSpeech
          module Actor
            # DecayInnerSpeech ticks the inner voice stream on its configured schedule,
            # decaying the salience of all queued utterances.  Without this actor the
            # stream would grow indefinitely and old utterances would remain at full
            # salience, distorting urgency calculations.
            #
            # Delegates to Runners::InnerSpeech#update_inner_speech, which calls
            # InnerVoice#tick → SpeechStream#decay_all.
            class DecayInnerSpeech < Legion::Extensions::Actors::Every
              def time(**)
                options = Legion::Extensions::Agentic::Language.settings[:inner_speech]
                seconds = options[:decay_interval_seconds] if options.is_a?(Hash)
                unless seconds.is_a?(Numeric) && seconds.real? && seconds.finite? && seconds.positive?
                  log.warn 'action=schedule reason=invalid_decay_interval'
                  raise ArgumentError, 'inner_speech.decay_interval_seconds must be a positive finite number'
                end

                log.debug { "action=schedule runner=#{runner_function} interval_seconds=#{seconds}" }
                seconds
              end

              def runner_class
                Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech
              end

              def runner_function
                'update_inner_speech'
              end

              def run_now?
                false
              end

              def use_runner?
                false
              end

              def check_subtask?
                false
              end

              def generate_task?
                false
              end
            end
          end
        end
      end
    end
  end
end
