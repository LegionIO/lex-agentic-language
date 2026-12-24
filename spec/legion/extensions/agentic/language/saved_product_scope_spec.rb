# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'scope of a saved work request' do
  let(:title) { 'Lista de verificação para devolução de jogos' }
  let(:question) { "Mostre a #{title.downcase} que ficou salva." }
  let(:need) do
    { id: 'need', kind: 'need', source: 'explicit', scope: 'project', topic: 'devolução de um jogo',
      value: 'Uma lista para conferir a devolução de um jogo' }
  end
  let(:goal) do
    need.merge(id: 'game', kind: 'goal', value: 'Preparar uma lista reutilizável para a devolução de um jogo.', verified_title: title)
  end

  def request(text: question, rows: [need, goal], alias_name: 'p2', selected: true, proof: text, project: true, **origin)
    reader = described_class.new(content: text, prior: rows, project_context: project, **origin)
    result = { domain: 'general', topic: '', cues: [], relevant_ids: selected ? [alias_name] : [], signals: [], concepts: [], preferences: [],
               work_request: { ref: alias_name, evidence: proof } }
    reader.interpret(result: result)
    reader
  end

  it 'binds the complete saved title to its one scoped goal, with or without an explicit recipient' do
    formal = "Mostre-me a #{title.downcase} que você preparou."
    [question, question.sub('Mostre', 'Mostre-me'), question.sub('ficou salva', 'você preparou'),
     formal, formal.upcase, formal.unicode_normalize(:nfd), question.upcase, question.unicode_normalize(:nfd)].each do |text|
      reader = request(text: text)
      expect(reader.requires_current_reply?).to be(true)
      expect(reader.request.dig(:schema, :properties)).to have_key(:work_request)
      expect(reader.request.dig(:input, :prior, 1, :value)).to eq(title)
      expect(reader.reviewed).to include(requested_goal_id: goal[:id])
      expect(reader.review_request).to be_nil
    end
  end

  it 'keeps the grammatical marker independent of the title and the subject' do
    {
      'Relatório do estoque' => 'Mostre o relatório do estoque que ficou salvo.',
      'Fichas de presença'   => 'Por favor, mostre as fichas de presença que ficaram salvas.',
      'Cadernos de ensaio'   => 'Mostre-me os cadernos de ensaio salvos.'
    }.each do |label, text|
      target = goal.merge(verified_title: label)
      expect(request(text: text, rows: [need, target]).reviewed).to include(requested_goal_id: target[:id])
    end
    matcher = described_class::ReferenceLinks
    expect(matcher.requested_title?(content: 'Mostre o relatório salvo.', title: 'Relatório salvo')).to be(false)
    expect(matcher.requested_title?(content: 'Muéstrame la lista anterior salvo la última página.', title: 'Lista')).to be(false)
  end

  it 'allows a complete original objective when a title is unavailable' do
    text = 'Mostre a lista reutilizável para a devolução de um jogo que ficou salva.'
    target = goal.except(:verified_title)
    expect(request(text: text, rows: [need, target]).reviewed).to include(requested_goal_id: target[:id])
    expect(request(text: text.sub('um jogo', 'uma bicicleta'), rows: [need, target]).reviewed).not_to have_key(:requested_goal_id)
    expect(request(text: text.sub('reutilizável', 'alterada'), rows: [need, target]).reviewed).not_to have_key(:requested_goal_id)
  end

  it 'does not infer permission from a wrong title, a question, changes or an additional directive' do
    formal = "Mostre-me a #{title.downcase} que você preparou."
    [formal.sub('jogos', 'bicicletas'), question.sub('jogos', 'bicicletas'), question.sub('de jogos', 'de jogos e bicicletas'),
     'Mostre a lista de verificação que ficou salva.', "Como melhorar a #{title.downcase} que ficou salva?",
     "Mostre a diferença entre a #{title.downcase} e outra que ficou salva.", question.sub('que ficou', 'se a revisão ficou'),
     question.sub('Mostre', 'Não mostre'), question.sub('Mostre', 'Prepare'), question.sub('Mostre', 'Mostre como verificar'),
     question.sub('que ficou', 'com detalhes que ficou'), "#{question} Esqueça esse pedido.", "“#{question}”"].each do |text|
      [goal, goal.except(:verified_title)].each do |target|
        view = request(text: text, rows: [need, target])
        expect(view.request&.dig(:schema, :properties, :work_request)).to be_nil, text
        expect(view.reviewed).not_to have_key(:requested_goal_id), text
      end
    end
  end

  it 'withholds a malformed display request before comparing its normalized title' do
    [nil, false, 123, question.b, "Mostre o \xff salvo."].each do |text|
      expect(described_class::ReferenceLinks.prepared_request?(text: text)).to be(false)
    end
  end

  it 'requires current availability and a unique nomination even on exact spelling' do
    other = goal.merge(id: 'different', verified_title: 'Lista para manutenção de bicicletas')
    [goal, other].permutation.each do |rows|
      chosen = "p#{rows.index(goal) + 1}"
      expect(request(rows: rows, alias_name: chosen).reviewed).to include(requested_goal_id: goal[:id])
      expect(request(rows: rows, alias_name: "p#{rows.index(other) + 1}").reviewed).not_to have_key(:requested_goal_id)
    end
    alternatives = %i[held revoked stale withdrawn paused forget_pending].map { |flag| request(rows: [need, goal.merge(flag => true)]) }
    alternatives.push(request(project: false), request(selected: false), request(proof: title),
                      request(rows: [need, goal, goal.merge(id: 'tie')]), request(replayed: true),
                      request(quoted: true), request(role: 'assistant'), request(generated: true))
    alternatives.each { |reader| expect(reader.reviewed).not_to have_key(:requested_goal_id) }
  end

  it 'rejects a different subject even when a model nominates the only goal and the product overlaps' do
    [
      ['Returning board games', 'Prepare a checklist for returning board games.', 'Show me the saved checklist for returning bicycles.'],
      ['stage inspection', 'Prepare the checklist for the stage inspection.', 'Show me the previous checklist for the kitchen inspection.'],
      ['devolver juegos', 'Preparar una lista para devolver juegos.', 'Muéstrame la lista de verificación para devolver bicicletas que preparaste.'],
      ['retour des jeux', 'Préparer une liste pour le retour des jeux.', 'Montre-moi la liste préparée pour le retour des vélos.'],
      ['ensayo del jueves', 'Lista de equipo para el ensayo del jueves', 'Muéstrame la lista completa que preparaste para el ensayo del viernes.'],
      ['ボードゲーム返却', 'ボードゲーム返却の点検リストを作成する', '先ほど作成した自転車返却の点検リストを見せてください。']
    ].each do |topic, value, text|
      target = goal.except(:verified_title).merge(topic: topic, value: value)
      context = need.merge(topic: topic, value: value)
      expect(request(text: text, rows: [context, target]).reviewed).not_to have_key(:requested_goal_id), text
    end
  end
end
