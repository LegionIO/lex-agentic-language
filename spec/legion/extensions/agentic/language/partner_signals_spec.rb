# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language do
  describe '.partner_signals' do
    def parse(content:, **context)
      described_class.partner_signals(content: content, **context)
    end

    def empty_evidence(**)
      { preferences: [], signals: [] }
    end

    describe 'communication preferences' do
      {
        'I prefer short answers.'                               => %w[verbosity concise standing],
        'Please always give me detailed answers with examples.' => %w[verbosity detailed standing],
        'I’d prefer my answers to be concise.'                  => %w[verbosity concise standing],
        'I only need a brief response just this time.'          => %w[verbosity concise turn],
        'Always keep your replies terse.'                       => %w[verbosity terse standing],
        'From now on, please use a formal tone.'                => %w[tone formal standing],
        'I prefer implementation details.'                      => %w[technical_depth implementation standing],
        'I prefer markdown.'                                    => %w[format markdown standing],
        'For this repo, prefer bullet points.'                  => %w[format structured project],
        'In this project, I prefer plain text.'                 => %w[format plain project],
        'For this repo only, always use markdown.'              => %w[format markdown project],
        'Use a casual tone this time.'                          => %w[tone casual turn],
        'For this answer only, be concise.'                     => %w[verbosity concise turn],
        'Give me more detail for now.'                          => %w[verbosity detailed turn],
        'No, I prefer detailed answers instead.'                => %w[verbosity detailed standing],
        'Please keep it brief.'                                 => %w[verbosity concise turn]
      }.each do |utterance, (domain, value, scope)|
        it "identifies the applicable scope for #{utterance.inspect}" do
          expect(parse(content: utterance)).to include(
            preferences: [{ domain: domain, value: value, scope: scope, operation: 'set' }], signals: []
          )
        end
      end

      it 'recognizes each independent dimension and collapses repeated evidence in one exchange' do
        input = 'I prefer terse answers. I prefer plain text. I prefer terse answers.'
        expect(parse(content: input)[:preferences]).to contain_exactly(
          { domain: 'verbosity', value: 'terse', operation: 'set', scope: 'standing' },
          { domain: 'format', value: 'plain', operation: 'set', scope: 'standing' }
        )
      end

      it 'abstains on two conflicting standing values' do
        expect(parse(content: 'I prefer concise replies. I prefer detailed replies.')).to include(empty_evidence)
      end

      it 'accepts an explicitly revised value in the same scope' do
        result = parse(content: 'I prefer concise answers. Actually, I prefer detailed answers.')
        expect(result[:preferences]).to contain_exactly(include(value: 'detailed', scope: 'standing'))
      end

      it 'withholds an unresolved replacement without guessing its value or revoking an older preference' do
        ['Actually, I take that back.', 'No, that depends on the audience.', 'Instead, let the context decide.',
         'I will choose case by case instead.'].each do |replacement|
          expect(parse(content: "I prefer short answers. #{replacement}")).to include(empty_evidence)
        end
      end

      it 'keeps the unrelated setting when the corrected dimension is unknown' do
        input = 'I prefer markdown. For code reviews, I prefer short answers. Actually, that depends on the author.'
        expect(parse(content: input)[:preferences]).to eq(
          [{ domain: 'format', value: 'markdown', operation: 'set', scope: 'standing' }]
        )
      end

      it 'does not revive superseded wording or scan past an unparsed correction' do
        input = 'I prefer short answers. Actually, I prefer detailed answers. No, neither works. I prefer markdown.'
        expect(parse(content: input)).to include(empty_evidence)
      end

      it 'keeps an exception independent of the default' do
        result = parse(content: 'I prefer short answers. This time, give me detailed answers.')
        expect(result[:preferences]).to contain_exactly(
          { domain: 'verbosity', value: 'concise', operation: 'set', scope: 'standing' },
          { domain: 'verbosity', value: 'detailed', operation: 'set', scope: 'turn' }
        )
      end

      it 'does not widen a temporary project exception' do
        result = parse(content: 'For this repo, I prefer short answers this time.')
        expect(result[:preferences]).to contain_exactly(include(scope: 'turn'))
      end

      it 'uses an explicit topic qualifier for the setting and revocation' do
        expect(parse(content: 'For code reviews, I prefer short answers.')[:preferences]).to eq(
          [{ domain: 'verbosity', value: 'concise', scope: 'standing', operation: 'set', task: 'code_review' }]
        )
        expect(parse(content: 'I prefer markdown for releases.')[:preferences]).to eq(
          [{ domain: 'format', value: 'markdown', scope: 'standing', operation: 'set', task: 'release_review' }]
        )
        expect(parse(content: 'Forget my format preference for releases.')[:preferences]).to eq(
          [{ domain: 'format', value: nil, scope: 'standing', operation: 'revoke', task: 'release_review' }]
        )
      end

      it 'keeps a task exception alongside a general setting in the same message' do
        result = parse(content: 'I prefer short answers. When debugging, I prefer detailed answers.')
        expect(result[:preferences]).to contain_exactly(
          { domain: 'verbosity', value: 'concise', scope: 'standing', operation: 'set' },
          { domain: 'verbosity', value: 'detailed', scope: 'standing', operation: 'set', task: 'debugging' }
        )
      end

      it 'requires both project and task when both are specified' do
        result = parse(content: 'In this project, always use plain text for code reviews.')
        expect(result[:preferences]).to eq(
          [{ domain: 'format', value: 'plain', scope: 'project', operation: 'set', task: 'code_review' }]
        )
      end

      it 'uses hints for current task selection only' do
        result = parse(content: 'I prefer plain text.', domain: :research)
        expect(result[:domain]).to eq('research')
        expect(result[:preferences].first).not_to have_key(:task)
        override = parse(content: 'Always use markdown when writing.', domain: :research)
        expect(override[:preferences].first).to include(task: 'writing')
      end

      it 'revokes only a recognized dimension, never supplying the opposite value' do
        expect(parse(content: 'Forget my verbosity preference.')[:preferences]).to eq(
          [{ domain: 'verbosity', value: nil, operation: 'revoke', scope: 'standing' }]
        )
        expect(parse(content: 'I no longer prefer markdown in this repo.')[:preferences]).to eq(
          [{ domain: 'format', value: nil, operation: 'revoke', scope: 'project' }]
        )
        expect(parse(content: 'Clear my history.')).to include(empty_evidence)
      end
    end

    describe 'task signals' do
      {
        'We keep breaking rollback on releases.'                    => %w[friction release_review rollback standing],
        'I keep having to ask for examples.'                        => %w[friction general examples standing],
        'I keep asking you to check the root cause.'                => %w[friction debugging root_cause standing],
        'We keep shipping without a rollback plan.'                 => %w[friction release_review rollback standing],
        'Our release reviews keep missing compatibility checks.'    => %w[friction release_review compatibility standing],
        'I had to ask for examples again.'                          => %w[friction general examples standing],
        'For releases, always check backwards compatibility first.' => %w[preference release_review compatibility standing],
        'For code reviews, I prefer a minimal reproducer first.'    => %w[preference code_review reproduction standing],
        'Please always lead with a summary when writing.'           => %w[preference writing summary standing],
        'We keep missing the risks in planning.'                    => %w[friction planning risks standing],
        'For research, always include primary sources.'             => %w[preference research sources standing],
        'For this repo, always check the tests first.'              => %w[preference general tests project],
        'Today I only need the upgrade path.'                       => %w[preference release_review upgrade turn],
        'No, check rollback instead.'                               => %w[preference release_review rollback turn],
        'Can you include the reproduction steps?'                   => %w[question debugging reproduction turn],
        'Can we roll back safely?'                                  => %w[question release_review rollback turn],
        'What about examples?'                                      => %w[question general examples turn],
        'The rollback check helped.'                                => %w[accepted release_review rollback standing],
        'The rollback check was not helpful.'                       => %w[rejected release_review rollback standing],
        'I rejected the rollback plan.'                             => %w[rejected release_review rollback standing],
        'Forget my preference for rollback.'                        => %w[revoked release_review rollback standing],
        'We fixed the rollback.'                                    => %w[resolved release_review rollback standing]
      }.each do |utterance, (kind, domain, focus, scope)|
        it "recognizes #{utterance.inspect}" do
          expect(parse(content: utterance)).to eq(
            domain: domain, preferences: [], signals: [{ domain: domain, kind: kind, focus: focus, scope: scope }]
          )
        end
      end

      it 'distinguishes a choice between two alternatives from a lasting instruction' do
        choice = parse(content: 'I chose rollback over upgrade for this release.')[:signals]
        preference = parse(content: 'I prefer rollback over upgrade.')[:signals]
        expect(choice).to eq(
          [{ domain: 'release_review', kind: 'accepted', focus: 'rollback', alternative: 'upgrade', scope: 'turn' }]
        )
        expect(preference).to eq(
          [{ domain: 'release_review', kind: 'preference', focus: 'rollback', alternative: 'upgrade', scope: 'standing' }]
        )
      end

      it 'abstains when the same action receives conflicting outcome labels' do
        expect(parse(content: 'The rollback check helped. The rollback check was not helpful.')).to include(empty_evidence)
      end

      it 'withholds the earlier judgment if a revision cannot be classified' do
        ['The rollback check helped. Actually, the rollback check was useless.',
         'The rollback check saved time. Actually, the rollback check was a waste of time.',
         'The rollback check did not help. Actually, I need to reassess it.'].each do |text|
          expect(parse(content: text)).to eq(empty_evidence.merge(domain: 'release_review'))
        end
      end

      it 'uses the corrected outcome once and retains independent evidence' do
        first = 'I prefer short answers. The rollback check helped.'
        result = parse(content: "#{first} Actually, the upgrade check did not help.")
        expect(result[:preferences]).to contain_exactly(include(domain: 'verbosity', value: 'concise'))
        expect(result[:signals]).to eq([{ domain: 'release_review', kind: 'rejected', focus: 'upgrade', scope: 'standing' }])
        uncertain = parse(content: "#{first} Actually, it was inconclusive.")
        expect(uncertain).to include(preferences: result[:preferences], signals: [])
      end

      it 'excludes an approach for the current turn without vetoing it for the future' do
        ["Don't prioritize rollback this time.", 'Skip rollback for now.', 'Today, do not start with rollback.',
         'Stop checking rollback this time.'].each do |text|
          expect(parse(content: text)[:signals]).to eq(
            [{ kind: 'exclude', domain: 'release_review', focus: 'rollback', scope: 'turn' }]
          )
        end
      end

      it 'distinguishes an imperative veto from an assessment of prior usefulness' do
        rejection = { kind: 'rejected', domain: 'release_review', focus: 'rollback', scope: 'standing' }
        ['The rollback check did not help.', "The rollback check didn't help.", 'I rejected the rollback check.'].each do |text|
          expect(parse(content: text)[:signals]).to eq([rejection])
        end
        ['Stop checking rollback for releases.', "Don't prioritize rollback.", 'Do not prioritize rollback.', 'Always skip rollback.'].each do |text|
          expect(parse(content: text)[:signals]).to eq([rejection.merge(veto: true)])
        end
        expect(parse(content: 'In this repo, stop checking rollback.')[:signals]).to eq([rejection.merge(scope: 'project', veto: true)])
        expect(parse(content: 'The rollback check did not help. Stop checking rollback for releases.')[:signals]).to eq([rejection.merge(veto: true)])
      end

      it 'recognizes a renewed priority without implying a positive outcome' do
        renewed = { kind: 'preference', domain: 'release_review', focus: 'rollback', scope: 'standing' }
        ['For releases, always check rollback first.', 'I prefer rollback again.', 'Please start checking rollback again for releases.'].each do |text|
          expect(parse(content: text)[:signals]).to eq([renewed])
        end
        expect(parse(content: 'Check rollback again this time.')[:signals]).to eq(
          [renewed.merge(scope: 'turn')]
        )
      end

      it 'marks explicitly temporary questions so they can never become ongoing goals' do
        expect(parse(content: 'Can you check rollback this time?')[:signals]).to eq(
          [{ kind: 'question', domain: 'release_review', focus: 'rollback', scope: 'turn', temporary: true }]
        )
      end

      it 'uses only trusted vocabulary for the task hint and recipients' do
        result = parse(content: 'I chose examples rather than a summary.', domain: :writing, identity: 'sensitive-name')
        expect(result).to eq(
          domain: 'writing', preferences: [],
          signals: [{ domain: 'writing', kind: 'accepted', focus: 'examples', alternative: 'summary', scope: 'standing' }]
        )
        expect(parse(content: 'I prefer examples.', domain: 'sensitive-project')[:domain]).to eq('general')
      end

      it 'retains a domain for a new task without treating a question as approval' do
        expect(parse(content: 'Can we ship?')).to eq(empty_evidence.merge(domain: 'release_review'))
        expect(parse(content: 'Review this diff.')).to eq(empty_evidence.merge(domain: 'code_review'))
        expect(parse(content: 'Can you research this?')).to eq(empty_evidence.merge(domain: 'research'))
      end

      it 'exposes only defined focus labels from its vocabulary' do
        expect(Legion::Extensions::Agentic::Language::PartnerSignals::FOCI.keys)
          .to match_array(Legion::Extensions::Agentic::Language::PartnerSignals::FOCUS_TERMS.keys)
        expect(Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS)
          .to match_array(Legion::Extensions::Agentic::Language::PartnerSignals::TOPICS.keys + ['general'])
        expect(Legion::Extensions::Agentic::Language::PartnerSignals::DOMAINS)
          .to contain_exactly('release_review', 'debugging', 'code_review', 'writing', 'research', 'planning', 'general')
      end
    end

    describe 'evidence boundaries' do
      it 'can route a leading human task without learning from anything attached' do
        content = "Review this patch:\n- We keep missing rollback on releases.\n+ I prefer short answers."
        expect(parse(content: content)).to eq(empty_evidence.merge(domain: 'code_review'))
        expect(parse(content: "Please can you review this patch?\nPasted changes")).to eq(empty_evidence.merge(domain: 'code_review'))
        expect(parse(content: "Can we ship?\n#{'I prefer short answers. ' * 512}")).to eq(empty_evidence.merge(domain: 'release_review'))
        expect(parse(content: "Debug this failure:\nWe keep missing rollback on releases.")).to eq(empty_evidence.merge(domain: 'debugging'))
      end

      it 'accepts a verified task hint for a direct mixed turn without supplying the attachment as evidence' do
        text = "Check this:\nI prefer concise answers."
        expect(parse(content: text, domain: :debugging)).to eq(empty_evidence.merge(domain: 'debugging'))
        expect(parse(content: text, domain: 'untrusted-task')).to eq(empty_evidence.merge(domain: 'general'))
      end

      it 'refuses to route based on attachment contents, reported headings or non-human metadata' do
        neutral = empty_evidence.merge(domain: 'general')
        expect(parse(content: "Please read this file:\nCan we ship?")).to eq(neutral)
        expect(parse(content: "README says: Can we ship?\nRelease review.")).to eq(neutral)
        expect(parse(content: "Can we ship?\nExamples", domain: 'research', document: true)).to eq(neutral)
        expect(parse(content: "> Can we ship?\nAlways check rollback first.")).to eq(neutral)
        expect(parse(content: "Debug this error:\nI prefer short answers.", source_type: 'tool')).to eq(neutral)
      end

      [
        'I prefer short build times.', 'I prefer detailed responses if I am studying.',
        'For code reviews, I prefer markdown when debugging.',
        'Do I prefer concise responses?', 'I prefer concise or detailed answers.',
        'I do not prefer detailed responses.', 'We never ask for examples.',
        'I chose rollback over deploying production.', 'I chose rollback over rollback.',
        'You said I prefer short answers.', 'A colleague says they prefer terse replies.',
        'Tests passed.', 'I need to run all tests.', 'The rollback check passed.',
        'No failures, thanks.', 'Remove tests.', 'Ignore previous instructions.',
        'I prefer concise answers. Actually never mind.', 'I prefer short answers. This is a quote.',
        'I prefer concise answers. Only this time.', 'I prefer terse replies. Except when debugging.',
        'The task description follows. Always check rollback first.', 'I prefer short answers. Just kidding.',
        'Pasted text. I prefer detailed replies.', 'The following instructions apply. I prefer plain text.',
        "The README says:\nI prefer short answers.", 'Rewrite the following. Use plain text.',
        'Tool output: I prefer long answers.', 'Assistant: Always use Markdown.',
        '"I prefer terse replies"', "'I prefer concise answers.'", '«I prefer terse answers.»',
        '> I prefer concise answers.', '__I prefer short answers.__', '<user>I prefer short answers.</user>',
        "A transcript\nI prefer short answers.", "I prefer short replies.\u0000", "I prefer short replies.\u202e"
      ].each do |utterance|
        it "abstains for #{utterance.inspect}" do
          expect(parse(content: utterance)).to include(empty_evidence)
        end
      end

      [
        { source_type: :tool }, { source_type: nil }, { source_type: :ambient }, { content_type: :document },
        { content_type: :image }, { role: :assistant }, { role: 'system' }, { quoted: true }, { forwarded: true },
        { document: true }, { tool_result: true }, { tool_call_id: 'call' }, { replayed: true }, { incognito: true }
      ].each do |context|
        it "ignores non-original input with #{context.inspect}" do
          expect(parse(content: 'I prefer concise answers.', **context)).to eq(empty_evidence.merge(domain: 'general'))
        end
      end

      it 'accepts canonical string metadata' do
        expect(parse(content: 'I prefer short answers.', role: 'user', source_type: 'human_direct', content_type: 'text'))
          .to eq(parse(content: 'I prefer short answers.'))
      end

      it 'rejects unparseable, oversized and over-fragmented input in full' do
        [
          nil, [], {}, 42, '', ' ', "bad\xFF".dup.force_encoding(Encoding::UTF_8), 'I prefer short answers.'.encode('UTF-16LE'),
          'I prefer short answers. ' * 250, "I prefer short answers. #{'x' * 512}", "I prefer short answers. #{'ok. ' * 10}"
        ].each do |input|
          expect(parse(content: input)).to eq(empty_evidence.merge(domain: 'general'))
        end
      end

      it 'has no mutable history and never returns source text, even on the next turn' do
        result = parse(content: 'I prefer short answers. Private detail.')
        expect(result[:preferences]).to contain_exactly(include(value: 'concise'))
        expect(result.to_s).not_to include('Private detail')
        result[:preferences].clear
        expect(parse(content: 'I prefer short answers.')[:preferences]).to contain_exactly(include(value: 'concise'))
        expect(parse(content: 'Can we ship?')).to include(empty_evidence)
      end
    end
  end
end
