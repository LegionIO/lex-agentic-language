# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'an explicitly discontinued need' do
  let(:prior) do
    { kind: 'need', scope: 'standing', source: 'explicit', topic: 'studio handover',
      value: 'Tuesday studio handover note on the blue portfolio', id: 'a' * 64 }
  end
  let(:sibling) { prior.merge(topic: 'catalogue', value: 'A catalogue of the prints', id: 'b' * 64) }
  let(:human) { 'I no longer need the studio handover note.' }
  let(:claim) do
    { kind: 'need', scope: 'standing', source: 'explicit', action: 'resolved', ref: 'p1',
      evidence: human, confidence: 0.97, topic: '', value: '', cues: [] }
  end
  let(:blank) { { domain: 'general', topic: '', cues: [], relevant_ids: ['p1'], signals: [], preferences: [], concepts: [] } }

  def reader(text: human, rows: [prior, sibling], proposal: claim.merge(evidence: text), **context)
    view = described_class.new(content: text, prior: rows, **context)
    view.interpret(result: blank.merge(concepts: [proposal]))
    expect(view.reviewed[:concepts]).to be_empty
    view
  end

  it 'requires a matching independent vote for the whole named need in the original scope' do
    [true, false].each do |project|
      scope = project ? 'project' : 'standing'
      view = reader(rows: [prior.merge(scope: scope), sibling.merge(scope: scope)], proposal: claim.merge(scope: scope), project_context: project)
      expect(view.requires_current_reply?).to be(true)
      request = view.review_request
      expect(request.dig(:schema, :required)).to eq(['checks'])
      expect(request[:system]).to include('entire named need')
      rows = request.dig(:input, :candidates)
      expect(rows).to contain_exactly(include(group: 'concepts', evidence: human, prior: include(topic: prior[:topic]),
                                              proposal: include(action: 'resolved', kind: 'need', scope: scope)))
      expect(request.inspect).not_to include(prior[:id], sibling[:id])
      vote = { ref: rows.first[:ref], supported: true }
      [[], [vote.merge(supported: false)], [vote, vote], [vote.merge(ref: 'stale')]].each do |checks|
        expect(view.reviewed(result: { checks: checks })[:concepts]).to be_empty
      end
      result = view.reviewed(result: { checks: [vote] })
      expect(result[:concepts]).to eq([claim.except(:evidence).merge(ref: prior[:id], scope: scope, topic: prior[:topic], value: prior[:value])])
      expect(result).to include(preferences: [], signals: [])
    end
  end

  it 'recognizes the existing discontinuation and denial grammar in another language' do
    human = 'Ya no necesito la nota del relevo del estudio.'
    row = prior.merge(topic: 'relevo del estudio', value: 'Nota del relevo del estudio para el martes')
    view = reader(text: human, rows: [row])
    ref = view.review_request.dig(:input, :candidates, 0, :ref)
    result = view.reviewed(result: { checks: [{ ref: ref, supported: true }] })
    expect(result[:concepts]).to contain_exactly(include(action: 'resolved', ref: row[:id]))
  end

  it 'does not expand a partial quotation or treat a proposed change to the draft as closure' do
    [
      'I no longer need the studio handover note to mention the blue portfolio.',
      'I no longer need the blue portfolio in the studio handover note.',
      'I no longer need the proposal for a studio handover note.',
      'I did not say I no longer need the studio handover note.',
      'I no longer prefer the studio handover note.',
      'Could I say I no longer need the studio handover note?',
      'They no longer need the studio handover note.',
      'Please write that I no longer need the studio handover note.',
      'I no longer need the studio handover note. Actually, keep it.',
      'I no longer need the studio handover note; the blue portfolio stays.',
      'I do not need the studio handover note.',
      'I no longer need the note.',
      'I no longer need the catalogue or the studio handover note.'
    ].each do |text|
      expect(reader(text: text).review_request).to be_nil, text
    end
    expect(reader(proposal: claim.merge(evidence: 'the studio handover note')).review_request).to be_nil
    expect(reader(text: "Please add this sentence. #{human}", proposal: claim).review_request).to be_nil
  end

  it 'requires a current, uniquely matched explicit need and a fresh human statement' do
    hidden = %i[withdrawn held paused stale generated replayed revoked forget_pending].map { |key| [prior.merge(key => true)] }
    [[], [prior, prior.merge(id: sibling[:id])], [prior.merge(source: 'inferred')], [prior.merge(scope: 'project')], *hidden].each do |rows|
      expect(reader(rows: rows).review_request).to be_nil
    end
    [claim.merge(ref: 'p2'), claim.merge(confidence: 0.5), claim.merge(source: 'inferred'), claim.merge(scope: 'turn'),
     claim.merge(pending_resolution: true), claim.merge(kind: 'goal'), claim.merge(action: 'confirm')].each do |proposal|
      expect(reader(proposal: proposal).review_request).to be_nil
    end
    [reader(quoted: true), reader(previous_response: human), reader(forwarded: true), reader(project_context: true),
     reader(recent_turns: [{ role: :user, content: 'What should I say?' }, { role: :assistant, content: human }])].each do |view|
      expect(view.review_request).to be_nil
    end
  end
end
