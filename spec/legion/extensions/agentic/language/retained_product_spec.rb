# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'a single product for later use' do
  let(:task) { "Could you save a short note for tomorrow's support call with the last completed file and the next safe check?" }
  let(:human) { "The export stalled halfway through. #{task}" }
  let(:witness) { "save a short note for tomorrow's support call" }
  let(:criteria) { ['the last completed file', 'the next safe check'] }
  let(:document) { { format: 'draft', criteria: criteria, evidence: task } }
  let(:source) { { coverage: 'none', source_phrase: '', references: [], evidence: '' } }
  let(:challenge) { { kind: 'none', claim: '', evidence: '' } }
  let(:need) do
    { kind: 'need', scope: 'turn', action: 'assert', source: 'explicit', ref: '', confidence: 0.95, cues: [], approach: '',
      topic: 'stalled export', value: 'Stalled export troubleshooting note for the support call tomorrow', evidence: human,
      deliverable_requirement: [document], evidence_requirement: source, review_requirement: challenge }
  end
  let(:base) { { domain: 'general', topic: '', cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] } }

  def propose(claim: need, text: human, turn: base, **context)
    reader = described_class.new(content: text, **context)
    data = turn.merge(concepts: claim.is_a?(Array) ? claim : [claim])
    expect(reader.interpret(result: data)[:concepts]).to be_empty
    expect(reader.reviewed[:concepts]).to be_empty
    reader
  end

  private

  def ballot(reader, evidence: witness, supported: true, **decisions)
    rows = reader.review_request.fetch(:input).fetch(:candidates)
    checks = rows.map { |row| { ref: row.fetch(:ref), supported: row[:group] == 'concepts' ? supported : true } }
    { checks: checks, work_intent: 'requested_work', evidence: evidence }.merge(decisions)
  end

  it 'separates the instruction from the owner or project that can retain the resulting work' do
    [true, false].each do |project|
      reader = propose(project_context: project)
      review = reader.review_request
      target = project ? 'project' : 'standing'
      expect(review.fetch(:system)).to include('kept beyond', 'current response', 'no preference')
      expect(review.dig(:schema, :required)).to match_array(%w[checks work_intent evidence])
      expect(review.fetch(:input)).not_to have_key(:recurrence_ref)
      expect(review.dig(:input, :candidates)).to contain_exactly(include(group: 'concepts', purpose: 'deliverable', scope: target,
                                                                         proposal: include(scope: 'turn', kind: 'need'),
                                                                         evidence_by_requirement: { deliverable_requirement: task }))
      result = reader.reviewed(result: ballot(reader))
      expected = need.except(:approach, :evidence, :review_requirement, :evidence_requirement)
                     .merge(ref: nil, scope: target, deliverable_requirement: document.except(:evidence))
      expect(result[:concepts]).to eq([expected])
      expect(result).to include(preferences: [], signals: [])
      expect(result.inspect).not_to include(witness, task, 'work_intent', 'requested_goal_id')
      expect(need[:scope]).to eq('turn')
    end
  end

  it 'keeps the original meaning, format, conditions and future use across languages' do
    examples = [
      ['¿Me dejas guardada una lista de comprobaciones de la impresora para la visita del viernes? Incluye la señal de que funciona.',
       'impresora', 'Lista para la impresora en la visita del viernes', 'checklist', 'la señal de que funciona',
       'guardada una lista de comprobaciones de la impresora para la visita del viernes'],
      ['Garde une comparaison des deux trajets pour notre réunion de lundi. Indique le nombre de correspondances.',
       'deux trajets', 'Comparaison pour la réunion de lundi des deux trajets', 'comparison', 'le nombre de correspondances',
       'Garde une comparaison des deux trajets pour notre réunion de lundi'],
      ['次の打ち合わせで使うため、同期エラーの原因を切り分けるメモを残しておいて。最初に確認する項目も入れて。',
       '同期エラー', '打ち合わせ用の同期エラーのメモ', 'draft', '最初に確認する項目', '同期エラーの原因を切り分けるメモを残しておいて'],
      ['Bitte bewahre die Fragen zur Fehlersuche für das Treffen am Montag auf. Nenne jeweils eine Beobachtung.',
       'Fehlersuche', 'Fragen für Montag zur Fehlersuche beim Treffen', 'diagnostic_questions', 'eine Beobachtung',
       'bewahre die Fragen zur Fehlersuche für das Treffen am Montag auf']
    ]
    examples.each do |text, topic, value, format, part, quote|
      specification = { format: format, criteria: [part], evidence: text }
      entry = need.merge(topic: topic, value: value, evidence: text, deliverable_requirement: [specification])
      reader = propose(text: text, claim: entry)
      approved = reader.reviewed(result: ballot(reader, evidence: quote))
      expect(approved[:concepts]).to contain_exactly(include(value: value, topic: topic, deliverable_requirement: specification.except(:evidence)))
      expect(approved[:preferences]).to be_empty
    end
  end

  it 'requires both an affirmative work decision and a fresh, bounded witness for this exact instruction' do
    reader = propose
    yes = ballot(reader)
    invalid = [nil, ballot(propose), ballot(reader, supported: false), yes.merge(checks: []), yes.merge(checks: yes[:checks] * 2),
               yes.merge(scope: 'project'), yes.merge(command: 'confirmed'), yes.merge(work_intent: 'preference'),
               yes.merge(work_intent: 'unclear'), yes.merge(work_intent: 'other'), yes.merge(work_intent: 'work')]
    yes.each_key { |key| invalid.push(yes.except(key), yes.merge(key.to_s => yes[key])) }
    [nil, true, '', 'file', human, 'a stitched quote', 'save a short no', " #{witness}", "\xff".b, *criteria].each do |bad|
      invalid << yes.merge(evidence: bad)
    end
    invalid.each { |answer| expect(reader.reviewed(result: answer)).to include(concepts: [], preferences: []) }
    expect(reader.reviewed(result: { success: true, data: yes.transform_keys(&:to_s) })[:concepts].size).to eq(1)
  end

  it 'binds storage and requirements to the original request even if a local reviewer mutates its copy' do
    reader = propose(project_context: true)
    approval = ballot(reader)
    review = reader.review_request
    candidate = review.fetch(:input).fetch(:candidates).first
    candidate.fetch(:scope).replace('standing')
    candidate.dig(:proposal, :deliverable_requirement, :criteria).clear
    review.dig(:schema, :properties).delete(:evidence)
    expect(reader.reviewed(result: approval.except(:evidence))[:concepts]).to be_empty
    accepted = reader.reviewed(result: approval)
    expect(accepted[:concepts]).to contain_exactly(include(scope: 'project', deliverable_requirement: document.except(:evidence)))
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_evidence_bytes: 10 } } } }) do
      expect(reader.reviewed(result: approval)[:concepts]).to be_empty
    end
  end

  it 'can verify a whole short instruction but never treats a verbatim echo as a decision' do
    text = 'Save a note for the rehearsal tomorrow.'
    proposal = need.merge(topic: 'rehearsal', value: 'Rehearsal note for tomorrow', evidence: text,
                          deliverable_requirement: [document.merge(evidence: text, criteria: [])])
    view = propose(claim: proposal, text: text)
    approved = ballot(view, evidence: text)
    expect(view.reviewed(result: approved)[:concepts]).to contain_exactly(include(value: proposal[:value], scope: 'standing'))
    [approved.except(:checks), approved.except(:work_intent), approved.merge(work_intent: 'unclear'),
     approved.merge(work_intent: 'other'), ballot(view, evidence: text, supported: false)].each do |answer|
      expect(view.reviewed(result: answer)[:concepts]).to be_empty
    end
    expect(propose(claim: proposal, text: text, previous_response: text).review_request).to be_nil
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_clause_bytes: text.bytesize - 1 } } } }) do
      bounded = propose(claim: proposal, text: text)
      expect(bounded.reviewed(result: ballot(bounded, evidence: text))[:concepts]).to be_empty
    end
  end

  it 'binds the retention quote to the product and rejects a paragraph supplied as one instruction' do
    view = propose
    expect(view.reviewed(result: ballot(view, evidence: 'The export stalled halfway through.'))[:concepts]).to be_empty
    paragraph = need.merge(deliverable_requirement: [document.merge(evidence: human)])
    combined = propose(claim: paragraph)
    expect(combined.reviewed(result: ballot(combined, evidence: human))[:concepts]).to be_empty
    expect(combined.reviewed(result: ballot(combined))[:concepts].size).to eq(1)
  end

  it 'respects a tighter evidence policy for compact writing without requiring spaces between words' do
    text = '来週の会議用に議事メモを保存して。'
    proposal = need.merge(topic: '会議', value: '来週の会議の議事メモ', evidence: text,
                          deliverable_requirement: [document.merge(evidence: text, criteria: [])])
    short = '保存して'
    [short.length, short.length + 1].each do |minimum|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { min_evidence_words: minimum } } } }) do
        reader = propose(claim: proposal, text: text)
        result = reader.reviewed(result: ballot(reader, evidence: short))
        expect(result[:concepts].size).to eq(minimum == short.length ? 1 : 0)
        expect(reader.reviewed(result: ballot(reader, evidence: text))[:concepts].size).to eq(1)
      end
    end
  end

  it 'requires a prior-bound decision for the same stored work even under a new short label' do
    prior = need.slice(:kind, :value, :source).merge(id: 'b' * 64, scope: 'standing', topic: 'export handover')
    normalized = prior.merge(value: need[:value].upcase.gsub(' ', '  '))
    [prior, normalized].each do |known|
      expect(propose(prior: [known]).review_request).to be_nil
    end
    other = prior.merge(value: 'Bibliography for a gallery opening')
    reader = propose(prior: [other])
    expect(reader.reviewed(result: ballot(reader))[:concepts].size).to eq(1)
  end

  it 'decides adjacent corroboration separately and cannot borrow its evidence to retain the product' do
    concern = 'The archive labels are hard to read.'
    prior = { id: 'c' * 64, scope: 'standing', kind: 'need', topic: 'archive labels', value: 'Archive labels too hard to read', source: 'inferred' }
    support = need.merge(action: 'support', scope: 'standing', ref: 'p1', topic: '', value: '', source: 'inferred', evidence: concern,
                         deliverable_requirement: [])
    reader = described_class.new(content: "#{concern} #{human}", prior: [prior])
    reader.interpret(result: base.merge(concepts: [support, need]))
    expect(reader.reviewed[:concepts]).to be_empty
    candidates = reader.review_request.fetch(:input).fetch(:candidates)
    expect(candidates.map { |row| row[:purpose] }).to match_array(%w[deliverable corroboration])
    both = ballot(reader)
    expect(reader.reviewed(result: both)[:concepts]).to contain_exactly(include(ref: prior[:id]), include(value: need[:value]))
    expect(reader.reviewed(result: both.merge(evidence: concern))[:concepts]).to contain_exactly(include(ref: prior[:id]))
    only_note = candidates.map { |row| { ref: row[:ref], supported: row[:purpose] == 'deliverable' } }
    expect(reader.reviewed(result: both.merge(checks: only_note))[:concepts]).to contain_exactly(include(value: need[:value]))
    only_support = candidates.map { |row| { ref: row[:ref], supported: row[:purpose] == 'corroboration' } }
    expect(reader.reviewed(result: both.merge(checks: only_support))[:concepts]).to contain_exactly(include(ref: prior[:id]))
  end

  it 'passes a later withdrawal through the ordinary review of the one matched source' do
    [true, false].each do |project|
      original = propose(project_context: project)
      stored = original.reviewed(result: ballot(original)).fetch(:concepts).first
      prior = stored.slice(:scope, :topic, :kind, :value, :source).merge(id: 'a' * 64)
      other = prior.merge(id: 'b' * 64, topic: 'weekly invoices', value: 'Invoice summary for the finance meeting')
      words = 'Forget the note about the stalled export.'
      change = need.merge(action: 'forget', topic: '', value: '', scope: prior[:scope], evidence: words, ref: 'p1', deliverable_requirement: [])
      view = described_class.new(content: words, prior: [prior, other], project_context: project)
      view.interpret(result: base.merge(concepts: [change]))
      expect(view.reviewed[:concepts]).to be_empty
      request = view.review_request
      expect(request.dig(:schema, :required)).to eq(['checks'])
      expect(request.fetch(:input).fetch(:candidates)).to contain_exactly(include(prior: include(topic: prior[:topic])))
      ref = request.dig(:input, :candidates, 0, :ref)
      result = view.reviewed(result: { checks: [{ ref: ref, supported: true }] })
      expect(result[:concepts]).to contain_exactly(include(action: 'forget', ref: prior[:id], scope: prior[:scope]))
      wrong = propose(text: words, claim: change.merge(ref: 'p2'), prior: [prior, other], project_context: project)
      expect(wrong.review_request).to be_nil
    end
  end

  it 'keeps the exact unit and boundary of a later-use task and rejects a changed number before voting' do
    text = 'Could you keep a note for the vendor call about reconnects taking more than 45 seconds?'
    format = document.merge(evidence: text, criteria: ['more than 45 seconds'])
    proposal = need.merge(evidence: text, topic: 'reconnects', value: 'Vendor call note on reconnects over 45 seconds', deliverable_requirement: [format])
    view = propose(text: text, claim: proposal)
    result = view.reviewed(result: ballot(view, evidence: 'keep a note for the vendor call'))
    expect(result[:concepts]).to contain_exactly(include(deliverable_requirement: format.except(:evidence)))
    altered = proposal.merge(value: proposal[:value].sub('45', '40'))
    expect(propose(text: text, claim: altered).review_request).to be_nil
  end

  it 'does not infer storage from an answer, an uncertain future use, a hypothetical, or a request to act' do
    [
      ['Write a short note on the stalled export for this reply.', 'other'],
      ['I might use a note about the stalled export on my next call.', 'unclear'],
      ['If I need a note on the stalled export later, I will ask.', 'other'],
      ['Can you email a note on the stalled export to the support team?', 'other']
    ].each do |text, intent|
      entry = need.merge(value: 'Stalled export note', evidence: text, deliverable_requirement: [document.merge(evidence: text, criteria: [])])
      reader = propose(claim: entry, text: text)
      refusal = ballot(reader, evidence: 'stalled export', work_intent: intent)
      expect(reader.reviewed(result: refusal)).to include(concepts: [], preferences: [])
    end
  end

  it 'leaves an ordinary question and an immediate action without a product on the existing path' do
    ['Which stalled export should I inspect?', 'Inspect this stalled export just once.'].each do |text|
      entry = need.merge(evidence: text, value: 'Stalled export inspection', deliverable_requirement: [])
      reader = described_class.new(content: text)
      reader.interpret(result: base.merge(concepts: [entry]))
      expect(reader.review_request).to be_nil
      output = reader.reviewed
      expect(output[:concepts].reject { |row| row[:scope] == 'turn' }).to be_empty
      expect(output).to include(preferences: [], signals: [])
    end
  end

  it 'omits withdrawn, repeated or ungrounded work before review' do
    prior = need.slice(:kind, :topic, :value, :source).merge(scope: 'standing', id: 'a' * 64)
    readers = [propose(text: "#{human} I withdraw this request."), propose(text: "Do not save this. #{human}"),
               propose(text: "No quiero guardar nada. #{human}"), propose(text: "#{human} #{human}"),
               propose(prior: [prior]), propose(generated: true), propose(replayed: true), propose(quoted: true),
               propose(incognito: true), propose(previous_response: human)]
    [need.merge(source: 'inferred'), need.merge(action: 'correct', ref: 'p1'), need.merge(kind: 'preference'),
     need.merge(confidence: 0.6), need.merge(ref: 'p1'), need.merge(approach: 'draft'), [need, need],
     need.except(:evidence_requirement), need.except(:review_requirement), need.merge(value: 'Export troubleshooting note in 30 seconds'),
     need.merge(deliverable_requirement: document), need.merge(deliverable_requirement: [document, document]),
     need.merge(deliverable_requirement: [document.merge(criteria: criteria + ['A new obligation'])])].each do |bad|
      readers << propose(claim: bad)
    end
    readers.each { |reader| expect(reader.review_request).to be_nil }
  end

  it 'keeps an adjacent temporary instruction out of lasting style settings even after a positive review' do
    style = 'Keep it concise for this task.'
    text = "#{human} #{style}"
    literal = Legion::Extensions::Agentic::Language.partner_signals(content: style)
    expect(literal[:preferences]).to contain_exactly(include(scope: 'turn', domain: 'verbosity', value: 'concise'))
    preference = { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: style }
    [preference, preference.merge(scope: 'project', evidence: 'Keep it concise')].each do |choice|
      reader = propose(text: text, turn: base.merge(preferences: [choice]), project_context: choice[:scope] == 'project')
      approved = reader.reviewed(result: ballot(reader))
      expect(approved[:concepts]).to contain_exactly(include(value: need[:value]))
      expect(approved[:preferences]).to contain_exactly(include(scope: 'turn', domain: 'verbosity', value: 'concise'))
    end
    permanent = 'I prefer concise replies.'
    separate = propose(text: "#{text} #{permanent}", turn: base.merge(preferences: [preference.merge(evidence: permanent)]))
    expect(separate.reviewed(result: ballot(separate))[:preferences]).to contain_exactly(include(scope: 'standing'))
  end

  it 'keeps adjacent temporary clauses separate from independently quoted standing preferences' do
    permanent = 'I prefer plain text'
    temporary = 'Keep it concise for this task.'
    ["#{permanent}. #{temporary}", "#{permanent}; #{temporary}"].each do |text|
      lasting = { operation: 'set', scope: 'standing', domain: 'format', value: 'plain', task: '', evidence: permanent }
      fleeting = { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: text }
      reader = described_class.new(content: text)
      reader.interpret(result: base.merge(preferences: [lasting, fleeting]))
      rows = reader.review_request.fetch(:input).fetch(:candidates)
      votes = rows.map { |row| { ref: row.fetch(:ref), supported: true } }
      expect(reader.reviewed(result: { checks: votes })[:preferences]).to contain_exactly(
        include(scope: 'standing', domain: 'format', value: 'plain'),
        include(scope: 'turn', domain: 'verbosity', value: 'concise')
      )
    end
  end

  it 'preserves two independently quoted standing style preferences' do
    format = 'I prefer plain text.'
    verbosity = 'I prefer concise replies.'
    preferences = [
      { operation: 'set', scope: 'standing', domain: 'format', value: 'plain', task: '', evidence: format },
      { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: verbosity }
    ]
    reader = described_class.new(content: "#{format} #{verbosity}")
    reader.interpret(result: base.merge(preferences: preferences))
    rows = reader.review_request.fetch(:input).fetch(:candidates)
    votes = rows.map { |row| { ref: row.fetch(:ref), supported: true } }
    expect(reader.reviewed(result: { checks: votes })[:preferences]).to contain_exactly(
      include(scope: 'standing', domain: 'format'), include(scope: 'standing', domain: 'verbosity')
    )
  end

  it 'keeps independently cited preferences across commas and conjunctions under review' do
    format = 'I prefer plain text'
    temporary = 'keep it concise for this task'
    ["#{format}, but #{temporary}.", "#{format}, and #{temporary}.",
     "#{temporary}, while #{format}.", "#{format}, #{temporary}."].each do |text|
      preferences = [
        { operation: 'set', scope: 'standing', domain: 'format', value: 'plain', task: '', evidence: format },
        { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: temporary }
      ]
      reader = described_class.new(content: text)
      reader.interpret(result: base.merge(preferences: preferences))
      expect(reader.reviewed[:preferences]).to be_empty
      rows = reader.review_request.fetch(:input).fetch(:candidates)
      votes = rows.map { |row| { ref: row.fetch(:ref), supported: true } }
      expect(reader.reviewed(result: { checks: votes })[:preferences]).to contain_exactly(
        include(scope: 'standing', domain: 'format'), include(scope: 'turn', domain: 'verbosity')
      )
      expect(reader.reviewed(result: { checks: votes.map { |vote| vote.merge(supported: false) } })[:preferences]).to be_empty
    end
  end

  it 'retains temporary qualifiers attached through a comma on either side of the request' do
    quote = 'I prefer concise replies'
    ["#{quote}, for this task.", "For this task, #{quote}."].each do |text|
      preference = { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: quote }
      reader = described_class.new(content: text)
      reader.interpret(result: base.merge(preferences: [preference]))
      rows = reader.review_request.fetch(:input).fetch(:candidates)
      votes = rows.map { |row| { ref: row.fetch(:ref), supported: true } }
      expect(reader.reviewed(result: { checks: votes })[:preferences]).to contain_exactly(include(scope: 'turn'))
    end
  end

  it 'keeps current diagnostics independent and cannot promote the same words into a style or priority' do
    question = 'Which file completed before the export stalled?'
    human_turn = "#{human} #{question}"
    ask = { kind: 'question', domain: 'debugging', focus: 'verification', alternative: '', scope: 'turn', evidence: question }
    preference = { operation: 'set', scope: 'standing', domain: 'verbosity', value: 'concise', task: '', evidence: 'a short note' }
    priority = ask.merge(scope: 'standing', kind: 'preference', evidence: 'the next safe check')
    reader = propose(text: human_turn, turn: base.merge(preferences: [preference], signals: [priority, ask]))
    refusal = ballot(reader, work_intent: 'unclear', evidence: '')
    expect(reader.reviewed(result: refusal)).to include(concepts: [], preferences: [], signals: [ask.except(:alternative, :evidence)])
    expect(reader.reviewed(result: ballot(reader))[:concepts].size).to eq(1)
  end

  context 'when a plan for this reply and a retained note concern the same subject' do
    let(:question) { 'Could you give me a short plan for the stalled export right here?' }
    let(:request) { 'Please keep a note on the stalled export for the morning handover with the next safe check.' }
    let(:later) { 'keep a note on the stalled export for the morning handover' }
    let(:plan) do
      need.merge(value: 'Stalled export recovery plan', evidence: question,
                 deliverable_requirement: [{ format: 'checklist', criteria: [], evidence: question }])
    end
    let(:note) do
      need.merge(value: 'Morning handover note about the stalled export', evidence: request,
                 deliverable_requirement: [document.merge(criteria: [criteria.last], evidence: request)])
    end
    let(:text) { "#{question} #{request}" }

    it 'allows only the exact later-use product, in either order, even with two positive votes' do
      [true, false].product([[note, plan], [plan, note]]).each do |project, pair|
        reader = propose(text: text, claim: pair, project_context: project)
        request = reader.review_request
        rows = request.fetch(:input).fetch(:candidates)
        expect(rows.size).to eq(2)
        expect(request.dig(:schema, :properties, :ref, :enum)).to match_array(rows.map { |row| row[:ref] } + [''])
        selected = rows.find { |row| row[:evidence] == note[:evidence] }.fetch(:ref)
        decision = ballot(reader, ref: selected, evidence: later)
        result = reader.reviewed(result: decision)
        expect(result[:concepts]).to contain_exactly(include(scope: project ? 'project' : 'standing', value: note[:value],
                                                             deliverable_requirement: { format: 'draft', criteria: [criteria.last] }))
        expect(result).to include(preferences: [], signals: [])
      end
    end

    it 'keeps both diagnostic votes outside the choice of a product to retain' do
      primary = 'Can the stalled export resume from a verified checkpoint?'
      secondary = 'Whether a second export attempt duplicates the stalled export records.'
      direction = { check: primary, countercheck: secondary, evidence: question, ref: '' }
      reader = propose(text: text, claim: [plan, note], turn: base.merge(direction: direction))
      request = reader.review_request
      rows = request.dig(:input, :candidates)
      expect(rows.map { |row| row[:group] }).to eq(%w[concepts concepts direction direction])
      expect(request.dig(:schema, :properties, :ref, :enum)).to match_array([rows[0][:ref], rows[1][:ref], ''])
      response = ballot(reader, ref: rows[1][:ref], evidence: later)
      result = reader.reviewed(result: response)
      expect(result[:concepts]).to contain_exactly(include(value: note[:value]))
      expect(result).to include(direction: { check: primary, countercheck: secondary, ref: nil }, signals: [], preferences: [])
      response[:checks].last[:supported] = false
      expect(reader.reviewed(result: response)[:direction]).to eq(check: primary, countercheck: nil, ref: nil)
      expect(reader.reviewed(result: response.merge(work_intent: 'other', evidence: '')))
        .to include(concepts: [], direction: { check: primary, countercheck: nil, ref: nil })
    end

    it 'never transfers a retention phrase or approval to the immediate plan' do
      reader = propose(text: text, claim: [plan, note])
      immediate, saved = reader.review_request.fetch(:input).fetch(:candidates).map { |row| row.fetch(:ref) }
      yes = ballot(reader, ref: saved, evidence: later)
      refused = [yes.except(:ref), yes.merge(ref: ''), yes.merge(ref: 'unknown'), yes.merge(ref: immediate),
                 yes.merge(evidence: 'a short plan'), yes.merge(work_intent: 'unclear'), ballot(reader, supported: false, ref: saved, evidence: later)]
      refused.each { |response| expect(reader.reviewed(result: response)[:concepts]).to be_empty }
      expect(propose(text: text, claim: [plan, note.merge(evidence: text)]).review_request).to be_nil
    end
  end

  it 'binds the original sources, exact challenge and every condition to this single assignment' do
    request = 'Keep a printer checklist for Friday’s visit. Include the printer status.'
    cite = 'Quote an exact passage from Printer.md beside each check.'
    assess = 'Have an independent reviewer test the claim that the printer drops jobs after sleep.'
    words = [request, cite, assess].join(' ')
    requirement = { format: 'checklist', criteria: ['the printer status'], evidence: request }
    sources = { source_phrase: '', references: ['Printer.md'], coverage: 'quoted_each_item', evidence: cite }
    review = { kind: 'independent_challenge', claim: 'the printer drops jobs after sleep', evidence: assess }
    proposed = need.merge(topic: 'printer', value: 'Printer checklist for Friday’s visit and jobs dropped after sleep', evidence: request,
                          deliverable_requirement: [requirement], evidence_requirement: sources, review_requirement: review)
    expect(propose(claim: proposed, text: words).review_request).to be_nil
    reader = propose(claim: proposed, text: words, quoted_checklists: true)
    approval = ballot(reader, evidence: 'Keep a printer checklist for Friday’s visit', coverage: 'quoted_each_item')
    %w[none whole_work each_item].each do |scope|
      expect(reader.reviewed(result: approval.merge(coverage: scope))[:concepts]).to be_empty
    end
    stored = reader.reviewed(result: approval).fetch(:concepts)
    expect(stored).to contain_exactly(include(evidence_requirement: { source: 'Printer.md', references: ['Printer.md'], scope: 'item', display: 'verbatim' },
                                              deliverable_requirement: requirement.except(:evidence), review_requirement: review.except(:evidence)))
    expect(propose(claim: proposed.merge(evidence_requirement: source), text: words, quoted_checklists: true).review_request).to be_nil

    primary = 'Does the printer preserve pending jobs after sleep?'
    other = 'Whether the printer duplicates jobs when it wakes from sleep.'
    guidance = { check: primary, countercheck: other, evidence: review[:claim], ref: '' }
    combined = propose(claim: proposed, text: "The meeting room changed. #{words}", quoted_checklists: true, turn: base.merge(direction: guidance))
    assessment = combined.review_request
    rows = assessment.dig(:input, :candidates)
    expect(assessment.dig(:schema, :required)).to match_array(%w[self_contained work_intent evidence coverage checks])
    expect(rows.map { |row| row[:group] }).to eq(%w[concepts direction direction])
    expect(rows.first[:evidence_by_requirement]).to eq(deliverable_requirement: request, review_requirement: assess, evidence_requirement: cite)
    approved = ballot(combined, evidence: approval[:evidence], coverage: 'quoted_each_item', self_contained: true)
    expect(combined.reviewed(result: approved)).to include(concepts: stored, direction: guidance.except(:evidence).merge(ref: nil))
    expect(combined.reviewed(result: approved.merge(self_contained: false))).to include(concepts: [], direction: include(countercheck: other))
    approved[:checks].last[:supported] = false
    expect(combined.reviewed(result: approved)).to include(concepts: stored, direction: { check: primary, countercheck: nil, ref: nil })
    expect(combined.reviewed(result: approved.merge(coverage: 'each_item'))).to include(concepts: [], direction: include(check: primary))
  end
end
