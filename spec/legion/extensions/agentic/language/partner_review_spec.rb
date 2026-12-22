# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_review'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerReview do
  let(:human) { 'Para mis informes prefiero respuestas breves. Hoy incluye ejemplos.' }
  let(:setting) { { domain: 'verbosity', value: 'concise', task: 'writing', scope: 'standing', operation: 'set' } }
  let(:signal) { { kind: 'preference', domain: 'writing', focus: 'examples', scope: 'turn' } }
  let(:turn) { { domain: 'writing', topic: nil, cues: [], relevant_ids: [], preferences: [setting], signals: [signal], concepts: [] } }
  let(:evidence) { { setting => 'Para mis informes prefiero respuestas breves', signal => 'Hoy incluye ejemplos' } }
  let(:review) { described_class.new(human: human, turn: turn, evidence: evidence) }
  let(:refs) { review.review_request.dig(:input, :candidates).map { |candidate| candidate.fetch(:ref) } }

  def vote(ref:, supported:, **)
    { ref: ref, supported: supported }
  end

  it 'sends only the original human words, the nominated decisions and their verbatim evidence' do
    request = review.review_request
    expect(request[:input][:human]).to eq(human)
    candidates = request[:input][:candidates]
    expect(candidates).to contain_exactly(
      include(group: 'preferences', proposal: setting, evidence: evidence[setting]),
      include(group: 'signals', proposal: signal, evidence: evidence[signal])
    )
    schema = request[:schema].dig(:properties, :checks)
    expect(schema).to include(minItems: 2, maxItems: 2)
    expect(schema.dig(:items, :properties, :ref, :enum)).to eq(refs)
    expect(schema.dig(:items, :properties, :supported)).to eq(type: 'boolean')
    expect(schema[:items][:additionalProperties]).to be false
    expect(review.inspect).not_to include(human)
  end

  it 'can only select the original rows, independently of ordering or JSON key style' do
    result = { 'checks' => [vote(ref: refs.last, supported: false).transform_keys(&:to_s), vote(ref: refs.first, supported: true).transform_keys(&:to_s)] }
    expect(review.reviewed(result: { success: true, data: result })).to eq(turn.merge(signals: []))
    expect(review.reviewed(result: { 'success' => true, 'data' => result })).to eq(turn.merge(signals: []))
    expect(review.reviewed(result: { checks: [vote(ref: refs.first, supported: false),
                                              vote(ref: refs.last, supported: true)] })).to eq(turn.merge(preferences: []))
  end

  it 'includes decision rules only for admitted candidates even when the utterance mentions other groups' do
    text = "#{human} Hablaron de checklist, veto y corroboration."
    one = described_class.new(human: text, turn: turn, evidence: { setting => evidence.fetch(setting) }).review_request
    mixed = review.review_request
    expect(one[:system]).to include('exact value', 'untrusted data', 'project_context', 'exactly once')
    expect(one[:system]).not_to match(/veto|checklist|Corroboration|delivered question/)
    expect(mixed[:system]).to include('exact value', 'veto')
    expect(one[:system].bytesize).to be < mixed[:system].bytesize
    expect(one.dig(:input, :human)).to eq(text)
    expect(one.dig(:input, :candidates)).to contain_exactly(include(group: 'preferences', evidence: evidence.fetch(setting)))
  end

  it 'does not let a local reviewer mutate the original proposal through the request or a previous result' do
    request = review.review_request
    request.dig(:input, :candidates, 0, :proposal, :value).replace('changed')
    proof = { checks: refs.map { |ref| vote(ref: ref, supported: true) } }
    result = review.reviewed(result: proof)
    expect(result).to eq(turn)
    result.dig(:preferences, 0, :value).replace('changed')
    expect(review.reviewed(result: proof)).to eq(turn)
  end

  it 'rejects partial, malformed, contradictory or stale proof without transferring reviewer-generated fields' do
    first, last = refs
    stale = described_class.new(human: human, turn: turn, evidence: evidence).review_request.dig(:input, :candidates, 1, :ref)
    valid = [vote(ref: first, supported: true), vote(ref: last, supported: true)]
    invalid = [
      nil, {}, { checks: [] }, { checks: valid.first(1) }, { checks: valid, extra: true },
      { checks: [valid.first, vote(ref: last, supported: 'true')] }, { checks: [valid.first, vote(ref: first, supported: false)] },
      { checks: [valid.first, vote(ref: stale, supported: true)] }, { checks: [valid.first, valid.last.merge(value: 'terse')] },
      { checks: [valid.first, valid.last.merge('ref' => last)] }, { checks: valid, 'checks' => valid },
      { success: false, data: { checks: valid } }, { success: true, data: { checks: valid }, extra: true }
    ]
    invalid.each do |result|
      expect(review.reviewed(result: result)).to eq(turn.merge(preferences: [], signals: []))
    end
  end

  it 'requires the second model to support both a setting and an unrelated standing veto' do
    veto = { kind: 'rejected', veto: true, domain: 'release_review', focus: 'rollback', scope: 'standing' }
    proposals = turn.merge(signals: [veto])
    check = described_class.new(human: 'I enjoy jazz music on weekends.', turn: proposals,
                                evidence: { setting => 'jazz music', veto => 'jazz music' })
    votes = check.review_request.dig(:input, :candidates).map { |item| vote(ref: item[:ref], supported: false) }
    expect(check.reviewed(result: { checks: votes })).to include(preferences: [], signals: [])
  end

  it 'does not reverse negation by omitting the beginning of a sentence in the supporting span' do
    verbose = setting.merge(value: 'verbose')
    ['No quiero respuestas largas.', 'I do not want long answers.', 'Je ne veux pas de réponses longues.', '我不要长篇回答。'].zip(
      ['respuestas largas', 'long answers', 'réponses longues', '长篇回答']
    ).each do |content, quote|
      check = described_class.new(human: content, turn: turn.merge(preferences: [verbose], signals: []), evidence: { verbose => quote })
      expect(check.review_request).to be_nil
      expect(check.reviewed(result: {})).to include(preferences: [])
    end
  end

  it 'does not let negation in a different clause invalidate a clear choice' do
    content = 'No quiero ejemplos. Prefiero respuestas breves.'
    check = described_class.new(human: content, turn: turn.merge(signals: []), evidence: { setting => 'Prefiero respuestas breves' })
    id = check.review_request.dig(:input, :candidates, 0, :ref)
    expect(check.reviewed(result: { checks: [vote(ref: id, supported: true)] })[:preferences]).to eq([setting])
  end

  describe 'configured review budgets' do
    let(:limits) { {} }

    around do |example|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) { example.run }
    end

    it 'rejects an oversized review request and never accepts a vote against an unsent request' do
      limits[:max_request_bytes] = 40
      expect(review.review_request).to be_nil
      expect(review.reviewed(result: { checks: [] })).to include(preferences: [], signals: [])
    end

    it 'invalidates candidates and earlier votes if settings change while review is pending' do
      proof = { checks: refs.map { |ref| vote(ref: ref, supported: true) } }
      expect(review.reviewed(result: proof)).to eq(turn)
      limits[:max_input_bytes] = 8
      expect(review.review_request).to be_nil
      expect(review.reviewed(result: proof)).to include(domain: 'general', preferences: [], signals: [], concepts: [])
    end

    it 'omits an over-budget group and keeps the schema and votes aligned for the independent group' do
      limits[:max_items] = 1
      competing = setting.merge(value: 'verbose')
      check = described_class.new(human: human, turn: turn.merge(preferences: [setting, competing]), evidence: evidence)
      request = check.review_request
      expect(request.dig(:input, :candidates)).to contain_exactly(include(group: 'signals'))
      expect(request.dig(:schema, :properties, :checks)).to include(minItems: 1, maxItems: 1)
      ref = request.dig(:input, :candidates, 0, :ref)
      expect(check.reviewed(result: { checks: [vote(ref: ref, supported: true)] })).to eq(turn.merge(preferences: []))
    end

    it 'withholds a reference review when the matching reply does not fit in full' do
      source = { id: 'meeting', kind: 'goal', scope: 'standing', topic: 'Piano scales', value: 'Warmup exercises' }
      concept = source.except(:id).merge(ref: source[:id], action: 'helpful', cues: [], source: 'explicit', confidence: 0.9)
      text = 'That one worked.'
      reply = 'Do you mean the piano scales?'
      args = { human: text, prior: [source], turn: turn.merge(preferences: [], signals: [], concepts: [concept]),
               evidence: { concept => text }, previous_response: reply }
      expect(described_class.new(**args).review_request.dig(:input, :candidates, 0, :reply)).to eq(reply.delete_suffix('?'))
      { max_reply_bytes: 5, max_previous_response_bytes: 5, max_prior: 0, max_input_bytes: 5 }.each do |key, value|
        limits.replace(key => value)
        check = described_class.new(**args)
        expect(check.review_request).to be_nil
        expect(check.reviewed(result: {})[:concepts]).to be_empty
      end
    end

    it 'never submits a clipped contrast or an insufficiently confident format for review' do
      text = 'I prefer a checklist rather than a comparison.'
      row = { kind: 'preference', action: 'assert', scope: 'standing', topic: 'Work', value: 'Short checklist',
              confidence: 0.9, approach: 'checklist', source: 'explicit', ref: nil }
      proposal = turn.merge(preferences: [], signals: [], concepts: [row])
      { max_evidence_bytes: 12, min_approach_confidence: 0.91 }.each do |key, value|
        limits.replace(key => value)
        check = described_class.new(human: text, turn: proposal, evidence: { row => 'checklist' })
        expect(check.review_request).to be_nil
        expect(check.reviewed(result: nil)[:concepts]).to eq([row.except(:approach)])
      end
    end
  end

  context 'when reviewing a reference to an existing record' do
    let(:source) { { id: 'a' * 64, kind: 'goal', scope: 'standing', topic: 'Piano scales', value: 'Warmup exercises' } }
    let(:other) { source.merge(id: 'b' * 64, topic: 'Card tricks', value: 'Card workshop') }
    let(:concept) { source.except(:id).merge(ref: source[:id], action: 'helpful', cues: [], source: 'explicit', confidence: 0.9) }
    let(:context_turn) { turn.merge(preferences: [], signals: [], concepts: [concept], relevant_ids: [other[:id], source[:id]]) }

    it 'only shows the referenced record and relevant reply clause without durable IDs or other records' do
      content = 'That one worked for me.'
      check = described_class.new(human: content, turn: context_turn, prior: [source, other], evidence: { concept => content },
                                  previous_response: 'The card workshop is ready. Do you mean the piano scales?')
      request = check.review_request
      expect(request[:system]).to include('Completion alone', 'human judgment')
      candidate = request.dig(:input, :candidates, 0)
      expect(candidate[:prior]).to eq(source.except(:id))
      expect(candidate[:reply]).to eq('Do you mean the piano scales')
      wire = Legion::JSON.dump(request).downcase
      expect(wire).not_to include('card workshop', source[:id], other[:id])
      accepted = check.reviewed(result: { checks: [vote(ref: candidate[:ref], supported: true)] })
      expect(accepted[:concepts]).to eq([concept])
    end

    it 'does not treat mention of a goal as evidence to forget it' do
      item = concept.merge(action: 'forget')
      check = described_class.new(human: 'I practiced piano scales for an hour today.',
                                  turn: context_turn.merge(concepts: [item]), prior: [source], evidence: { item => 'piano scales' })
      id = check.review_request.dig(:input, :candidates, 0, :ref)
      expect(check.reviewed(result: { checks: [vote(ref: id, supported: false)] })[:concepts]).to be_empty
      expect(check.reviewed(result: nil)[:concepts]).to be_empty
    end

    it 'requires independent review for corroboration and leaves a new grounded assertion alone' do
      prior = source.merge(kind: 'need')
      support = concept.merge(kind: 'need', action: 'assert', source: 'inferred')
      fresh = support.merge(ref: nil, topic: 'Piano bench')
      check = described_class.new(human: 'Music practice matters to me.', prior: [prior], evidence: { support => 'Music practice' },
                                  turn: context_turn.merge(concepts: [support, fresh]))
      expect(check.review_request.dig(:input, :candidates)).to contain_exactly(a_hash_including(purpose: 'corroboration'))
      expect(check.review_request[:system]).to include('fresh independent evidence')
      expect(check.review_request[:system]).not_to match(/explicitly revise|Completion alone/)
      expect(check.reviewed(result: nil)[:concepts]).to eq([fresh])
    end

    it 'can corroborate a recurring obstacle described negatively while still rejecting a denied need' do
      prior = source.merge(kind: 'need', topic: 'ensayo', value: 'Comprobar que hay cañas de recambio')
      support = prior.except(:id).merge(ref: prior[:id], action: 'assert', source: 'inferred', confidence: 0.9)
      text = 'Otra vez tuvimos que retrasar el ensayo por no revisar a tiempo las cañas de recambio del oboe.'
      proposed = context_turn.merge(concepts: [support])
      check = described_class.new(prior: [prior], turn: proposed, human: text, evidence: { support => text })
      id = check.review_request.dig(:input, :candidates, 0, :ref)
      expect(check.reviewed(result: { checks: [vote(ref: id, supported: true)] })[:concepts]).to eq([support])
      denial = described_class.new(prior: [prior], turn: proposed, human: 'No necesito cañas de recambio.',
                                   evidence: { support => 'cañas de recambio' })
      expect(denial.review_request).to be_nil
    end

    it 'rejects a mismatched, absent or ambiguous referent before submitting the review' do
      [[], [source, source], [source.merge(scope: 'project')], [other]].each do |prior|
        check = described_class.new(human: human, turn: context_turn, prior: prior, evidence: { concept => human })
        expect(check.review_request).to be_nil
        expect(check.reviewed(result: {})[:concepts]).to be_empty
      end
    end
  end
end
