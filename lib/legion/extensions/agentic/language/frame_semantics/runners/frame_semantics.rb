# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module FrameSemantics
          module Runners
            module FrameSemantics
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def create_semantic_frame(name:, domain:, **)
                frame = engine.create_frame(name: name, domain: domain)
                log.debug("[frame_semantics] created frame name=#{name} domain=#{domain} id=#{frame.id[0..7]}")
                { frame_id: frame.id, name: frame.name, domain: frame.domain, created: true }
              end

              def define_frame_slot(frame_id:, name:, slot_type: :core, required: true, **)
                frame = engine.define_slot(frame_id: frame_id, name: name, slot_type: slot_type, required: required)
                if frame
                  log.debug("[frame_semantics] defined slot #{name} on frame #{frame_id[0..7]}")
                  { defined: true, frame_id: frame_id, slot_name: name, slot_type: slot_type }
                else
                  log.debug 'action=define_frame_slot status=skipped reason=frame_not_found'
                  { defined: false, reason: :frame_not_found }
                end
              end

              def fill_frame_slot(frame_id:, slot_name:, filler:, **)
                result = engine.fill_slot(frame_id: frame_id, slot_name: slot_name, filler: filler)
                if result
                  log.debug("[frame_semantics] filled slot #{slot_name} on frame #{frame_id[0..7]}")
                  { filled: true, frame_id: frame_id, slot_name: slot_name, filler: filler }
                else
                  log.debug 'action=fill_frame_slot status=skipped reason=slot_or_frame_not_found'
                  { filled: false, reason: :slot_or_frame_not_found }
                end
              end

              def instantiate_semantic_frame(frame_id:, context:, confidence: 0.7, **)
                instance = engine.instantiate_frame(frame_id: frame_id, context: context, confidence: confidence)
                if instance
                  log.debug("[frame_semantics] instantiated frame #{frame_id[0..7]} instance=#{instance.id[0..7]}")
                  { instantiated: true, instance_id: instance.id, frame_id: frame_id,
                    filled_count: instance.filled_count }
                else
                  log.debug 'action=instantiate_semantic_frame status=skipped reason=frame_not_found'
                  { instantiated: false, reason: :frame_not_found }
                end
              end

              def add_frame_relation(frame_id:, relation:, target_frame_id:, **)
                result = engine.add_frame_relation(frame_id: frame_id, relation: relation,
                                                   target_frame_id: target_frame_id)
                if result
                  log.debug("[frame_semantics] added relation #{relation} #{frame_id[0..7]}->#{target_frame_id[0..7]}")
                  { added: true, frame_id: frame_id, relation: relation, target_frame_id: target_frame_id }
                else
                  log.debug 'action=add_frame_relation status=skipped reason=invalid_frame_or_relation'
                  { added: false, reason: :invalid_frame_or_relation }
                end
              end

              def activate_semantic_frame(frame_id:, **)
                result = engine.activate_frame(frame_id: frame_id)
                if result
                  log.debug("[frame_semantics] activated frame #{frame_id[0..7]}")
                  { activated: true, frame_id: frame_id }
                else
                  log.debug 'action=activate_semantic_frame status=skipped reason=frame_not_found'
                  { activated: false, reason: :frame_not_found }
                end
              end

              def active_frames_report(**)
                frames = engine.active_frames
                log.debug("[frame_semantics] active_frames count=#{frames.size}")
                { frames: frames.map(&:to_h), count: frames.size }
              end

              def related_frames_report(frame_id:, **)
                frames = engine.related_frames(frame_id: frame_id)
                log.debug("[frame_semantics] related_frames frame=#{frame_id[0..7]} count=#{frames.size}")
                { frames: frames.map(&:to_h), count: frames.size }
              end

              def complete_frames_report(**)
                frames = engine.complete_frames
                log.debug("[frame_semantics] complete_frames count=#{frames.size}")
                { frames: frames.map(&:to_h), count: frames.size }
              end

              def update_frame_semantics(**)
                engine.decay_all
                engine.prune_inactive
                log.debug('[frame_semantics] decay_all + prune_inactive complete')
                { updated: true, stats: engine.to_h }
              end

              def frame_semantics_stats(**)
                stats = engine.to_h
                log.debug { "action=frame_semantics_stats frames=#{stats[:frame_count]} active=#{stats[:active_count]} instances=#{stats[:instance_count]}" }
                stats
              end

              private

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
