# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'reviewing a work description' do
  let(:occasion) { 'On each bridge survey' }
  let(:description) { 'a log of corrosion readings' }
  let(:task) { "#{occasion} I need #{description}." }
  let(:citation) { 'Use handbook.md as a reference for the log.' }
  let(:human) { "#{task} #{citation}" }
  let(:label) { 'Log of corrosion readings on each bridge survey using handbook.md' }
  let(:product) { { format: 'checklist', evidence: description, criteria: ['corrosion readings'] } }
  let(:source) { { coverage: 'whole_work', source_phrase: '', references: ['handbook.md'], evidence: citation } }
  let(:entry) do
    { kind: 'need', action: 'assert', source: 'explicit', scope: 'standing', topic: 'Corrosion readings', value: label,
      confidence: 0.92, cues: [], evidence: human, ref: '', evidence_requirement: source, deliverable_requirement: [product],
      review_requirement: { kind: 'none', claim: '', evidence: '' } }
  end
  let(:result) { { domain: 'general', topic: '', cues: [], preferences: [], signals: [], relevant_ids: [], concepts: [entry] } }

  def read(claim: entry, content: human, **)
    view = described_class.new(content: content, **)
    initial = view.interpret(result: result.merge(concepts: [claim]))
    expect(initial[:concepts]).to be_empty
    expect(view.reviewed[:concepts]).to be_empty
    view
  end

  private

  def verdict(view, **choices)
    refs = view.review_request.fetch(:input).fetch(:candidates)
    { recurrence: 'repeated_events', recurrence_evidence: occasion, coverage: 'whole_work',
      format_choice: 'content_only', checks: refs.map { |row| { ref: row[:ref], supported: true } } }.merge(choices)
  end

  it 'asks about the required content separately from the suggested form on the same quoted task' do
    view = read
    request = view.review_request
    input = request[:input]
    candidate = input[:candidates].fetch(0)
    expect(input.values_at(:recurrence_ref, :coverage_ref)).to eq([candidate[:ref], candidate[:ref]])
    expect(input[:candidates]).to contain_exactly(include(purpose: 'work_description', format_candidate: product.except(:evidence),
                                                          evidence: human, evidence_by_requirement: { evidence_requirement:    citation,
                                                                                                      deliverable_requirement: description }))
    expect(candidate[:proposal]).to include(value: label, kind: 'need')
    expect(candidate[:proposal]).not_to have_key(:deliverable_requirement)
    expect(request[:schema][:required]).to match_array(%w[coverage checks recurrence recurrence_evidence format_choice])
    expect(request.dig(:schema, :properties, :format_choice, :enum)).to match_array(%w[proposed_format content_only other_format unclear])

    candidate[:proposal][:value].clear
    candidate[:format_candidate][:criteria].clear
    approved = view.reviewed(result: verdict(view))
    expect(approved[:concepts]).to contain_exactly(include(value: label, scope: 'standing', topic: 'Corrosion readings',
                                                           evidence_requirement: { scope: 'work', source: 'handbook.md', references: ['handbook.md'] }))
    expect(approved[:concepts].first.keys & %i[approach format_candidate review_description review_recurrence deliverable_requirement]).to be_empty
    expect(approved[:preferences]).to be_empty
    expect(approved.inspect).not_to include(human, citation)
    expect(view.reviewed[:concepts]).to be_empty
  end

  it 'retains a requested form in another language only on a positive decision in the original project' do
    timing = 'En cada inspección de salidas'
    words = 'una lista de verificación de los indicadores luminosos'
    proof = 'Usa salidas.md como fuente para la lista.'
    text = "#{timing} necesito #{words}. #{proof}"
    value = 'Lista de verificación de indicadores luminosos para cada inspección de salidas con salidas.md'
    proposed = product.merge(evidence: words, criteria: ['indicadores luminosos'])
    claim = entry.merge(value: value, topic: 'Indicadores luminosos', evidence: text, deliverable_requirement: [proposed],
                        evidence_requirement: source.merge(evidence: proof, references: ['salidas.md']))
    view = read(claim: claim, content: text, project_context: true)
    choice = verdict(view, recurrence_evidence: timing, format_choice: 'proposed_format')
    rejected = choice.merge(checks: choice[:checks].map { |check| check.merge(supported: false) })
    expect(view.reviewed(result: rejected)[:concepts]).to be_empty
    accepted = view.reviewed(result: choice)
    expect(accepted[:concepts]).to contain_exactly(include(scope: 'project', value: value, deliverable_requirement: proposed.except(:evidence),
                                                           evidence_requirement: { scope: 'work', source: 'salidas.md', references: ['salidas.md'] }))
    expect(accepted[:preferences]).to be_empty
  end

  it 'withholds a different required form and every incomplete, refused or stale decision' do
    view = read
    yes = verdict(view)
    stale = verdict(read)
    denied = yes.merge(checks: yes[:checks].map { |vote| vote.merge(supported: false) })
    decisions = [nil, stale, denied, yes.except(:format_choice), yes.except(:coverage), yes.except(:checks),
                 yes.except(:recurrence), yes.except(:recurrence_evidence), yes.merge('format_choice' => 'proposed_format'),
                 yes.merge(format_choice: 'draft'), yes.merge(format_choice: 'unclear'), yes.merge(format_choice: 'other_format'),
                 yes.merge(coverage: 'none'), yes.merge(coverage: 'each_item'), yes.merge(recurrence_evidence: description),
                 yes.merge(recurrence_evidence: 'corrosion readings'), yes.merge(recurrence_evidence: citation)]
    decisions.concat(%w[one_event hypothetical withdrawn unclear].map { |decision| yes.merge(recurrence: decision) })
    decisions.each do |decision|
      expect(view.reviewed(result: decision)[:concepts]).to be_empty
    end

    table = 'a spreadsheet of corrosion readings'
    text = human.sub(description, table)
    claim = entry.merge(evidence: text, value: label.sub('Log', 'Spreadsheet'), deliverable_requirement: [product.merge(evidence: table)])
    specified = read(claim: claim, content: text)
    expect(specified.reviewed(result: verdict(specified, format_choice: 'other_format'))[:concepts]).to be_empty
  end

  it 'keeps incomplete content, extra conditions and earlier records off the alternative ballot' do
    claims = [
      entry.merge(value: 'Measurements during bridge surveys'),
      entry.merge(deliverable_requirement: [product.merge(criteria: [])]),
      entry.merge(deliverable_requirement: [product.merge(evidence: 'corrosion readings')]),
      entry.merge(deliverable_requirement: [product.merge(evidence: 'of corrosion readings')]),
      entry.merge(deliverable_requirement: [product.merge(criteria: ['corrosion readings', 'bridge survey'])]),
      entry.merge(deliverable_requirement: [product.merge(criteria: ['corrosion readings', 'unrequested text'])]),
      entry.merge(evidence_requirement: source.merge(coverage: 'each_item')),
      entry.merge(deliverable_requirement: product),
      entry.merge(scope: 'project'),
      entry.merge(review_description: task)
    ]
    prior = { id: 'a' * 64, kind: 'need', topic: 'bridge', value: 'Bridge temperature readings', source: 'explicit', scope: 'standing' }
    controls = [read(prior: [prior]), read(prior: [prior.merge(held: true)]), read(previous_response: human),
                read(content: "#{human} The log must contain the inspector signature."),
                read(content: "#{human} Use appendix.md as well."), read(generated: true)]
    (claims.map { |row| read(claim: row) } + controls).each do |view|
      request = view.review_request
      next unless request

      expect(request[:input]).not_to have_key(:recurrence_ref)
      expect(request[:schema][:properties]).not_to have_key(:format_choice)
      expect(view.reviewed(result: verdict(view))[:concepts]).to be_empty
    end
  end

  it 'preserves the single prescribed product when the user names the exact format' do
    written = 'a checklist of corrosion readings'
    text = human.sub(description, written)
    claim = entry.merge(evidence: text, value: label.sub('Log', 'Checklist'), deliverable_requirement: [product.merge(evidence: written)])
    view = read(claim: claim, content: text)
    request = view.review_request
    expect(request.dig(:schema, :required)).to match_array(%w[checks coverage])
    expect(request.dig(:input, :candidates, 0, :proposal, :deliverable_requirement)).to eq(product.except(:evidence))
    expect(view.reviewed(result: verdict(view))[:concepts]).to be_empty
    accepted = view.reviewed(result: verdict(view).slice(:coverage, :checks))
    expect(accepted[:concepts]).to contain_exactly(include(deliverable_requirement: product.except(:evidence)))
  end
end
