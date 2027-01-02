# lex-agentic-language

Domain consolidation gem for language processing and communication. Bundles 9 sub-modules into one loadable unit under `Legion::Extensions::Agentic::Language`.

## Overview

**Gem**: `lex-agentic-language`
**Version**: 0.1.64
**Namespace**: `Legion::Extensions::Agentic::Language`

All nine consolidated components default to local execution and do not expose their own runners through tool discovery. This does not suppress ordinary eligible tools from native `Legion::LLM.chat` narration. The existing inner-speech timer remains available locally. Runner discovery contains the original business operations only; linguistic and journal helpers are separate from those operation lists. Existing positional calls remain supported, and keyword APIs accept extra context. Grammar, Frame Semantics and Language results now include `success` alongside their existing data fields.

Request budgets use compact JSON. Language requires `legion-json` 1.3.3
or later so default serialization excludes pretty-print whitespace.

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

Narration requires `legion-llm` 0.16.41 or later. Native `Legion::LLM.chat`
returns the completed assistant message. The host decides when to start
inference. The core LLM may offer and execute its registered tools during
the request; Language accepts the final assistant text after completed tool
rounds. Debate remains disabled.
An active request propagates its original routing, provider or transport
error to the job owner. When inference is offline, a dream can use the
current question and proposed check with `source: :mechanical`.

## Narration and journal settings

A dream tick with `cognitive_state[:source] == :dream` and an `:evidence`
projection uses current observations, goals, outcomes, checks, memory
summaries, agenda questions and conflicts. Keep tool findings in
`tool_observations` and tentative explanations in `hypotheses`. Both accept
arrays of text. The host verifies the provenance and scope of every item.
Tool observations use Defense's result screening, so a finding can include
a link. A tool result or hypothesis cannot establish a human preference.
A separate part of the request carries previous journal entries in chronological
order. The narrator can challenge an earlier idea and see which parts of the
evidence have changed. Numeric counters alone never trigger a dream request.

Configure these keys under `extensions.agentic.language.narrator`.

| Key | Default | Meaning |
| --- | ---: | --- |
| `max_journal_size` | 500 | Retain this many entries per person and project. Zero disables recording and history while active. |
| `recent_entries_limit` | 10 | Default number of entries for `recent_entries` and `Journal#recent`. |
| `mood_history_limit` | 20 | Default number of entries for `mood_history`. |
| `dream_history_limit` | 12 | Recent dreams within the retained entries for this person and project. Zero excludes earlier prose. |
| `dream_item_limit` | 16 | Maximum statements per evidence category. |
| `dream_item_bytes` | `null` | Optional byte limit for one statement. |
| `dream_narrative_bytes` | `null` | Optional byte limit for a reflection or journal entry. |
| `dream_inquiry_bytes` | 768 | Maximum UTF-8 bytes for each of the objective, question and countercheck in a personal review. Zero disables the proposal. |
| `dream_prompt_bytes` | `null` | Optional UTF-8 byte limit for the encoded user message. Whole current statements take priority. |
| `dream_max_output_tokens` | 32,768 | Reserve up to this many tokens for a dream reply, subject to a lower host `llm.max_output_tokens`. Use `null` to inherit the host limit. |

With `null` settings, Defense screens individual statements and reflections
using its conversation limits. The narrator passes the selected material to
`Legion::LLM.chat` once. Legion LLM owns context checks, routing and tool
execution. Tool results remain tool observations, not human evidence.
Set a positive byte limit to constrain the narrator further.
The output reservation leaves the selected evidence intact. It does not
pin a provider, instance, model or tier. Ordinary narration inherits the
host output budget.

The four history limits accept integers from 0 through 500. The in-memory
journal also has a fixed ceiling of 500 entries across all scopes. Lowering
the limit for one project trims that project's oldest entries on append.
An explicit `limit:` changes the number returned, within the retained history.

Ordinary narration uses the following nested settings. Both mechanical prose
and the optional model prompt fill in missing metrics only after checking
which observations were supplied. A configured value alone never triggers a
model request. Observed zeros are preserved.

| Key | Defaults |
| --- | --- |
| `missing_metrics` | `valence` 0, `arousal` 0.5, `curiosity` 0, `confidence` 0, `memory_health` 1, `reflection_health` 1 |
| `mood_thresholds` | `valence` 0.3, `active` 0.5, `alert` 0.7, `dormant` 0.2 |
| `prose_thresholds` | `gut` 0.3, `high_valence` 0.5, `low_valence` 0.1 |
| `prose_thresholds.intensity` | `high` 0.7, `medium` 0.4, `low` 0.1 for arousal, curiosity and prediction confidence |
| `prose_thresholds.health` | `excellent` 0.9, `good` 0.7, `fair` 0.5, `poor` 0.3 |

Scores range from 0 to 1. The missing valence can range from −1 to 1.
Keep thresholds in descending order from the highest band to the lowest.

Only a completed entry enters the in-memory journal. A model response must
contain assistant text, no tool calls and a terminal `end_turn` or
`stop_sequence`. A missing, truncated, filtered or unsafe active reply
defers the cycle. Repeated answers return `repeated_dream`. Neither case
offers a journal write or acknowledges completion.

The comparison ignores ordinary changes in case, spacing and punctuation.
It preserves numeric signs, comparisons, percentages and the exact contents
of inline code between backticks. A change from `-5 ms` to `+5 ms` counts
as new information in personal and prepared public dreams.

Pass the same verified `identity:` and `dream_scope:` to `narrate`,
`recent_entries`, `entries_since`, `mood_history`, `current_narrative` and
`narrator_stats`. Unscoped reads show only public entries. The caller
authenticates the person and supplies the scope for their active project.
A host that needs to recheck this context before recording a dream can pass
a block to `narrate` and invoke the yielded callback only after the check.
The callback returns the stored entry on a write. It returns `nil` if
retention was disabled during generation or when the host tried to save it.
For a durable receipt, use `record.call { |entry| commit_receipt(entry) }`.
The block receives the exact frozen entry before it becomes visible. Only
`true` allows the local append. Disabled retention suppresses the block too.

