# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'reviewing an omitted work format' do
  let(:occasion) { 'For each dispatch rehearsal' }
  let(:task) { "#{occasion} I need a reusable recovery checklist after a failed parcel transfer." }
  let(:question) { 'Which passages in the dispatch and recovery manuals support each item?' }
  let(:proof) { 'Use dispatch.md and recovery.md as the sources' }
  let(:claim) { 'a restart guarantees exactly one parcel' }
  let(:challenge) { "Have another reviewer independently challenge the claim that #{claim}." }
  let(:text) { "#{task} #{question} #{proof}. #{challenge}" }
  let(:documents) { %w[dispatch.md recovery.md] }
  let(:retained_source) { { source: 'dispatch.md and recovery.md', scope: 'item', references: documents } }
  let(:citation) { { coverage: 'each_item', source_phrase: '', references: documents, evidence: proof } }
  let(:assessment) { { kind: 'independent_challenge', claim: claim, evidence: challenge } }
  let(:item) do
    { kind: 'need', action: 'assert', scope: 'standing', topic: 'recovery checklist with cited passages',
      value: 'A reusable recovery checklist after a failed parcel transfer with citations from the dispatch manuals',
      cues: [], source: 'explicit', confidence: 0.95, ref: '', evidence: "#{task} #{question}",
      evidence_requirement: citation, review_requirement: assessment, deliverable_requirement: [] }
  end
  let(:base) { { domain: 'general', topic: '', cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] } }

  def read(entry: item, content: text, proposals: base, **context)
    reader = described_class.new(content: content, **context)
    draft = reader.interpret(result: proposals.merge(concepts: entry.is_a?(Array) ? entry : [entry]))
    expect(draft[:concepts]).to be_empty
    expect(reader.reviewed[:concepts]).to be_empty
    reader
  end

  private

  def vote(view, timing: 'repeated_events', witness: occasion, coverage: 'each_item', supported: true)
    rows = view.review_request.fetch(:input).fetch(:candidates)
    { checks: rows.map { |row| { ref: row.fetch(:ref), supported: supported } },
      recurrence: timing, recurrence_evidence: witness, coverage: coverage }
  end

  it 'reviews one product on its own recurring use, with timing independent of individual citations' do
    view = read
    ballot = view.review_request
    input = ballot.fetch(:input)
    candidate = input[:candidates].fetch(0)
    expect(input.values_at(:recurrence_ref, :coverage_ref)).to eq([candidate[:ref], candidate[:ref]])
    expect(input[:candidates]).to contain_exactly(include(group: 'concepts', purpose: 'deliverable',
                                                          evidence_by_requirement: { deliverable_requirement: task, review_requirement: challenge,
                                                                                     evidence_requirement: proof }))
    expect(ballot[:schema][:required]).to match_array(%w[checks coverage recurrence recurrence_evidence])
    expect(ballot.inspect).not_to include('review_recurrence')
    expect(view.reviewed(result: vote(view, coverage: 'whole_work')).dig(:concepts, 0, :evidence_requirement, :scope)).to eq('work')

    accepted = view.reviewed(result: vote(view))
    expect(accepted[:concepts]).to contain_exactly(include(kind: 'need', scope: 'standing', value: item[:value],
                                                           deliverable_requirement: { format: 'checklist', criteria: [] },
                                                           evidence_requirement: retained_source,
                                                           review_requirement: assessment.except(:evidence)))
    expect(accepted[:preferences]).to be_empty
    expect(accepted.inspect).not_to include(task, proof, challenge, 'review_recurrence', 'review_coverage', 'recurrence_evidence')
  end

  it 'uses the original document span when the complete request was copied into the label' do
    [proof, 'use dispatch.md and recovery.md'].each do |label|
      view = read(entry: item.merge(evidence_requirement: citation.merge(source_phrase: label)), project_context: true)
      input = view.review_request.fetch(:input)
      expect(input.dig(:candidates, 0, :evidence_by_requirement, :evidence_requirement)).to eq(proof)
      stored = view.reviewed(result: vote(view))[:concepts]
      expect(stored).to contain_exactly(include(scope: 'project', deliverable_requirement: include(format: 'checklist'), evidence_requirement: retained_source))
    end
  end

  it 'reviews the same copied source label on a fully quoted product and keeps its literal criteria' do
    specified = { format: 'checklist', criteria: ['failed parcel transfer', 'reusable'], evidence: task }
    proposed = item.merge(deliverable_requirement: [specified])
    [proof, proof.downcase].each do |label|
      entry = proposed.merge(evidence_requirement: citation.merge(source_phrase: label))
      view = read(entry: entry, project_context: true)
      input = view.review_request.fetch(:input)
      target = input.fetch(:candidates).first
      expect(input.values_at(:recurrence_ref, :coverage_ref)).to eq([target[:ref], target[:ref]])
      expect(target[:evidence_by_requirement]).to eq(evidence_requirement: proof, review_requirement: challenge, deliverable_requirement: task)
      expect(view.reviewed(result: vote(view).except(:recurrence))[:concepts]).to be_empty
      expect(view.reviewed(result: vote(view, timing: 'one_event'))[:concepts]).to be_empty
      expect(view.reviewed(result: vote(view, supported: false))[:concepts]).to be_empty
      expect(view.reviewed(result: vote(view))[:concepts]).to contain_exactly(include(scope: 'project', evidence_requirement: retained_source,
                                                                                      review_requirement: assessment.except(:evidence),
                                                                                      deliverable_requirement: specified.except(:evidence)))
    end

    sources = citation.merge(source_phrase: proof.downcase)
    claim = proposed.merge(evidence_requirement: sources)
    expect(read(entry: claim, content: "#{text} Include the loading dock location.").review_request).to be_nil
    [claim.merge(scope: 'turn'), claim.merge(evidence_requirement: sources.merge(references: documents.reverse)),
     claim.merge(deliverable_requirement: [specified.merge(format: 'draft')]),
     claim.merge(deliverable_requirement: [specified.merge(evidence: 'a failed parcel transfer')])].each do |invalid|
      expect(read(entry: invalid).review_request).to be_nil
    end
  end

  it 'keeps an independent question when the corresponding need is only temporary or hypothetical' do
    signal = { kind: 'question', scope: 'turn', domain: 'general', focus: 'sources', alternative: '', evidence: question }
    request = base.merge(signals: [signal])
    { 'For one dispatch rehearsal' => 'one_event', 'If a transfer ever failed' => 'hypothetical' }.each do |words, timing|
      human = text.sub(occasion, words)
      candidate = item.merge(evidence: item[:evidence].sub(occasion, words))
      view = read(entry: candidate, content: human, proposals: request)
      verdict = view.reviewed(result: vote(view, timing: timing, witness: words))
      expect(verdict[:signals]).to contain_exactly(include(kind: 'question'))
      expect(verdict[:concepts]).to be_empty
      expect(verdict[:preferences]).to be_empty
    end
  end

  it 'rejects unauthenticated recurrence evidence and never accepts a partial, stale or refused vote' do
    reader = read
    yes = vote(reader)
    other = read
    expect(other.reviewed(result: yes)[:concepts]).to be_empty
    denied = [nil, yes.except(:recurrence), yes.except(:recurrence_evidence), yes.except(:coverage),
              yes.merge(coverage: 'none'), yes.merge(coverage: 'item'), yes.merge(recurrence: 'forever'),
              yes.merge('recurrence' => 'repeated_events'), yes.merge(checks: []), yes.merge(checks: yes[:checks] * 2),
              vote(reader, supported: false)]
    denied.concat(%w[unclear one_event withdrawn hypothetical].map { |purpose| vote(reader, timing: purpose) })
    denied.concat([nil, true, '', task, question, 'each item', 'recovery checklist', 'dispatch rehear',
                   " #{occasion}", 'For one', 'Every Saturday', "\xff".b].map { |quote| vote(reader, witness: quote) })
    denied.each do |decision|
      expect(reader.reviewed(result: decision)[:concepts]).to be_empty
    end
  end

  it 'does not invent documents, repair an incomplete source set or accept an unsupported challenge' do
    sources = citation.merge(source_phrase: proof)
    [
      sources.merge(references: documents.reverse), sources.merge(references: documents.take(1)),
      sources.merge(references: %w[dispatch.md other.md]), sources.merge(references: []),
      sources.merge(source_phrase: 'Use DISPATCH.md and recovery.md as the sources'),
      sources.merge(source_phrase: 'another.md'), sources.merge(evidence: 'an earlier request'),
      sources.merge(coverage: 'none')
    ].each do |wrong|
      expect(read(entry: item.merge(evidence_requirement: wrong)).review_request).to be_nil, wrong.inspect
    end
    entry = item.merge(evidence_requirement: sources)
    expect(read(entry: entry.merge(review_requirement: assessment.merge(claim: 'another outcome'))).review_request).to be_nil
    expect(read(entry: entry, content: "#{text} #{proof}.").review_request).to be_nil
    expect(read(entry: entry, content: text.sub('dispatch.md', 'private/dispatch.md')).review_request).to be_nil
  end

  it 'does not infer duration, lift a one-time scope or borrow authority from a prior' do
    entry = item.merge(evidence_requirement: citation.merge(source_phrase: proof))
    prior = { id: 'a' * 64, kind: 'need', topic: 'dispatch', value: 'Missing parcel receipts', scope: 'project', source: 'explicit' }
    [entry.merge(scope: 'turn'), entry.merge(scope: 'project'), entry.merge(source: 'inferred'),
     entry.merge(confidence: 0.55), entry.merge(ref: 'p1'), entry.merge(approach: 'draft'),
     entry.merge(review_recurrence: ['dispatch']), [entry, entry]].each do |proposal|
      expect(read(entry: proposal).review_request).to be_nil
    end
    [[prior], [prior.merge(scope: 'standing')], [prior.merge(held: true)], [prior.merge(id: nil)]].each do |rows|
      expect(read(entry: entry, prior: rows, project_context: true).review_request).to be_nil
    end
    expect(read(entry: entry, generated: true).review_request).to be_nil
    expect(read(entry: entry, previous_response: text).review_request).to be_nil
    expect(read(entry: entry, content: "An article says “#{text}”").review_request).to be_nil
    expect(read(entry: entry, content: "#{text} I withdraw this request.").review_request).to be_nil
    expect(read(entry: entry, content: text.sub(occasion, 'Only for today')).review_request).to be_nil
  end

  it 'never guesses a requested format from the summary or a citation in isolation' do
    stored = item.merge(evidence_requirement: citation.merge(source_phrase: proof))
    { 'checklist' => 'record', 'reusable' => 'draft' }.each do |original, replacement|
      candidate = stored.merge(evidence: stored[:evidence].sub(original, replacement))
      expect(read(entry: candidate, content: text.sub(original, replacement)).review_request).to be_nil
    end
    incomplete = stored.merge(topic: 'dispatch recovery', value: 'Reusable procedure after a failed parcel transfer')
    expect(read(entry: incomplete).review_request).to be_nil
  end

  it 'keeps the original language and source names on a directly named format' do
    words = 'Para cada ensayo de envíos necesito una checklist de entrega si falla el transporte del paquete.'
    source = 'Cita envío.md y recuperación.md como fuentes.'
    statement = 'un paquete entregado confirma la recepción'
    second = "Solicita una revisión independiente de la afirmación de que #{statement}."
    label = 'Checklist de entrega de paquetes en cada ensayo'
    entry = item.merge(evidence: words, value: label, topic: 'ensayo de envíos',
                       evidence_requirement: citation.merge(evidence: source, references: %w[envío.md recuperación.md]),
                       review_requirement: assessment.merge(evidence: second, claim: statement))
    view = read(entry: entry, content: [words, source, second].join(' '))
    expect(view.review_request.dig(:input, :candidates, 0, :evidence_by_requirement, :deliverable_requirement)).to eq(words)
    result = view.reviewed(result: vote(view, witness: 'Para cada ensayo de envíos'))
    expect(result[:concepts]).to contain_exactly(include(value: label, evidence_requirement: include(references: %w[envío.md recuperación.md]),
                                                         review_requirement: include(claim: statement)))
  end

  it 'preserves the ordinary ballot when a product and criteria were supplied explicitly' do
    specified = { format: 'checklist', criteria: ['failed parcel transfer'], evidence: task }
    view = read(entry: item.merge(deliverable_requirement: [specified]))
    request = view.review_request
    expect(request[:input]).not_to have_key(:recurrence_ref)
    expect(request[:schema][:required]).to match_array(%w[checks coverage])
    answer = vote(view).except(:recurrence, :recurrence_evidence)
    expect(view.reviewed(result: answer)[:concepts]).to contain_exactly(include(deliverable_requirement: specified.except(:evidence)))
  end
end
