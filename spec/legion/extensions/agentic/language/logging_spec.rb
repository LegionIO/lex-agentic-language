# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'
require 'legion/extensions/agentic/language/runners/dream'

RSpec.describe Legion::Extensions::Agentic::Language, 'decision logging' do
  let(:events) { [] }
  let(:level) { :debug }
  let(:human) { 'Para mis informes prefiero respuestas breves.' }
  let(:reader) { Legion::Extensions::Agentic::Language::PartnerInsights.new(content: human, project_context: true) }
  let(:preference) { { domain: 'verbosity', value: 'concise', task: 'writing', scope: 'standing', operation: 'set', evidence: human } }
  let(:proposal) { { domain: 'writing', topic: '', cues: [], relevant_ids: [], preferences: [preference], signals: [], concepts: [] } }

  before do
    allow(Legion::Logging).to receive(:current_settings).and_return(level: level)
    allow(Legion::Logging).to receive(:configuration_generation).and_return(Object.new)
    allow(Legion::Logging).to receive(:emit_tagged) do |severity, message, **context|
      events << [severity, message, context]
    end
  end

  def messages(level)
    events.select { |severity, _| severity == level }.map { |_, message| message }
  end

  it 'explains a withheld source condition without logging the claim, source or quotation' do
    source = 'Una pausa implica un fallo'
    requirement = { scope: 'work', source: source, evidence: 'pausa implica un fallo', references: [] }
    item = { action: 'assert', kind: 'need', source: 'explicit', scope: 'standing', topic: 'informes', value: 'Lista para informes',
             ref: '', cues: [], confidence: 0.9, evidence: human, evidence_requirement: requirement }
    view = Legion::Extensions::Agentic::Language::PartnerInsights.new(content: "#{human} #{source}.")
    view.interpret(result: proposal.merge(concepts: [item]))
    expect(view.reviewed[:concepts]).to be_empty
    expect(messages(:debug)).to include(a_string_including('status=withheld reason=invalid_evidence_requirement'))
    expect(events.inspect).not_to include(human, source, requirement[:evidence], item[:value])
  end

  it 'distinguishes recent dialogue screening, encoded history limits and remaining request space' do
    earlier = { role: :user, content: 'Describe the release report.' }
    answer = { role: :assistant, content: "#{'Read the deployment report. ' * 50}See [details](https://example.org/guide)." }
    rows = [earlier, answer]
    empty = described_class.extraction_request(content: human)
    rejected = [earlier, answer.merge(content: "~~~\ncontact person@example.com\n~~~")]
    expect(described_class.extraction_request(content: human, recent_turns: rejected)).to eq(empty)
    [{ max_recent_bytes: Legion::JSON.dump(rows).bytesize - 1 },
     { max_request_bytes: Legion::JSON.dump(empty).bytesize }].each do |limits|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) do
        expect(described_class.extraction_request(content: human, recent_turns: rows)).to eq(empty)
      end
    end
    expect(messages(:debug)).to include(a_string_including('action=recent_turns', 'reason=rejected_fragment role=assistant'),
                                        a_string_including('action=recent_turns', 'reason=history_budget'),
                                        a_string_including('action=recent_turns', 'reason=request_budget stage=interpretation'))
    expect(events.inspect).not_to include(earlier[:content], answer[:content], 'person@example.com')
  end

  it 'reports actual UTF-8 request sizes, admitted groups and independent verdicts' do
    request = reader.request
    reader.interpret(result: proposal)
    review = reader.review_request
    ref = review.dig(:input, :candidates, 0, :ref)
    result = reader.reviewed(result: { checks: [{ ref: ref, supported: false }] })

    expect(result[:preferences]).to be_empty
    expect(messages(:debug)).to include(a_string_including("request_bytes=#{Legion::JSON.dump(request).bytesize}",
                                                           "human_bytes=#{human.bytesize}", 'project_context=true'))
    expect(messages(:debug)).to include(a_string_including('candidates=1 groups=preferences', "request_bytes=#{Legion::JSON.dump(review).bytesize}"))
    expect(messages(:info)).to include(a_string_including('status=grounded domain=writing proposed=1', 'preferences=1'),
                                       a_string_including('action=partner_review status=complete candidates=1 supported=0 rejected=1 preferences=0'))
    expect(messages(:debug)).to include(a_string_including('status=selected', 'proposed=1 retained=1 rejected=0'))
    expect(messages(:info)).to include(a_string_including('status=grounded', 'proposed=1 retained=1 rejected=0'),
                                       a_string_including('status=complete', 'proposed=1 retained=0 withheld=0'))
    expect(events.inspect).not_to include(human, ref, preference[:value])
  end

  it 'shows whether a current-turn check was offered, grounded and independently supported' do
    check = '¿Conservan los informes breves las fuentes principales?'
    direction = { check: check, countercheck: '', ref: '', evidence: human }
    reader.request
    reader.interpret(result: proposal.merge(direction: direction))
    candidates = reader.review_request.fetch(:input).fetch(:candidates)
    expect(candidates.map { |candidate| candidate[:group] }).to eq(%w[preferences direction])
    votes = candidates.map { |candidate| { ref: candidate[:ref], supported: candidate[:group] != 'direction' } }
    reader.reviewed(result: { checks: votes })
    expect(messages(:debug)).to include(a_string_including('status=prepared', 'direction_offered=true'))
    expect(messages(:info)).to include(a_string_including('status=grounded', 'direction_proposed=true direction_grounded=true'),
                                       a_string_including('status=complete', 'direction=false'))
  end

  it 'reports both schema options when a saved objective can accompany the diagnostic' do
    text = 'Mi mostri la lista che hai preparato per lo stand delle cartoline?'
    task = { id: 'goal', kind: 'goal', scope: 'project', source: 'explicit',
             topic: 'stand delle cartoline', value: 'Preparare una lista di controllo per lo stand delle cartoline a ogni fiera.' }
    source = Legion::Extensions::Agentic::Language::PartnerInsights.new(content: text, prior: [task], project_context: true)
    expect(source.request[:schema][:properties]).to include(:direction, :work_request)
    expect(messages(:debug)).to include(a_string_including('direction_offered=true work_request_offered=true'))
  end

  it 'distinguishes an empty answer from failed grounding and a candidate rejected before review' do
    reader.interpret(result: proposal.merge(preferences: []))
    reader.interpret(result: proposal.merge(preferences: [preference.merge(evidence: 'Different human words')]))
    expect(messages(:info)).to include(a_string_including('proposed=0 retained=0 rejected=0'),
                                       a_string_including('proposed=1 retained=0 rejected=1'))

    denied = Legion::Extensions::Agentic::Language::PartnerReview.new(
      human: human, turn: { preferences: [preference.except(:evidence)] }, evidence: {}
    )
    expect(denied.review_request).to be_nil
    expect(messages(:debug)).to include(a_string_including('reason=no_candidates', 'proposed=1 retained=0 rejected=1'))
  end

  it 'reports a supported format withheld when its correction was rejected' do
    original = { id: 'a' * 64, kind: 'preference', topic: 'PR reviews', value: 'Short draft', scope: 'project' }
    change = original.except(:id).merge(action: 'correct', ref: original[:id], approach: 'checklist', source: 'explicit', confidence: 0.96)
    text = 'For PR reviews, I would now like a checklist.'
    review = Legion::Extensions::Agentic::Language::PartnerReview.new(
      human: text, prior: [original], turn: { concepts: [change] }, evidence: { change => text }
    )
    votes = review.review_request.dig(:input, :candidates).map { |item| { ref: item[:ref], supported: item[:group] == 'approach' } }
    expect(review.reviewed(result: { checks: votes })[:concepts]).to be_empty
    expect(messages(:info)).to include(a_string_including('supported=1 rejected=1', 'proposed=2 retained=0 withheld=1'))
    expect(events.inspect).not_to include(text, original[:id])
  end

  it 'explains skipped turns, budget refusals, missing candidates and malformed votes' do
    expect(described_class.extraction_request(content: human, sensitive: true)).to be_nil
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_request_bytes: 32 } } } }) do
      expect(described_class.extraction_request(content: human)).to be_nil
    end
    reader.interpret(result: proposal.merge(preferences: []))
    expect(reader.review_request).to be_nil
    reader.interpret(result: proposal)
    reader.review_request
    expect(reader.reviewed(result: { checks: [{ ref: 'stale-canary', supported: true }] })[:preferences]).to be_empty
    expect(messages(:debug)).to include(a_string_including('reason=not_direct_turn'), a_string_including('reason=no_candidates'))
    expect(messages(:warn)).to include(a_string_including('reason=request_budget', 'limit=32'), a_string_including('reason=invalid_votes'))
    expect(events.inspect).not_to include(human, 'stale-canary')
  end

  context 'at warning level' do
    let(:level) { :warn }

    it 'relies on the configured logger for filtering without changing the outcome' do
      reader.interpret(result: proposal)
      ref = reader.review_request.dig(:input, :candidates, 0, :ref)
      expect(reader.reviewed(result: { checks: [{ ref: ref, supported: true }] })[:preferences]).to contain_exactly(include(scope: 'project'))
      expect(messages(:debug) + messages(:info)).to be_empty
      reader.interpret(result: { unexpected: 'model-canary' })
      expect(messages(:warn)).to include(a_string_including('reason=invalid_response'))
      expect(events.inspect).not_to include('model-canary')
    end
  end

  context 'with a private inner voice' do
    let(:voice) { Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::InnerVoice.new }
    let(:client) { Legion::Extensions::Agentic::Language::InnerSpeech::Client.new(voice: voice) }
    let(:text) { 'A synthetic thought for the next pass.' }

    it 'reports the state and activity of every operation without copying a thought or topic' do
      client.inner_speak(content: text, topic: 'topic-canary')
      client.inner_plan(content: text)
      client.inner_question(content: text)
      client.inner_debate(content_a: text, content_b: text)
      client.switch_inner_voice(voice_type: :curious)
      client.inner_interrupt(content: text)
      client.break_inner_rumination(redirect_topic: 'redirect-canary')
      client.recent_inner_speech
      client.inner_narrative
      client.update_inner_speech
      client.inner_speech_stats

      actions = events.map { |_, message| message[/\Aaction=(\w+)/, 1] }
      expect(actions).to match_array(Legion::Extensions::Agentic::Language::InnerSpeech::Runners::InnerSpeech.public_instance_methods(false).map(&:to_s))
      expect(messages(:info)).to include('action=switch_inner_voice active_voice=curious')
      expect(messages(:info)).to include(a_string_including('action=update_inner_speech stream_size=7', 'urgent=1'))
      expect(events.inspect).not_to include(text, 'topic-canary', 'redirect-canary')
    end

    it 'distinguishes a partial debate from refused writes at capacity' do
      limit = Legion::Extensions::Agentic::Language::InnerSpeech::Helpers::Constants::MAX_STREAM_LENGTH
      (limit - 1).times { voice.speak(content: text) }
      expect(client.inner_debate(content_a: text, content_b: text)).to include(count: 1)
      expect(client.inner_debate(content_a: text, content_b: text)).to include(count: 0)
      %i[inner_speak inner_plan inner_question inner_interrupt].each do |action|
        expect(client.public_send(action, content: text)).to eq(success: false, reason: :stream_full)
        expect(messages(:warn)).to include("action=#{action} status=skipped reason=stream_full")
      end
      expect(client.switch_inner_voice(voice_type: 'invalid-canary')).to eq(success: false, reason: :invalid_voice)
      expect(messages(:warn)).to include(a_string_including('added=1 requested=2'), a_string_including('added=0 requested=2'),
                                         a_string_including('reason=invalid_voice'))
      expect(events.inspect).not_to include(text, 'invalid-canary')
    end
  end

  it 'reports cached reads, scoped journal counts and frame statistics' do
    knowledge = Legion::Extensions::Agentic::Language::Language::Client.new
    knowledge.summarize(domain: :testing)
    knowledge.what_do_i_know(domain: :testing)
    knowledge.can_answer_wonder?(wonder: { domain: :testing })
    knowledge.knowledge_map
    knowledge.language_stats
    narrator = Legion::Extensions::Agentic::Language::Narrator::Client.new
    narrator.recent_entries
    narrator.entries_since(since: Time.now.utc)
    narrator.mood_history
    narrator.current_narrative
    narrator.narrator_stats
    Legion::Extensions::Agentic::Language::FrameSemantics::Helpers::Client.new.frame_semantics_stats

    expect(messages(:debug)).to include(a_string_including('action=what_do_i_know refreshed=false'),
                                        a_string_including('action=can_answer_wonder answerable=false'),
                                        'action=knowledge_map domains=1', 'action=language_stats cached_domains=1',
                                        'action=recent_entries returned=0 total=0', 'action=entries_since returned=0',
                                        'action=mood_history filtered=false returned=0', 'action=current_narrative available=false',
                                        a_string_including('action=narrator_stats entries=0'), a_string_including('action=frame_semantics_stats frames=0'))
  end

  context 'with a queued dream' do
    let(:runner) { Legion::Extensions::Agentic::Language::Runners::Dream }
    let(:operation) { 'a' * 64 }
    let(:question) { 'What would the earlier reader do?' }
    let(:answer) { 'I would check the earlier reader with one saved record.' }
    let(:stop) { :end_turn }

    before do
      now = 100.0
      allow(Process).to receive(:clock_gettime).and_call_original
      allow(Process).to receive(:clock_gettime).with(Process::CLOCK_MONOTONIC) { now }
      allow(Legion::LLM).to receive(:started?).and_return(true)
      allow(Legion::LLM).to receive(:chat) do
        now += 0.025
        Legion::LLM::Inference::Response.build(request_id: 'test', conversation_id: 'test',
                                               message: { role: :assistant, content: answer }, stop: { reason: stop })
      end
      client = Legion::Extensions::Agentic::Language::Narrator::Client.new
      narrator = lambda do |**|
        client.narrate(identity: 'owner-canary', dream_scope: 'scope-canary',
                       cognitive_state: { source: :dream, evidence: { questions: [question] } })
      end
      commit = lambda do |narration:|
        now += 2
        { success: narration[:success], status: narration[:success] ? :reviewed : :deferred }
      end
      described_class.bind_dream_review!(handler: lambda do |**_opts, &review|
        review.call(narrator: narrator, selection: {}, context: {}, commit: commit)
      end)
    end

    after { described_class.bind_dream_review!(handler: nil) }

    it 'emits one native marker before each regular and queued dream call with the exact UTF-8 sizes' do
      expected = []
      allow(Legion::LLM).to receive(:chat) do |messages:, system:, **|
        name = expected.empty? ? :narration : :dream_narration
        message = messages.fetch(0).fetch(:content)
        expected << "action=gaia_llm_call source=lex-agentic-language operation=#{name} api=chat " \
                    "input_bytes=#{message.bytesize} system_bytes=#{system.bytesize}"
        expect(messages(:unknown)).to eq(expected)
        Legion::LLM::Inference::Response.build(request_id: 'test', conversation_id: 'test',
                                               message: { role: :assistant, content: answer }, stop: { reason: :end_turn })
      end
      client = Legion::Extensions::Agentic::Language::Narrator::Client.new
      client.narrate(cognitive_state: { curiosity: { top_question: '¿Qué falta?' } })
      runner.review(operation_id: operation)
      expect(Legion::LLM).to have_received(:chat).twice
      expect(messages(:unknown)).to eq(expected)
    end

    it 'emits no model marker for an empty turn, a screened dream or offline narration' do
      client = Legion::Extensions::Agentic::Language::Narrator::Client.new
      client.narrate
      client.narrate(cognitive_state: { source: :dream, evidence: { questions: [''] } })
      allow(Legion::LLM).to receive(:started?).and_return(false)
      runner.review(operation_id: operation)
      expect(Legion::LLM).not_to have_received(:chat)
      expect(messages(:unknown)).to be_empty
    end

    it 'separates actual model time from commit and records one terminal receipt' do
      expect(runner.review(operation_id: operation, task_id: 9)).to eq(success: true, status: :reviewed)
      expect(messages(:debug)).to include(a_string_including('action=dream_narration status=prepared fields=1 items=1'))
      expect(messages(:info)).to include(a_string_including('action=dream_model status=completed', "reply_bytes=#{answer.bytesize}", 'duration_ms=25.0'))
      expect(events.select { |_, text| text == 'action=dream_review status=reviewed' }).to contain_exactly([:info, anything, hash_including(task_id: 9)])
      expect(events.inspect).not_to include(operation, 'owner-canary', 'scope-canary', question, answer)
    end

    it 'propagates the original model error and reports no completion' do
      failure = IOError.new('transport-canary')
      allow(Legion::LLM).to receive(:chat).and_raise(failure)
      expect { runner.review(operation_id: operation) }.to(raise_error { |raised| expect(raised).to equal(failure) })
      expect(messages(:unknown)).to contain_exactly(a_string_including('operation=dream_narration api=chat'))
      expect(messages(:warn)).to include(a_string_including('action=dream_model status=interrupted', 'duration_ms='))
      expect(events.inspect).not_to include('transport-canary', 'status=reviewed')
    end

    context 'with a truncated reply' do
      let(:stop) { :max_tokens }

      it 'distinguishes a rejected model reply from a committed journal' do
        expect(runner.review(operation_id: operation)).to eq(success: false, status: :deferred)
        expect(messages(:warn)).to include(a_string_including('reason=max_tokens'))
        expect(messages(:debug)).to include(a_string_including('reason=unusable_narration'), 'action=dream_review status=deferred')
        expect(events.inspect).not_to include('status=reviewed', answer)
      end
    end
  end
end