To check which authorized items survived screening and the prompt budget,
call `Legion::Extensions::Agentic::Language::Helpers::Dream.project(tick_results:, evidence:)`.
It returns the exact current category lists used for narration and journal
fingerprints, or `{}` if nothing fits. It never reads the journal or calls
a model. The host can repeat this check against fresh evidence before committing.

For continuity after a restart, the host can pass `prior_fingerprints:` from
the last committed entry for the same identity, project and learning epoch.
This map contains only category names and SHA-256 digests of the screened
items. The prompt names added, changed and removed categories without exposing
the digests. With only this map, the narrator includes local prose when
the active journal matches the receipt. A new process starts without prose.

The host may also supply `prior_narrations:` as an array of authorized
journal strings, oldest first. This sequence replaces the in-memory view.
Use `[]` to begin a fresh sequence. In a personal dream, pass a valid
`prior_fingerprints:` map from the same authorized history. The host owns
the identity, project, learning epoch, deletion and durable history checks.
Language screens the newest entries again against the current limits. It
uses them for comparison and repetition detection only. Earlier words never
enter the current fingerprints or become new journal records.

For a public dream whose model request already completed, Imagination can
pass `prepared_narrative:` with its evidence. The narrator checks the entry
and returns `source: :journal` when it accepts it. Supplying this keyword,
even with an unusable value, never starts a second model call. Personal
dreams and ordinary narration reject that keyword.

```ruby
client = Legion::Extensions::Agentic::Language::Narrator::Client.new
evidence = {
  questions: ['Can the earlier reader open the new record?'],
  tool_observations: ['The compatibility check still fails on a missing field.'],
  hypotheses: ['The new writer may have renamed the field.']
}
client.narrate(
  cognitive_state: { source: :dream, evidence: evidence },
  prior_narrations: ['I thought the writer was ready after the round trip.'],
  prepared_narrative: 'The round trip used the new reader. I still need to compare the old field names.'
)
```

Pass `{}` after deletion or when no prior entry is authorized. A malformed
map disables comparison for that request. Omit the keyword for standalone
in-memory history. Zero `dream_history_limit` or `max_journal_size` prevents
both prior comparisons and earlier prose from reaching the prompt.

Self may nominate a current question or next check in a mechanical reflection.
Language includes the tentative field and zero-based index in the one narration
request only when the same screened item remains at that position in the
final prompt. Mechanical prose, failed phases and invalidated checks stay out.

### Asking about an open hypothesis

The host can nominate one unresolved idea that has support from the person's
own words. Pass the exact text from the one-element `evidence[:hypotheses]`
array in `cognitive_state[:inquiry]`. This requires a verified identity and
dream scope. A missing, ambiguous or screened-out hypothesis leaves the
ordinary narration request unchanged.

Language asks for one JSON object through the same text-capable
`Legion::LLM.chat` call, then validates the bounded proposal locally. It asks
for a neutral question in the person's language and a specific observation
that could disprove the idea. The model can abstain by leaving the three
proposal fields blank. Older replies containing plain prose still work.

When a proposal passes screening, the host's journal callback receives
`entry[:inquiry]` with `objective`, `question` and `countercheck`. The
narrator checks for three distinct, single-line strings and a single question.
Each must also fit any smaller item or narrative limit and pass Defense's
label checks. A valid narrative is still usable when a proposal fails.
The host can call
`Legion::Extensions::Agentic::Language::Helpers::Dream.valid_inquiry?(inquiry:)`
to recheck an earlier proposal under the current limits.

Spanish questions can place the opening sign after an introductory
clause. The reader keeps the complete line, including the condition.
A copy with different spacing or omitted question marks remains a
duplicate. A change to a sign, comparison, decimal or scale can make
the response different. Independent review still decides what it means.

The host still decides whether the question is relevant and whether to
show it. A proposal alone creates no new fact about the person, performs
no action, and grants no permission.

### Local dream review

The host can register one handler for a running instance.

```ruby
require 'legion/extensions/agentic/language/dream_review'

handler = method(:with_dream_context)
Legion::Extensions::Agentic::Language.bind_dream_review!(handler: handler)
# On shutdown, detach only this boot's handler.
Legion::Extensions::Agentic::Language.unbind_dream_review!(handler: handler)
```

Tick submits `Legion::Extensions::Agentic::Language::Runners::Dream.review`
through `Legion::Ingress.run` with `generate_task: true` and
`check_subtask: false`. The required `operation_id` is a 64-character lowercase
hexadecimal handle. Only this handle and the optional framework task ID reach
the registered handler. After claiming the reservation, the host yields the
local `narrator:`, `context:`, `selection:` and `commit:` callbacks and inputs.
Language runs the narrator and checks the same registration is still active
before asking the host to commit. The host rechecks the owner, deadline and
evidence before writing. Direct calls return `success` and `status`.
A shutdown or rebind invalidates an in-flight completion. There is no
HTTP route, MCP tool or generated subscription for this operation.

When the current LegionIO task matches the runner, function and task ID,
an obsolete reservation or a repeated journal returns `task.skipped`. An
inactive host returns `task.cancelled`. These results carry a short `reason`
and keep `success: false` so neither can start a success relationship.
The framework records `task.completed` for every non-exception runner result
before the host sees that returned Hash. A host that needs `task.skipped` or
`task.cancelled` persisted in the task table must re-persist the returned
status directly through its database path; both are terminal legion-data
statuses, while the wire `TaskUpdate` vocabulary does not accept them.
`check_subtask: false` prevents a completion check publication for this work.
An elapsed lease, malformed input, a failed write or unusable narration still
counts as a failure. Provider exceptions propagate to Runner.

### Decision logs

Language uses the host's Legion logging configuration. It requires
`legion-logging` 1.5.6 or later so queued dream reports can carry the host's
native `task_id` field. At debug level,
`partner_interpretation` and `partner_review` report request sizes in UTF-8
bytes, eligible groups and reasons for skipping work. Info records grounded
proposal counts and the reviewer's supported and rejected votes. GAIA owns
the timing of its structured interpretation and review calls.

Before each narrator chat, `log.unknown` emits `action=gaia_llm_call`
with operation `narration` or `dream_narration`, input and system byte counts.
The host logger controls color. Offline fallbacks and skipped turns emit no marker.

