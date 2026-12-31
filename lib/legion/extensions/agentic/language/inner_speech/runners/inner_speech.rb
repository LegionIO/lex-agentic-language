# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module InnerSpeech
          module Runners
            module InnerSpeech
              include Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def inner_speak(content:, mode: :narrating, topic: :general, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                utterance = voice.speak(content: content, mode: mode, topic: topic)
                unless utterance
                  log.warn 'action=inner_speak status=skipped reason=stream_full'
                  return { success: false, reason: :stream_full }
                end

                log.debug { "action=inner_speak status=added mode=#{utterance.mode} voice=#{utterance.voice}" }
                { success: true, utterance_id: utterance.id, mode: utterance.mode }
              end

              def inner_plan(content:, topic: :general, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                utterance = voice.plan(content: content, topic: topic)
                unless utterance
                  log.warn 'action=inner_plan status=skipped reason=stream_full'
                  return { success: false, reason: :stream_full }
                end

                log.debug { "action=inner_plan status=added voice=#{utterance.voice}" }
                { success: true, utterance_id: utterance.id }
              end

              def inner_question(content:, topic: :general, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                utterance = voice.question(content: content, topic: topic)
                unless utterance
                  log.warn 'action=inner_question status=skipped reason=stream_full'
                  return { success: false, reason: :stream_full }
                end

                log.debug { "action=inner_question status=added voice=#{utterance.voice}" }
                { success: true, utterance_id: utterance.id }
              end

              def inner_debate(content_a:, content_b:, topic: :general, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                results = voice.debate(content_a: content_a, content_b: content_b, topic: topic)
                if results.size == 2
                  log.debug 'action=inner_debate status=complete added=2'
                else
                  log.warn "action=inner_debate reason=stream_full added=#{results.size} requested=2"
                end
                { success: true, utterances: results.map(&:id), count: results.size }
              end

              def switch_inner_voice(voice_type:, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                result = voice.switch_voice(voice: voice_type)
                unless result
                  log.warn 'action=switch_inner_voice status=skipped reason=invalid_voice'
                  return { success: false, reason: :invalid_voice }
                end

                log.info { "action=switch_inner_voice active_voice=#{result}" }
                { success: true, active_voice: result }
              end

              def inner_interrupt(content:, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                utterance = voice.interrupt(content: content)
                unless utterance
                  log.warn 'action=inner_interrupt status=skipped reason=stream_full'
                  return { success: false, reason: :stream_full }
                end

                log.debug { "action=inner_interrupt status=added urgency=#{utterance.urgency_label}" }
                { success: true, utterance_id: utterance.id }
              end

              def break_inner_rumination(redirect_topic: :general, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                result = voice.break_rumination(redirect_topic: redirect_topic)
                log.debug { "action=break_inner_rumination redirect_attempted=#{result}" }
                { success: true, rumination_broken: result }
              end

              def recent_inner_speech(count: 5, **)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                speech = voice.recent_speech(count: count)
                log.debug { "action=recent_inner_speech returned=#{speech.size}" }
                { success: true, utterances: speech, count: speech.size }
              end

              def inner_narrative(**)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                narrative = voice.narrative
                condensed = voice.condensed_narrative
                log.debug { "action=inner_narrative narrative_bytes=#{narrative.bytesize} condensed_bytes=#{condensed.bytesize}" }
                { success: true, narrative: narrative, condensed: condensed }
              end

              def update_inner_speech(**)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                result = voice.tick
                log.info do
                  "action=update_inner_speech stream_size=#{result[:size]} salient=#{result[:salient_count]} " \
                    "urgent=#{result[:urgent_count]} ruminating=#{result[:ruminating]}"
                end
                { success: true }.merge(result)
              end

              def inner_speech_stats(**)
                voice = (@voice ||= Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new)
                stats = voice.to_h
                log.debug do
                  "action=inner_speech_stats stream_size=#{stats[:stream_size]} total=#{stats[:total_utterances]} " \
                    "history_size=#{stats[:history_size]}"
                end
                { success: true }.merge(stats)
              end
            end
          end
        end
      end
    end
  end
end
