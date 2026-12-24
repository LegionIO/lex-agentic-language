# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'requests for prepared work' do
  let(:human) { 'Muéstrame la lista completa que preparaste para el ensayo de la orquesta.' }
  let(:need) do
    { id: 'need-1', kind: 'need', source: 'explicit', scope: 'standing', topic: 'cañas del oboe',
      value: 'Una lista para no olvidar las cañas en el próximo ensayo' }
  end
  let(:goal) { need.merge(id: 'goal-1', kind: 'goal', value: 'Preparar una lista breve de preguntas para el ensayo') }
  let(:turn) { { domain: 'general', topic: '', relevant_ids: %w[p1 p2], concepts: [], preferences: [], signals: [], cues: [] } }

  def build(text: human, prior: [need, goal], request: { ref: 'p2', evidence: text }, data: turn, **context)
    reader = described_class.new(content: text, prior: prior, **context)
    reader.interpret(result: data.merge(work_request: request))
    reader
  end

  it 'recognizes an explicit request in its original language without scheduling another model call' do
    reader = build
    expect(reader.requires_current_reply?).to be(true)
    expect(reader.request.dig(:schema, :properties, :work_request)).to include(required: %w[evidence ref])
    expect(reader.request[:input].inspect).not_to include(goal[:id])
    expect(reader.review_request).to be_nil
    expect(reader.reviewed).to include(requested_goal_id: goal[:id], signals: [], concepts: [], preferences: [])
  end

  it 'matches an existing work product independently of the subject or chosen approach' do
    text = 'Please show me the fee comparison you prepared for the harvest.'
    prior = [need, goal.merge(topic: 'harvest', value: 'Prepare a comparison of the harvest fees')]
    expect(build(text: text, prior: prior).reviewed).to include(requested_goal_id: goal[:id])
    other = 'Please show me the previous harvest weather forecast.'
    expect(build(text: other, prior: prior).reviewed).not_to have_key(:requested_goal_id)
  end

  context 'when more than one goal describes the same kind of product' do
    let(:thursday) { goal.merge(id: 'first', topic: 'jueves ensayo', value: 'Preparar una lista de equipo para el ensayo del jueves.') }
    let(:reeds) { goal.merge(id: 'second', topic: 'cañas del oboe', value: 'Preparar una lista de preguntas sobre las cañas antes del ensayo.') }
    let(:request_text) { 'Muéstrame la lista completa que preparaste para el ensayo del jueves.' }

    it 'uses a unique subject in the current request, independently of order and model ranking' do
      [thursday, reeds].permutation.each do |rows|
        ref = "p#{rows.index(thursday) + 1}"
        match = build(text: request_text, prior: rows, request: { ref: ref, evidence: request_text })
        expect(match.review_request).to be_nil
        expect(match.reviewed).to include(requested_goal_id: 'first')
        other = "p#{rows.index(reeds) + 1}"
        wrong = build(text: request_text, prior: rows, request: { ref: other, evidence: request_text })
        expect(wrong.reviewed).not_to have_key(:requested_goal_id)
      end
    end

    it 'resolves a shared product without a language or product-name rule' do
      examples = [
        ['Please show me the fee comparison you prepared for the harvest.', 'harvest', 'Fee comparison for harvest', 'winter', 'Fee comparison for winter'],
        ['Please show me the inventory you prepared for la orquesta de verano.', 'orquesta verano', 'Summer inventory', 'taller', 'Workshop inventory'],
        ['Montre-moi la liste préparée pour le musée.', 'musée', 'Liste du musée', 'concert', 'Liste du concert'],
        ['先ほど作成した演奏会の持ち物リストを見せてください。', '演奏会', '演奏会の持ち物リストを作成する', '合宿', '合宿の持ち物リストを作成する']
      ]
      examples.each do |text, subject, product, other, alternative|
        items = [reeds.merge(topic: other, value: alternative), thursday.merge(topic: subject, value: product)]
        expect(build(text: text, prior: items).reviewed).to include(requested_goal_id: 'first'), text
      end
    end

    it 'withholds ambiguous subjects even when the model names a single goal' do
      single = turn.merge(relevant_ids: ['p2'])
      mismatches = [
        [request_text, thursday.merge(id: 'copy')],
        ['Muéstrame la lista que preparaste para el ensayo.', thursday.merge(id: 'friday', topic: 'viernes ensayo')],
        ['Muéstrame la lista que preparaste para el ensayo del jueves y las cañas del oboe.', reeds],
        ['Muéstrame la lista completa que preparaste.', reeds]
      ]
      mismatches.each do |text, competing|
        target = thursday.merge(value: 'Lista completa para el ensayo del jueves.')
        expect(build(text: text, prior: [competing, target], data: single).reviewed).not_to have_key(:requested_goal_id), text
      end
    end

    it 'does not infer a complete subject from a partial match or from earlier context' do
      text = 'Please show me the inventory you prepared for the orchard.'
      items = [reeds.merge(topic: 'nursery', value: 'Seedling inventory'),
               thursday.merge(topic: 'orchard equipment', value: 'Orchard equipment inventory')]
      recent = [{ role: :user, content: 'Please prepare the orchard equipment inventory.' }]
      expect(build(text: text, prior: items, recent_turns: recent).reviewed).not_to have_key(:requested_goal_id)
    end

    it 'requires the product too, and never recovers an absent, unselected or held goal' do
      options = { text: request_text, prior: [reeds, thursday] }
      expect(build(**options, text: 'Muéstrame el presupuesto que preparaste para el ensayo del jueves.').reviewed)
        .not_to have_key(:requested_goal_id)
      expect(build(**options, data: turn.merge(relevant_ids: ['p1'])).reviewed).not_to have_key(:requested_goal_id)
      expect(build(**options, prior: [reeds, thursday.merge(held: true)]).reviewed).not_to have_key(:requested_goal_id)
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_prior: 1 } } } }) do
        expect(build(**options).reviewed).not_to have_key(:requested_goal_id)
      end
    end
  end

  it 'distinguishes a request for an assessment from a request to display the same earlier result' do
    row = goal.merge(topic: '演奏会', value: '演奏会の持ち物リストを作成する')
    question = build(text: '先ほど作成した演奏会の持ち物リストに改善点はありますか？', prior: [need, row])
    request = build(text: '先ほど作成した演奏会の持ち物リストを見せてください。', prior: [need, row])
    expect(question.requires_current_reply?).to be(false)
    expect(question.reviewed).not_to have_key(:requested_goal_id)
    expect(request.requires_current_reply?).to be(true)
    expect(request.reviewed).to include(requested_goal_id: row[:id])
  end

  it 'does not treat related questions, implicit reminders or a request for new work as delivery instructions' do
    ['¿Me dejo algo para el ensayo de la orquesta?', '¿Preparaste la lista para el ensayo?',
     'Muéstrame cómo comprobar la lista que preparaste para el ensayo.',
     'No me muestres la lista que preparaste para el ensayo.',
     'Muéstrame la lista para el ensayo que preparaste. Mejor no.',
     'Can you explain how to verify the previous rehearsal checklist?',
     'Create a revised checklist for the rehearsal.'].each do |text|
      expect(build(text: text).reviewed).not_to have_key(:requested_goal_id), text
    end
  end

  it 'withholds unselected, ambiguous, stale, foreign or falsely quoted work' do
    [build(request: { ref: 'p1', evidence: human }), build(request: { ref: 'p2', evidence: 'la lista' }),
     build(request: { ref: goal[:id], evidence: human }), build(data: turn.merge(relevant_ids: ['p1'])),
     build(prior: [need, goal, goal.merge(id: 'goal-2')]), build(prior: [need, goal.merge(held: true)]),
     build(prior: [need, goal.merge(scope: 'project')]), build(project_context: true)].each do |reader|
      expect(reader.reviewed).not_to have_key(:requested_goal_id)
    end
  end

  it 'uses the existing independent vote and declines delivery on a missing or negative decision' do
    signal = { kind: 'question', domain: 'general', focus: 'verification', scope: 'turn', alternative: '', evidence: human }
    reader = build(data: turn.merge(signals: [signal]))
    review = reader.review_request
    rows = review.fetch(:input).fetch(:candidates)
    expect(rows.map { |row| row[:group] }).to eq(%w[signals work_request])
    expect(rows.last).to include(proposal: { kind: 'goal', scope: 'standing' }, evidence: human)
    expect(review.inspect).not_to include(goal[:id])
    expect(reader.reviewed).not_to have_key(:requested_goal_id)
    votes = rows.map { |row| { ref: row[:ref], supported: row[:group] == 'signals' } }
    expect(reader.reviewed(result: { checks: votes })).not_to have_key(:requested_goal_id)
    accepted = votes.map { |vote| vote.merge(supported: true) }
    expect(reader.reviewed(result: { checks: accepted })).to include(requested_goal_id: goal[:id])
  end
end