`dream_narration` reports the number of packed items and history candidates.
`dream_model` measures the model call in milliseconds. A completed model
reply can still be rejected by screening or superseded by a new turn.
`dream_review` reports the queued job's final status after the host decides
whether to commit. Warnings identify rejected responses and budget limits.
These events omit human text, model prose, evidence and reservation handles.

Inner speech uses the same logger for local clients and host runners.
Debug events show accepted utterances, narrative byte counts, and the
salient and urgent counts after decay. Voice changes appear at info level.
Warnings distinguish a full stream, a partial debate and an invalid voice.
These events leave out utterance text and topics.

## Actors

- `Language::InnerSpeech::Actor::DecayInnerSpeech` decays utterance salience via `update_inner_speech`. Set `extensions.agentic.language.inner_speech.decay_interval_seconds` to a positive finite number of seconds. The default is 60. The first tick waits one interval.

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

A request in ordinary prose can select the active task before or after the
facts it describes. For example, asking to review a patch that fixes a bug
can select code review. A separate earlier report retains its own scope.
Conflicting requests leave the task unresolved. An explicit caller hint
still takes priority. A statement such as “PR is closed.” can retain its
observed subject without selecting a workflow. “Review my PR.” requests work.

Pass `include_task_source: true` to `partner_signals` to receive the optional
`task_source` for eligible prose. The possible values are `:literal`,
`:mention`, `:ambiguous` and `:conflict`. With the same opt-in,
`reader.reviewed(result: verdict, include_task_source: true)` can return a
`reviewed_task` when a single complete question about that task receives
independent support. A predicted domain or a partial quotation cannot supply
this evidence. Both fields are absent by default.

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
| “The rollback check helped. Actually, I take that back.” | No new judgment about the check |
| “The rollback check passed.” | No evidence about human preference |

Only apply a communication setting within its stated scope and optional task. The `domain:` argument supplies the current task hint. The person must explicitly qualify the setting for it to carry a `task` restriction.

Treat reported outcomes, friction and questions as evidence with their own provenance. A choice between alternatives can inform a later forecast. It never grants authority. A temporary veto (`kind: 'exclude'`) or a question marked `temporary: true` applies only to this turn.

When a person corrects a statement in the same turn, the parser keeps a
recognized replacement. If it cannot resolve the correction, it withholds
the preceding claim and keeps independent settings. This leaves the host’s
reviewed interpretation free to supply a supported replacement. Withholding
a new claim does not erase earlier evidence.

Literal and model-reviewed questions use the same one-time qualifier rule.
For example, “Just this once, could I see the sources you relied on?” keeps
`temporary: true` after review, even when the evidence quotes only the question.

A separately quoted style preference keeps its own scope when a neighboring
instruction after a comma is temporary. A qualifier alone before or after
the comma still limits the request. The independent reviewer checks each
proposal against the complete human turn.

This conservative English grammar assumes `source_type: :human_direct` and `content_type: :text` by default. Supply actual source metadata. By default, the learner accepts single-line plain text with at most 4,096 bytes and eight clauses of at most 384 bytes each, stopping at unrelated prose. `Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS` lists supported task hints and `Legion::Extensions::Agentic::Language::PartnerSignals::FOCI` maps supported concerns to display labels.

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

The host supplies `project_context`. In a trusted project, durable claims
stay in that project. Without it, the interpreter should omit project-only
claims. Independent recurring needs can be standing. A question or one-time
instruction applies to the current turn. A person can separately request
that a specific product be kept for later. A topic or filename cannot
supply project authorization.

A single checklist requested for every shipment describes recurring work,
even alongside a question about today's shipment. Saving a checklist for
one visit tomorrow starts as a `turn` request and needs separate evidence
that the person wants it kept. A reusable format alone establishes neither.

### Checks for the current answer

When the request budget allows a direction, the generated response must
include that decision. A useful check identifies what to inspect and the
observable result that would decide the question. All four fields are
empty strings when there is no grounded check to add.

`reader.requires_current_reply?` flags possible edits, withdrawals and feedback that may change the current reply. The host also checks delivery and correlation. Ordinary follow-ups can retain their scoped history when the host schedules interpretation on a worker.

A complete opening task can precede context on the same line or sit above
an attachment. Supporting text supplies no preference or evidence of a
successful result. A competing task or explicit revision in same-line
context, or at the start of the first nonempty continuation line, keeps
the new fallback inactive. Marked diffs and quotations remain inert.

When a statement names one known subject and contrasts its recorded
quantity or ratio with a replacement, the host can resolve the possible
edit before replying. This includes a change to just the denominator and
a statement followed by a separate question. A question alone, a repeated
amount or an unrelated measurement does not trigger this comparison.
Scheduling supplies no approval. The regular review must still confirm
the exact target, evidence and proposed value.

A correction can repeat a previously matched subject without creating a
new label. An amount-only edit with a shorter subject needs the signed
statement for that same scoped need. The check can establish continuity
only for the exact value with one amount changed. A separate reviewer
must still approve the correction.

The interpretation request can propose a `direction`. Its `check` is a verification question for the answering model. An optional `countercheck` tests a different possibility. Each must name the current subject and add something beyond the person's words. The reader checks the exact evidence against the current input and resolves a supplied prior alias before returning a scoped `ref`.

Use `reader.reviewed[:direction]` only for the originating turn. An absent check leaves the reply unchanged. Neither a check nor its countercheck is evidence about the person, a tool instruction, or authorization to act.

The schema requests short diagnostics. Each generated check is limited to
the smaller of `max_clause_bytes` and `max_evidence_bytes` in Unicode code
points. The combined transient text, including any source labels and the
newline between checks, must fit `max_evidence_bytes` in UTF-8.
At the exact character ceiling, a check must end with sentence punctuation,
optionally followed by a closing bracket. A full-length unpunctuated check
could have been cut off, so the reader withholds it. A clipped optional
countercheck leaves a complete, supported primary check intact.
An ordinary grounded question can stand alone after interpretation.
A diagnostic statement needs independent review. The reviewer can accept
the specific test and refuse unrelated work in the same request. A missing
or negative vote withholds the check. If both checks need review, each
gets its own vote in the same request. An optional check can only accompany
an accepted primary. A rejected or oversized alternative leaves a valid
primary intact. The pair adds no evidence about the person.

