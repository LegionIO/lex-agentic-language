# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Language
        module ConceptualBlending
          module Runners
            module ConceptualBlending
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def create_mental_space(name:, domain:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] create_space: name_bytes=#{name.to_s.bytesize} domain_bytes=#{domain.to_s.bytesize}"
                space = engine.create_space(name: name, domain: domain)
                { success: true, space: space.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_mental_space)
                { success: false, error: e.message }
              end

              def add_space_element(space_id:, name:, properties: {}, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] add_element: space=#{space_id} name_bytes=#{name.to_s.bytesize}"
                engine.add_element_to_space(space_id: space_id, name: name, properties: properties)
                { success: true, space_id: space_id, element: name }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :add_space_element)
                { success: false, error: e.message }
              end

              def add_space_relation(space_id:, from:, to:, type:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] add_relation: space=#{space_id} #{from}->#{to} type=#{type}"
                engine.add_relation_to_space(space_id: space_id, from: from, to: to, type: type)
                { success: true, space_id: space_id, relation: { from: from, to: to, type: type } }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :add_space_relation)
                { success: false, error: e.message }
              end

              def create_blend(space_a_id:, space_b_id:, blend_type: :double_scope, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] blend: a=#{space_a_id} b=#{space_b_id} type=#{blend_type}"
                blend = engine.blend(space_a_id: space_a_id, space_b_id: space_b_id, blend_type: blend_type)
                return { success: false, reason: :invalid_blend_type } unless blend

                { success: true, blend: blend.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :create_blend)
                { success: false, error: e.message }
              end

              def elaborate_blend(blend_id:, emergent_property:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] elaborate: blend=#{blend_id} property_bytes=#{emergent_property.to_s.bytesize}"
                blend = engine.elaborate_blend(blend_id: blend_id, emergent_property: emergent_property)
                { success: true, blend: blend.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :elaborate_blend)
                { success: false, error: e.message }
              end

              def compress_blend(blend_id:, removed_element:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] compress: blend=#{blend_id} remove_bytes=#{removed_element.to_s.bytesize}"
                blend = engine.compress_blend(blend_id: blend_id, removed_element: removed_element)
                { success: true, blend: blend.to_h }
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :compress_blend)
                { success: false, error: e.message }
              end

              def best_blends(limit: 5, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] best_blends: limit=#{limit}"
                blends = engine.best_blends(limit: limit)
                { success: true, blends: blends.map(&:to_h), count: blends.size }
              end

              def blend_quality(blend_id:, **)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug "[conceptual_blending] blend_quality: blend=#{blend_id}"
                quality = engine.blend_quality(blend_id: blend_id)
                { success: true }.merge(quality)
              rescue ArgumentError => e
                handle_exception(e, level: :warn, operation: :blend_quality)
                { success: false, error: e.message }
              end

              def update_conceptual_blending(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug '[conceptual_blending] update: decay + prune cycle'
                decayed = engine.decay_stale
                pruned  = engine.prune_weak
                { success: true, decayed: decayed, pruned: pruned }
              end

              def conceptual_blending_stats(**)
                engine = (@engine ||= Legion::Extensions::Agentic::Language::ConceptualBlending::Helpers::BlendingEngine.new)
                log.debug '[conceptual_blending] stats'
                stats = engine.to_h
                { success: true }.merge(stats)
              end
            end
          end
        end
      end
    end
  end
end
