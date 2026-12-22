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
    expect(events.inspect).not_to include(human, ref, preference[:value])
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