If a short follow-up refers to one product requested earlier in the same
turn, review can use both the immediate question and the verified product
quote. Each receives a separate verdict in the same request. The answering
model may receive an approved question even if the reviewer rejects the
longer-term work. Only the question survives for that turn.

When a check uses a prior fact and the fact or retained diagnostic contains
a number, require review of its quantity, unit, denominator, boundary and
direction. A one-time exception leaves the original condition unchanged.

For a one-time sourced task, Language can attach the named documents to a
question about that same task. The complete question and document names
must fit the same budget. The reviewer must approve them together.
The same rule applies to questions about whether a named subject previously
executed. A request to perform an operation stays excluded. The one-time
task creates no standing need or preference.

### Evidence for prepared work

Every generated concept has an evidence decision. By default, document
`coverage` can be `whole_work` or `each_item`. Copy exact filenames into `references`
with the full citation request in `evidence` and an empty `source_phrase`.
Keep citation filenames such as `README.md` out of the concept's `topic`
and `value`. Use `source_phrase` for a described source when no filename
is available. An absent requirement uses
`coverage: 'none'`, empty `source_phrase` and `evidence` strings and `references: []`.
The reader removes that empty decision and still accepts older records
that omit the field. A nonempty requirement needs a separate continuous
quote from the current human input. Never join separated excerpts into
one quote.

A host that can retain and deliver exact passages may opt in with
`Legion::Extensions::Agentic::Language::PartnerInsights.new(content: text, quoted_checklists: true)`.
The default keeps the original request and review schemas. The trusted
caller supplies this option directly. A message or model output cannot enable it.
Only a new checklist with an explicit request for the literal passage
beside each check can use `quoted_each_item`. The independent reviewer
must agree on that choice and approve the complete assignment. A missing
or conflicting decision withholds the work. Ordinary per-item references remain
`each_item`.

If the interpreter lists every filename but quotes only the display request,
the reader can recover the complete clause from the current human message.
The filenames must appear together in the supplied order, in the same clause
as the unique quoted request. The reviewer still receives the whole message.

When one literal criterion appears only in the interpreter's original
citation quote, the same review can include `criterion_candidate` for
`coverage_ref`. The reviewer must choose `criterion_role`. A `product`
decision keeps the criterion in its original position. A `display_only`
decision records the condition once in the display requirement only when
both judgments agree on `quoted_each_item` and the reviewer approves the
complete assignment. A missing or unclear decision withholds the work.
Numeric limits and conditions elsewhere in the clause remain in the
ordered checklist criteria. The existing review makes both decisions in
one call.

The stored requirement adds `display: 'verbatim'` to `scope: 'item'`.
It contains no passage text or permission. At delivery the host must
verify the requesting owner, project, current source grants, revisions
and exact passages for the selected product.

**Upgrade and rollback.** Before enabling this option, upgrade every
reader and worker sharing the store to at least GAIA 0.13.24, Language
0.1.48, Memory 0.2.18 and Executive 0.2.21. GAIA 0.13.23 keeps the
original behavior when used with this Language release. Once a quoted
requirement is stored, keep the compatible versions during rollback.
Memory 0.2.17 rejects the entire snapshot containing the new field,
including unrelated facts. Disabling the option leaves existing records
unchanged.

When someone explicitly requests proof for a recurring need, the optional
`evidence_requirement` on that concept records the source phrase, a `scope`
of `item` or `work` and bounded `references`. Source wording must occur in
the current human statement. Document labels may also come from verified
earlier human messages in the same conversation. If the person names a
source but supplies no document label, `references` can be empty.
The evidence quote remains local to interpretation and review. A source label grants
no read access. The host still verifies eligibility and supports each finding
with actual observations. A source-only correction of an existing explicit
need must pass independent review.

Use `assert` with an empty `ref` for a new need. A source-only change to
an existing need uses `correct`, the matching prior alias, empty topic
and value, and the same evidence quote on the concept and requirement.
The host preserves the existing work description. A new explicit need
with grounded sources does not require another model call on its own.

When `references` is empty and the source explicitly lists document names,
the reader checks each name in the human quotation. A comma-separated
proposal can match a different connective only if the complete ordered list
appears in that single quotation. The stored source keeps the person's
wording. An incomplete list, a path fragment or an unsupported requirement
withholds the qualified need. The debug log records
`reason=invalid_evidence_requirement` without the text.

When an empty scope conflicts with a complete document list, the task and
citation quotes must overlap in the current human input. Only one exact set
of labels may occur. The reviewer decides whether every named document is
required for the whole work. Language withholds the need pending approval.

Keep a claim to test or a request for critique in the work description.
If the model presents a detail of sourced work as a separate ongoing need,
the reviewer must find independent evidence for that second request before
it can become a goal.

### Standing requirements

For a recurring test, a person might require at most 3 rejected records
per 1,000. Keep that requirement on the explicit need. It does not specify
a product or grant an operation. Quantities in the proposed value must
match the original evidence in order, including signs and decimal marks.
When a correction quotes the old limit, the resolved prior must account
for those figures. An unrelated record cannot supply them.

The reviewer checks the direction, denominator, units, duration and
exceptions on the same ballot as other pending decisions. A quantified
statement may require a review when it is the only candidate. An ordinary
unquantified observation retains its existing path.

If a translated summary lacks support, a single explicit need can instead
offer one exact condition in the person's language. The condition must
appear once, inside a separate request quote within the current statement,
with all the same quantities. Only that condition can pass the ordinary
review. The disputed product remains visible to the reviewer and cannot
be assigned by this decision. An existing source or independent review
requirement rules out this path.

### A product requested for one need

Generated `deliverable_requirement` is an empty array for no requested
product or an array containing one object with `format`, exact `criteria`
from the current turn and an `evidence` quote. Use `checklist`, `comparison`,
`draft` or `diagnostic_questions` for a requested format. The reviewer checks
all conditions on the explicit need. Only the approved format and literal
criteria reach the stored object. They leave general preferences unchanged.

