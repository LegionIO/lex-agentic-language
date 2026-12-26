# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'independent challenges' do
  let(:task) { 'I need a reusable dispatch checklist for missing shipment receipts.' }
  let(:target) { 'dispatch proves receipt of the shipment' }
  let(:challenge) { "Get a separate review of the claim that #{target}." }
  let(:proof) { 'Cite each dispatch manual, dock.md and cargo.md.' }
  let(:text) { [task, proof, challenge].join(' ') }
  let(:none) { { kind: 'none', claim: '', evidence: '' } }
  let(:review) { { kind: 'independent_challenge', claim: target, evidence: challenge } }
  let(:source) { { source: 'dock.md and cargo.md', scope: 'work', evidence: proof, references: %w[dock.md cargo.md] } }
  let(:record) do
    { id: 'a' * 64, kind: 'need', source: 'explicit', scope: 'standing', topic: 'shipment',
      value: 'Reusable checklist to verify dispatch and shipment receipts' }
  end
  let(:item) do
    record.except(:id).merge(action: 'assert', ref: '', confidence: 0.91, cues: [], evidence: task, review_requirement: review)
  end

  def propose(entries: [item], content: text, **)
    view = described_class.new(content:, **)
    view.interpret(result: { domain: 'general', topic: '', cues: [], relevant_ids: [], signals: [], preferences: [], concepts: entries })
    view
  end

  private

  def vote(view, supported: true)
    rows = view.review_request.dig(:input, :candidates)
    view.reviewed(result: { checks: rows.map { |row| { ref: row[:ref], supported: supported } } })
  end

  it 'keeps ordinary work and older records free of a new condition' do
    existing = propose(entries: [item.except(:review_requirement)])
    view = propose(entries: [item.merge(review_requirement: none)])
    expect(view.review_request).to be_nil
    expect(view.reviewed).to eq(existing.reviewed)
    expect(view.reviewed[:concepts]).to contain_exactly(include(topic: 'shipment'))
    schema = view.request.dig(:schema, :properties, :concepts, :items)
    expect(schema[:required]).to include('review_requirement')
    expect(schema.dig(:properties, :review_requirement, :required)).to match_array(%w[kind claim evidence])
    limit = Legion::Extensions::Agentic::Language.settings[:partner]
    expect(schema.dig(:properties, :review_requirement, :properties, :claim, :maxLength)).to eq(limit[:max_value_bytes])
    expect(schema.dig(:properties, :review_requirement, :properties, :evidence, :maxLength)).to eq(limit[:max_evidence_bytes])
    expect(schema.dig(:properties, :review_requirement, :additionalProperties)).to be(false)
  end

  it 'requires a successful, independent vote on one explicit, scoped need with both conditions' do
    view = propose(entries: [item.merge(evidence_requirement: source)], project_context: true)
    request = view.review_request
    rows = request.dig(:input, :candidates)
    expect(rows).to contain_exactly(include(group: 'concepts', purpose: 'independent_challenge',
                                            proposal: include(review_requirement:   review.except(:evidence),
                                                              evidence_requirement: source.except(:evidence))))
    expect(request[:system]).to include('independent_challenge')
    expect(view.reviewed[:concepts]).to be_empty
    expect(vote(view, supported: false)[:concepts]).to be_empty
    stored = vote(view)[:concepts]
    expect(stored).to contain_exactly(include(kind: 'need', scope: 'project', topic: 'shipment',
                                              review_requirement: review.except(:evidence), evidence_requirement: source.except(:evidence)))
    expect(stored.inspect).not_to include(challenge, proof, task)
  end

  it 'binds a challenge-only correction to explicit prior work without replacing its subject' do
    edit = item.merge(action: 'correct', topic: '', value: '', ref: 'p1', evidence: challenge)
    view = propose(entries: [edit], content: challenge, prior: [record])
    expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(prior: record.except(:id, :source)))
    expect(vote(view)[:concepts]).to contain_exactly(include(action: 'correct', ref: record[:id], value: record[:value],
                                                             review_requirement: review.except(:evidence)))
    [record.merge(held: true), record.merge(source: 'inferred'), record.merge(topic: 'woodwork', value: 'Plan an oak shelf')].each do |other|
      expect(propose(entries: [edit], content: challenge, prior: [other]).review_request).to be_nil
    end
  end

  it 'abstains on malformed, unsupported, rejected or unauthorized proposals instead of downgrading them' do
    [review.merge(kind: 'vote'), review.merge(claim: 'shipment arrived'), review.merge(evidence: target),
     review.merge(claim: " #{target}"), review.merge(evidence: 'ask somebody else'),
     review.merge(tool: 'outside'), none.merge(claim: target), none.merge(evidence: challenge),
     review.merge('kind' => 'independent_challenge')].each do |condition|
      view = propose(entries: [item.merge(review_requirement: condition)])
      expect(view.review_request).to be_nil, condition.inspect
      expect(view.reviewed[:concepts]).to be_empty
    end
    [item.merge(scope: 'turn'), item.merge(source: 'inferred'), item.merge(confidence: 0.6),
     item.merge(kind: 'preference'), item.merge(action: 'support', ref: 'p1')].each do |row|
      expect(propose(entries: [row], prior: [record]).review_request).to be_nil
    end
    denied = "I do not need an independent assessment of whether #{target}."
    request = item.merge(review_requirement: review.merge(evidence: denied))
    expect(propose(entries: [request], content: "#{task} #{denied}").review_request).to be_nil
  end

  it 'uses the current human evidence in other languages without treating it as permission' do
    statement = 'Necesito una lista reutilizable para verificar los paquetes.'
    claim = 'un envío garantiza la entrega del paquete'
    request = "Pide una evaluación independiente de la afirmación de que #{claim}."
    condition = review.merge(claim: claim, evidence: request)
    entry = item.merge(topic: 'paquetes', value: 'Lista para verificar la entrega de paquetes', evidence: statement, review_requirement: condition)
    view = propose(entries: [entry], content: "#{statement} #{request}")
    expect(vote(view)[:concepts]).to contain_exactly(include(review_requirement: condition.except(:evidence)))
    expect(propose(entries: [entry], content: statement, previous_response: request).review_request).to be_nil
  end

  it 'requires the complete literal claim within both native byte limits' do
    claim = "#{target} for the package marked with the café logo"
    condition = "Independently assess whether #{claim}."
    data = item.merge(review_requirement: review.merge(claim: claim, evidence: condition))
    { max_value_bytes: claim.bytesize, max_evidence_bytes: condition.bytesize }.each do |key, bytes|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { key => bytes } } } }) do
        expect(vote(propose(entries: [data], content: "#{task} #{condition}"))[:concepts].size).to eq(1)
      end
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { key => bytes - 1 } } } }) do
        expect(propose(entries: [data], content: "#{task} #{condition}").review_request).to be_nil
      end
    end
  end

  context 'when an earlier interpretation split the conditions across proposals' do
    let(:topic) { 'Missing shipment receipts checklist' }
    let(:intro) { 'Prepare a reusable checklist for missing shipment receipts' }
    let(:citation) { 'with references to dock.md and cargo.md' }
    let(:sentence) { "#{intro}, #{citation}." }
    let(:claim) { 'restart produces exactly one dispatch' }
    let(:request) { "Have an independent reviewer challenge the claim that a #{claim}." }
    let(:human) { "#{sentence} #{request}" }
    let(:support) do
      item.except(:review_requirement).merge(action: 'support', ref: 'p1', topic: '', value: '', cues: %w[dock.md cargo.md],
                                             source: 'inferred', evidence: citation)
    end
    let(:fresh) do
      item.except(:review_requirement).merge(topic: 'restart verification', evidence: request, cues: [claim, 'reviewer'],
                                             value: 'Verification that a restart after missing shipment receipts produces exactly one dispatch')
    end

    private

    def separated(claims: [support, fresh], source_text: human, prior: [record])
      view = described_class.new(content: source_text, prior: prior)
      view.interpret(result: { domain: 'general', topic: topic, cues: [], relevant_ids: [], signals: [], preferences: [], concepts: claims })
      view
    end

    it 'offers the same current work and both exact constraints for one vote, without changing the prior' do
      [support, fresh].permutation.each do |rows|
        view = separated(claims: rows)
        candidate = view.review_request.dig(:input, :candidates).fetch(0)
        expect(candidate).to include(group: 'concepts', purpose: 'independent_challenge')
        expect(candidate).not_to have_key(:prior)
        expect(candidate[:proposal]).to include(topic: topic, evidence_requirement: source.except(:evidence),
                                                review_requirement: { kind: 'independent_challenge', claim: claim })
        expect(view.reviewed[:concepts]).to be_empty
        expect(vote(view, supported: false)[:concepts]).to be_empty
        expect(vote(view)[:concepts]).to contain_exactly(include(topic: topic, ref: nil, action: 'assert',
                                                                 evidence_requirement: source.except(:evidence),
                                                                 review_requirement: { kind: 'independent_challenge', claim: claim }))
      end
    end

    it 'never binds labels or an inferred claim from a different task, ineligible prior or unsupported source' do
      unrelated = human.sub(intro, 'I keep a separate set of documents for invoices')
      [separated(source_text: unrelated), separated(claims: [support, fresh.merge(scope: 'turn')])].each do |view|
        final = view.review_request ? vote(view) : view.reviewed
        expect(final[:concepts]).not_to include(have_key(:review_requirement), have_key(:evidence_requirement))
      end
    end

    it 'withholds an unsafe or ambiguous combination without keeping an unrestricted replacement' do
      [separated(prior: []), separated(prior: [record.merge(held: true)]),
       separated(claims: [support.merge(cues: %w[dock.md secret.md]), fresh]),
       separated(claims: [support, fresh.merge(cues: ['misstated claim'])]),
       separated(claims: [support, support, fresh]),
       separated(claims:      [support.merge(evidence: citation.sub('dock.md', 'docs/dock.md')), fresh],
                 source_text: human.sub('dock.md', 'docs/dock.md'))].each do |view|
        final = view.review_request ? vote(view) : view.reviewed
        expect(final[:concepts]).to be_empty
      end
    end
  end

  context 'when a scope abstention contradicts explicit current document names' do
    let(:opening) { 'I need a reusable shipment receipt checklist with citations from each dispatch manual' }
    let(:source_quote) { 'with citations from each dispatch manual, dock.md and cargo.md' }
    let(:request) { "#{opening}, dock.md and cargo.md. #{challenge}" }
    let(:condition) { source.merge(source: 'dock.md', scope: 'none', evidence: source_quote) }
    let(:work) { item.merge(evidence_requirement: condition, evidence: opening) }

    it 'requires an affirmative scope decision even if no other review is pending' do
      [work, work.except(:review_requirement)].each do |entry|
        view = propose(entries: [entry], content: request)
        ballot = view.review_request
        expect(ballot[:system]).to include('proposed scope')
        candidates = ballot.dig(:input, :candidates)
        expect(candidates).to contain_exactly(include(group:    'concepts',
                                                      proposal: include(evidence_requirement: source.except(:evidence))))
        expect(view.reviewed[:concepts]).to be_empty
        expect(vote(view, supported: false)[:concepts]).to be_empty
        approved = vote(view)[:concepts]
        expect(approved).to contain_exactly(include(evidence_requirement: source.except(:evidence)))
        expect(approved.first[:review_requirement]).to eq(entry[:review_requirement]&.except(:evidence))
        expect(approved.first.keys).to match_array(entry.keys - [:evidence])
      end
    end

    it 'never proposes a guessed source list or a condition from another task' do
      [condition.merge(source: 'manuals'), condition.merge(references: ['dock.md']),
       condition.merge(references: %w[cargo.md dock.md]), condition.merge(source: ''),
       condition.merge(evidence: 'dock.md and cargo.md'), condition.merge(references: ['dock.md', 'other.md']),
       condition.merge(references: [])].each do |invalid|
        view = propose(entries: [work.merge(evidence_requirement: invalid)], content: request)
        expect(view.review_request).to be_nil
        expect(view.reviewed[:concepts]).to be_empty
      end
      [request.sub('dock.md', 'docs/dock.md'), "#{request} Check spare.md too.",
       "#{opening}. A different shipment #{source_quote}. #{challenge}"].each do |body|
        view = propose(entries: [work], content: body)
        expect(view.review_request).to be_nil
        expect(view.reviewed[:concepts]).to be_empty
      end
    end
  end
end
