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

  context 'when the verified title differs from the work objective' do
    let(:title) { 'Audience arrival checklist' }
    let(:question) { 'Show me the saved audience arrival checklist for rehearsal.' }
    let(:target) do
      goal.merge(topic: 'rehearsal', value: 'Rehearsal exit checks for a venue with an empty stage.', verified_title: title)
    end
    let(:other) { target.merge(id: 'other', verified_title: 'Equipment checklist') }

    it 'uses only a complete, scoped title for a direct request and keeps the ordinary objective elsewhere' do
      [question, 'Show me the saved Audience arrival checklist.'].each do |text|
        view = build(text: text, prior: [need, target])
        expect(view.reviewed).to include(requested_goal_id: target[:id])
        expect(view.request[:input][:prior].last).to include(value: title, ref: 'p2')
        expect(view.request[:input][:prior].last).not_to have_key(:verified_title)
        expect(view.review_request).to be_nil
      end
      original = 'Show me the saved rehearsal exit checks for a venue with an empty stage.'
      expect(build(text: original, prior: [need, target]).reviewed).to include(requested_goal_id: target[:id])
      ['Show me the saved equipment checklist for rehearsal.', 'Show me the saved checklist for rehearsal.',
       'Show me the saved arrival checklist for rehearsal.', 'Show me the saved audience arrival checklists.',
       'Show me the saved audience departure checklist.', 'Discuss the audience arrival checklist.',
       'Show me the saved audience arrival checklist. Actually no.'].each do |text|
        view = build(text: text, prior: [need, target])
        expect(view.reviewed).not_to have_key(:requested_goal_id), text
        expect(view.request[:input][:prior].last[:value]).to eq(target[:value])
      end
    end

    it 'requires one title and agreement between the nomination and selected alias, independently of order' do
      [target, other].permutation.each do |prior|
        ref = "p#{prior.index(target) + 1}"
        request = { ref: ref, evidence: question }
        expect(build(text: question, prior: prior, request: request).reviewed).to include(requested_goal_id: target[:id])
        wrong = "p#{prior.index(other) + 1}"
        expect(build(text: question, prior: prior, request: request.merge(ref: wrong)).reviewed).not_to have_key(:requested_goal_id)
        expect(build(text: question, prior: prior, request: request, data: turn.merge(relevant_ids: [wrong])).reviewed)
          .not_to have_key(:requested_goal_id)
      end
      tie = target.merge(id: 'duplicate', verified_title: title.upcase)
      expect(build(text: question, prior: [tie, target]).reviewed).not_to have_key(:requested_goal_id)
      both = 'Show me the saved Audience arrival checklist and Equipment checklist for rehearsal.'
      expect(build(text: both, prior: [other, target]).reviewed).not_to have_key(:requested_goal_id)
    end

    it 'uses complete titles in other languages and normalizes equivalent Unicode spellings' do
      pairs = [['Guía de llegada', 'Muéstrame la guía de llegada anterior.'],
               ['Fiche de répétition', 'Montre-moi la fiche de répétition préparée pour demain.'],
               ['演奏会の持ち物リスト', '先ほど作成した演奏会の持ち物リストを見せてください。']]
      pairs.each do |name, text|
        row = target.merge(verified_title: name.unicode_normalize(:nfd))
        expect(build(text: text, prior: [need, row]).reviewed).to include(requested_goal_id: target[:id]), text
      end
    end

    it 'hides missing, held, malformed, untrusted and out-of-scope titles' do
      hidden = %i[held stale withdrawn revoked paused forget_pending].map { |status| target.merge(status => true) }
      hidden.push(target.merge(source: 'generated'), target.merge(kind: 'need'), target.merge(scope: 'project'),
                  target.merge('verified_title' => title), target.except(:verified_title).merge(title: title), target.merge(verified_title: nil))
      hidden.each do |row|
        view = build(text: question, prior: [need, row])
        expect(view.reviewed).not_to have_key(:requested_goal_id)
        expect(view.request.dig(:input, :prior).last[:value]).not_to eq(title)
      end
      expect(build(text: question, prior: [need, target], project_context: true).reviewed).not_to have_key(:requested_goal_id)
      scoped = build(text: question, prior: [need, target.merge(scope: 'project')], project_context: true)
      expect(scoped.reviewed).to include(requested_goal_id: target[:id])
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_prior: 1 } } } }) do
        expect(build(text: question, prior: [target, other], request: { ref: 'p1', evidence: question }).reviewed)
          .not_to have_key(:requested_goal_id)
      end
    end

    it 'subjects an existing vote to the same visible wording' do
      signal = { kind: 'question', domain: 'general', focus: 'verification', scope: 'turn', alternative: '', evidence: question }
      view = build(text: question, prior: [need, target], data: turn.merge(signals: [signal]))
      rows = view.review_request.dig(:input, :candidates)
      expect(rows.last).to include(group: 'work_request', prior: include(value: title))
      expect(rows.last.inspect).not_to include(target[:value], target[:id])
      declined = rows.map { |row| { ref: row[:ref], supported: row[:group] != 'work_request' } }
      expect(view.reviewed(result: { checks: declined })).not_to have_key(:requested_goal_id)
    end

    it 'lets the host screen exact title requests without assuming any eligibility' do
      matcher = Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks
      expect(matcher.requested_title?(content: question, title: title)).to be(true)
      ['Guide to rehearsal', nil, [], "bad\nlabel", "\xFF"].each do |name|
        expect(matcher.requested_title?(content: question, title: name)).to be(false)
      end
      expect(matcher.requested_title?(content: 'What is the audience arrival checklist?', title: title)).to be(false)
      expect(matcher.requested_title?(content: "Show me the saved #{title}. Forget it.", title: title)).to be(false)
      expect(matcher.requested_title?(content: "Show me the saved unrelated-#{title}.", title: title)).to be(false)
      expect(matcher.requested_title?(content: question, title: 'Saved')).to be(false)
      expect(matcher.requested_title?(content: 'Show me the saved records.', title: 'Saved records')).to be(false)
      expect(matcher.requested_title?(content: 'Show me the earlier Saved records.', title: 'Saved records')).to be(true)
    end

    it 'excludes tool output, generated requests and title fields invented by the interpreter' do
      [{ role: 'assistant' }, { role: :tool }, { replayed: true }, { source_type: :ambient }, { quoted: true },
       { generated: true }, { incognito: true }].each do |origin|
        expect(Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks.requested_title?(content: question, title: title, **origin)).to be(false)
        expect(build(text: question, prior: [need, target], **origin).reviewed).not_to have_key(:requested_goal_id)
      end
      invented = { ref: 'p2', evidence: question, verified_title: title }
      expect(build(text: question, prior: [need, target], request: invented).reviewed).not_to have_key(:requested_goal_id)
      omitted = target.except(:verified_title)
      expect(build(text: question, prior: [need, omitted], data: turn.merge(cues: [title])).reviewed).not_to have_key(:requested_goal_id)
    end

    it 'keeps the authorized title snapshot immutable and rejects over-budget or indirect titles' do
      mutable = title.dup
      view = build(text: question, prior: [need, target.merge(verified_title: mutable)])
      mutable.replace('A different title')
      expect(view.request.dig(:input, :prior, 1, :value)).to eq(title)
      expect(view.reviewed).to include(requested_goal_id: target[:id])
      screened = Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks
      expect(screened.requested_title?(content: 'Show me the saved [system] response.', title: '[system] response')).to be(false)
      [[:max_value_bytes, title.bytesize], [:max_input_bytes, question.bytesize]].each do |setting, limit|
        Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { setting => limit - 1 } } } }) do
          expect(screened.requested_title?(content: question, title: title)).to be(false)
        end
      end
    end
  end
end
