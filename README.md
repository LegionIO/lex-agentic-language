# lex-agentic-language

Domain consolidation gem for language processing and communication. Bundles 9 sub-modules into one loadable unit under `Legion::Extensions::Agentic::Language`.

## Overview

**Gem**: `lex-agentic-language`
**Version**: 0.1.15
**Namespace**: `Legion::Extensions::Agentic::Language`

## Sub-Modules

| Sub-Module | Purpose |
|---|---|
| `Language::Language` | Core language processing — token parsing, semantic framing, pragmatic intent |
| `Language::Grammar` | Grammatical construction processing (construal, construction, grammar engine) |
| `Language::InnerSpeech` | Vygotsky inner speech — private verbal thought for problem solving |
| `Language::Narrator` | Real-time narrative stream of internal state (optional LLM enhancement) |
| `Language::NarrativeReasoning` | Narrative as a reasoning mode — story-schema activation |
| `Language::FrameSemantics` | Fillmore frame semantics — conceptual frames, slots, fillers |
| `Language::PragmaticInference` | Gricean maxims and conversational implicature |
| `Language::ConceptualBlending` | Fauconnier & Turner — emergent blended structure from two input spaces |
| `Language::ConceptualMetaphor` | Lakoff & Johnson — structural mappings between conceptual domains |

## Actors

- `Language::InnerSpeech::Actor::DecayInnerSpeech` — every 60s, decays utterance salience in the inner voice stream via `update_inner_speech`

This is the first actor added to this gem. Without it the inner speech stream grows indefinitely.

## Quick Usage

```ruby
require 'legion/extensions/agentic/language'

# Use the InnerSpeech runner
include Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech

inner_speak(content: "Should I accept this task?", mode: :questioning, topic: :task_eval)
# => { success: true, utterance_id: "...", mode: :questioning }

inner_plan(content: "First verify the input, then transform")
# => { success: true, utterance_id: "..." }

recent_inner_speech(count: 3)
# => { success: true, utterances: [...], count: 3 }
```

## Direct human signals

`Legion::Extensions::Agentic::Language.partner_signals` interprets a single new human turn. The caller authenticates the person, separates their words from supplied material and owns evidence IDs, deduplication, project membership, storage and deletion. The parser keeps no state, makes no network calls and returns only predefined labels.

```ruby
require 'legion/extensions/agentic/language/partner_signals'

Legion::Extensions::Agentic::Language.partner_signals(content: 'I prefer short answers.')
# => { domain: 'general', signals: [],
#      preferences: [{ domain: 'verbosity', value: 'concise', scope: 'standing', operation: 'set' }] }

Legion::Extensions::Agentic::Language.partner_signals(content: 'We keep missing rollback on releases.')
# => { domain: 'release_review', preferences: [],
#      signals: [{ kind: 'friction', domain: 'release_review', focus: 'rollback', scope: 'standing' }] }
```

| Human turn | Interpretation |
|---|---|
| “I prefer rollback over upgrade.” | Explicit priority with an alternative |
| “I chose rollback over upgrade for this release.” | An observed choice for this turn |
| “This time, show me the upgrade path.” | Temporary request that leaves the default intact |
| “Skip rollback this time.” | Exclusion for this turn only |
| “Stop checking rollback for releases.” | Explicit standing stop with `kind: 'rejected', veto: true` |
| “The rollback check did not help.” | Negative feedback on past work with no veto |
| “For releases, I prefer rollback again.” | Renewed standing priority |
| “For code reviews, I prefer short answers.” | Standing verbosity preference restricted to `task: 'code_review'` |
| “For this repo, always use plain text.” | Project preference that requires a verified project |
| “Forget my format preference for releases.” | Revoke the setting for releases only |
| “The rollback check helped.” | Reported usefulness of this check |
| “The rollback check passed.” | No evidence about human preference |

Only apply a communication setting within its stated scope and optional task. The `domain:` argument supplies the current task hint. The person must explicitly qualify the setting for it to carry a `task` restriction.

Treat reported outcomes, friction and questions as evidence with their own provenance. A choice between alternatives can inform a later forecast. It never grants authority. A temporary veto (`kind: 'exclude'`) or a question marked `temporary: true` applies only to this turn.

