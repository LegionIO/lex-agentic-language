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
     'Review this patch. Actually, hold off.'].each do |text|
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