The reader also accepts earlier objects. A format of `none` normally has
empty criteria and evidence. For a preference or interest, an exact copy
of its evidence with no criteria is redundant. For a new need, every
criterion must repeat part of the same current statement and the separate
quote must belong to that statement. The reviewer must confirm that no
product or proof obligation was lost. Contradictory or unsupported work
stays withheld.

For qualified work, `evidence_by_requirement` supplies the reviewer with
each verified source, challenge and product quote alongside the claim.
The reviewer accepts or rejects the whole assignment. No quoted instructions
are saved with it.

### Keeping a single product for later

“Can you give me a plan here and keep a short note for tomorrow’s call?”
asks for two things. The plan belongs in the current reply. The note is a
candidate for separate work. The interpreter quotes each request on its
own `turn` need. The host supplies the proposed storage scope on the review
candidate, separate from `proposal.scope`. That scope is `project` in an
authenticated project and `standing` for the owner's private context.

The existing reviewer must approve the exact product, choose
`work_intent: requested_work` and quote a unique span from that task in
`evidence` showing why the result should outlast the reply. The quote
must come from the proposed product request. One complete, short
instruction can serve as its own quote within `max_clause_bytes`. In
scripts without word separators, the reader checks `min_evidence_words`
against the number of letters in the quote. When multiple
products qualify for review, the top-level `ref` must identify the single
product to keep. An empty selection, ambiguous assignment or evidence from
another task leaves the products out of storage. Separate questions keep
their own votes.

The writer receives the topic, value and requirements. When a later request
depends on earlier sentences in the same message, cite the relevant span
in the concept's evidence. Quote the request itself under the deliverable.
Keep essential facts, codes and refusals in the bounded value. Cues and
evidence quotes cannot supply the writer with missing details. Only actual
instructions about the product belong in its criteria.

The reader checks complete alphanumeric references and looks for a shared
term from each supporting clause before the request. Repeating only words
from the request may fail this check. Keep distinctive terms from the
original facts, since a paraphrase can lose the match. The reviewer must
still check meaning, negation, completeness and permission to keep this
particular product. When a single proposal quotes only the later request,
the same review also checks whether it stands on its own. A missing or
negative `self_contained` decision withholds the product. This decision
stays in the review. It cannot add a fact or authorize storage by itself.

Reject a proposal that omits an essential fact. Only a genuinely unclear
or missing fact calls for clarification.

Independent support for an earlier need has its own decision. A matching
prior work description still requires a reference even when the proposed
topic changes. This check applies to the prior records the host supplied.

Only the approved need and its requirements reach the host. A later use
does not establish a habit, preference, document access or permission to
act. The host still controls storage, scheduling, verification and delivery.
A request to display completed work continues to use `work_request`.

### Checking recurring work

An empty product array can be an omission. For one new, explicit durable
need with no prior records, a named product may still go to review when
the same supported format appears literally in the task and its topic or
summary. The person must have requested named sources and an independent
challenge. The summary must support the challenged subject on its own.
No criterion is invented. If the model put the citation request in the
source label, Language can use the exact contiguous filenames only when
the current quote and supplied list agree.

For that candidate alone, `recurrence_ref` and `coverage_ref` refer to the
same work. The existing review must return `recurrence` and a verbatim
`recurrence_evidence` span from the task. One document can cover many
occasions. A reusable format or per-item citation alone cannot establish
repeated use. Only `repeated_events` with a matching occasion, valid
coverage and affirmative approval can retain this proposed work.
The alternatives are `one_event`, `hypothetical`, `withdrawn` and
`unclear`. A one-turn proposal stays one-turn. This decision cannot change
the person’s project, set a general preference or grant access.

The same citation check is available when the interpreter already supplied
the format. It must match the explicitly named product and quote the complete
task. The reader verifies the named sources, the separate challenge and
each literal criterion. Additional statements outside those requests
prevent recovery of a mistaken source label.

Sometimes a person specifies the information they need without choosing a
presentation. For one new need with no prior records, a whole-work citation
and no other conditions, the reviewer can consider the exact description
separately from a suggested format. The task and named source request must
account for the entire turn. The proposed value must preserve the content
in order and contain every criterion verbatim. A literally named supported
format keeps its ordinary review.

For this decision, `format_candidate` is separate from the need. The same
review must confirm recurring use, quote the occasion, resolve citation
coverage, decide `format_choice` and approve the complete work.

| Decision | Effect after approval |
| --- | --- |
| `proposed_format` | Keep the requested format, including its equivalent in the person's language, and the literal criteria |
| `content_only` | Keep the original need with its whole-work source requirement and leave the presentation open |
| `other_format` or `unclear` | Withhold the entire assignment |

A missing or negative vote always withholds this work. A method chosen during
planning creates no user preference, format requirement or access grant.

For one new product with explicit citation coverage in either direction,
`coverage_ref` identifies the candidate. The response must include one
`coverage` decision. Use `each_item` for explicit per-item sourcing and
`whole_work` for references covering the product as a whole. A requirement
to test every item alone does not require a citation for every item.
A negative vote or `none` withholds the work. The selection cannot alter
an existing need or a separate candidate. Earlier whole-work objects
using `scope: 'work'` keep their original approval format.

Two proposed corrections can describe one product. When the task and claim
identify one eligible need, the same review can vote on a joint assignment.
Both constituent decisions and that assignment must agree. Otherwise the
existing records remain intact. The review sees temporary references and
the original scoped content, with no new permission to execute work.

### When the proposed kind conflicts with the requested work

A new statement in an authenticated project can be labeled a preference
even though the proposal carries a complete work request, named sources
and an independent challenge. One such conflict can enter the existing
review when there is no prior record. The reviewer receives the original
words, all verified terms and a single `intent_ref`. Language withholds the
disputed kind so the reviewer can assess the person's request independently.

Only `work_intent: requested_work` and `challenge_link: same_task` can
qualify the need. The same vote must confirm recurring use with a literal
occasion, the original citation coverage, the complete product and every
stated criterion. A separate subject, a preference, a one-time request,
a missing field or a negative vote leaves this proposal unrecorded.
A proposed diagnostic for the current answer has its own decision.
This process creates neither a communication setting nor a grant to act.