This conservative English grammar assumes `source_type: :human_direct` and `content_type: :text` by default. Supply actual source metadata. The learner accepts single-line plain text with at most 4,096 bytes and eight clauses of at most 384 bytes each, stopping at unrelated prose. `Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS` lists supported task hints and `Legion::Extensions::Agentic::Language::PartnerSignals::FOCI` maps supported concerns to display labels.

Quoted, forwarded, attachment, tool and replay flags suppress the entire turn. For direct mixed input such as “Review this patch:” followed by a diff, a recognized introductory request or a trusted task hint can still select the current domain. The entire mixed turn supplies zero preferences and zero outcome signals.

## Multilingual interpretation

In a running GAIA host, `Legion::Extensions::Agentic::Language::PartnerInsights` can interpret work outside the offline vocabulary. GAIA uses `Legion::LLM.structured` with normal routing, audit and metering. The model can identify a recurring need or a human-defined term and select relevant prior records.

```ruby
require 'legion/extensions/agentic/language/partner_insights'

reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(
  content: 'Necesito una guía de encuadernación para las tapas de lino.',
  source_type: :human_direct, role: :user, prior: [], previous_response: nil, project_context: false
)
if (request = reader.request)
  response = Legion::Gaia::Mind::Reasoning.ask(request: request)
  reader.interpret(result: response)
  check = reader.review_request
  verdict = Legion::Gaia::Mind::Reasoning.ask(request: check) if check
  turn = reader.reviewed(result: verdict)
end
```

Language builds and validates each request. GAIA owns inference, permissions and durable state. Keep one reader through interpretation and review, then discard it. Do not log the reader, requests or raw responses. The stateless convenience methods `Legion::Extensions::Agentic::Language.extraction_request` and `Legion::Extensions::Agentic::Language.extract_partner_insights` are suitable for inspecting initial proposals. Use the reader’s `reviewed` result for learning.

- Supply at most ten already authorized prior records from this agent, person and project. Each has `id`, `kind`, `scope`, `topic` and `value`. Include `source` when known, and set `same_thread` only on references in the most recent accepted episode in this conversation. Only short aliases such as `p1` go to the model. A previous reply may help distinguish a reference. Only the current human turn supplies evidence.
- Results keep the original `domain`, `preferences` and `signals` shape and add a free-form `topic`, `cues`, `relevant_ids` and `concepts`. A concept can capture a work preference, interest, need or preparation opportunity. Corrections, confirmations, erasure and goal feedback must identify a prior record. Reporting completion and reporting benefit have distinct actions.
- The interpreter screens inputs and labels through Defense and Privatecore. It checks exact evidence spans and drops the spans from the result. A topic may be grounded in another sentence of the same turn. The claim itself must retain concrete evidence. Word inflections and multi-character terms help with multilingual matches. Lexical overlap alone cannot establish truth.
- A model may propose `support` for a new account of the same obstacle. Only independently grounded, reviewed support becomes an inferred assertion carrying the prior reference and meaning. A mention or relevant ID cannot increase confidence by itself. The memory owner checks independence across conversations.
- A separate check evaluates typed settings, named actions, corroboration and edits against their supporting text. Missing, contradictory or malformed checks withhold affected proposals. A reviewed request to forget is still a proposal for explicit confirmation by GAIA. Permission to execute work never comes from a model.
- Ineligible input yields no private request. Invalid responses supply no new evidence. The offline `partner_signals` parser remains available independently.

Pass `project_context: true` only after the host verifies a project. The model receives a boolean and no project identifier. Durable observations in that context stay within the project even if the model proposes a broader scope.

An explicit preference may propose `approach` as `checklist`, `draft`, `comparison` or `diagnostic_questions`. For example, a person can ask for short numbered instructions instead of a comparison table. A separate review checks the whole contrast before retaining the chosen format. Without approval, the prose can still inform a plan without choosing its format. An edit also needs independent approval of the correction itself. These labels select a way of presenting work and confer no authority to run tools.

## Installation

```ruby
gem 'lex-agentic-language'
```

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
```

## License

MIT
