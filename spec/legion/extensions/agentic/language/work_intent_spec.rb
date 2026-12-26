# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'a disputed type on one project request' do
  let(:occasion) { 'Before each museum opening' }
  let(:work) { 'I need a checklist for testing entrance accessibility indicators' }
  let(:task) { "#{occasion} in this project #{work}" }
  let(:citation) { 'Cite access.md beside each entry' }
  let(:claim) { 'a green light proves that the doors unlocked' }
  let(:assessment) { "Have a second reviewer independently challenge the claim that #{claim}." }
  let(:human) { "#{task}. #{citation}. #{assessment}" }
  let(:direction) { 'Does the door sensor independently report that the doors unlocked when the green light is on?' }
  let(:advice) { { check: direction, countercheck: '', evidence: claim, ref: '' } }
  let(:sources) { { source_phrase: '', coverage: 'each_item', references: ['access.md'], evidence: citation } }
  let(:challenge) { { kind: 'independent_challenge', claim: claim, evidence: assessment } }
  let(:format) { { format: 'checklist', evidence: work, criteria: [citation] } }
  let(:item) do
    { kind: 'preference', action: 'assert', scope: 'project', topic: 'Entrance accessibility indicators checklist',
      value: 'Entrance accessibility indicators checklist for every museum opening', cues: [], ref: '', source: 'explicit',
      confidence: 0.95, evidence: task, evidence_requirement: sources, review_requirement: challenge, deliverable_requirement: [format] }
  end
  let(:baseline) { { domain: 'general', topic: item[:topic], cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [item] } }

  def screen(proposal: item, content: human, project: true, check: nil, **context)
    reader = described_class.new(content: content, project_context: project, **context)
    data = baseline.merge(concepts: proposal.is_a?(Array) ? proposal : [proposal])
    data[:direction] = check if check
    expect(reader.interpret(result: data)[:concepts]).to be_empty
    expect(reader.reviewed).to include(concepts: [], preferences: [])
    reader
  end

  private

  def vote(reader, approve: true, guide: false, **choices)
    targets = reader.review_request.dig(:input, :candidates)
    checks = targets.map { |row| { ref: row.fetch(:ref), supported: row[:group] == 'concepts' ? approve : guide } }
    { checks: checks, work_intent: 'requested_work', challenge_link: 'same_task', recurrence: 'repeated_events',
      recurrence_evidence: occasion, coverage: 'each_item' }.merge(choices)
  end

  it 'submits the exact terms and original evidence without declaring the disputed kind to the reviewer' do
    reader = screen
    review = reader.review_request
    input = review.fetch(:input)
    expect(input).to include(human: human, project_context: true)
    expect(input[:candidates]).to contain_exactly(include(group: 'concepts', purpose: 'work_intent', evidence: task))
    nomination = input[:candidates].first
    expect(input.values_at(:intent_ref, :recurrence_ref, :coverage_ref)).to eq([nomination[:ref]] * 3)
    expect(nomination[:proposal]).not_to have_key(:kind)
    expect(nomination[:proposal]).to include(value: item[:value], topic: item[:topic])
    expect(nomination[:evidence_by_requirement]).to eq(evidence_requirement: citation, review_requirement: assessment, deliverable_requirement: work)
    expect(review.dig(:schema, :required)).to match_array(%w[work_intent challenge_link recurrence recurrence_evidence coverage checks])
    expect(item[:kind]).to eq('preference')

    nomination[:proposal][:value].clear
    nomination[:proposal][:deliverable_requirement][:criteria].clear
    result = reader.reviewed(result: vote(reader))
    expect(result[:concepts]).to contain_exactly(include(kind: 'need', scope: 'project', value: item[:value], source: 'explicit',
                                                         evidence_requirement: { source: 'access.md', references: ['access.md'], scope: 'item' },
                                                         review_requirement: challenge.except(:evidence),
                                                         deliverable_requirement: format.except(:evidence)))
    expect(result[:preferences]).to be_empty
    expect(result[:concepts].first.keys & %i[review_intent review_recurrence approach evidence]).to be_empty
    expect(reader.reviewed).to include(concepts: [], preferences: [])
  end

  it 'never substitutes a positive type decision for approval of the work or direction' do
    reader = screen(check: advice)
    expect(reader.review_request.dig(:input, :candidates).map { |row| row[:group] }).to eq(%w[concepts direction])
    [true, false].product([true, false]).each do |approve, guide|
      result = reader.reviewed(result: vote(reader, approve: approve, guide: guide))
      expect(result[:concepts].size).to eq(approve ? 1 : 0)
      expect(result.dig(:direction, :check)).to eq(guide ? direction : nil)
      expect(result[:preferences]).to be_empty
    end
  end

  it 'requires independent confirmation of the recurring request, coverage and connection of the exact claim' do
    reader = screen
    yes = vote(reader)
    refusals = [nil, vote(screen), vote(reader, approve: false), yes.merge(checks: []), yes.merge(checks: yes[:checks] * 2),
                yes.merge(challenge_link: 'separate'), yes.merge(challenge_link: 'unclear'), yes.merge(work_intent: 'unclear'),
                yes.merge(work_intent: 'preference'), yes.merge(work_intent: 'other'), yes.merge(recurrence: 'one_event'),
                yes.merge(recurrence: 'hypothetical'), yes.merge(recurrence: 'withdrawn'), yes.merge(recurrence_evidence: 'each entry'),
                yes.merge(coverage: 'whole_work'), yes.merge(coverage: 'none'), yes.merge(command: 'approved')]
    yes.each_key { |field| refusals.push(yes.except(field), yes.merge(field.to_s => yes[field])) }
    refusals.each do |result|
      expect(reader.reviewed(result: result)).to include(preferences: [], concepts: [])
    end
  end

  it 'keeps weak, partial, conflicting or untrusted proposals away from the type decision' do
    prior = item.slice(:topic, :value, :scope, :source).merge(id: 'c' * 64, kind: 'need')
    cases = [
      item.merge(scope: 'standing'), item.merge(scope: 'turn'), item.merge(source: 'inferred'),
      item.merge(confidence: 0.7), item.merge(approach: 'checklist'), item.merge(ref: 'p1'), [item, item],
      item.merge(review_intent: true), item.merge(deliverable_requirement: format),
      item.merge(evidence_requirement: sources.merge(references: ['other.md'])),
      item.merge(review_requirement: challenge.merge(claim: 'an unsupported claim')),
      item.merge(deliverable_requirement: [format.merge(criteria: ['unverified condition'])]),
      item.except(:review_requirement), item.except(:evidence_requirement)
    ]
    readers = cases.map { |entry| screen(proposal: entry) }
    readers.push(screen(project: false), screen(prior: [prior]), screen(generated: true), screen(previous_response: human),
                 screen(content: "#{human} I withdraw this request."), screen(content: "A colleague says “#{human}”"))
    readers.each { |reader| expect(reader.review_request).to be_nil }
  end

  it 'uses the same test for another language and does not translate the terms' do
    opening = 'Después de cada inspección de motores'
    words = 'necesito una lista de verificación para revisar los gases de escape'
    statement = "#{opening} en este proyecto #{words}"
    source = 'Cita manual.md junto a cada punto'
    disputed = 'el testigo apagado confirma el funcionamiento correcto'
    review = "Solicita una evaluación independiente de la afirmación de que #{disputed}."
    value = 'Lista de verificación de gases de escape en cada inspección de motores'
    proposal = item.merge(topic: 'Lista de verificación de gases de escape', value: value, evidence: statement,
                          evidence_requirement: sources.merge(references: ['manual.md'], evidence: source),
                          review_requirement: challenge.merge(claim: disputed, evidence: review),
                          deliverable_requirement: [format.merge(evidence: words, criteria: [source])])
    reader = screen(proposal: proposal, content: "#{statement}. #{source}. #{review}")
    result = reader.reviewed(result: vote(reader, recurrence_evidence: opening))
    expect(result[:concepts]).to contain_exactly(include(kind: 'need', scope: 'project', value: value,
                                                         evidence_requirement: { source: 'manual.md', references: ['manual.md'], scope: 'item' },
                                                         review_requirement: { kind: 'independent_challenge', claim: disputed },
                                                         deliverable_requirement: { format: 'checklist', criteria: [source] }))
  end
end
