# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'timing of quantitative changes' do
  let(:rule) do
    { id: 'a' * 64, scope: 'standing', source: 'explicit', kind: 'need', topic: 'Kestrel rollback test rejection threshold',
      value: 'Previous reader rejects at most 3 of every 1000 queue records written by the candidate' }
  end
  let(:subject_text) { 'For each Kestrel rollback test I am changing the previous reader limit' }
  let(:old) { '3 rejections per 1000 records' }
  let(:updated) { '3 rejections per 2000 records' }
  let(:sentence) { "#{subject_text} from #{old} to #{updated}." }
  let(:spanish) do
    rule.merge(topic: 'prueba de reversión Kestrel', value: 'El lector anterior rechace como máximo 7 de cada 1000 registros de la cola')
  end

  private

  def immediate?(text, prior: [rule], **)
    described_class.new(content: text, prior: prior, **).requires_current_reply?
  end

  it 'resolves a matched prior ratio before a queued worker would lose the edit' do
    [sentence, sentence.sub('I am', 'I’m'), sentence.sub('I am', 'we are'), sentence.sub('I am', "we're"),
     sentence.sub(updated, '7 rejections per 1000 records'), sentence.sub(old, '3/1000').sub(updated, '3/2000'),
     "#{subject_text} to #{updated} rather than #{old}.", "What should I verify next? #{sentence}",
     "#{sentence} Can you summarize what changed?"].each do |content|
      expect(immediate?(content)).to be(true), content
    end
    expect(immediate?(sentence, prior: [rule.merge(scope: 'project')], project_context: true)).to be(true)
    expect(immediate?(sentence, prior: [rule.merge(same_thread: true)])).to be(true)
  end

  it 'uses the same subject and quantity evidence across languages and existing preferences' do
    change = 'En cada prueba de reversión de Kestrel, cambio el límite del lector anterior de 7 de cada 1000 registros a 7 de cada 2000 registros.'
    expect(immediate?("¿Qué cambia? #{change}", prior: [spanish])).to be(true)
    arabic = spanish.merge(value: spanish[:value].tr('0-9', '٠-٩'))
    expect(immediate?(change.tr('0-9', '٠-٩'), prior: [arabic])).to be(true)
    french = rule.merge(topic: 'contrôle du colis Jade', value: 'Limite de 4 retours pour 800 colis au dépôt')
    update = 'Pour le contrôle du colis Jade je passe de 4 retours pour 800 colis au dépôt à 4 retours pour 900 colis au dépôt.'
    expect(immediate?(update, prior: [french])).to be(true)
    weight = rule.merge(kind: 'preference', topic: 'pack weight', value: 'Backpacking pack weight maximum 12 kilograms')
    expect(immediate?('For backpacking trips I am changing my maximum pack weight from 12 kilograms to 9 kilograms.', prior: [weight])).to be(true)
  end

  it 'keeps questions, separate observations and unrelated numbers eligible for a worker' do
    ["At the Kestrel rollback test the previous reader recorded #{old} yesterday and #{updated} today.",
     "Could the previous Kestrel rollback test reader limit move from #{old} to #{updated}?",
     'Will it rain tomorrow?', 'The new report covers 3 tests and 2000 events.',
     'A marble floor costs 3 per 1000 tiles and a granite floor costs 3 per 2000 tiles.',
     sentence.sub('Kestrel', 'Otter'), sentence.sub(old, updated), sentence.sub(updated, old),
     sentence.sub('1000', '1200'), "#{subject_text} from #{old}.", "#{subject_text} from #{old} to 300 records."].each do |text|
      expect(immediate?(text)).to be(false), text
    end
    expect(immediate?('¿Qué cambia en la prueba de reversión Kestrel entre 7 de cada 1000 y 7 de cada 2000 registros?', prior: [spanish])).to be(false)
  end

  it 'rejects stale, ambiguous and out-of-scope facts before scheduling the comparison' do
    [[], [rule, rule.merge(id: 'b' * 64)], [rule.merge(held: true)], [rule.merge(revoked: true)],
     [rule.merge(kind: 'goal')], [rule.merge(source: 'inferred')], [rule.merge(scope: 'project')]].each do |prior|
      expect(immediate?(sentence, prior: prior)).to be(false), prior.inspect
    end
    expect(immediate?(sentence, generated: true)).to be(false)
    expect(immediate?(sentence, replayed: true)).to be(false)
    expect(immediate?(sentence, project_context: true)).to be(false)
  end

  it 'does not rank references for a table containing only numbers' do
    view = described_class.new(content: '1 2. ' * 400, prior: [rule])
    expect(view).not_to receive(:best_matches)
    expect(view.requires_current_reply?).to be(false)
  end

  it 'retains the independent correction verdict and abstains on missing or denied proof' do
    view = described_class.new(content: sentence, prior: [rule])
    expect(view.requires_current_reply?).to be(true)
    value = rule[:value].sub('1000', '2000')
    edit = rule.except(:id).merge(action: 'correct', topic: '', value: value, ref: 'p1', evidence: sentence,
                                  confidence: 0.95, cues: [], deliverable_requirement: [])
    view.interpret(result: { domain: 'general', topic: '', cues: [], relevant_ids: [], signals: [], preferences: [], concepts: [edit] })
    rows = view.review_request.dig(:input, :candidates)
    expect(rows).to contain_exactly(include(group: 'concepts', prior: include(value: rule[:value]), proposal: include(value: value), evidence: sentence))
    expect(view.reviewed[:concepts]).to be_empty
    expect(view.reviewed(result: { checks: [] })[:concepts]).to be_empty
    ref = rows.first[:ref]
    expect(view.reviewed(result: { checks: [{ ref: ref, supported: false }] })[:concepts]).to be_empty
    expect(view.reviewed(result: { checks: [{ ref: ref, supported: true }] })[:concepts])
      .to contain_exactly(include(action: 'correct', ref: rule[:id], value: value))
  end
end
