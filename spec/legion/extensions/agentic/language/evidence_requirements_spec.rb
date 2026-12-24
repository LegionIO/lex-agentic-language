# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'evidence requested for work' do
  let(:statement) { 'I need a reusable checklist before every rehearsal.' }
  let(:question) { 'Which passages from the venue and safety manuals support each rehearsal check?' }
  let(:text) { "#{statement} #{question}" }
  let(:names) { %w[venue.md safety.md] }
  let(:requirement) { { source: 'venue and safety manuals', references: names, scope: 'item', evidence: question } }
  let(:prior) do
    { id: 'need-1', kind: 'need', source: 'explicit', scope: 'standing', topic: 'rehearsal',
      value: 'A repeatable rehearsal checklist', same_thread: true }
  end
  let(:history) do
    [{ role: :user, content: 'Prepare a rehearsal checklist using venue.md and safety.md.' },
     { role: :assistant, content: 'My own list mentions safety-other.md.' }]
  end
  let(:claim) do
    prior.slice(:kind, :scope, :source, :value, :topic).merge(action: 'assert', ref: '', cues: ['rehearsal'],
                                                              confidence: 0.95, evidence: statement, evidence_requirement: requirement)
  end
  let(:turn) { { domain: 'general', topic: '', cues: [], signals: [], preferences: [], relevant_ids: [], concepts: [] } }

  def reader(content: text, proposal: claim, recent_turns: history, **context)
    result = described_class.new(content:, recent_turns:, **context)
    result.interpret(result: turn.merge(concepts: [proposal]))
    result
  end

  it 'retains only an explicit bounded requirement and sources from verified human turns' do
    view = reader
    request = view.request
    expect(request[:system]).to include('preserve that constraint', 'Never infer filenames')
    schema = request.dig(:schema, :properties, :concepts, :items)
    expect(schema[:required]).to include('evidence_requirement')
    expect(schema.dig(:properties, :evidence_requirement, :required)).to match_array(%w[source references scope evidence])
    expect(schema.dig(:properties, :evidence_requirement, :properties, :scope, :enum)).to match_array(%w[item work none])
    expect(schema.dig(:properties, :evidence_requirement, :additionalProperties)).to be(false)
    expect(view.review_request).to be_nil
    expect(view.reviewed[:concepts]).to contain_exactly(
      include(kind: 'need', source: 'explicit', evidence_requirement: requirement.except(:evidence))
    )
    expect(view.reviewed.inspect).not_to include(statement, question, 'safety-other.md')
  end

  it 'accepts only an unambiguous empty decision and omits it from the retained claim' do
    none = { scope: 'none', source: '', references: [], evidence: '' }
    old = reader(proposal: claim.except(:evidence_requirement)).reviewed
    expect(old[:concepts]).to contain_exactly(include(value: prior[:value]))
    [none, none.transform_keys(&:to_s)].each do |empty|
      view = reader(proposal: claim.merge(evidence_requirement: empty))
      expect(view.review_request).to be_nil
      expect(view.reviewed).to eq(old)
    end
    [none.except(:evidence), none.merge(source: 'manual'), none.merge(references: names),
     none.merge(evidence: question), none.merge(scope: 'item'), none.merge('scope' => 'none')].each do |ambiguous|
      expect(reader(proposal: claim.merge(evidence_requirement: ambiguous)).reviewed[:concepts]).to be_empty
    end
  end

  context 'when a person specifies two sources and asks what can be verified' do
    let(:proof) { 'Each rehearsal checklist item needs a citation from venue.md or safety.md. Cover both documents.' }
    let(:ask) { 'Which parts can be verified now?' }
    let(:content) { "#{statement} #{proof} #{ask}" }
    let(:sources) { { scope: 'item', source: 'venue.md or safety.md', references: names, evidence: proof } }
    let(:edit) { claim.merge(action: 'correct', ref: 'p1', topic: '', value: '', evidence: proof, evidence_requirement: sources) }
    let(:check) { 'Does each rehearsal checklist item name a passage that supports its citation?' }
    let(:signal) { { kind: 'question', domain: 'general', focus: 'verification', alternative: '', scope: 'turn', evidence: ask } }
    let(:direction) { { check: check, countercheck: '', evidence: proof, ref: '' } }
    let(:facts) { [prior, prior.merge(id: 'other', topic: 'costumes', value: 'Inventory of evening costumes')] }

    it 'keeps two explicitly cited basenames on a new need without another model call' do
      view = reader(content: content, proposal: claim.merge(evidence_requirement: sources), recent_turns: [])
      expect(view.review_request).to be_nil
      expect(view.reviewed[:concepts]).to contain_exactly(include(evidence_requirement: sources.except(:evidence)))
    end

    it 'does not repair a mismatched assertion or join separated pieces of evidence' do
      current = described_class.new(content: content, prior: facts)
      first = claim.except(:evidence_requirement).merge(ref: 'p1')
      skipped = "#{proof.split('. Cover').first}. #{ask}"
      second = first.merge(ref: 'p2', action: 'support', evidence: skipped)
      proposals = current.interpret(result: turn.merge(concepts: [first, second], signals: [signal], relevant_ids: %w[p1 p2]))
      expect(proposals[:concepts]).to be_empty
      expect(current.review_request.dig(:input, :candidates)).to contain_exactly(include(group: 'signals'))
      expect(reader(content: content, prior: facts,
                    proposal: edit.merge(evidence: skipped, evidence_requirement: sources.merge(evidence: skipped))).review_request).to be_nil
    end

    it 'reviews the exact source correction and the operator check separately on an existing need' do
      current = described_class.new(content: content, prior: facts)
      request = current.request
      expect(current.requires_current_reply?).to be(true)
      expect(request[:system]).to include('one continuous span', 'Never use assert with a prior ref', 'same evidence')
      current.interpret(result: turn.merge(concepts: [edit], signals: [signal], direction: direction, relevant_ids: ['p1']))
      candidates = current.review_request.dig(:input, :candidates)
      expect(candidates.map { |row| row[:group] }).to match_array(%w[signals concepts direction])
      expect(candidates).to include(include(group: 'concepts', evidence: proof, proposal: include(evidence_requirement: sources.except(:evidence))))
      expect(current.reviewed[:concepts]).to be_empty
      expect(current.reviewed).not_to have_key(:direction)
      accepted = candidates.map { |row| { ref: row[:ref], supported: true } }
      retained = current.reviewed(result: { checks: accepted })
      expect(retained[:concepts]).to contain_exactly(
        include(action: 'correct', ref: prior[:id], value: prior[:value], evidence_requirement: sources.except(:evidence))
      )
      expect(retained[:direction]).to include(check: check)
      expect(retained.inspect).not_to include(proof, ask)
      refused = candidates.map { |row| { ref: row[:ref], supported: row[:group] != 'concepts' } }
      expect(current.reviewed(result: { checks: refused })[:concepts]).to be_empty
    end

    it 'rejects a negated source condition even when its exact words are present' do
      denial = 'I do not need any citations from venue.md or safety.md.'
      negative = claim.merge(evidence_requirement: sources.merge(evidence: denial))
      expect(reader(content: "#{statement} #{denial}", proposal: negative).reviewed[:concepts]).to be_empty
    end
  end

  it 'can retain the requirement without inventing a missing filename, permission or document' do
    proposal = claim.merge(evidence_requirement: requirement.merge(references: [], scope: 'work'))
    view = reader(proposal:, recent_turns: [], project_context: true)
    expect(view.reviewed[:concepts]).to contain_exactly(
      include(scope: 'project', evidence_requirement: { scope: 'work', references: [], source: requirement[:source] })
    )
    expect(reader(proposal: claim.except(:evidence_requirement)).reviewed[:concepts].first)
      .not_to have_key(:evidence_requirement)
  end

  it 'compares required sources without changing their order or combining conflicting instructions' do
    [requirement.merge(references: names.reverse), requirement.merge(references: names.take(1)),
     requirement.merge(scope: 'work')].each do |other|
      view = described_class.new(content: text, recent_turns: history)
      view.interpret(result: turn.merge(concepts: [claim, claim.merge(evidence_requirement: other)]))
      if other[:references] == names.reverse
        expect(view.reviewed[:concepts]).to contain_exactly(include(evidence_requirement: requirement.except(:evidence)))
      else
        expect(view.reviewed[:concepts]).to be_empty
      end
    end
  end

  it 'never treats a partial path as a standalone filename in a compact writing system' do
    labels = ['安全手冊.md']
    request = claim.merge(evidence_requirement: requirement.merge(references: labels))
    usable = reader(content: "#{text} See 安全手冊.md.", proposal: request)
    expect(usable.reviewed[:concepts]).to contain_exactly(include(evidence_requirement: include(references: labels)))
    ['private/安全手冊.md', 'private／安全手冊.md', '私有安全手冊.md', '安全手冊.md.txt'].each do |name|
      current = reader(content: "#{text} See #{name}.", proposal: request)
      expect(current.reviewed[:concepts]).to be_empty
    end
  end

  it 'rejects ungrounded, quoted, assistant-only, stale and invented source labels' do
    invalid = [requirement.merge(source: 'another manual'), requirement.merge(evidence: 'an earlier question'),
               requirement.merge(grant: true), requirement.merge(scope: 'all'), requirement.merge(references: ['venue.md', 'venue.md']),
               requirement.merge(references: ['safety-other.md']), requirement.merge(references: ['not-mentioned.md']),
               requirement.merge(references: ['../venue.md']), requirement.merge(references: ['venue.md', 'fety.md'])]
    invalid.each do |candidate|
      expect(reader(proposal: claim.merge(evidence_requirement: candidate)).reviewed[:concepts]).to be_empty
    end
    expect(reader(recent_turns: []).reviewed[:concepts]).to be_empty
    expect(reader(recent_turns: [history.first.merge(content: 'Read other-venue.md and safety.md.')]).reviewed[:concepts]).to be_empty
    expect(reader(recent_turns: [history.first.merge(content: 'Read docs/venue.md and safety.md.')]).reviewed[:concepts]).to be_empty
    expect(reader(proposal: claim.merge(source: 'inferred')).reviewed[:concepts]).to be_empty
    expect(reader(proposal: claim.merge(kind: 'preference')).reviewed[:concepts]).to be_empty
    expect(reader(proposal: claim.merge(scope: 'turn')).reviewed[:concepts]).to be_empty
  end

  it 'honors smaller label and history policies without silently turning qualified work into an unsupported claim' do
    [{ max_recent_messages: 0 }, { max_recent_bytes: 0 }, { max_cue_bytes: 7 }, { max_cues: 1 }].each do |limits|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) do
        expect(reader.reviewed[:concepts]).to be_empty
      end
    end
  end

  it 'requires an independent vote before changing the source requirement on one named prior need' do
    edit = claim.merge(action: 'correct', value: '', topic: '', evidence: question, ref: 'p1')
    view = reader(content: question, proposal: edit, prior: [prior])
    expect(view.requires_current_reply?).to be(true)
    proposals = view.review_request.fetch(:input).fetch(:candidates)
    expect(proposals).to contain_exactly(
      include(group: 'concepts', evidence: question, proposal: include(value:                prior[:value],
                                                                       evidence_requirement: requirement.except(:evidence)))
    )
    ref = proposals.first[:ref]
    expect(view.reviewed[:concepts]).to be_empty
    expect(view.reviewed(result: { checks: [{ ref:, supported: false }] })[:concepts]).to be_empty
    expect(view.reviewed(result: { checks: [{ ref:, supported: true }] })[:concepts]).to contain_exactly(
      include(action: 'correct', topic: prior[:topic], value: prior[:value], ref: prior[:id],
              evidence_requirement: requirement.except(:evidence))
    )
    expect(reader(content: question, proposal: edit, prior: [prior.merge(source: 'inferred')]).review_request).to be_nil
    expect(reader(content: question, proposal: edit, prior: [prior.merge(held: true)]).review_request).to be_nil
  end
end
