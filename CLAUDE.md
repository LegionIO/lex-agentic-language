# lex-agentic-language

`Legion::Extensions::Agentic::Language` groups nine language modules.
Keep their entry points distinct from the partner interpretation APIs.

## Modules

| Module | Purpose | Example runner methods |
| --- | --- | --- |
| Language | Summarize traces and inspect knowledge | `summarize`, `knowledge_map` |
| Grammar | Represent constructions and construals | `create_grammar_construction`, `use_grammar_construction` |
| InnerSpeech | Maintain an agent's private verbal stream | `inner_speak`, `inner_plan`, `update_inner_speech` |
| Narrator | Generate and query scoped journal entries | `narrate`, `recent_entries`, `narrator_stats` |
| NarrativeReasoning | Organize events and trace their causes | `create_narrative`, `trace_narrative_causes` |
| FrameSemantics | Build semantic frames and fill slots | `create_semantic_frame`, `fill_frame_slot` |
| PragmaticInference | Analyze a speaker's utterance and implicature | `analyze_utterance`, `detect_maxim_violations` |
| ConceptualBlending | Combine mental spaces | `create_mental_space`, `create_blend` |
| ConceptualMetaphor | Map concepts between domains | `create_metaphor`, `apply_metaphor` |

## Inner speech

The [decay actor](lib/legion/extensions/agentic/language/inner_speech/actors/decay_inner_speech.rb)
declares a 60-second interval and targets `update_inner_speech`. Each tick
decays utterance salience down to its floor. An inner utterance tracks mode,
voice, urgency, salience and topic. It is salient at 0.3 and urgent at 0.6.
`condensed_content` selects the opening words using the condensation ratio.
Pragmatic inference represents an external speaker's utterance separately.

## Partner evidence and narration

- `partner_signals` reads a direct human turn without a model. The host owns
  authentication, project membership, consent and durable state.
- Keep one `Legion::Extensions::Agentic::Language::PartnerInsights` per turn.
  Learn from its reviewed result. Never log raw requests or evidence.
- The narrator calls public native `Legion::LLM.chat` when the service is
  running. Do not impose `tools: []` or `tool_choice: none`: the core LLM may
  use eligible registered tools, and Language accepts only a final assistant
  reply after completed tool rounds. Debate remains disabled. Preserve
  mechanical narration offline.
- Keep the same verified identity and project scope for recording and reading.
  The host may defer the journal write until it rechecks the owner and evidence.

See [settings.rb](lib/legion/extensions/agentic/language/settings.rb) for
`extensions.agentic.language` defaults and the [README](README.md) for
examples and verification.