### Independent challenges

For a single fresh need with no prior records, a short summary may omit the
subject of a requested challenge. The reader can use the separate, unique
product and challenge quotes when the product, topic and exact claim
identify the same subject in the current scope. A reviewer must still
approve the complete work and every requested condition.

An explicit request for a second assessment can qualify a standing or
project need. Keep the claim and the requested documents on the same
concept. For example, a shipment checklist can require an independent check
of whether dispatch proves receipt.

```ruby
review_requirement = {
  kind: 'independent_challenge',
  claim: 'dispatch proves receipt of the shipment',
  evidence: 'Obtain an independent review of the claim that dispatch proves receipt of the shipment.'
}
```

The proposed claim must occur verbatim inside its own current human quote.
The reader enforces `max_value_bytes` for the claim and `max_evidence_bytes`
for the quote. The regular review must confirm that the person requested
this assessment on the same work. Only `kind` and `claim` remain after approval.
A refusal or missing vote withholds that work, including an interpretation
that split its citation request and challenge across proposals.

Generated proposals without this requirement use `kind: 'none'` and empty
strings for `claim` and `evidence`. Older inputs may omit the field. Neither
a request nor its approval grants a tool, identifies an operator or counts
as a completed review.

### Feedback on delivered work

An explicit statement that a whole named need has ended can nominate
`resolved` for that exact active, explicit prior need. For example,
“I no longer need the studio handover note.” still requires an independent
vote. A bare mention, change to one criterion, temporary exception or
instruction to include that sentence in a draft cannot retire the need.
This decision grants no erasure, execution or credit for completed work.

A repeated assistant sentence alone cannot rate a goal as helpful or
unhelpful. A separate comment or correction about the same work can
still go through the regular review.

For a verified, bounded reply, `Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.each_assistant_span(text: reply)`
yields the entire reply first, then the nonempty clauses on each line.
It also yields complete statements following a text label and balanced
quotations on one line. A checklist line starting with `- [ ] ` also
supplies its first statement without the empty box. The original line stays
available. A word containing an apostrophe remains intact.
A receipt made before this change cannot acquire missing spans by itself.
It strips surrounding whitespace and preserves spelling and punctuation.
The host can use these same spans for a scoped delivery receipt without
reintroducing the earlier answer into the model request. The host verifies
the source of the reply and controls receipt size and retention.

Use `Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.echo_text(text:)` for local comparison. It normalizes
canonical Unicode composition, whitespace and a single final full stop.
`Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.echo_match?(text:, comment:)` compares the complete comment
with the reply and its intact spans. These comparisons preserve case,
negation, units, signs, decimal marks, ranges and version numbers.
They leave the original reply and the person's words unchanged.

### Requests for prepared work

Two prepared results may both be lists. A request for the list prepared
for a particular rehearsal can select that result when its full subject
uniquely matches. A shared product name alone leaves the choice open.
Matching the subject runs locally.

When the wording falls outside the usual display requests, the interpreter
can still nominate one matching objective alongside the ordinary diagnostic.
The reviewer must approve the complete request in the same scope. An
instruction to change the work, a question about its quality, or a request
to cancel it does not ask to see the saved product. If recall is the only
candidate, it still needs the review call. When the prompt budget cannot
fit both fields, the diagnostic keeps its place.

This selection follows the host’s existing wait policy. A queued review
cannot change a reply that has already gone to the provider.

When a single goal names a specific subject in its objective, a request
for a different subject cannot select it through a shared product word.
Someone may ask for the orchestra rehearsal list when the goal's topic
is oboe reeds. If the request omits that topic entirely, the original
need or opportunity must support the whole description. Its main terms
must follow the saved objective in order, and the goal's own recorded
cues must identify the additional context. A partial topic, competing
source or different qualifier leaves the selection open.

A Portuguese display request may use either “Mostre” or “Mostre-me”.
The named object must match a verified title or appear verbatim in the
original scoped objective with the complete subject. A condition, change
request, separate instruction or conflicting goal is insufficient.

A person can also name the complete title of a verified result. The host
can use `Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks.requested_title?(content:, title:)`
to check wording. It must verify ownership, readiness and current source
access before supplying `verified_title` on an eligible goal. A match alone
grants no access.

For a unique direct request, the interpreter and reviewer see the matched
title in that goal’s `value` for this turn. Other requests keep the original
objective. The comparison accepts equivalent Unicode spelling and case.
Partial titles, duplicate matches and an inconsistent nomination cannot
select work by title. The host checks delivery eligibility again.

A direct request to show an earlier result can nominate one existing goal through `work_request`. The reader requires a verbatim current request, a matching product and a single relevant goal. A request to discuss the same subject cannot select a work product. An existing review may veto delivery. The host receives `requested_goal_id` only on success and must still check the owning scope, the current verification seal and eligibility before showing anything. This selection does not create a goal or prove the work helped.

The interpreter always considers new work, preferences and recurring needs in
the original language. It adds rules for existing facts or goals only when
the scoped input contains those records. The reviewer receives rules for
the admitted proposals and the complete human turn. Both stages keep the
same JSON schemas, exact evidence requirements and configured limits.

For example, “When I open a PR review, the first thing I look for is which
tests failed and why. I need that in each review.” can propose a `tests`
priority for `code_review`. The reviewer must confirm the intent and scope.
An instruction about how to present the failure details can supply a separate
workflow preference. A correction needs an unambiguous prior and new evidence.

Grounding counts cover proposed preference, signal and concept rows. Review
selection counts cover nominations, including separate work format decisions.
At completion, `rejected` counts negative votes and `withheld` counts supported
formats whose underlying correction was rejected. These counts describe the
reader's decisions before the host checks eligibility to persist them.

