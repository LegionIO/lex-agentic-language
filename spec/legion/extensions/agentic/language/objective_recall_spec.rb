# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'reviewed recall by objective' do
  let(:human) { 'Mi mostri la lista che hai preparato per lo stand delle cartoline?' }
  let(:need) do
    { id: 'need', kind: 'need', scope: 'project', source: 'explicit', topic: 'stand delle cartoline',
      value: 'A ogni fiera serve una lista di controllo per lo stand delle cartoline. ' \
             'Usare pianta.md e cartelli.md e citare un passo esatto accanto a ogni voce. ' \
             'Chiedere a Plexus di verificare se lo stand delle cartoline va accanto alla fontana.' }
  end
  let(:goal) { need.merge(id: 'goal', kind: 'goal', value: 'Preparare una lista di controllo per lo stand delle cartoline a ogni fiera.') }

  def reader_for(text: human, rows: [need, goal], ref: 'p2', evidence: text, **origin)
    reader = described_class.new(content: text, prior: rows, project_context: true, **origin)
    reader.request
    reader.interpret(result: { domain: 'general', topic: '', cues: [], relevant_ids: [ref], preferences: [], signals: [], concepts: [],
                               work_request: { ref: ref, evidence: evidence } })
    reader
  end

  private

  def decide(reader, supported:)
    review = reader.review_request
    expect(review).not_to be_nil
    reader.reviewed(result: { checks: review[:input][:candidates].map { |row| { ref: row[:ref], supported: supported } } })
  end

  it 'offers the Italian saved-work request without replacing direction and requires independent approval' do
    reader = reader_for
    expect(reader.requires_current_reply?).to be(false)
    expect(reader.request[:schema][:properties]).to include(:direction, :work_request)
    expect(reader.reviewed).not_to have_key(:requested_goal_id)
    candidate = reader.review_request[:input][:candidates].fetch(0)
    expect(candidate).to include(group: 'work_request', evidence: human, prior: goal.slice(:kind, :topic, :value, :scope))
    expect(decide(reader, supported: false)).not_to have_key(:requested_goal_id)
    expect(decide(reader, supported: true)).to include(requested_goal_id: 'goal', concepts: [], preferences: [], signals: [])
  end

  it 'reviews complete objective requests across languages without prescribing their opening words' do
    [
      ['May I see the checklist you prepared for returning board games?', 'returning board games', 'Checklist for returning board games'],
      ['¿Puedo ver la lista que preparaste para devolver juegos?', 'devolver juegos', 'Una lista para devolver juegos'],
      ['Puis-je voir la liste préparée pour le retour des jeux ?', 'retour des jeux', 'Une liste pour le retour des jeux'],
      ['以前作成したボードゲーム返却の点検リストを見せてもらえますか？', 'ボードゲーム返却', 'ボードゲーム返却の点検リストを作成する']
    ].each do |text, topic, value|
      source = need.merge(topic: topic, value: value)
      target = source.merge(id: 'goal', kind: 'goal')
      reader = reader_for(text: text, rows: [source, target])
      expect(reader.reviewed).not_to have_key(:requested_goal_id), text
      expect(decide(reader, supported: true)).to include(requested_goal_id: 'goal'), text
      expect(decide(reader, supported: false)).not_to have_key(:requested_goal_id), text
    end
  end

  it 'gives the reviewer the whole turn to reject assessment, new work, commands and cancellation' do
    ['La lista per lo stand delle cartoline è corretta?', 'Prepara una nuova lista per lo stand delle cartoline.',
     'Elimina la lista per lo stand delle cartoline.', "#{human} No, non mostrarla."].each do |text|
      reader = reader_for(text: text)
      expect(reader.reviewed).not_to have_key(:requested_goal_id)
      review = reader.review_request
      expect(review).not_to be_nil
      expect(review[:input][:human]).to eq(text)
      expect(review[:system]).to include('complete requested', 'cancellation', 'grants no authority')
      expect(decide(reader, supported: false)).not_to have_key(:requested_goal_id)
    end
  end

  it 'withholds ambiguous, shared-noun, foreign, unavailable and unselected goals before review' do
    [
      { rows: [need, goal, goal.merge(id: 'duplicate')] },
      { rows: [need, goal.merge(scope: 'standing')] }, { rows: [need, goal.merge(held: true)] },
      { rows: [need, goal.merge(source: nil)] }, { ref: 'p1' }, { ref: 'goal' }, { evidence: 'stand delle cartoline' },
      { text: 'Mi mostri la lista che hai preparato per lo stand dei fiori?' },
      { text: 'Mi mostri la lista che hai preparato?' },
      { rows: [need, goal.merge(topic: 'stand delle cartoline blu')] }
    ].each do |options|
      reader = reader_for(**options)
      expect(reader.review_request).to be_nil, options.inspect
      expect(reader.reviewed).not_to have_key(:requested_goal_id)
    end
  end

  it 'cannot admit recall after its optional schema exceeds the request budget' do
    bytes = Legion::JSON.dump(reader_for.request).bytesize
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_request_bytes: bytes - 1 } } } }) do
      reader = reader_for
      expect(reader.request[:schema][:properties]).to have_key(:direction)
      expect(reader.request[:schema][:properties]).not_to have_key(:work_request)
      expect(reader.review_request).to be_nil
      expect(reader.reviewed).not_to have_key(:requested_goal_id)
    end
  end
end
