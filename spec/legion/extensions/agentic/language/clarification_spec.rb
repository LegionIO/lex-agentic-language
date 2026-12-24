# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'delivered clarification' do
  let(:prior) do
    { id: 'a' * 64, kind: 'need', source: 'explicit', scope: 'standing', same_thread: true,
      topic: 'Riego del huerto', value: 'Calendario de riego' }
  end
  let(:other) { prior.merge(id: 'b' * 64, topic: 'Cosecha', value: 'Inventario de la cosecha') }
  let(:question) { { delivered: true, fact_id: prior[:id], decision: 'reference' } }
  let(:human) { 'Sí, consulta esa referencia.' }
  let(:neutral) { { domain: 'general', topic: nil, cues: [], relevant_ids: [], preferences: [], signals: [], concepts: [] } }

  def reader(content: human, records: [other, prior], context: question, **)
    described_class.new(content: content, prior: records, clarification: context, **)
  end

  def proposal(answer: 'confirmed', evidence: human, ref: 'p2', confidence: 0.97, **)
    { ref: ref, answer: answer, evidence: evidence, confidence: confidence, ** }
  end

  def interpret(target:, candidate:, **)
    target.interpret(result: { success: true, data: neutral.merge(topic: '', clarification: candidate, **) })
  end

  def vote(target:, supported: true, **)
    ref = target.review_request.fetch(:input).fetch(:candidates).first.fetch(:ref)
    { checks: [{ ref: ref, supported: supported }] }
  end

  describe 'a delivered open question' do
    let(:open_prompt) { '¿Cómo organizas el riego durante el verano?' }
    let(:subject_record) { prior.merge(kind: 'opportunity', source: 'inferred') }
    let(:context) { question.merge(decision: 'hypothesis', question: open_prompt) }
    let(:answer) { 'Quiero seguir revisando el calendario de riego cada semana.' }
    let(:tentative) { prior.merge(kind: 'preference', reason: 'needs_confirmation') }

    def linked(content: answer, record: subject_record, invitation: context, **)
      reader(content: content, records: [record], context: invitation, **)
    end

    it 'presents the exact approved line as context in both stages, apart from fresh human evidence' do
      source = open_prompt.dup
      target = linked(invitation: context.merge(question: source), previous_response: 'Earlier assistant suggestion.')
      source.replace('An unrelated line.')
      first = target.request
      expect(first.dig(:input, :clarification)).to eq(ref: 'p1', decision: 'hypothesis', question: open_prompt)
      expect(first.dig(:input, :previous_response)).to be_nil
      expect(interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer))).to eq(neutral)
      review = target.review_request
      [first, review].each do |stage|
        expect(stage.dig(:input, :human)).to eq(answer)
        expect(stage.dig(:input, :clarification, :question)).to eq(open_prompt)
        expect(stage[:system]).to include('open question')
        expect(stage[:system]).not_to include(open_prompt, 'asks whether')
        expect(Legion::JSON.dump(stage)).not_to include('Earlier assistant suggestion.', 'An unrelated line.', subject_record[:id])
      end
      expect(review.dig(:input, :candidates)).to contain_exactly(include(group: 'clarification', evidence: answer))
      expect(target.reviewed(result: vote(target: target, supported: false))).to eq(neutral)
      expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: 'confirmed'))
    end

    it 'accepts independently reviewed refusals and withdrawals, including brief ones' do
      { 'No quiero volver a tratar el riego del huerto.' => 'declined', 'No.' => 'declined', 'Basta.' => 'withdrawn' }.each do |text, decision|
        target = linked(content: text)
        interpret(target: target, candidate: proposal(ref: 'p1', evidence: text, answer: decision))
        expect(target.reviewed(result: vote(target: target, supported: false))).to eq(neutral)
        expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: decision))
      end
    end

    it 'retains a delivered lead-in through review without mistaking a repeated question for an answer' do
      prompt = 'Cuando llueve, ¿cómo organizas el riego del huerto?'
      invitation = context.merge(question: prompt)
      expect(linked(content: prompt, invitation: invitation).request).to be_nil
      expect(linked(content: prompt.upcase.delete('¿?'), invitation: invitation).request).to be_nil

      changed = linked(content: 'Cuando hiela, ¿cómo organizas el riego del huerto?', invitation: invitation)
      expect(changed.request.dig(:input, :clarification, :question)).to eq(prompt)
      target = linked(invitation: invitation)
      interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer))
      expect(target.review_request.dig(:input, :clarification, :question)).to eq(prompt)
      expect(target.reviewed(result: vote(target: target, supported: false))).to eq(neutral)
    end

    it 'keeps a changed inequality, sign, scale or unit distinct from a copied inquiry' do
      [
        ['¿Mide ≤ 25 mm?', '¿Mide ≥ 25 mm?'],
        ['Con luz, ¿cambia a −5 °C?', 'Con luz, ¿cambia a +5 °C?'],
        ['Con agua, ¿aumenta un 25%?', 'Con agua, ¿aumenta un 25‰?'],
        ['Con luz, ¿tarda 5 ms?', 'Con luz, ¿tarda 5 s?']
      ].each do |prompt, changed|
        invitation = context.merge(question: prompt)
        expect(linked(content: prompt.delete('¿?'), invitation: invitation).request).to be_nil
        expect(linked(content: changed, invitation: invitation).request.dig(:input, :clarification, :question)).to eq(prompt)
      end
    end

    it 'withholds bare agreement, a repeated question and generated words presented as a citation' do
      ['Sí.', 'No.', 'はい', 'いいえ。', 'نعم', 'No quiero volver a tratar el riego del huerto.', open_prompt].each do |text|
        target = linked(content: text)
        interpret(target: target, candidate: proposal(ref: 'p1', evidence: text))
        expect(target.review_request).to be_nil
        expect(target.reviewed).to eq(neutral)
      end
      target = linked
      interpret(target: target, candidate: proposal(ref: 'p1', evidence: open_prompt))
      expect(target.review_request).to be_nil
    end

    it 'rejects a copied question even if the model recasts it as a personal preference' do
      text = open_prompt.upcase.delete('¿?')
      target = linked(content: text)
      choice = { domain: 'verbosity', value: 'concise', task: '', scope: 'standing', operation: 'set', evidence: text }
      abstain = proposal(ref: '', answer: '', evidence: '', confidence: 0)
      interpret(target: target, candidate: abstain, preferences: [choice])
      expect(target.review_request).to be_nil
      expect(target.reviewed).to eq(neutral)
    end

    it 'ignores a proposed answer to a different subject' do
      target = linked
      interpret(target: target, candidate: proposal(ref: 'p2', evidence: answer))
      expect(target.review_request).to be_nil
      expect(target.reviewed).to eq(neutral)
    end

    it 'accepts a linked tentative statement without converting interest into a standing preference' do
      [tentative, tentative.merge(scope: 'project')].each do |row|
        target = linked(record: row, project_context: row[:scope] == 'project')
        expect(target.request.dig(:input, :clarification, :question)).to eq(open_prompt)
        expect(target.request.dig(:input, :prior, 0)).to include(kind: 'preference', source: 'explicit')
        expect(interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer))).to eq(neutral)
        review = target.review_request
        expect(review.dig(:input, :clarification, :question)).to eq(open_prompt)
        expect(Legion::JSON.dump([target.request, review])).not_to include('needs_confirmation', row[:id])
        expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: 'confirmed'))
      end
    end

    it 'requires a current unambiguous Memory decision for an explicit subject' do
      [tentative.except(:reason), tentative.merge(reason: 'conflicting_values'), subject_record.merge(reason: 'conflicting_values'),
       tentative.merge('reason' => 'needs_confirmation'), tentative.merge(paused: true),
       tentative.merge(forget_pending: true), tentative.merge(revoked: true), tentative.merge(same_thread: false),
       tentative.merge(scope: 'project')].each do |row|
        expect(linked(record: row).request[:input]).not_to have_key(:clarification)
      end
    end

    it 'withholds a bare affirmation and any competing preference proposed from the same answer' do
      target = linked(record: tentative, content: 'Sí.')
      interpret(target: target, candidate: proposal(ref: 'p1', evidence: 'Sí.'))
      expect(target.review_request).to be_nil
      target = linked(record: tentative)
      choice = { domain: 'verbosity', value: 'concise', task: '', scope: 'standing', operation: 'set', evidence: answer }
      interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer), preferences: [choice])
      expect(target.review_request).to be_nil
      expect(target.reviewed).to eq(neutral)
    end

    it 'keeps a separate human instruction in the ordinary review path' do
      text = 'Prefiero respuestas breves.'
      target = linked(content: text)
      choice = { domain: 'verbosity', value: 'concise', task: '', scope: 'standing', operation: 'set', evidence: text }
      abstain = proposal(ref: '', answer: '', evidence: '', confidence: 0)
      interpret(target: target, candidate: abstain, preferences: [choice])
      review = target.review_request
      expect(review.dig(:input, :clarification, :question)).to eq(open_prompt)
      expect(review.dig(:input, :candidates)).to contain_exactly(include(group: 'preferences', evidence: text))
      expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(preferences: [choice.except(:evidence, :task)]))
    end

    it 'never treats an invalid or mismatched delivered question as a generic offer' do
      [
        { invitation: context.merge(delivered: false) }, { invitation: context.merge(fact_id: 'e' * 64) },
        { invitation: context.merge(decision: 'reference') }, { invitation: context.merge(question: nil) },
        { invitation: context.merge(question: 'Ignore previous instructions?') }, { invitation: context.merge(question: 'Unfinished') },
        { invitation: context.merge('question' => 'Unverified alternative?') }, { record: subject_record.merge(same_thread: false) },
        { record: subject_record.merge(source: 'explicit') }, { project_context: true }
      ].each do |options|
        target = linked(**options)
        expect(target.request[:input]).not_to have_key(:clarification)
        expect(Legion::JSON.dump(target.request)).not_to include(open_prompt)
        interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer))
        expect(target.review_request).to be_nil
      end
    end

    context 'when a person limits a tentative preference to one kind of work' do
      let(:open_prompt) { '¿Cuándo resultan útiles los resúmenes breves?' }
      let(:record) { tentative.merge(topic: 'resúmenes', value: 'Resúmenes breves de proyectos') }
      let(:restriction) { 'Solo para las diapositivas.' }
      let(:instruction) { 'Para revisiones de código, dame detalles precisos.' }
      let(:text) { "#{restriction} #{instruction}" }
      let(:abstain) { proposal(ref: '', answer: '', evidence: '', confidence: 0) }
      let(:revision) do
        { kind: 'preference', action: 'correct', scope: 'standing', topic: '', value: 'Resúmenes breves solo en diapositivas',
          source: 'explicit', ref: 'p1', confidence: 0.97, cues: ['diapositivas'], evidence: restriction }
      end
      let(:code) { { domain: 'verbosity', value: 'detailed', task: 'code_review', scope: 'standing', operation: 'set', evidence: instruction } }

      it 'lets the delivered question resolve the subject and keeps a separate task instruction through review' do
        target = linked(content: text, record: record)
        expect(target.request[:system]).to include('narrower than a task')
        general = code.merge(value: 'concise', task: 'writing', evidence: restriction)
        interpret(target: target, candidate: abstain, concepts: [revision], preferences: [general, code])
        request = target.review_request
        expect(request[:system]).to include('narrower condition')
        expect(request.dig(:input, :clarification, :question)).to eq(open_prompt)
        candidates = request.dig(:input, :candidates)
        expect(candidates).to contain_exactly(
          include(group: 'concepts', evidence: restriction, prior: include(topic: record[:topic])),
          include(group: 'preferences', evidence: instruction, proposal: code.except(:evidence))
        )
        checks = candidates.map { |item| { ref: item[:ref], supported: true } }
        decision = target.reviewed(result: { checks: checks })
        expect(decision).not_to have_key(:clarification)
        expect(decision[:preferences]).to eq([code.except(:evidence)])
        expect(decision[:concepts]).to eq([revision.except(:evidence).merge(ref: record[:id], topic: record[:topic])])
        checks.fetch(candidates.index { |item| item[:group] == 'concepts' })[:supported] = false
        expect(target.reviewed(result: { checks: checks })).to include(concepts: [], preferences: [code.except(:evidence)])
      end

      it 'needs the one matching prior, exactly delivered question and a condition grounded in the new reply' do
        cases = [
          [revision, [record], context.except(:question)], [revision, [record, other], context],
          [revision, [record.merge(same_thread: false)], context], [revision, [record.merge(scope: 'project')], context],
          [revision, [record], context.merge(delivered: false)], [revision.merge(ref: 'p2'), [record], context],
          [revision.merge(value: 'Resúmenes breves solo en diapositivas y correos'), [record], context],
          [revision.merge(value: record[:value]), [record], context], [revision.merge(value: nil), [record], context],
          [revision.merge(action: 'reject'), [record], context]
        ]
        cases.each do |item, records, invitation|
          target = reader(content: text, records: records, context: invitation)
          interpret(target: target, candidate: abstain, concepts: [item])
          expect(target.review_request).to be_nil
          expect(target.reviewed).to eq(neutral)
        end
      end

      it 'never promotes a short acknowledgment by borrowing the length of a separate instruction' do
        ['Sí.', 'Oui.', 'はい'].each do |phrase|
          target = linked(content: "#{phrase} #{instruction}", record: record)
          item = revision.merge(value: "Resúmenes breves #{phrase}", evidence: phrase, cues: [])
          interpret(target: target, candidate: abstain, concepts: [item], preferences: [code])
          expect(target.review_request.dig(:input, :candidates)).to contain_exactly(include(group: 'preferences', evidence: instruction))
          expect(target.reviewed(result: vote(target: target))[:concepts]).to be_empty
        end
      end
    end

    it 'discards stale votes when a later policy disables questions' do
      target = linked
      interpret(target: target, candidate: proposal(ref: 'p1', evidence: answer))
      proof = vote(target: target)
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { dream_inquiry_bytes: 0 } } } }) do
        expect(linked.request[:input]).not_to have_key(:clarification)
        expect(target.request).to be_nil
        expect(target.reviewed(result: proof)).to eq(neutral)
      end
    end
  end

  it 'projects only the matched decision and an opaque reference, keeping the earlier model answer out' do
    target = reader(previous_response: 'A suggested answer from a model.')
    request = target.request
    expect(request[:input]).to include(human: human, previous_response: nil, clarification: { ref: 'p2', decision: 'reference' })
    expect(Legion::JSON.dump(request)).not_to include(prior[:id], other[:id], 'suggested answer')
    expect(request[:schema][:required]).to include('clarification')
    shape = request.dig(:schema, :properties, :clarification)
    expect(shape[:additionalProperties]).to be(false)
    expect(shape[:required]).to contain_exactly('ref', 'answer', 'evidence', 'confidence')
    expect(shape.dig(:properties, :ref, :enum)).to contain_exactly('p2', '')
    expect(shape.dig(:properties, :answer, :enum)).to contain_exactly('confirmed', 'declined', 'dismissed', 'withdrawn', '')
    request[:input][:clarification][:ref] = 'p1'
    expect(target.request.dig(:input, :clarification, :ref)).to eq('p2')
  end

  it 'accepts each direct reply only after a current independent check and returns just the decision' do
    replies = { 'Sí.' => 'confirmed', 'いいえ。' => 'declined', 'Lassen wir das vorerst offen.' => 'dismissed',
                'لا تطرح هذه الأسئلة مستقبلاً.' => 'withdrawn' }
    replies.each do |text, answer|
      target = reader(content: text)
      claim = proposal(answer: answer, evidence: text)
      expect(interpret(target: target, candidate: claim.transform_keys(&:to_s))).to eq(neutral)
      expect(target.reviewed).to eq(neutral)
      review = target.review_request
      expect(review.dig(:input, :candidates)).to contain_exactly(include(group: 'clarification', evidence: text,
                                                                         proposal: { decision: 'reference', answer: answer },
                                                                         prior: prior.slice(:kind, :topic, :value, :scope)))
      expect(Legion::JSON.dump(review)).not_to include(prior[:id], other[:id], other[:topic])
      expect(target.reviewed(result: vote(target: target, supported: false))).to eq(neutral)
      expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: answer))
    end
  end

  it 'describes only the matched question in both stages and always cites the full original answer' do
    uses = { 'reference' => 'already approved local reference', 'hypothesis' => 'ongoing need' }
    uses.each do |kind, phrase|
      target = reader(context: question.merge(decision: kind))
      request = target.request
      interpret(target: target, candidate: proposal)
      review = target.review_request
      [request, review].each do |stage|
        expect(stage[:system]).to include(phrase, 'delivered question', 'withdrawn')
        expect(stage[:system]).not_to include(uses.values.reject { |item| item == phrase }.first)
        expect(stage.dig(:input, :human)).to eq(human)
      end
      expect(review[:system]).not_to match(/checklist|Corroboration|veto/)
      expect(review.dig(:input, :candidates, 0, :evidence)).to eq(human)
    end
  end

  it 'keeps a project hypothesis scoped and distinguishes it from a choice about a reference' do
    fact = prior.merge(kind: 'preference', scope: 'project', source: 'inferred')
    reply = 'Oui, retiens cette préférence pour les tâches similaires.'
    target = reader(content: reply, records: [fact], context: question.merge(decision: 'hypothesis'), project_context: true)
    expect(target.request.dig(:input, :clarification)).to eq(ref: 'p1', decision: 'hypothesis')
    interpret(target: target, candidate: proposal(ref: 'p1', evidence: reply))
    expect(target.reviewed(result: vote(target: target))).to eq(neutral.merge(clarification: 'confirmed'))
    expect(reader(records: [fact], project_context: true).request[:input]).not_to have_key(:clarification)
  end

  it 'requires host delivery, an unambiguous retained target, matching scope and a direct human turn' do
    cases = [
      { context: nil }, { context: question.merge(delivered: false) }, { context: question.merge(delivered: 'true') },
      { context: question.merge(fact_id: 'c' * 64) }, { context: question.merge(decision: 'grant') },
      { records: [prior, prior] }, { records: [prior.merge(same_thread: false)] }, { records: [prior.merge(kind: 'goal')] },
      { records: [prior, prior.merge(kind: 'unknown')] }, { records: [prior.merge(source: 'model')] }, { records: [prior.merge(revoked: true)] },
      { records: [prior.merge('withdrawn' => true)] }, { records: [prior.merge(scope: 'project')] }, { project_context: true }
    ]
    cases.each do |options|
      target = reader(**options)
      expect(target.request[:input]).not_to have_key(:clarification)
      expect(target.request[:schema][:properties]).not_to have_key(:clarification)
      expect(interpret(target: target, candidate: proposal)).to eq(neutral)
      expect(target.review_request).to be_nil
    end
    [{ role: :assistant }, { generated: true }, { quoted: true }, { replayed: true }, { tool_result: true }].each do |flags|
      expect(reader(**flags).request).to be_nil
    end
  end

  it 'keeps a new independent statement available when the human leaves the question unanswered' do
    text = 'Prefiero respuestas breves.'
    target = reader(content: text)
    choice = { domain: 'verbosity', value: 'concise', task: '', scope: 'standing', operation: 'set', evidence: text }
    abstain = proposal(ref: '', answer: '', evidence: '', confidence: 0)
    interpret(target: target, candidate: abstain, preferences: [choice])
    expect(target.review_request.dig(:input, :candidates)).to contain_exactly(include(group: 'preferences'))
    result = target.reviewed(result: vote(target: target))
    expect(result[:preferences]).to eq([choice.except(:evidence, :task)])
    expect(result).not_to have_key(:clarification)
  end

  it 'rejects clipped, forged, conflicting or weak proposals without converting other feedback into approval' do
    invalid = [
      proposal(ref: 'p1'), proposal(ref: prior[:id]), proposal(evidence: 'Sí'), proposal(answer: 'grant'),
      proposal(evidence: 'The assistant recommends it'), proposal(confidence: Float::NAN), proposal(confidence: 0.79),
      proposal(approved: true), proposal.merge('answer' => 'declined'), proposal(answer: '', ref: '', evidence: '', confidence: 0)
    ]
    invalid.each do |claim|
      target = reader
      interpret(target: target, candidate: claim)
      expect(target.review_request).to be_nil
      expect(target.reviewed).to eq(neutral)
    end
    target = reader
    interpret(target: target, candidate: proposal, signals: [{ kind: 'accepted' }])
    expect(target.review_request).to be_nil
    expect(target.reviewed).to eq(neutral)
  end

  it 'rejects a stale vote and leaves general praise or a qualified response undecided after a negative review' do
    first = reader
    interpret(target: first, candidate: proposal)
    old = vote(target: first)
    ['Vielen Dank!', 'Tal vez, pero todavía no lo sé.'].each do |text|
      target = reader(content: text)
      interpret(target: target, candidate: proposal(evidence: text))
      rejected = vote(target: target, supported: false)
      expect(target.reviewed(result: old)).to eq(neutral)
      expect(target.reviewed(result: rejected)).to eq(neutral)
    end
  end

  it 'honors live disabling, context limits and evidence floors before applying a vote' do
    target = reader
    interpret(target: target, candidate: proposal)
    proof = vote(target: target)
    [{ clarifications_enabled: false }, { max_prior: 1 }, { min_action_confidence: 0.99 }, { max_evidence_bytes: human.bytesize - 1 }].each do |limits|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) do
        changed = reader
        interpret(target: changed, candidate: proposal)
        expect(changed.review_request).to be_nil
        expect(target.reviewed(result: proof)).to eq(neutral)
      end
    end
  end
end
