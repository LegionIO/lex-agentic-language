# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module PragmaticInference
          module Runners
            module PragmaticInference
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def analyze_utterance(content:, speaker:, speech_act:, literal_meaning: nil,
                                    domain: nil, maxim_scores: {}, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                unless Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants.valid_speech_act?(speech_act)
                  log.debug 'action=analyze_utterance status=skipped reason=invalid_speech_act'
                  return { success: false, error: :invalid_speech_act }
                end

                utterance = engine.analyze_utterance(
                  content:         content,
                  speaker:         speaker,
                  speech_act:      speech_act,
                  literal_meaning: literal_meaning,
                  domain:          domain,
                  maxim_scores:    maxim_scores
                )

                log.debug "[pragmatic_inference] analyzed utterance id=#{utterance.id[0..7]} " \
                          "speaker_bytes=#{speaker.to_s.bytesize} speech_act=#{speech_act} " \
                          "compliance=#{utterance.overall_compliance.round(2)}"

                { success: true, utterance_id: utterance.id, overall_compliance: utterance.overall_compliance,
                  violated_maxims: utterance.violated_maxims }
              end

              def detect_maxim_violations(utterance_id:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                if utterance_id.to_s.length < 3
                  log.debug 'action=detect_maxim_violations status=skipped reason=invalid_utterance_id'
                  return { success: false, error: :invalid_utterance_id }
                end

                violations = engine.detect_violations(utterance_id: utterance_id)

                log.debug "[pragmatic_inference] violations detected id=#{utterance_id[0..7]} count=#{violations.size}"

                { success: true, utterance_id: utterance_id, violations: violations, violation_count: violations.size }
              end

              def generate_pragmatic_implicature(utterance_id:, inferred_meaning:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                if utterance_id.to_s.length < 3
                  log.debug 'action=generate_pragmatic_implicature status=skipped reason=invalid_utterance_id'
                  return { success: false, error: :invalid_utterance_id }
                end
                if inferred_meaning.to_s.length < 3
                  log.debug 'action=generate_pragmatic_implicature status=skipped reason=invalid_inferred_meaning'
                  return { success: false, error: :invalid_inferred_meaning }
                end

                result = engine.generate_implicature(utterance_id: utterance_id, inferred_meaning: inferred_meaning)

                if result
                  log.debug "[pragmatic_inference] implicature added id=#{utterance_id[0..7]}"
                  { success: true, utterance_id: utterance_id, inferred_meaning: result }
                else
                  log.debug "[pragmatic_inference] implicature failed: utterance not found id=#{utterance_id[0..7]}"
                  { success: false, error: :utterance_not_found }
                end
              end

              def speaker_pragmatic_profile(speaker:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                if speaker.to_s.length < 3
                  log.debug 'action=speaker_pragmatic_profile status=skipped reason=invalid_speaker'
                  return { success: false, error: :invalid_speaker }
                end

                profile = engine.speaker_profile(speaker: speaker)

                log.debug "[pragmatic_inference] speaker profile speaker_bytes=#{speaker.to_s.bytesize} " \
                          "utterances=#{profile[:utterance_count]}"

                { success: true, **profile }
              end

              def utterances_by_speech_act(speech_act:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                unless Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants.valid_speech_act?(speech_act)
                  log.debug 'action=utterances_by_speech_act status=skipped reason=invalid_speech_act'
                  return { success: false, error: :invalid_speech_act }
                end

                utterances = engine.by_speech_act(speech_act: speech_act)

                log.debug "[pragmatic_inference] by_speech_act act=#{speech_act} count=#{utterances.size}"

                { success: true, speech_act: speech_act, utterances: utterances.map(&:to_h), count: utterances.size }
              end

              def utterances_by_speaker(speaker:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                if speaker.to_s.length < 3
                  log.debug 'action=utterances_by_speaker status=skipped reason=invalid_speaker'
                  return { success: false, error: :invalid_speaker }
                end

                utterances = engine.by_speaker(speaker: speaker)

                log.debug "[pragmatic_inference] by_speaker speaker=#{speaker} count=#{utterances.size}"

                { success: true, speaker: speaker, utterances: utterances.map(&:to_h), count: utterances.size }
              end

              def most_violated_maxim(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                maxim = engine.most_violated_maxim

                log.debug "[pragmatic_inference] most violated maxim=#{maxim.inspect}"

                { success: true, maxim: maxim,
                  description: maxim ? Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::MAXIM_DESCRIPTIONS[maxim] : nil }
              end

              def overall_cooperative_compliance(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                cooperation = engine.overall_cooperation
                total = engine.count

                log.debug "[pragmatic_inference] cooperation=#{cooperation.round(2)} total=#{total}"

                { success: true, cooperation: cooperation, utterance_count: total }
              end

              def update_pragmatic_inference(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                engine.decay_all

                log.debug "[pragmatic_inference] decay applied to #{engine.count} utterances"

                { success: true, decayed_count: engine.count,
                  decay_rate: Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::Constants::DECAY_RATE }
              end

              def pragmatic_inference_stats(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::PragmaticInference::Helpers::PragmaticEngine.new)
                stats = engine.to_h

                log.debug "[pragmatic_inference] stats: utterances=#{stats[:utterance_count]} " \
                          "cooperation=#{stats[:overall_cooperation]}"

                { success: true, **stats }
              end
            end
          end
        end
      end
    end
  end
end
