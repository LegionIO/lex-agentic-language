# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language, 'local operation surfaces' do
  [
    ['Legion::Extensions::Agentic::Language::ConceptualBlending', 'Legion::Extensions::Agentic::Language::ConceptualBlending::Runners::ConceptualBlending',
     %w[
       create_mental_space add_space_element add_space_relation create_blend elaborate_blend compress_blend
       best_blends blend_quality update_conceptual_blending conceptual_blending_stats
     ]],
    ['Legion::Extensions::Agentic::Language::ConceptualMetaphor', 'Legion::Extensions::Agentic::Language::ConceptualMetaphor::Runners::ConceptualMetaphor',
     %w[
       create_metaphor apply_metaphor add_metaphor_entailment find_metaphors_for conventional_metaphors
       novel_metaphors strongest_metaphors metaphors_by_type update_conceptual_metaphor conceptual_metaphor_stats
     ]],
    ['Legion::Extensions::Agentic::Language::FrameSemantics', 'Legion::Extensions::Agentic::Language::FrameSemantics::Runners::FrameSemantics',
     %w[
       create_semantic_frame define_frame_slot fill_frame_slot instantiate_semantic_frame add_frame_relation
       activate_semantic_frame active_frames_report related_frames_report complete_frames_report
       update_frame_semantics frame_semantics_stats
     ]],
    ['Legion::Extensions::Agentic::Language::Grammar', 'Legion::Extensions::Agentic::Language::Grammar::Runners::CognitiveGrammar',
     %w[
       create_grammar_construction create_grammar_construal use_grammar_construction construals_for_scene_report
       entrenched_constructions_report constructions_by_domain_report most_used_constructions
       update_cognitive_grammar cognitive_grammar_stats
     ]],
    ['Legion::Extensions::Agentic::Language::InnerSpeech', 'Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech',
     %w[
       inner_speak inner_plan inner_question inner_debate switch_inner_voice inner_interrupt break_inner_rumination
       recent_inner_speech inner_narrative update_inner_speech inner_speech_stats
     ]],
    ['Legion::Extensions::Agentic::Language::Language', 'Legion::Extensions::Agentic::Language::Language::Runners::Language',
     %w[
       summarize what_do_i_know can_answer_wonder? knowledge_map language_stats
     ]],
    ['Legion::Extensions::Agentic::Language::NarrativeReasoning', 'Legion::Extensions::Agentic::Language::NarrativeReasoning::Runners::NarrativeReasoning',
     %w[
       create_narrative add_narrative_event add_narrative_theme advance_narrative_arc trace_narrative_causes
       complete_narratives domain_narratives most_coherent_narratives update_narrative_reasoning
       narrative_reasoning_stats
     ]],
    ['Legion::Extensions::Agentic::Language::Narrator', 'Legion::Extensions::Agentic::Language::Narrator::Runners::Narrator',
     %w[
       narrate recent_entries entries_since mood_history current_narrative narrator_stats
     ]],
    ['Legion::Extensions::Agentic::Language::PragmaticInference', 'Legion::Extensions::Agentic::Language::PragmaticInference::Runners::PragmaticInference',
     %w[
       analyze_utterance detect_maxim_violations generate_pragmatic_implicature speaker_pragmatic_profile
       utterances_by_speech_act utterances_by_speaker most_violated_maxim overall_cooperative_compliance
       update_pragmatic_inference pragmatic_inference_stats
     ]],
    ['Legion::Extensions::Agentic::Language', 'Legion::Extensions::Agentic::Language::Runners::Dream', %w[
      review
    ]]
  ].each do |namespace_name, runner_name, operations|
    it "keeps only the original business operations on #{runner_name}" do
      namespace = Object.const_get(namespace_name, false)
      runner = Object.const_get(runner_name, false)
      expect(namespace.remote_invocable?).to be(false)
      expect(namespace.mcp_tools?).to be(false)
      expect(runner.public_instance_methods(false).map(&:to_s)).to match_array(operations)
      expect(runner.singleton_methods(false)).to be_empty
    end
  end
end
