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
