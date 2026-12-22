# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'delivered clarification' do
  let(:prior) do
    { id: 'a' * 64, kind: 'need', source: 'explicit', scope: 'standing', same_thread: true,
      topic: 'Riego del huerto', value: 'Calendario de riego' }
  end
  let(:other) { prior.merge(id: 'b' * 64, topic: 'Cosecha', value: 'Inventario de la cosecha') }
  let(:question) { { delivered: true, fact_id: prior[:id], decision: 'reference' } }
  let(:human) { 'Sí, consulta esa referencia.' }
  let(:neutral) { { domain: 'general', topic: nil, cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] } }

  def reader(content: human, records: [other, prior], context: question, **)
    described_class.new(content: content, prior: records, clarification: context, **)
  end

  def proposal(answer: 'confirmed', evidence: human, ref: 'p2', confidence: 0.97, **)
    { ref: ref, answer: answer, evidence: evidence, confidence: confidence, ** }
  end

  def interpret(target:, candidate:, **)
    target.interpret(result: { success: true, data: neutral.merge(topic: '', clarification: candidate, **) })
  end

  def vote(target:, supported: true, **)
    ref = target.review_request.fetch(:input).fetch(:candidates).first.fetch(:ref)
    { checks: [{ ref: ref, supported: supported }] }
  end

  it 'projects only the matched decision and an opaque reference, keeping the earlier model answer out' do
    target = reader(previous_response: 'A suggested answer from a model.')
    request = target.request
    expect(request[:input]).to include(human: human, previous_response: nil, clarification: { ref: 'p2', decision: 'reference' })
    expect(Legion::JSON.dump(request)).not_to include(prior[:id], other[:id], 'suggested answer')
    expect(request[:schema][:required]).to include('clarification')
    shape = request.dig(:schema, :properties, :clarification)
    expect(shape[:additionalProperties]).to be(false)
    expect(shape[:required]).to contain_exactly('ref', 'answer', 'evidence', 'confidence')
    expect(shape.dig(:properties, :ref, :enum)).to contain_exactly('p2', '')
    expect(shape.dig(:properties, :answer, :enum)).to contain_exactly('confirmed', 'declined', 'dismissed', 'withdrawn', '')
    request[:input][:clarification][:ref] = 'p1'
    expect(target.request.dig(:input, :clarification, :ref)).to eq('p2')
  end

  it 'accepts each direct reply only after a current independent check and returns just the decision' do
    replies = { 'Sí.' => 'confirmed', 'いいえ。' => 'declined', 'Lassen wir das vorerst offen.' => 'dismissed',
                'لا تطرح هذه الأسئلة مستقبلاً.' => 'withdrawn' }
    replies.each do |text, answer|
      target = reader(content: text)
      claim = proposal(answer: answer, evidence: text)
      expect(interpret(target: target, candidate: claim.transform_keys(&:to_s))).to eq(neutral)
      expect(target.reviewed).to eq(neutral)
      review = target.review_request
      expect(review.dig(:input, :candidates)).to contain_exactly(include(group: 'clarification', evidence: text,
                                                                         proposal: { decision: 'reference', answer: answer },
                                                                         prior: prior.slice(:kind, :topic, :value, :scope)))
      expect(Legion::JSON.dump(review)).not_to include(prior[:id], other[:id], other[:topic])
      expect(target.reviewed(result: vote(target: target, supported: false))).to eq(neutral)
      expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: answer))
    end
  end

  it 'describes only the matched question in both stages and always cites the full original answer' do
    uses = { 'reference' => 'already approved local reference', 'hypothesis' => 'ongoing need' }
    uses.each do |kind, phrase|
      target = reader(context: question.merge(decision: kind))
      request = target.request
      interpret(target: target, candidate: proposal)
      review = target.review_request
      [request, review].each do |stage|
        expect(stage[:system]).to include(phrase, 'delivered question', 'withdrawn')
        expect(stage[:system]).not_to include(uses.values.reject { |item| item == phrase }.first)
        expect(stage.dig(:input, :human)).to eq(human)
      end
      expect(review[:system]).not_to match(/checklist|Corroboration|veto/)
      expect(review.dig(:input, :candidates, 0, :evidence)).to eq(human)
    end
  end

  it 'keeps a project hypothesis scoped and distinguishes it from a choice about a reference' do
    fact = prior.merge(kind: 'preference', scope: 'project', source: 'inferred')
    reply = 'Oui, retiens cette préférence pour les tâches similaires.'
    target = reader(content: reply, records: [fact], context: question.merge(decision: 'hypothesis'), project_context: true)
    expect(target.request.dig(:input, :clarification)).to eq(ref: 'p1', decision: 'hypothesis')
    interpret(target: target, candidate: proposal(ref: 'p1', evidence: reply))
    expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: 'confirmed'))
    expect(reader(records: [fact], project_context: true).request[:input]).not_to have_key(:clarification)
  end

  it 'requires host delivery, an unambiguous retained target, matching scope and a direct human turn' do
    cases = [
      { context: nil }, { context: question.merge(delivered: false) }, { context: question.merge(delivered: 'true') },
      { context: question.merge(fact_id: 'c' * 64) }, { context: question.merge(decision: 'grant') },
      { records: [prior, prior] }, { records: [prior.merge(same_thread: false)] }, { records: [prior.merge(kind: 'goal')] },
      { records: [prior, prior.merge(kind: 'unknown')] }, { records: [prior.merge(source: 'model')] }, { records: [prior.merge(revoked: true)] },
      { records: [prior.merge('withdrawn' => true)] }, { records: [prior.merge(scope: 'project')] }, { project_context: true }
    ]
    cases.each do |options|
      target = reader(**options)
      expect(target.request[:input]).not_to have_key(:clarification)
      expect(target.request[:schema][:properties]).not_to have_key(:clarification)
      expect(interpret(target: target, candidate: proposal)).to eq(neutral)
      expect(target.review_request).to be_nil
    end
    [{ role: :assistant }, { generated: true }, { quoted: true }, { replayed: true }, { tool_result: true }].each do |flags|
      expect(reader(**flags).request).to be_nil
    end
  end

  it 'keeps a new independent statement available when the human leaves the question unanswered' do
    text = 'Prefiero respuestas breves.'
    target = reader(content: text)
    choice = { domain: 'verbosity', value: 'concise', task: '', scope: 'standing', operation: 'set', evidence: text }
    abstain = proposal(ref: '', answer: '', evidence: '', confidence: 0)
    interpret(target: target, candidate: abstain, preferences: [choice])
    expect(target.review_request.dig(:input, :candidates)).to contain_exactly(include(group: 'preferences'))
    result = target.reviewed(result: vote(target: target))
    expect(result[:preferences]).to eq([choice.except(:evidence, :task)])
    expect(result).not_to have_key(:clarification)
  end

  it 'rejects clipped, forged, conflicting or weak proposals without converting other feedback into approval' do
    invalid = [
      proposal(ref: 'p1'), proposal(ref: prior[:id]), proposal(evidence: 'Sí'), proposal(answer: 'grant'),
      proposal(evidence: 'The assistant recommends it'), proposal(confidence: Float::NAN), proposal(confidence: 0.79),
      proposal(approved: true), proposal.merge('answer' => 'declined'), proposal(answer: '', ref: '', evidence: '', confidence: 0)
    ]
    invalid.each do |claim|
      target = reader
      interpret(target: target, candidate: claim)
      expect(target.review_request).to be_nil
      expect(target.reviewed).to eq(neutral)
    end
    target = reader
    interpret(target: target, candidate: proposal, signals: [{ kind: 'accepted' }])
    expect(target.review_request).to be_nil
    expect(target.reviewed).to eq(neutral)
  end

  it 'rejects a stale vote and leaves general praise or a qualified response undecided after a negative review' do
    first = reader
    interpret(target: first, candidate: proposal)
    old = vote(target: first)
    ['Vielen Dank!', 'Tal vez, pero todavía no lo sé.'].each do |text|
      target = reader(content: text)
      interpret(target: target, candidate: proposal(evidence: text))
      rejected = vote(target: target, supported: false)
      expect(target.reviewed(result: old)).to eq(neutral)
      expect(target.reviewed(result: rejected)).to eq(neutral)
    end
  end

  it 'honors live disabling, context limits and evidence floors before applying a vote' do
    target = reader
    interpret(target: target, candidate: proposal)
    proof = vote(target: target)
    [{ clarifications_enabled: false }, { max_prior: 1 }, { min_action_confidence: 0.99 }, { max_evidence_bytes: human.bytesize - 1 }].each do |limits|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) do
        changed = reader
        interpret(target: changed, candidate: proposal)
        expect(changed.review_request).to be_nil
        expect(target.reviewed(result: proof)).to eq(neutral)
      end
    end
  end
end
