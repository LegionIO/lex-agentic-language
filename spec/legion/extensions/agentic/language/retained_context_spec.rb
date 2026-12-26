# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'facts needed for a saved product' do
  let(:request) { 'Please save a short local note for the next shift.' }
  let(:proof) { 'save a short local note for the next shift' }
  let(:facts) { 'Use pickup tag BOX-74K in the note. The violet cart reached the east gate. The depot closes on Friday. I refused a reroute.' }
  let(:human) { "#{facts} #{request}" }
  let(:summary) { 'Next shift note with pickup tag BOX-74K, violet cart at east gate, Friday depot closure and refused reroute' }
  let(:product) { { format: 'draft', evidence: request, criteria: ['short', 'local', 'for the next shift'] } }
  let(:claim) do
    { kind: 'need', scope: 'turn', action: 'assert', source: 'explicit', ref: '', confidence: 0.97,
      topic: 'shift note', value: summary, cues: [], evidence: human, deliverable_requirement: [product],
      evidence_requirement: { coverage: 'none', source_phrase: '', references: [], evidence: '' },
      review_requirement: { kind: 'none', claim: '', evidence: '' } }
  end

  def proposed(text: human, row: claim, direction: nil, **)
    reader = described_class.new(content: text, **)
    data = { domain: 'general', topic: '', cues: [], signals: [], preferences: [], concepts: [row], relevant_ids: [] }
    data[:direction] = direction if direction
    reader.interpret(result: data)
    expect(reader.reviewed[:concepts]).to be_empty
    reader
  end

  private

  def decide(reader, supported:)
    review = reader.review_request
    expect(review[:system]).to include('whole human turn', 'generic placeholders')
    check = { ref: review.dig(:input, :candidates, 0, :ref), supported: supported }
    reader.reviewed(result: { checks: [check], work_intent: 'requested_work', evidence: proof })
  end

  it 'keeps only the bounded value and the actual product conditions across both owner scopes' do
    [false, true].each do |project|
      reader = proposed(project_context: project)
      expect(reader.request[:system]).to include('essential earlier', 'exact references, refusals and later use in value')
      decision = decide(reader, supported: true)
      expected = { scope: project ? 'project' : 'standing', value: summary, deliverable_requirement: product.except(:evidence) }
      expect(decision[:concepts]).to contain_exactly(include(expected))
      expect(decision).to include(preferences: [], signals: [])
      expect(decision.inspect).not_to include(request, facts, proof)
    end
  end

  it 'rejects a changed reference even when its digits match, a dropped fact, or a missing refusal' do
    [summary.sub('BOX-74K', 'BOX-74P'), summary.sub('violet cart at east gate, ', ''),
     summary.sub('Friday depot closure and ', ''), summary.sub(' and refused reroute', '')].each do |value|
      expect(proposed(row: claim.merge(value: value)).review_request).to be_nil
    end
  end

  it 'allows review to veto an incomplete description or inverted meaning even with proof of later use' do
    [claim.merge(value: summary.sub('Friday ', '')), claim.merge(value: summary.sub('refused', 'accepted')),
     claim.merge(evidence: request, value: 'Short local note for the following shift')].each do |row|
      reader = proposed(row: row)
      expect(decide(reader, supported: false)).to include(concepts: [], preferences: [])
    end
  end

  it 'requires a separate sufficiency decision if the model quotes only the last request' do
    reader = proposed(row: claim.merge(evidence: request, value: 'Short local note for the following shift'))
    review = reader.review_request
    expect(review.dig(:schema, :required)).to include('self_contained')
    check = { ref: review.dig(:input, :candidates, 0, :ref), supported: true }
    ballot = { checks: [check], work_intent: 'requested_work', evidence: proof }
    [ballot, ballot.merge(self_contained: false), ballot.merge(self_contained: 'yes')].each do |vote|
      expect(reader.reviewed(result: vote)[:concepts]).to be_empty
    end
  end

  it 'leaves an independent earlier remark outside a self-contained request' do
    task = 'Please save a short local note for the next shift about the violet cart at the east gate.'
    value = 'Shift note on the location of the violet cart by the east gate'
    row = claim.merge(value: value, evidence: task, deliverable_requirement: [product.merge(evidence: task)])
    reader = proposed(text: "Another order is Q-53Z. #{task}", row: row)
    ref = reader.review_request.dig(:input, :candidates, 0, :ref)
    vote = { checks: [{ ref: ref, supported: true }], work_intent: 'requested_work', evidence: proof, self_contained: true }
    retained = reader.reviewed(result: vote)
    expect(retained[:concepts]).to contain_exactly(include(value: value))
    expect(retained.inspect).not_to include('Q-53Z', 'self_contained')
  end

  context 'when the turn also needs an immediate check' do
    let(:check) { 'Does the east gate record show the violet cart arriving?' }
    let(:other) { 'Whether the violet cart left the east gate after arrival.' }
    let(:advice) { { check: check, countercheck: other, evidence: 'The violet cart reached the east gate.', ref: '' } }
    let(:expected) { { check: check, countercheck: other, ref: nil } }

    it 'decides retention of all four criteria separately from the two diagnostics' do
      instructions = "#{request} Include the pickup tag, the cart location, the depot schedule and the reroute decision."
      criteria = ['the pickup tag', 'the cart location', 'the depot schedule', 'the reroute decision']
      body = "#{facts} #{instructions}"
      value = summary.sub('Friday depot closure', 'depot closes Friday')
      entry = claim.merge(value: value, evidence: body, deliverable_requirement: [product.merge(evidence: instructions, criteria: criteria)])
      reader = proposed(text: "#{body} Which cart record should we check?", row: entry, direction: advice, project_context: true)
      review = reader.review_request
      candidates = review.dig(:input, :candidates)
      expect(candidates.map { |row| row[:group] }).to eq(%w[concepts direction direction])
      expect(candidates.first.dig(:proposal, :deliverable_requirement, :criteria)).to eq(criteria)
      expect(candidates.drop(1).map { |row| row[:proposal] }).to eq([{ check: check }, { check: other }])
      expect(review.dig(:schema, :required)).to match_array(%w[work_intent evidence checks])
      votes = candidates.map { |row| { ref: row[:ref], supported: true } }
      approval = { checks: votes.reverse, work_intent: 'requested_work', evidence: proof }
      accepted = reader.reviewed(result: approval)
      expect(accepted).to include(preferences: [], signals: [], direction: expected)
      expect(accepted[:concepts]).to contain_exactly(include(value: value, scope: 'project',
                                                             deliverable_requirement: { format: 'draft', criteria: criteria }))
      expect(accepted[:concepts].inspect).not_to include(check, other, facts, proof)
      [approval.merge(work_intent: 'other'), approval.merge(evidence: 'I refused a reroute.'), approval.merge(evidence: criteria.first)].each do |refusal|
        expect(reader.reviewed(result: refusal)).to include(concepts: [], direction: expected)
      end
      rejected = approval.merge(checks: [votes.first, votes[1], votes.last.merge(supported: false)])
      expect(reader.reviewed(result: rejected)).to include(concepts: accepted[:concepts], direction: expected.merge(countercheck: nil))
      denied = approval.merge(checks: [votes.first, votes[1].merge(supported: false), votes.last])
      expect(reader.reviewed(result: denied).except(:direction)).to eq(accepted.except(:direction))
      expect(reader.reviewed(result: denied)).not_to have_key(:direction)
    end

    it 'requires a separate sufficiency decision even when both diagnostic votes pass' do
      task = 'Please save a short local note for the next shift about the violet cart at the east gate.'
      value = 'Shift note on the location of the violet cart by the east gate'
      row = claim.merge(value: value, evidence: task, deliverable_requirement: [product.merge(evidence: task)])
      reader = proposed(text: "Another order is Q-53Z. #{task}", row: row, direction: advice.merge(evidence: task))
      review = reader.review_request
      expect(review.dig(:schema, :required)).to match_array(%w[self_contained work_intent evidence checks])
      votes = review.dig(:input, :candidates).map { |candidate| { ref: candidate[:ref], supported: true } }
      expect(votes.size).to eq(3)
      approval = { checks: votes, work_intent: 'requested_work', evidence: proof, self_contained: true }
      accepted = reader.reviewed(result: approval)
      expect(accepted[:concepts]).to contain_exactly(include(value: value, scope: 'standing'))
      expect(accepted.inspect).not_to include('Q-53Z', 'self_contained')
      expect(reader.reviewed(result: approval.merge(self_contained: false))).to include(concepts: [], direction: expected)
      expect(reader.reviewed(result: approval.merge(work_intent: 'unclear'))).to include(concepts: [], direction: expected)
      expect(reader.reviewed(result: approval.except(:self_contained))[:concepts]).to be_empty
    end
  end

  it 'does not copy an unrelated number, undo a withdrawal or supply a missing value from a cue' do
    reader = proposed(text: "Another order is Q-53Z. #{human}")
    decision = decide(reader, supported: true)
    expect(decision.inspect).not_to include('Q-53Z')
    expect(proposed(text: "Do not save anything. #{human}").review_request).to be_nil
    expect(proposed(row: claim.merge(value: 'Next shift note', cues: ['BOX-74K'])).review_request).to be_nil
  end
end
