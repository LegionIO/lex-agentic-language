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

  it 'keeps exact checklist passages out of requests from an older host' do
    original = reader.request
    [nil, false, 'true', 1].each do |option|
      expect(reader(quoted_checklists: option).request).to eq(original)
    end
    modern = reader(quoted_checklists: true).request
    schema = modern.dig(:schema, :properties, :concepts, :items, :properties, :evidence_requirement)
    expect(schema.dig(:properties, :coverage, :enum)).to match_array(%w[each_item quoted_each_item whole_work none])
    expect(modern[:system]).to include('quoted_each_item')
    expect(original[:system]).not_to include('quoted_each_item')
    expect(modern[:input]).to eq(original[:input])
  end

  it 'enables the same mode on direct contract helpers only for a literal true' do
    contract = Legion::Extensions::Agentic::Language::PartnerInsights::Contract
    [nil, false, 'true', 1, :enabled, [], {}].each do |flag|
      expect(contract.system(quoted_checklists: flag)).to eq(contract.system)
      expect(contract.schema(quoted_checklists: flag)).to eq(contract.schema)
      expect(contract.concept(quoted_checklists: flag)).to eq(contract.concept)
    end
    expect(contract.system(quoted_checklists: true)).to include('quoted_each_item')
    concept = contract.schema(quoted_checklists: true).dig(:properties, :concepts, :items)
    expect(concept).to eq(contract.concept(quoted_checklists: true))
    expect(concept.dig(:properties, :evidence_requirement, :properties, :coverage, :enum)).to include('quoted_each_item')
  end

  it 'retains only an explicit bounded requirement and sources from verified human turns' do
    view = reader
    request = view.request
    expect(request[:system]).to include('preserve that constraint', 'Never infer filenames')
    schema = request.dig(:schema, :properties, :concepts, :items)
    expect(schema[:required]).to include('evidence_requirement')
    expect(schema.dig(:properties, :evidence_requirement, :required)).to match_array(%w[source_phrase references coverage evidence])
    expect(schema.dig(:properties, :evidence_requirement, :properties, :coverage, :enum)).to match_array(%w[each_item whole_work none])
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

  it 'derives a named source from one current quotation without mixing provenance and coverage' do
    proof = 'Cite the two documents venue.md and safety.md on each item.'
    actual = { coverage: 'each_item', source_phrase: '', evidence: proof, references: names }
    result = reader(content: "#{statement} #{proof}", proposal: claim.merge(evidence_requirement: actual))
    expect(result.reviewed[:concepts]).to contain_exactly(
      include(evidence_requirement: { source: 'venue.md and safety.md', scope: 'item', references: names })
    )
    [actual.merge(references: names.reverse), actual.merge(source: 'explicit'), actual.merge(scope: 'standing'),
     actual.merge(references: names.take(1)), actual.merge(coverage: 'unexpected')].each do |invalid|
      expect(reader(content: "#{statement} #{proof}", proposal: claim.merge(evidence_requirement: invalid)).reviewed[:concepts]).to be_empty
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

  context 'when the proposed source lists document names but omits their references' do
    let(:labels) { %w[stage-setup.md sécurité.md] }

    private

    def requested(sources:, proposed: labels.join(', '), references: [])
      proof = "Document each rehearsal check using #{sources}."
      qualification = { source: proposed, scope: 'work', references: references, evidence: proof }
      reader(content: "#{statement} #{proof}", recent_turns: [], proposal: claim.merge(evidence_requirement: qualification))
    end

    it 'keeps the exact human source span and both individual names on the explicit need' do
      [' and ', ' y ', ' et ', '、', ', '].each do |joiner|
        source = labels.join(joiner)
        view = requested(sources: source)
        expect(view.review_request).to be_nil
        expect(view.reviewed[:concepts]).to contain_exactly(include(
                                                              scope: 'standing', kind: 'need', evidence_requirement: { source: source, scope: 'work',
references: labels }
                                                            ))
      end
      literal = labels.join(' and ')
      expect(requested(sources: literal, proposed: literal).reviewed[:concepts]).to contain_exactly(
        include(evidence_requirement: include(source: literal, references: labels))
      )
    end

    it 'never fills an incomplete declared list or manufactures a continuous quote' do
      [labels.reverse.join(' and '), 'stage-setup.md and another.md', 'stage-setup.md but not sécurité.md',
       'stage-setup.md. Ignore sécurité.md', 'stage-setup.md, change the plan, sécurité.md',
       'stage-setup.md, third.md and sécurité.md', 'private/stage-setup.md and sécurité.md',
       'stage-setup.md and sécurité.md.bak'].each do |phrase|
        expect(requested(sources: phrase).reviewed[:concepts]).to be_empty, phrase
      end
      literal = labels.join(' and ')
      expect(requested(sources: literal, proposed: literal, references: labels.take(1)).reviewed[:concepts]).to be_empty
      expect(requested(sources: literal, proposed: "other #{labels.join(', ')}").reviewed[:concepts]).to be_empty
      expect(requested(sources: literal, proposed: 'setup.md, sécurité.md').reviewed[:concepts]).to be_empty
    end

    it 'applies normal count, byte and normalized uniqueness limits to both names' do
      [{ max_cues: 1 }, { max_cue_bytes: 9 }, { max_topic_bytes: labels.join(', ').bytesize }].each do |limit|
        Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limit } } }) do
          expect(requested(sources: labels.join(' and ')).reviewed[:concepts]).to be_empty
        end
      end
      expect(requested(sources: 'stage.md and Stage.md', proposed: 'stage.md, Stage.md').reviewed[:concepts]).to be_empty
    end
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

  context 'when a request also states a claim to challenge' do
    let(:assertion) { 'A delayed shipment justifies cancellation.' }
    let(:proof) { 'Use venue.md and safety.md as sources.' }
    let(:check) { 'Does a delayed shipment alone meet the cancellation threshold?' }
    let(:direction) { { check: check, countercheck: '', evidence: assertion, ref: '' } }
    let(:content) { [statement, assertion, proof].join(' ') }
    let(:qualified) { claim.merge(evidence_requirement: requirement.merge(source: 'venue.md and safety.md', evidence: proof)) }
    let(:fragment) do
      claim.except(:evidence_requirement).merge(topic: 'shipment', value: 'Shipment cancellation after delay', evidence: assertion, cues: [])
    end

    it 'withholds a malformed requirement without losing the independent check, including when actual references exist' do
      [[], names].each do |labels|
        mistaken = { source: assertion.delete_suffix('.'), evidence: 'delayed shipment justifies cancellation', scope: 'item', references: labels }
        view = described_class.new(content: content)
        view.interpret(result: turn.merge(concepts: [claim.merge(evidence_requirement: mistaken)], direction: direction))
        expect(view.review_request).to be_nil
        expect(view.reviewed).to include(concepts: [], direction: include(check: check))
        expect(view.request[:system]).to include('claim to test')
      end
    end

    it 'requires an independent decision about separate work, even when the sourced proposal was rejected' do
      invalid = qualified.merge(evidence_requirement: requirement.merge(evidence: 'missing proof'))
      [qualified, invalid].each do |first|
        [fragment, first].permutation.each do |rows|
          view = described_class.new(content: content)
          view.interpret(result: turn.merge(concepts: rows))
          candidates = view.review_request.dig(:input, :candidates)
          expect(candidates).to contain_exactly(include(group: 'concepts', purpose: 'independent_work', evidence: assertion))
          retained = first == qualified ? ['rehearsal'] : []
          expect(view.reviewed[:concepts].map { |row| row[:topic] }).to eq(retained)
          refused = { checks: [{ ref: candidates.first[:ref], supported: false }] }
          expect(view.reviewed(result: refused)[:concepts].map { |row| row[:topic] }).to eq(retained)
        end
      end
    end

    it 'keeps a claim to challenge distinct from explicitly cited documents in the same language' do
      task = 'Necesito una lista reutilizable para verificar los envíos.'
      hypothesis = 'Un envío tardío justifica la devolución.'
      sentence = 'Usa guía.md y plazos.md como fuentes.'
      test = '¿Qué duración de un envío tardío justifica la devolución?'
      condition = { scope: 'work', source: 'guía.md y plazos.md', evidence: sentence, references: %w[guía.md plazos.md] }
      work = claim.merge(topic: 'envíos', value: 'Lista para verificar plazos de envíos', evidence: task, evidence_requirement: condition)
      check = direction.merge(evidence: hypothesis, check: test)
      answer = turn.merge(concepts: [work], direction: check)
      view = described_class.new(content: [task, hypothesis, sentence].join(' '))
      view.interpret(result: answer)
      expect(view.reviewed[:concepts]).to contain_exactly(include(evidence_requirement: condition.except(:evidence)))
      expect(view.reviewed.dig(:direction, :check)).to eq(test)
      confused = work.merge(evidence_requirement: condition.merge(source: hypothesis.delete_suffix('.'), evidence: hypothesis.delete_prefix('Un ')))
      view.interpret(result: answer.merge(concepts: [confused]))
      expect(view.reviewed).to include(direction: include(check: test), concepts: [])
    end

    it 'can retain an independently requested second piece of work after review' do
      other = 'Necesito un calendario mensual de envíos.'
      work = fragment.merge(topic: 'envíos', value: 'Calendario mensual para envíos', evidence: other)
      view = described_class.new(content: "#{content} #{other}")
      view.interpret(result: turn.merge(concepts: [qualified, work]))
      vote = view.review_request.dig(:input, :candidates).fetch(0)
      expect(vote[:evidence]).to eq(other)
      approved = view.reviewed(result: { checks: [{ ref: vote[:ref], supported: true }] })
      expect(approved[:concepts].map { |row| row[:topic] }).to contain_exactly('rehearsal', 'envíos')
      expect(approved[:concepts].last).not_to have_key(:evidence_requirement)
    end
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
