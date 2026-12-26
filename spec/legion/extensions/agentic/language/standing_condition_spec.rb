# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'standing conditions' do
  let(:prefix) { 'For each Kestrel rollback test' }
  let(:condition) { 'the previous reader to reject at most 3 out of every 1000 queue records written by the candidate' }
  let(:quote) { "I require #{condition}" }
  let(:human) { "#{prefix}, #{quote}." }
  let(:value) { 'Previous reader rejects at most 3 of every 1000 queue records written by the candidate' }
  let(:topic) { 'Kestrel rollback test rejection threshold' }
  let(:abstain) { { format: 'none', criteria: [], evidence: '' } }
  let(:old_product) { abstain.merge(criteria: [condition], evidence: prefix) }
  let(:need) do
    { kind: 'need', source: 'explicit', action: 'assert', topic: topic, scope: 'standing', value: value, evidence: quote,
      confidence: 0.95, ref: '', cues: ['Kestrel rollback test', 'previous reader', 'queue records', 'rejection rate'],
      evidence_requirement: { coverage: 'none', evidence: '', source_phrase: '', references: [] },
      review_requirement: { kind: 'none', claim: '', evidence: '' }, deliverable_requirement: old_product }
  end
  let(:base) { { domain: 'general', topic: topic, cues: [], preferences: [], signals: [], relevant_ids: [], concepts: [] } }
  let(:record) do
    { id: 'a' * 64, kind: 'preference', topic: 'pack weight', scope: 'standing', source: 'explicit', value: 'Backpacking pack weight maximum 12 kilograms' }
  end

  private

  def read(item, content: human, prior: [], **)
    view = described_class.new(content: content, prior: prior, **)
    view.interpret(result: base.merge(concepts: [item]))
    view
  end

  def resolve(view, vote: true)
    rows = view.review_request&.dig(:input, :candidates) || []
    view.reviewed(result: { checks: rows.map { |item| { ref: item.fetch(:ref), supported: vote } } })
  end

  it 'requires a decision on both original thresholds while preserving their independently cited needs' do
    second = condition.sub('3', '7')
    alternative = need.merge(evidence: second, value: value.sub('3', '7'), deliverable_requirement: abstain)
    [need, alternative, alternative.merge(deliverable_requirement: [])].each do |candidate|
      content = candidate == need ? human : human.sub('3', '7')
      view = read(candidate, content: content)
      request = view.review_request
      expect(request[:input][:human]).to eq(content)
      expect(request.dig(:input, :candidates)).to contain_exactly(include(group: 'concepts', purpose: 'standing_condition',
                                                                          evidence: candidate[:evidence], proposal: include(value: candidate[:value])))
      expect(request.dig(:input, :candidates, 0, :condition_evidence)).to eq(old_product) if candidate == need
      expect(view.reviewed[:concepts]).to be_empty
      expect(view.reviewed(result: { checks: [] })[:concepts]).to be_empty
      expect(resolve(view, vote: false)[:concepts]).to be_empty
      retained = resolve(view)
      expect(retained[:concepts]).to contain_exactly(candidate.slice(:source, :kind, :topic, :scope, :value, :action, :confidence, :cues).merge(ref: nil))
      expect(retained[:preferences]).to be_empty
    end
  end

  it 'never turns unsupported, unrequested or qualified work into an unrestricted need' do
    invalid = [old_product.merge(evidence: ''), old_product.merge(criteria: []), old_product.merge(criteria: ['unrequested task']),
               old_product.merge(criteria: [prefix]), old_product.merge(criteria: [condition, condition]), old_product.merge(format: 'other'),
               old_product.merge(evidence: 'An earlier instruction'), old_product.merge(permissions: true)]
    invalid.each { |item| expect(read(need.merge(deliverable_requirement: item)).review_request).to be_nil }
    other_request = 'Prepare a separate checklist for workshop access.'
    unrelated = need.merge(deliverable_requirement: old_product.merge(evidence: other_request))
    expect(read(unrelated, content: "#{other_request} #{human}").review_request).to be_nil
    [need.merge(approach: 'checklist'), need.merge(scope: 'turn'), need.merge(source: 'inferred'), need.merge(kind: 'goal'),
     need.merge(review_requirement: { kind: 'independent_challenge', claim: condition, evidence: quote }),
     need.merge(evidence_requirement: { scope: 'work', source: 'queue records', references: [], evidence: quote })].each do |entry|
      expect(resolve(read(entry))[:concepts]).to be_empty
    end
    expect(resolve(read(need, content: human.sub('I require', 'I do not require')))[:concepts]).to be_empty
    expect(resolve(read(need, generated: true))[:concepts]).to be_empty
  end

  it 'rejects added, reordered and altered quantities even with a positive response' do
    [value.sub('3', '30'), value.sub('3', '3.1'), value.sub('3', '3%'), value.sub('3', '-3'),
     value.sub('3', '1000').sub('every 1000', 'every 3'), value.sub('1000', '100')].each do |text|
      reader = read(need.merge(value: text))
      expect(reader.review_request).to be_nil
      expect(resolve(reader)[:concepts]).to be_empty
    end
  end

  it 'requires semantic review for changed units, reversed meaning and denominator scope in any language' do
    [value.sub('at most', 'at least'), value.sub('records', 'batches')].each do |text|
      view = read(need.merge(value: text, deliverable_requirement: []))
      ballot = view.review_request
      expect(ballot[:system]).to include('denominator', 'unit')
      expect(ballot.dig(:input, :candidates)).to contain_exactly(include(evidence: quote, purpose: 'standing_condition'))
      expect(resolve(view, vote: false)[:concepts]).to be_empty
    end
    question = 'Para cada prueba de transporte necesito un máximo de ٣ recibos perdidos por cada ١٠٠٠ paquetes.'
    proposal = need.merge(topic: 'pruebas de transporte', evidence: question, value: 'Pérdida máxima de ٣ recibos por cada ١٠٠٠ paquetes durante el transporte',
                          cues: [], deliverable_requirement: [])
    view = read(proposal, content: question)
    expect(view.reviewed[:concepts]).to be_empty
    expect(resolve(view)[:concepts]).to contain_exactly(include(value: proposal[:value]))
    expect(read(proposal.merge(value: proposal[:value].sub('٣', '٤')), content: question).review_request).to be_nil
  end

  it 'binds the current numbers to the correction and the displaced numbers to its exact prior' do
    other = record.merge(id: 'b' * 64, topic: 'weekend cycling', value: 'Bicycle weight below 18 kilograms')
    after = 'Backpacking pack weight maximum 9 kilograms'
    current = 'For backpacking trips I now prefer a maximum pack weight of 9 kilograms instead of 12 kilograms.'
    reversed = 'For backpacking trips I am changing my maximum pack weight from 12 kilograms to 9 kilograms.'
    [current, reversed].each do |content|
      amendment = need.merge(kind: 'preference', action: 'correct', ref: 'p2', topic: '', value: after, cues: [],
                             evidence: content, deliverable_requirement: abstain.merge(evidence: content))
      view = read(amendment, content: content, prior: [other, record])
      expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(prior: include(value: record[:value]), evidence: content))
      expect(resolve(view, vote: false)[:concepts]).to be_empty
      expect(resolve(view)[:concepts]).to contain_exactly(include(ref: record[:id], value: after, action: 'correct'))
      mistaken = content.sub('12', '18')
      wrong = amendment.merge(evidence: mistaken, deliverable_requirement: [])
      expect(read(wrong, content: mistaken, prior: [other, record]).review_request).to be_nil
      expect(read(amendment.merge(ref: 'p1'), content: content, prior: [other, record]).review_request).to be_nil
      expect(read(amendment, content: content, prior: [other, record.merge(held: true)]).review_request).to be_nil
    end
  end

  context 'when a correction cites an existing named condition' do
    let(:prior) do
      { id: 'a' * 64, kind: 'need', source: 'explicit', scope: 'standing', topic: 'revisión de los paquetes de Cedro',
        value: 'El lector rechaza como máximo 7 de cada 1000 tarjetas del lote de entrada' }
    end
    let(:new_limit) { prior[:value].sub('máximo 7', 'máximo 3') }
    let(:subject_name) { prior[:topic] }

    private

    def change(name, history: [prior], **)
      text = "En cada #{name}, necesito que el lector rechace como máximo 3 de cada 1000 tarjetas del lote de entrada."
      item = need.slice(:kind, :source, :scope, :confidence).merge(action: 'correct', ref: 'p1', topic: '', value: new_limit,
                                                                   cues: [], evidence: text)
      read(item, content: text, prior: history, **)
    end

    it 'offers a repeated name only for the matched prior' do
      [subject_name, subject_name.sub('de Cedro', 'identificados como Cedro')].each do |label|
        view = change(label)
        expect(view.review_request.dig(:input, :candidates)).to contain_exactly(
          include(purpose: 'standing_condition', prior: include(topic: subject_name, value: prior[:value]))
        )
        expect(resolve(view, vote: false)[:concepts]).to be_empty
        expect(resolve(view)[:concepts]).to contain_exactly(include(action: 'correct', ref: prior[:id], topic: subject_name, value: new_limit))
      end
    end

    it 'does not reconstruct a missing qualifier or a prior subject from untrusted metadata' do
      [subject_name, subject_name.sub('los', 'no'), subject_name.sub('los', 'cada'),
       subject_name.sub('los', 'su')].each do |known|
        source = prior.merge(topic: known, statement_match: true)
        claim = change(subject_name.sub('de los', 'de'), history: [source], statement_match: { ref: 'p1', value: new_limit })
        expect(resolve(claim)[:concepts]).to be_empty, known
      end
    end

    it 'does not treat a legacy constructor block as proof of the original statement' do
      text = 'En cada revisión de paquetes de Cedro, necesito que el lector rechace como máximo 3 de cada 1000 tarjetas del lote de entrada.'
      item = need.slice(:kind, :source, :scope, :confidence).merge(action: 'correct', ref: 'p1', topic: '', value: new_limit,
                                                                   cues: [], evidence: text)
      view = described_class.new(content: text, prior: [prior]) { raise 'Unexpected callback' }
      view.interpret(result: base.merge(concepts: [item]))
      expect(view.review_request).to be_nil
      expect(resolve(view)[:concepts]).to be_empty
    end

    it 'cannot use a sole partial reference, changed proper noun or reordered name as the target' do
      [subject_name.sub('Cedro', 'Olivo'), subject_name.sub('paquetes', 'sobres'), 'Cedro para revisión de los paquetes',
       subject_name.sub('de los', 'para mis')].each do |label|
        expect(resolve(change(label))[:concepts]).to be_empty, label
      end
    end

    it 'does not let an omitted code, revision or qualifier inherit a similar subject' do
      %w[A B AZ nocturnos].each do |identifier|
        extended = prior.merge(topic: subject_name.sub('paquetes', "paquetes #{identifier}"))
        expect(resolve(change(subject_name, history: [extended]))[:concepts]).to be_empty, identifier
      end
    end

    it 'does not borrow an earlier named subject from an unrelated correction' do
      [subject_name.sub('Cedro', 'Cedro-B'), "#{subject_name} Suplemento", subject_name.sub('Cedro', 'Clavel')].each do |name|
        statement = "Ya cerré la #{subject_name}. En cada #{name}, necesito que el lector rechace como máximo 3 de cada 1000 tarjetas del lote de entrada."
        item = need.slice(:kind, :source, :scope, :confidence).merge(action: 'correct', ref: 'p1', topic: '', value: new_limit,
                                                                     cues: [], evidence: statement)
        expect(resolve(read(item, content: statement, prior: [prior]))[:concepts]).to be_empty, statement
      end
    end

    it 'distinguishes the quoted name from words already present in the measured condition' do
      name = 'revisión del lector de Cedro'
      previous = prior.merge(topic: name)
      expect(resolve(change(name, history: [previous]))[:concepts]).to contain_exactly(include(value: new_limit, topic: name))
    end

    it 'preserves a valid project reference and keeps an identical standing fact outside the project' do
      local = prior.merge(scope: 'project')
      current = change(subject_name, history: [local], project_context: true)
      expect(resolve(current)[:concepts]).to contain_exactly(include(ref: prior[:id], scope: 'project', value: new_limit))
      expect(resolve(change(subject_name, history: [prior], project_context: true))[:concepts]).to be_empty
    end

    it 'keeps a prior held back, revoked, ambiguous or outside this scope unavailable' do
      [[prior.merge(held: true)], [prior.merge(revoked: true)], [prior.merge(scope: 'project')],
       [prior, prior.merge(id: 'b' * 64)]].each do |history|
        expect(resolve(change(subject_name, history: history))[:concepts]).to be_empty
      end
      expect(resolve(change(subject_name, generated: true))[:concepts]).to be_empty
      expect(resolve(change(subject_name, project_context: true))[:concepts]).to be_empty
    end

    it 'continues to reject a new label copied from the human statement' do
      text = "En cada #{subject_name} necesito que el lector rechace como máximo 3 de cada 1000 tarjetas del lote de entrada."
      proposal = need.slice(:kind, :scope, :confidence, :source).merge(topic: subject_name, action: 'assert', value: new_limit,
                                                                       evidence: text, ref: '', cues: [])
      expect(resolve(read(proposal, content: text))[:concepts]).to be_empty
    end
  end

  it 'can revise either half of a ratio when a repeated number belongs to both limits' do
    original = need.slice(:kind, :topic, :scope, :source, :value).merge(id: record[:id])
    old = '3 rejections per 1000 records'
    current = '3 rejections per 2000 records'
    ["from #{old} to #{current}", "to #{current} instead of #{old}"].each do |change|
      statement = "For each Kestrel rollback test I am changing the previous reader limit #{change}."
      proposed = need.merge(action: 'correct', ref: 'p1', topic: '', evidence: statement, value: value.sub('1000', '2000'), deliverable_requirement: [])
      view = read(proposed, content: statement, prior: [original])
      expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(prior: include(value: value), evidence: statement))
      expect(resolve(view)[:concepts]).to contain_exactly(include(ref: record[:id], value: proposed[:value]))
      expect(read(proposed.merge(value: value), content: statement, prior: [original]).review_request).to be_nil
    end
  end

  it 'cannot restore held, revoked or out-of-scope references during a direct numeric edit' do
    sentence = 'For backpacking trips I now prefer a maximum pack weight of 9 kilograms instead.'
    item = need.merge(kind: 'preference', action: 'correct', ref: 'p1', topic: '', value: 'Backpacking pack weight maximum 9 kilograms',
                      cues: [], evidence: sentence, deliverable_requirement: [])
    [record.merge(held: true), record.merge(revoked: true), record.merge(scope: 'project')].each do |prior|
      expect(read(item, content: sentence, prior: [prior]).review_request).to be_nil
    end
  end

  it 'tolerates only exact redundant evidence on a non-work proposal and preserves reviewer control of deletion' do
    %w[preference interest].each do |kind|
      prior = record.merge(kind: kind)
      text = 'Please forget the backpacking pack weight rule.'
      item = need.merge(kind: kind, action: 'forget', topic: '', ref: 'p1', value: '', cues: [], evidence: text,
                        deliverable_requirement: abstain.merge(evidence: text))
      view = read(item, content: text, prior: [prior])
      expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(evidence: text, prior: include(value: prior[:value])))
      expect(resolve(view, vote: false)[:concepts]).to be_empty
      expect(resolve(view)[:concepts]).to contain_exactly(include(ref: prior[:id], action: 'forget'))
      [abstain.merge(evidence: text.delete_suffix('.')), abstain.merge(evidence: text, criteria: ['pack weight'])].each do |product|
        expect(read(item.merge(deliverable_requirement: product), content: text, prior: [prior]).review_request).to be_nil
      end
    end
  end

  context 'when a summary changes language and a proposed product merely repeats a limit' do
    let(:topic) { 'prueba de reversión Kestrel' }
    let(:clause) { 'el lector anterior rechace como máximo 7 de cada 1000 registros de la cola escritos por la versión candidata' }
    let(:request_text) { "necesito que #{clause}" }
    let(:statement) { "En cada prueba de reversión de Kestrel, #{request_text}" }
    let(:human) { "#{statement}." }
    let(:product) { { format: 'checklist', evidence: request_text, criteria: [clause] } }
    let(:summary) { 'rejection ≤ 7/1000 by previous reader on candidate queue records' }
    let(:proposed) do
      need.merge(topic: topic, value: summary, evidence: statement, cues: ['rejection rate', 'previous reader', 'candidate queue records'],
                 deliverable_requirement: [product])
    end

    it 'offers a single review of the exact current condition and cannot authorize the disputed product' do
      view = read(proposed)
      ballot = view.review_request
      expect(ballot.dig(:input, :human)).to eq(human)
      rows = ballot.dig(:input, :candidates)
      expect(rows).to contain_exactly(include(group: 'concepts', purpose: 'standing_condition', evidence: statement,
                                              condition_evidence: product.except(:criteria), proposal: include(topic: topic, value: clause)))
      expect(rows.first[:proposal]).not_to have_key(:deliverable_requirement)
      expect(ballot.inspect).not_to include(summary)
      expect(view.reviewed[:concepts]).to be_empty
      expect(view.reviewed(result: { checks: [] })[:concepts]).to be_empty
      expect(resolve(view, vote: false)[:concepts]).to be_empty
      accepted = resolve(view)
      expect(accepted[:concepts]).to contain_exactly(proposed.slice(:source, :kind, :topic, :scope, :action, :confidence)
                                                        .merge(ref: nil, value: clause, cues: []))
      expect(accepted[:preferences]).to be_empty
    end

    it 'reviews a different recurring requirement without translating the selected phrase' do
      exact = 'chaque entrepôt accepte au maximum 4 retours sur 800 envois vérifiés'
      ask = "je demande que #{exact}"
      evidence = "Pour chaque audit de retour, #{ask}"
      french = proposed.merge(topic: 'audit des retours', evidence: evidence, value: 'Warehouse cap 4/800 for inspected shipments',
                              deliverable_requirement: [product.merge(evidence: ask, criteria: [exact])])
      view = read(french, content: "#{evidence}.")
      expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(purpose: 'standing_condition', evidence: evidence))
      expect(resolve(view)[:concepts]).to contain_exactly(include(value: exact))
    end

    it 'requires the whole claim, product quote and criterion to be distinct, nested and current' do
      bad_products = [
        [], [product.merge(evidence: clause)], [product.merge(evidence: statement)], [product.merge(criteria: [])],
        [product.merge(criteria: ['máximo 7'])], [product.merge(criteria: [clause, 'versión candidata'])],
        [product.merge(criteria: [clause.sub('7', '11')])]
      ]
      bad_products.each do |products|
        expect(read(proposed.merge(deliverable_requirement: products)).review_request).to be_nil, products.inspect
      end
      [proposed.merge(value: clause), proposed.merge(value: summary.sub('7', '8')), proposed.merge(scope: 'turn'),
       proposed.merge(source: 'inferred'), proposed.merge(topic: 'informe de viajes'), proposed.merge(topic: 'prueba de reversión Otter'),
       proposed.merge(confidence: 0.2)].each do |item|
        expect(read(item).review_request).to be_nil, item.inspect
      end
      expect(read(proposed, previous_response: human).review_request).to be_nil
      expect(read(proposed, content: "#{human} #{human}").review_request).to be_nil
      expect(read(proposed, content: human.sub('necesito', 'no necesito')).review_request).to be_nil
      view = described_class.new(content: human)
      view.interpret(result: base.merge(concepts: [proposed, proposed.merge(topic: 'otro asunto')]))
      expect(view.review_request).to be_nil
      expect(view.reviewed[:concepts]).to be_empty
    end

    it 'withholds the entire proposal if dropping a requested source or an independent challenge is at stake' do
      citation = 'Cita la documentación de archivo.md en cada elemento.'
      source = { source_phrase: '', coverage: 'each_item', references: ['archivo.md'], evidence: citation }
      challenge = "Pide a otra persona que compruebe si #{clause}."
      review = { kind: 'independent_challenge', claim: clause, evidence: challenge }
      expect(read(proposed.merge(evidence_requirement: source), content: "#{human} #{citation}").review_request).to be_nil
      expect(read(proposed.merge(review_requirement: review), content: "#{human} #{challenge}").review_request).to be_nil
    end

    it 'keeps a requested product, its criterion and source when the summary is already supported' do
      ask = "necesito una lista de verificación para comprobar que #{clause}"
      quoted = "En cada prueba de reversión de Kestrel, #{ask}"
      proof = 'Usa archivo.md como fuente para cada elemento.'
      source = { source_phrase: '', coverage: 'whole_work', references: ['archivo.md'], evidence: proof }
      label = 'Lista de comprobación de rechazo de 7 registros por cada 1000 escritos por la versión candidata'
      item = proposed.merge(value: label, evidence: quoted, deliverable_requirement: [product.merge(evidence: ask)], evidence_requirement: source)
      view = read(item, content: "#{quoted}. #{proof}")
      input = view.review_request.fetch(:input)
      expect(input[:candidates]).to contain_exactly(include(purpose: 'deliverable', ref: input.fetch(:coverage_ref)))
      vote = { checks: [{ ref: input[:coverage_ref], supported: true }] }
      expect(view.reviewed(result: vote)[:concepts]).to be_empty
      expect(view.reviewed(result: vote.merge(coverage: 'none'))[:concepts]).to be_empty
      accepted = view.reviewed(result: vote.merge(coverage: 'each_item'))
      expect(accepted[:concepts]).to contain_exactly(include(value: label, deliverable_requirement: product.except(:evidence),
                                                             evidence_requirement: include(scope: 'item', references: ['archivo.md'])))
    end
  end

  it 'adds no review to unrelated unquantified observations with a modern empty product' do
    words = 'For each repeat shipment I need the previous receipt checked against my dispatch records.'
    simple = need.merge(topic: 'shipment', value: 'Comparison of repeat shipment dispatch records with previous receipts',
                        cues: [], evidence: words, deliverable_requirement: [])
    view = read(simple, content: words)
    expect(view.review_request).to be_nil
    expect(view.reviewed[:concepts]).to contain_exactly(include(kind: 'need', value: simple[:value]))
  end

  it 'reviews the requested format separately without making a rejected limit permanent' do
    sentence = 'For Kestrel rollback reports I prefer checklists with a maximum of 8 entries.'
    item = need.merge(kind: 'preference', approach: 'checklist', value: 'Kestrel rollback checklist limit of 8 entries',
                      topic: 'rollback reports', evidence: sentence, deliverable_requirement: [])
    view = read(item, content: sentence)
    rows = view.review_request.dig(:input, :candidates)
    expect(rows.map { |row| row[:group] }).to eq(%w[concepts approach])
    votes = rows.map { |row| { ref: row[:ref], supported: row[:group] == 'approach' } }
    expect(view.reviewed(result: { checks: votes })[:concepts]).to be_empty
    expect(resolve(view)[:concepts]).to contain_exactly(include(value: item[:value], approach: 'checklist'))
  end
end