- Supply up to the configured limit of already authorized prior records (ten by default) from this agent, person and project. Each has `id`, `kind`, `scope`, `topic` and `value`. Include `source` when known, and set `same_thread` only on references in the most recent accepted episode in this conversation. Only short aliases such as `p1` go to the model. A previous reply may help distinguish a reference. Only the current human turn supplies evidence.
- Results keep the original `domain`, `preferences` and `signals` shape and add a free-form `topic`, `cues`, `relevant_ids` and `concepts`. A concept can capture a work preference, interest, need or preparation opportunity. Corrections, confirmations, erasure and goal feedback must identify a prior record. Reporting completion and reporting benefit have distinct actions.
- The interpreter screens inputs and labels through Defense and Privatecore. It checks exact evidence spans and drops the spans from the result. A topic may be grounded in another sentence of the same turn. The claim itself must retain concrete evidence. Word inflections and multi-character terms help with multilingual matches. Lexical overlap alone cannot establish truth.
- A person can discuss a system prompt, README or transcript across paragraphs. The interpreter receives the original line endings. Source headings, attributed passages and tool output remain excluded, and these source names cannot become retained labels.
- A model may propose `support` for a new account of the same obstacle. An inferred need or opportunity returned as a fresh `assert` can also nominate one matching prior in the same scope. The reviewer checks the human's current evidence even when the wording is identical. A positive vote preserves the prior reference and meaning. Ambiguous matches, rejected votes and one-turn priorities add no support. Memory counts independent conversations.
- A separate check evaluates typed settings, named actions, corroboration and edits against their supporting text. Missing, contradictory or malformed checks withhold affected proposals. A reviewed request to forget is still a proposal for explicit confirmation by GAIA. Permission to execute work never comes from a model.
- Ineligible input yields no private request. Invalid responses supply no new evidence. The offline `partner_signals` parser remains available independently.

Pass `project_context: true` only after the host verifies a project. The model receives a boolean and no project identifier. Durable observations in that context stay within the project even if the model proposes a broader scope.

An explicit preference may propose `approach` as `checklist`, `draft`, `comparison` or `diagnostic_questions`. For example, a person can ask for short numbered instructions instead of a comparison table. A separate review checks the whole contrast before retaining the chosen format. Without approval, the prose can still inform a plan without choosing its format. An edit also needs independent approval of the correction itself. These labels select a way of presenting work and confer no authority to run tools.

### Recent dialogue

The host can give `PartnerInsights` earlier messages from the same verified
agent, person, project and conversation. Supply the messages oldest first
and keep the current human turn separate. Use the trusted ingress projection.
Never accept a transcript from client metadata or a tool result.

```ruby
recent = [
  { role: :user, content: 'Which check should come first in a release review?' },
  { role: :assistant, content: 'I suggest rollback first. The other option is upgrade.' }
]
reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(
  content: 'Make the other one my default for future release reviews.',
  project_context: true, recent_turns: recent
)
```

In this example the earlier exchange identifies upgrade. The current message
establishes the intended duration and provides the exact quote for review.
The interpreter and independent reviewer receive earlier messages as quoted
data in `input.recent_turns`. They may use them to resolve a reference.
History provides no new evidence, instruction, permission or proof of delivery.
It creates no extra model call or observation. The reader keeps no separate
transcript after the host discards it.

An identifiable question can produce a `question` signal with `scope: 'turn'`.
Earlier dialogue may identify the subject when a follow-up asks about one
of its properties. Only the current question supplies evidence. A request
to compare options establishes no choice or lasting preference. The
`alternative` field requires an explicit human choice of one focus over
another in an `accepted` or `preference` signal.

The reader screens each fragment and keeps the newest contiguous messages.
A human message must pass Defense's `eligible_text?` and direct prose checks.
For a host-verified assistant reply, Defense's `eligible_result?` permits
links, Markdown tables and source code. Both roles retain credential,
identifier, control and authority checks. An assistant reply is context only.
A user message can stand alone. A reply stays with its user message. An
invalid, unsafe or oversized exchange stops selection of older exchanges.
The current human, prior records, complete candidates, instructions and schema
take priority. Review may drop additional old exchanges to fit its own budget.
With no eligible history the request keeps its original shape.
Language requires `lex-agentic-defense` 0.1.14 or later. Its
`Legion::Extensions::Agentic::Defense::EpistemicVigilance.conversation_revision` covers the Defense conversation
limits and Privatecore text policy. If that revision or Language partner
settings change during a turn, the reader declines pending requests and
discards outstanding results. A fresh reader screens the current human and
history under the new limits.
At debug level, `action=recent_turns` distinguishes `rejected_fragment`,
`history_budget` and `request_budget` without copying message text.

An explicitly linked `previous_response` keeps its existing limits. The same
reply appears only once at interpretation. A task-choice review can use its
screened conversation pair, while a review targeting a prior record still
uses only the matching reply clause. A delivered clarification omits recent
dialogue and the previous response.

### Answers to delivered questions

GAIA can supply one question after verifying that the human replied to its
delivered response in the same conversation, agent, person and project scope.
Pass this context only from the host. Keep the matching prior fact in the
authorized list with `same_thread: true`, its explicit scope and a source
of `explicit` or `inferred` from human evidence.

```ruby
reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(
  content: human_reply, prior: authorized_prior, project_context: project_context,
  clarification: { delivered: true, fact_id: fact_id, decision: 'reference' }
)
```

The `reference` decision concerns consulting an already approved local
reference for a need or opportunity. The `hypothesis` decision asks whether
to remember a preference or plan for an ongoing need.
The usual interpretation and review requests use a
temporary alias and the current human's complete reply in its original language.
They omit the earlier assistant response. Only a supported review can add
`clarification` to the returned turn. Its value is `confirmed`, `declined`,
`dismissed` or `withdrawn` for a request to stop future questions.

For an open question that originated in a personal dream, pass the exact
delivered line as `clarification[:question]` with `decision: 'hypothesis'`
and the matching tentative record. For a direct statement the host must
carry Memory's current `reason: 'needs_confirmation'` on that prior record.
Language leaves that reason out of the model input. Both stages receive
the line as quoted context. The person must express interest in pursuing
the subject in their own words. A bare affirmation or a copy of the question
supplies no support.
A brief refusal can still close the question after independent review.
The returned decision leaves the hypothesis tentative. A separate statement
from the person follows the ordinary evidence and review rules.

