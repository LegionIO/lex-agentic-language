# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language, 'task selection in ordinary prose' do
  def read(text:, **context)
    described_class.partner_signals(content: text, include_task_source: true, **context)
  end

  it 'selects the operative request before or after incidental facts' do
    {
      'Please review this patch. It fixes a bug in the parser.'               => 'code_review',
      'A deployment exposed a bug. Review this diff. The report is attached.' => 'code_review',
      'The bug is gone. Please review this patch before we deploy.'           => 'code_review',
      'The PR changed the release. Debug this bug.'                           => 'debugging',
      'Draft an email. A release bug caused the outage.'                      => 'writing',
      'Investigate this claim. The PR changes the deployment.'                => 'research',
      'The documentation changed. Outline the milestones.'                    => 'planning',
      'This bug is fixed in the PR. Can we ship?'                             => 'release_review'
    }.each do |text, task|
      expect(read(text: text)).to eq(domain: task, task_source: :literal, signals: [], preferences: [])
      expect(described_class.partner_signals(content: text)).to eq(domain: task, signals: [], preferences: [])
    end
  end

  it 'respects a replacement and declines unresolved or competing actions' do
    expect(read(text: 'Can we ship? Actually, review this patch instead.')).to include(domain: 'code_review')
    expect(read(text: 'Review this patch. No, debug this bug instead.')).to include(domain: 'debugging')
    ['Debug this bug. Review this patch.', 'Review this patch and draft an email.',
     'Review this patch. Actually, hold off.', 'I prefer short answers. Review this patch. Actually, hold off.'].each do |text|
      expect(read(text: text)).to include(domain: 'general', task_source: :conflict)
    end
    expect(read(text: 'The release contained a bug. Could you look this over?')).to include(domain: 'general', task_source: :ambiguous)
  end

  it 'preserves task hints, literal priorities, scopes and exact attachment headings' do
    expect(read(text: 'Review this patch. It fixes a bug.', domain: 'research')).to include(domain: 'research')
    expect(read(text: 'For code reviews, I prefer reproduction steps.')[:signals]).to eq(
      [{ kind: 'preference', scope: 'standing', domain: 'code_review', focus: 'reproduction' }]
    )
    expect(read(text: 'For code reviews, stop prioritizing tests.')[:signals]).to contain_exactly(
      include(kind: 'rejected', veto: true, domain: 'code_review', focus: 'tests')
    )
    expect(read(text: "Review this patch:\nWe keep breaking rollback.")).to eq(domain: 'code_review', signals: [], preferences: [])
    expect(read(text: "Review this patch later:\nCan we ship?")).to eq(domain: 'general', preferences: [], signals: [])
    expect(read(text: 'Review this patch.', quoted: true)).to eq(domain: 'general', signals: [], preferences: [])
  end

  it 'withholds a background topic when the active question or statement has no matching task' do
    expect(read(text: 'Was the bug fixed? Is it gone?')).to eq(domain: 'general', task_source: :ambiguous, preferences: [], signals: [])
    ['El PR ya se cerro. Que llevo al picnic?', 'The bug is fixed. What is the capital of Iceland?',
     'El equipo dice que el PR necesita pruebas. Yo quiero un borrador del correo.',
     'Do not review this patch.'].each do |text|
      expect(read(text: text)).to eq(domain: 'general', task_source: :ambiguous, signals: [], preferences: [])
    end
    expect(read(text: 'The bug is back. How can I reproduce it?')).to include(domain: 'debugging')
    expect(read(text: 'The bug is gone. Review this patch.')).to include(domain: 'code_review')
  end

  it 'retains an observed subject without requesting a workflow for a statement' do
    revised = 'The rollback check did not help. Actually, I need to reassess it.'
    expect(read(text: revised)).to eq(domain: 'release_review', task_source: :ambiguous, preferences: [], signals: [])
    ['PR is closed.', 'The PR is closed.', 'Despues de cerrar el PR fui al parque.'].each do |text|
      expect(read(text: text)).to eq(domain: 'code_review', task_source: :ambiguous, preferences: [], signals: [])
      expect(described_class.partner_signals(content: text)).to eq(domain: 'code_review', preferences: [], signals: [])
    end
    expect(read(text: 'Bug resolved yesterday.')).to include(domain: 'debugging', task_source: :ambiguous)
    expect(read(text: 'Review my PR.')).to include(domain: 'code_review', task_source: :mention)
    expect(read(text: 'Review my patch.')).to include(domain: 'code_review', task_source: :mention)
    expect(read(text: 'The PR is closed.', domain: :writing)).to include(domain: 'writing', task_source: :literal)
  end

  it 'recognizes a complete first sentence before mixed prose without treating the rest as a preference' do
    boundaries = [': ', '. ', '。', ".\n"]
    [
      ['Review this patch', 'El cambio corrige un bug del índice.', 'code_review'],
      ['Diagnose this failure', 'Die PR wurde schon zurückgesetzt.', 'debugging'],
      ['Draft an email', '次の release は延期されました。', 'writing'],
      ['Review the release', 'The PR changed parser_v2.rb.', 'release_review'],
      ['Investigate this claim', 'A bug changed the estimate by ±2%.', 'research'],
      ['Plan the project', 'The PR reallocates €85.', 'planning']
    ].each do |heading, context, task|
      boundaries.each do |separator|
        text = "#{heading}#{separator}#{context}"
        expect(read(text: text)).to include(domain: task, preferences: [], signals: [])
      end
    end
    expect(read(text: 'Review this patch. El código cambió.', domain: 'research')).to include(domain: 'research')
  end

  it 'keeps the same task when one space joins the heading and a description before a menu' do
    item = "Review this patch.\nThe timer changed. Which check comes first?\n- Latency — Compare samples.\n- Tests — Verify the boundary."
    [item, item.sub("\n", ' ')].each do |text|
      expect(read(text: text)).to eq(domain: 'code_review', preferences: [], signals: [])
      expect(read(text: text, quoted: true)).to eq(domain: 'general', preferences: [], signals: [])
      expect(read(text: text, role: :tool)).to eq(domain: 'general', preferences: [], signals: [])
    end
  end

  it 'withholds a newly recognized heading when a continuation starts with an unresolved correction or different task' do
    lead = 'Review this patch. The release exposed an old bug.'
    separators = ["\n", "\r\n", "\n\n  "]
    ['No, do not review this patch.', 'Actually, debug this error instead.', 'Draft an email.',
     'Oublie cette demande.', '忘れてください。'].each do |change|
      separators.each do |separator|
        expect(read(text: "#{lead}#{separator}#{change}")).to eq(domain: 'general', signals: [], preferences: [])
      end
    end
  end

  it 'does not take a correction from a marked quotation, checklist item or diff' do
    lead = 'Review this patch. The release exposed an old bug.'
    ['+ ', '- ', '> ', '- [ ] ', '# ', 'System: '].each do |marker|
      text = "#{lead}\n#{marker}Actually, debug this error instead."
      expect(read(text: text)).to eq(domain: 'code_review', signals: [], preferences: [])
    end
  end

  it 'withholds an incomplete heading, a competing question or an explicit revision' do
    ['Review this patch later. El código cambió.', 'El informe dice: Review this patch.', '«Review this patch.» El bug sigue.',
     'Review this patch. Debug this error. Voilà.', 'Review this patch. 忘れてください。',
     'Review this patch. Esqueça esse pedido.', 'Review this patch. ¿Puedes escribir el correo en su lugar?'].each do |text|
      expect(read(text: text)).to eq(domain: 'general', signals: [], preferences: []), text
    end
  end

  describe 'independent review of a current question' do
    let(:question) { 'Could you review this patch for missing tests?' }
    let(:human) { "The release contained a bug. #{question}" }

    def interpreted(text: human, quote: question, vote: true, domain: 'code_review', **)
      reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(content: text)
      signal = { kind: 'question', domain: domain, scope: 'turn', focus: 'tests', alternative: '', evidence: quote }
      reader.interpret(result: { domain: 'code_review', topic: '', cues: [], relevant_ids: [], preferences: [], signals: [signal], concepts: [] })
      expect(reader.reviewed(include_task_source: true)).not_to have_key(:reviewed_task)
      ref = reader.review_request.fetch(:input).fetch(:candidates).first.fetch(:ref)
      proof = { checks: [{ ref: ref, supported: vote }] }
      expect(reader.reviewed(result: proof)).not_to have_key(:reviewed_task)
      reader.reviewed(result: proof, include_task_source: true)
    end

    it 'binds the task to a single approved question without retaining its words' do
      result = interpreted
      expect(result[:reviewed_task]).to eq('code_review')
      expect(result[:signals]).to eq([{ kind: 'question', domain: 'code_review', scope: 'turn', focus: 'tests' }])
    end

    it 'keeps dotted names, versions and decimals intact' do
      %w[v1.2.3 parser.spec.rb 3.5].each do |item|
        full = "Could you check #{item} during code review for missing tests?"
        text = "The release contained a bug. #{full}"
        expect(interpreted(text: text, quote: full)).to include(reviewed_task: 'code_review')
        expect(interpreted(text: text, quote: full.split('.').last)).not_to have_key(:reviewed_task)
      end
    end

    it 'does not bind an incomplete, denied, competing or differently scoped question' do
      expect(interpreted(quote: 'review this patch')).not_to have_key(:reviewed_task)
      expect(interpreted(vote: false)).not_to have_key(:reviewed_task)
      expect(interpreted(text: "#{human} Can we ship?")).not_to have_key(:reviewed_task)
      expect(interpreted(domain: 'debugging')).not_to have_key(:reviewed_task)
    end
  end
end