If the person corrects the scope of one prior preference, the linked question
can identify an omitted subject. For example, after a question about brief
summaries, “Only for slides. Give me details for code reviews.” can narrow the
summary preference and set a separate choice for code reviews. The first
sentence cannot also establish a default for all writing. Each correction
needs fresh words from the current reply and its own review. A correction
leaves the generic answer field empty.

An ambiguous reply, general praise, failed review or conflicting interpretation
leaves the field absent. A decision grants no new access. The host must recheck
scope, delivery and authorization before acting on the result.

### Partner settings

Configure `extensions.agentic.language.partner` in Legion settings. For example, a deployment can send fewer prior records, accept fewer proposals per turn and require stronger evidence for editing a record.

```json
{
  "extensions": {
    "agentic": {
      "language": {
        "partner": {
          "max_prior": 3,
          "max_items": 2,
          "max_evidence_bytes": 384,
          "min_action_confidence": 0.9,
          "reference_stop_words": ["ticket", "issue"]
        }
      }
    }
  }
}
```

The bounds in [settings.rb](lib/legion/extensions/agentic/language/settings.rb) apply to every request. Recent dialogue limits can increase within the ranges below. Other budgets may decrease and minimum evidence requirements may increase. Invalid values raise `ArgumentError` before interpretation. Omitted settings retain their defaults.

| Settings | Default behavior |
|---|---|
| `clarifications_enabled` | Defaults to `true`. Set to `false` to omit the question context and disable answer interpretation. |
| `max_input_bytes`, `max_request_bytes` | Accept 8,192 UTF-8 bytes per human message and 32,768 serialized bytes per extraction or review request. Reject an oversized current turn or required request in full. |
| `max_recent_messages`, `max_recent_bytes` | Keep up to 8 earlier messages (0–32) and 16,384 UTF-8 bytes (0–32,768) for their encoded JSON array. Set either to zero to disable recent dialogue. Tighter Defense `text_bytes` limits apply to humans and `result_bytes` to assistant replies. |
| `max_prior`, `max_previous_response_bytes`, `max_reply_bytes` | Send up to 10 scoped records and 2,048 bytes of prior response. A review can use one matching reply clause of at most 320 bytes. Zero disables the corresponding context. |
| `max_items`, `max_cues` | Allow 4 proposals per group and 6 cues per list. Relevant IDs cannot exceed either the cue or prior limit. A format choice needs a separate vote. |
| `max_topic_bytes`, `max_value_bytes`, `max_cue_bytes`, `max_evidence_bytes` | Each topic, concept value, cue and quotation can use 120, 320, 64 and 768 bytes respectively. Never shorten a claim to fit. |
| `max_signal_bytes`, `max_clauses`, `max_clause_bytes` | Offline grammar accepts up to 4,096 bytes and 8 clauses of 384 bytes each. A smaller input cap applies here too. |
| `min_assert_confidence`, `min_action_confidence`, `min_approach_confidence` | Require at least 0.5 for new assertions, 0.8 for prior actions and 0.8 for proposing an approach. A new assertion with required sources, an independent challenge or a product must meet both the assertion and action minimums. |
| `min_evidence_words`, `min_distinct_ratio`, `min_coverage`, `min_compact_coverage` | Require 2 words in new word-separated evidence, half of claim terms to be distinct, and at least one third of distinct terms to match human input. Compact scripts use character pairs and 0.2 coverage. |
| `min_match_strength`, `min_restatement_terms`, `max_continuation_references` | Accept ranks 1 through 4 by default. Rank 4 requires a full topic match. Require 3 distinct terms for corroboration and allow up to 2 same-topic records for a continuation. |
| `copy_word_threshold`, `copy_char_threshold` | Reject copied spans starting at 6 words or embedded quotations starting at 20 characters. Lower either threshold to reject shorter copies. |
| `stop_words`, `reference_stop_words` | Add single words to the built-in multilingual exclusions for grounding or reference matching. An exclusion can remove evidence without making a weak match stronger. |

Requiring `legion/extensions/agentic/language/settings` registers the extension defaults with Legion. Standalone readers and hosted readers share the same configuration. A core caller selecting context can read the configured bound directly.

```ruby
require 'legion/extensions/agentic/language/settings'

limit = Legion::Settings[:extensions][:agentic][:language][:partner][:max_prior]
```

Apply the limit across all supplied records, including related goals. Omit a thread hint if a smaller selection hides an alternative. A reader cannot use a truncated prior list to authorize a change. If partner settings change before interpretation or review finishes, discard the reader and start a new turn.

## Installation

```ruby
gem 'lex-agentic-language'
```

Dream callers may pass `source_occurrences: [{ field: :questions, text: original_text, origins: [source_reference] }]` to narration or `Legion::Extensions::Agentic::Language::Helpers::Dream.project`. Metadata matches the exact original evidence field and text. Screening, item limits and prompt packing remove origins with their text. Use `Legion::Extensions::Agentic::Language::Helpers::Dream.project(tick_results: results, evidence: evidence, source_occurrences: occurrences, include_sources: true)` to inspect `{ current:, source_occurrences: }` without inference or journal access. Omitting `include_sources` preserves the existing text-only projection. Source references add no prompt fields or durable source store.

Partner interpretation retains independently eligible complete human clauses from mixed input. Reported text and rejected commands cannot supply human evidence; their remaining paragraph stays excluded. A later direct statement in a new paragraph can be admitted, while correction and withdrawal checks retain the original turn.

An excluded exception or condition withholds the statement it qualifies, including when an unmatched quotation or fence prevents that condition from becoming a complete clause. Incomplete text and its remainder supply no evidence; unrelated complete statements remain usable. Evidence quotes must preserve quantity and unit boundaries. Text-only dream collection stops screening once each field reaches its item limit; supplied occurrence metadata can still attach origins from later matching duplicates without admitting additional items.

## Development

Pull request tests and dependency audits use the same pinned companion revisions. The Legion LLM 0.16.110 companion uses bounded PDF extraction without the pdf-reader dependency. Published Language runtime requirements remain in the gemspec.

```bash
bundle install
mkdir -p tmp
bundle exec rspec --format json --out tmp/rspec_results.json --format progress --out tmp/rspec_progress.txt
bundle exec rubocop -A
```

## License

MIT
