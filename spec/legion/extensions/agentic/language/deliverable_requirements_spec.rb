# frozen_string_literal: true

require 'legion/extensions/agentic/language/partner_insights'

RSpec.describe Legion::Extensions::Agentic::Language::PartnerInsights, 'need-specific deliverables' do
  let(:task) { 'I need a reusable shipment checklist for each dispatch.' }
  let(:criteria) { ['Expected package count', 'Receipt timestamp'] }
  let(:instructions) { "#{task} Include Expected package count and Receipt timestamp." }
  let(:source) { 'Dispatch references must cite dock.md and cargo.md.' }
  let(:challenge) { 'Have another reviewer test the claim that dispatch guarantees receipt.' }
  let(:text) { [instructions, source, challenge].join(' ') }
  let(:record) do
    { id: 'a' * 64, kind: 'need', scope: 'standing', source: 'explicit', topic: 'shipment',
      value: 'Shipment dispatch checks for missing package receipts' }
  end
  let(:condition) { { format: 'checklist', criteria: criteria, evidence: instructions } }
  let(:claim) do
    record.except(:id).merge(action: 'assert', confidence: 0.95, ref: '', cues: [], evidence: task, deliverable_requirement: condition)
  end
  let(:documents) { { scope: 'work', source: 'dock.md and cargo.md', references: %w[dock.md cargo.md], evidence: source } }
  let(:review) { { kind: 'independent_challenge', claim: 'dispatch guarantees receipt', evidence: challenge } }
  let(:empty) { { format: 'none', criteria: [], evidence: '' } }
  let(:proposal) { { topic: '', domain: 'general', relevant_ids: [], cues: [], signals: [], preferences: [], concepts: [] } }

  private

  def inspect_work(entry = claim, content: text, **context)
    reader = described_class.new(content: content, **context)
    reader.interpret(result: proposal.merge(concepts: [entry]))
    reader
  end

  def decision(view, approved: true)
    rows = Array(view.review_request&.dig(:input, :candidates))
    view.reviewed(result: { checks: rows.map { |row| { ref: row[:ref], supported: approved } } })
  end

  it 'reports the effective work minimum and enforces both configured confidence checks' do
    [[0.5, 0.8], [0.7, 0.93], [0.96, 0.85]].each do |assertion, action|
      limits = { min_assert_confidence: assertion, min_action_confidence: action }
      Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: limits } } }) do
        minimum = [assertion, action].max
        entry = claim.merge(deliverable_requirement: [condition], evidence_requirement: documents, review_requirement: review)
        below = inspect_work(entry.merge(confidence: minimum.prev_float))
        expect(below.request[:system]).to include("With required sources, a challenge or a product, assert requires #{minimum}", 'Never inflate confidence')
        expect(below.review_request).to be_nil
        expect(below.reviewed[:concepts]).to be_empty
        at_limit = inspect_work(entry.merge(confidence: minimum))
        expect(at_limit.reviewed[:concepts]).to be_empty
        expect(decision(at_limit)[:concepts]).to contain_exactly(include(confidence: minimum))
      end
    end
  end

  context 'when one requested checklist needs passages from a named file' do
    let(:source) { 'Quote an exact passage from README.md beside each check.' }
    let(:citation) { { source_phrase: '', coverage: 'quoted_each_item', references: ['README.md'], evidence: source } }
    let(:work) do
      claim.merge(scope: 'project', evidence_requirement: citation, review_requirement: review,
                  deliverable_requirement: [{ format: 'checklist', criteria: [], evidence: task }])
    end

    it 'keeps the filename in the source requirement and reviews repeated use separately from a current question' do
      message = ['Which shipment is missing a receipt?', task, source, challenge].join(' ')
      view = inspect_work(work, content: message, project_context: true, quoted_checklists: true)
      expect(view.request[:system]).to include('One product for repeated events is durable', 'Keep citation filenames out of topic and value',
                                               'one deliverable_requirement entry')
      ballot = view.review_request
      expect(ballot.dig(:schema, :required)).to match_array(%w[checks coverage])
      expect(ballot.dig(:input, :candidates, 0, :proposal)).to include(scope: 'project', topic: work[:topic], value: work[:value])
      vote = { checks: [{ ref: ballot.dig(:input, :coverage_ref), supported: true }], coverage: 'quoted_each_item' }
      expect(view.reviewed(result: vote.merge(coverage: 'each_item'))[:concepts]).to be_empty
      expect(view.reviewed(result: vote)[:concepts]).to contain_exactly(
        include(evidence_requirement: { source: 'README.md', scope: 'item', references: ['README.md'], display: 'verbatim' },
                deliverable_requirement: { format: 'checklist', criteria: [] }, review_requirement: review.except(:evidence))
      )
      invalid = work.merge(value: "#{work[:value]} from README.md")
      expect(inspect_work(invalid, content: message, project_context: true, quoted_checklists: true).review_request).to be_nil
    end

    it 'requires separate evidence to keep a checklist for one later occasion' do
      later = 'Save a shipment checklist for the dock visit tomorrow.'
      entry = work.merge(scope: 'turn', evidence: later, value: 'Shipment checklist for dispatch and receipts at the dock tomorrow',
                         deliverable_requirement: [work[:deliverable_requirement].first.merge(evidence: later)])
      view = inspect_work(entry, content: [later, source, challenge].join(' '), project_context: true, quoted_checklists: true)
      expect(view.request[:system]).to include('one later occasion, use an explicit need with scope turn')
      ballot = view.review_request
      expect(ballot.dig(:schema, :required)).to match_array(%w[checks coverage work_intent evidence])
      expect(ballot.dig(:input, :candidates, 0)).to include(scope: 'project', proposal: include(scope: 'turn'))
      vote = { checks: [{ ref: ballot.dig(:input, :coverage_ref), supported: true }], coverage: 'quoted_each_item' }
      expect(view.reviewed(result: vote)[:concepts]).to be_empty
      allowed = vote.merge(work_intent: 'requested_work', evidence: later)
      expect(view.reviewed(result: allowed.merge(evidence: source))[:concepts]).to be_empty
      expect(view.reviewed(result: allowed)[:concepts]).to contain_exactly(include(scope: 'project', value: entry[:value]))
    end
  end

  it 'omits explicit abstentions and retains older inputs without guessing a work format' do
    ordinary = inspect_work(claim.except(:deliverable_requirement))
    omitted = inspect_work(claim.merge(deliverable_requirement: empty))
    expect(ordinary.reviewed).to eq(omitted.reviewed)
    expect(omitted.review_request).to be_nil
    expect(omitted.reviewed[:concepts].first).not_to have_key(:deliverable_requirement)
    schema = ordinary.request.dig(:schema, :properties, :concepts, :items)
    expect(schema[:required]).to include('deliverable_requirement')
    product = schema.dig(:properties, :deliverable_requirement)
    expect(product).to include(type: 'array', maxItems: 1)
    expect(product.dig(:items, :required)).to match_array(%w[format criteria evidence])
    expect(product.dig(:items, :additionalProperties)).to be(false)
    expect(product.dig(:items, :properties, :format, :enum)).not_to include('none')
    absent = inspect_work(claim.merge(deliverable_requirement: []))
    expect(absent.reviewed).to eq(ordinary.reviewed)
    expect(absent.review_request).to be_nil
  end

  it 'allows at most one product and keeps all its requirements together through review' do
    entry = claim.merge(evidence_requirement: documents, review_requirement: review, deliverable_requirement: [condition])
    view = inspect_work(entry)
    expect(view.reviewed[:concepts]).to be_empty
    expect(decision(view)[:concepts]).to contain_exactly(include(deliverable_requirement: condition.except(:evidence),
                                                                 evidence_requirement:    documents.except(:evidence),
                                                                 review_requirement:      review.except(:evidence)))
    [[nil], [false], [empty], [condition, nil], [condition, condition], [condition.merge(extra: true)]].each do |invalid|
      offered = inspect_work(entry.merge(deliverable_requirement: invalid))
      expect(offered.review_request).to be_nil
      expect(offered.reviewed[:concepts]).to be_empty
    end
  end

  it 'approves one complete request without making a general preference or granting an action' do
    view = inspect_work(claim.merge(evidence_requirement: documents, review_requirement: review, approach: 'checklist'), project_context: true)
    rows = view.review_request.dig(:input, :candidates)
    retained = { deliverable_requirement: condition.except(:evidence), evidence_requirement: documents.except(:evidence),
                 review_requirement: review.except(:evidence) }
    expect(rows).to contain_exactly(include(group: 'concepts', purpose: 'deliverable', proposal: include(retained)))
    expect(rows.first[:evidence_by_requirement]).to eq(deliverable_requirement: instructions, evidence_requirement: source, review_requirement: challenge)
    expect(view.review_request[:schema][:required]).to eq(['checks'])
    rows.first[:evidence_by_requirement][:review_requirement].clear
    expect(view.review_request.dig(:input, :candidates, 0, :evidence_by_requirement, :review_requirement)).to eq(challenge)
    expect(view.reviewed[:concepts]).to be_empty
    expect(decision(view, approved: false)[:concepts]).to be_empty
    approved = decision(view)
    expect(approved[:preferences]).to be_empty
    expect(approved[:concepts]).to contain_exactly(include(retained.merge(scope: 'project')))
    expect(approved[:concepts].first).not_to have_key(:approach)
    expect(approved.inspect).not_to include(instructions, challenge, source)
  end

  context 'when the interpreter proposes a separate citation on every item' do
    let(:citations) { { coverage: 'each_item', source_phrase: '', references: documents[:references], evidence: source } }
    let(:entry) { claim.merge(evidence_requirement: citations, review_requirement: review) }
    let(:reader) { inspect_work(entry) }

    context 'when a host can display a quoted checklist' do
      let(:statement) { 'Show a literal passage from dock.md or cargo.md beside every check.' }
      let(:message) { [instructions, statement, challenge].join(' ') }
      let(:marked) { citations.merge(coverage: 'quoted_each_item', evidence: statement) }
      let(:product) { entry.merge(evidence_requirement: marked, deliverable_requirement: [condition]) }

      private

      def check_request(proposed = product, **)
        inspect_work(proposed, content: message, quoted_checklists: true, **)
      end

      context 'when the citation quote omits the named files' do
        let(:display) { 'an exact passage beside each check' }
        let(:span) { "show #{display}" }
        let(:statement) { "Use dock.md and cargo.md, then #{span}." }
        let(:conditions) { [criteria.first, display, criteria.last] }
        let(:entry) do
          claim.merge(evidence_requirement: marked.merge(evidence: span), review_requirement: review,
                      deliverable_requirement: [condition.merge(criteria: conditions)])
        end

        private

        def ballot(view)
          ref = view.review_request.dig(:input, :coverage_ref)
          { checks: [{ ref: ref, supported: true }], coverage: 'quoted_each_item', criterion_role: 'display_only' }
        end

        it 'reviews the complete clause and preserves every criterion until an explicit decision' do
          view = check_request(entry, project_context: true)
          review_request = view.review_request
          input = review_request.fetch(:input)
          row = input[:candidates].first
          expect(input).to include(human: message, project_context: true, criterion_candidate: display, coverage_ref: row[:ref])
          expect(row[:evidence_by_requirement]).to eq(evidence_requirement: statement, deliverable_requirement: instructions, review_requirement: challenge)
          expect(row.dig(:proposal, :deliverable_requirement, :criteria)).to eq(conditions)
          expect(review_request.dig(:schema, :required)).to match_array(%w[coverage criterion_role checks])
          expect(review_request.dig(:schema, :properties, :criterion_role, :enum)).to match_array(%w[product display_only unclear])
          expect(view.reviewed[:concepts]).to be_empty

          vote = ballot(view)
          output = view.reviewed(result: { success: true, data: vote.transform_keys(&:to_s) })
          expect(output[:concepts]).to contain_exactly(
            include(scope: 'project', deliverable_requirement: { format: 'checklist', criteria: criteria },
                    evidence_requirement: { scope: 'item', display: 'verbatim', source: 'dock.md and cargo.md', references: documents[:references] },
                    review_requirement: review.except(:evidence))
          )
          expect(output.inspect).not_to include(display, statement, 'criterion_role', 'criterion_candidate')
          expect(output[:preferences]).to be_empty
          expect(view.reviewed(result: vote.merge(criterion_role: 'product')).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq(conditions)
          expect(entry.dig(:deliverable_requirement, 0, :criteria)).to eq(conditions)
        end

        it 'withholds the work when support, criterion role or quotation coverage fails' do
          view = check_request(entry)
          vote = ballot(view)
          [vote.except(:criterion_role), vote.except(:coverage), vote.merge('criterion_role' => 'product'),
           vote.merge(checks: [vote[:checks].first.merge(supported: false)]), ballot(check_request(entry)),
           *%w[each_item whole_work none].map { |coverage| vote.merge(coverage:) },
           *[nil, true, 'unclear', 'omit'].map { |role| vote.merge(criterion_role: role) }].each do |unsupported|
            expect(view.reviewed(result: unsupported)[:concepts]).to be_empty
          end
        end

        it 'uses the exact ordered labels and a single clause in either order or language' do
          [
            ['Utilise quai.md et colis.md et montre un passage exact pour chaque étape.', 'montre un passage exact pour chaque étape',
             'quai.md et colis.md', %w[quai.md colis.md]],
            ['Cita un pasaje en cada paso de guía.md y salida.md.', 'Cita un pasaje en cada paso', 'guía.md y salida.md', %w[guía.md salida.md]],
            ['資料は 倉庫.md、荷物.md から各項目に原文を添える。', '各項目に原文を添える', '倉庫.md、荷物.md', %w[倉庫.md 荷物.md]]
          ].each do |sentence, snippet, source_label, files|
            proposed = product.merge(evidence_requirement: marked.merge(evidence: snippet, references: files))
            [instructions, sentence, challenge].permutation.each do |order|
              view = inspect_work(proposed, content: order.join(' '), quoted_checklists: true)
              input = view.review_request.fetch(:input)
              expect(input.dig(:candidates, 0, :evidence_by_requirement, :evidence_requirement)).to eq(sentence)
              expect(input).not_to have_key(:criterion_candidate)
              proof = { coverage: 'quoted_each_item', checks: [{ ref: input[:coverage_ref], supported: true }] }
              result = view.reviewed(result: proof)
              expect(result.dig(:concepts, 0, :evidence_requirement)).to eq(source: source_label, references: files, scope: 'item', display: 'verbatim')
              expect(result.dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq(criteria)
            end
          end
        end

        it 'refuses to splice, reassign, negate or invent document evidence' do
          invalid = ['. ', '; ', ' — ', "\n", "\r", "\u2028", '。', '؟ ', '۔ '].map { |separator| "Use dock.md and cargo.md#{separator}#{span}." }
          invalid.push("Do not use dock.md and cargo.md and #{span}.", "Use dock.md and cargo.md, then #{span}?",
                       "Use dock.md and private/cargo.md to #{span}.", "Use dock.md and cargo.md, then re#{span}.",
                       "#{statement} Again #{span}.", "#{statement} Another text mentions cargo.md.", "Use cargo.md and dock.md to #{span}.")
          invalid.each do |sentence|
            view = inspect_work(entry, content: [instructions, sentence, challenge].join(' '), quoted_checklists: true)
            expect(view.review_request).to be_nil, sentence
            expect(view.reviewed[:concepts]).to be_empty
          end
          proof = entry.fetch(:evidence_requirement)
          [proof.merge(evidence: 'cargo.md, then show an exact passage'), proof.merge(references: ['dock.md']),
           proof.merge(references: %w[dock.md absent.md]), proof.merge(references: proof[:references].reverse),
           proof.merge(coverage: 'whole_work'), proof.merge(coverage: 'each_item')].each do |other|
            expect(check_request(entry.merge(evidence_requirement: other)).review_request).to be_nil
          end
          expect(inspect_work(entry, content: message).review_request).to be_nil
        end

        it 'keeps a separate condition inside the restored clause in its original position' do
          extra = 'include the delivery zone'
          words = message.sub(span, "#{extra} and #{span}")
          work = condition.merge(criteria: [criteria.first, display, extra, criteria.last])
          view = inspect_work(entry.merge(deliverable_requirement: [work]), content: words, quoted_checklists: true)
          expect(view.review_request.dig(:input, :criterion_candidate)).to eq(display)
          proof = ballot(view)
          expected = [criteria.first, extra, criteria.last]
          expect(view.reviewed(result: proof).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq(expected)

          work = condition.merge(criteria: expected)
          view = inspect_work(entry.merge(deliverable_requirement: [work]), content: words, quoted_checklists: true)
          expect(view.review_request[:input]).not_to have_key(:criterion_candidate)
          expect(view.reviewed(result: ballot(view))[:concepts]).to be_empty
          expect(view.reviewed(result: ballot(view).except(:criterion_role)).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq(expected)
        end

        it 'never uses a single role to remove one of two conditions in the original citation quote' do
          detail = 'include the delivery zone'
          citation = "#{detail} and #{span}"
          work = condition.merge(criteria: [detail, display])
          offered = entry.merge(evidence_requirement: marked.merge(evidence: citation), deliverable_requirement: [work])
          view = inspect_work(offered, content: message.sub(span, citation), quoted_checklists: true)
          review_request = view.review_request
          expect(review_request[:input]).not_to have_key(:criterion_candidate)
          expect(review_request.dig(:schema, :required)).to match_array(%w[checks coverage])
          expect(view.reviewed(result: ballot(view))[:concepts]).to be_empty
          proof = ballot(view).except(:criterion_role)
          expect(view.reviewed(result: proof).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq([detail, display])
        end

        it 'binds the role to the original criterion even if a local caller edits its copy' do
          view = check_request(entry)
          vote = ballot(view)
          input = view.review_request.fetch(:input)
          input[:criterion_candidate].replace(criteria.first)
          input.dig(:candidates, 0, :proposal, :deliverable_requirement, :criteria).clear
          expect(view.reviewed(result: vote).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq(criteria)
          expect(view.review_request.dig(:input, :criterion_candidate)).to eq(display)
        end

        it 'withholds oversized clauses and ambiguous assignments without accepting a shortened alternative' do
          long = message.sub('Use dock.md', "#{'Manual ' * 120}Use dock.md")
          expect(inspect_work(entry, content: long, quoted_checklists: true).review_request).to be_nil
          view = described_class.new(content: message, quoted_checklists: true)
          expect(view.interpret(result: proposal.merge(concepts: [entry, entry]))[:concepts]).to be_empty
          expect(view.review_request).to be_nil
          expect(view.reviewed[:concepts]).to be_empty
          expect(check_request(entry.merge(review_criterion: display)).review_request).to be_nil
        end

        it 'keeps literal limits and rejects an unsupported criterion instead of dropping it' do
          limited = "at least 2 lines and #{display}"
          words = message.sub(display, limited)
          proposed = entry.merge(evidence_requirement:    marked.merge(evidence: "show #{limited}"),
                                 deliverable_requirement: [condition.merge(criteria: [limited])])
          view = inspect_work(proposed, content: words, quoted_checklists: true)
          expect(view.review_request[:input]).not_to have_key(:criterion_candidate)
          expect(view.reviewed(result: ballot(view))[:concepts]).to be_empty
          proof = ballot(view).except(:criterion_role)
          expect(view.reviewed(result: proof).dig(:concepts, 0, :deliverable_requirement, :criteria)).to eq([limited])
          invented = entry.merge(deliverable_requirement: [condition.merge(criteria: conditions + ['Unstated deadline'])])
          expect(check_request(invented).review_request).to be_nil
        end
      end

      it 'requires the same supported quotation decision on one complete product' do
        view = check_request
        ballot = view.review_request
        ref = ballot.dig(:input, :coverage_ref)
        expect(ballot.dig(:schema, :properties, :coverage, :enum)).to include('quoted_each_item')
        expect(ballot.dig(:input, :candidates, 0, :evidence_by_requirement, :evidence_requirement)).to eq(statement)
        expect(view.reviewed[:concepts]).to be_empty
        accepted = { checks: [{ ref: ref, supported: true }], coverage: 'quoted_each_item' }
        approved = view.reviewed(result: accepted)
        expect(approved[:concepts]).to contain_exactly(
          include(kind: 'need', scope: 'standing', evidence_requirement: { source: 'dock.md or cargo.md', references: documents[:references],
                                                                          scope: 'item', display: 'verbatim' },
                  review_requirement: review.except(:evidence), deliverable_requirement: condition.except(:evidence))
        )
        expect(approved.inspect).not_to include(statement, 'quoted_each_item')
        expect(approved[:preferences]).to be_empty
        other = check_request
        other.review_request
        expect(other.reviewed(result: accepted)[:concepts]).to be_empty
        [accepted.except(:coverage), accepted.merge(checks: [{ ref: ref, supported: false }]),
         *%w[each_item whole_work none unsupported].map { |choice| accepted.merge(coverage: choice) }].each do |denied|
          expect(view.reviewed(result: denied)[:concepts]).to be_empty
        end
      end

      it 'withholds a bare duplicate even when the first product is invalid and screens separate work independently' do
        bare = claim.except(:deliverable_requirement).merge(topic: 'shipment dispatch')
        separate = bare.merge(topic: 'catalogue', value: 'Weekly catalogue of garden seedlings',
                              evidence: 'I need a garden catalogue of every seedling each week.')
        [product, product.merge(deliverable_requirement: [])].each do |marked_work|
          [marked_work, bare].permutation.each do |pair|
            view = described_class.new(content: "#{message} #{separate[:evidence]}", quoted_checklists: true)
            view.interpret(result: proposal.merge(concepts: pair + [separate]))
            ballot = view.review_request.fetch(:input)
            items = ballot.fetch(:candidates)
            expect(items.map { |row| row.dig(:proposal, :topic) }).not_to include(bare[:topic])
            expect(view.reviewed[:concepts]).to be_empty
            verdict = { checks: items.map { |row| { ref: row[:ref], supported: row[:purpose] == 'independent_work' } } }
            verdict[:coverage] = 'quoted_each_item' if ballot[:coverage_ref]
            expect(view.reviewed(result: verdict)[:concepts]).to contain_exactly(include(topic: separate[:topic]))
          end
        end
      end

      it 'keeps legacy requests and unsupported or one-sided changes out of display mode' do
        [inspect_work(product, content: message), inspect_work(product, content: message, quoted_checklists: 'true'),
         check_request(product.merge(scope: 'turn')), check_request(product.merge(scope: 'project')),
         check_request(product.merge(source: 'inferred')), check_request(product.merge(confidence: 0.2)),
         check_request(product.merge(action: 'correct', ref: 'p1'), prior: [record]),
         check_request(product.merge(evidence_requirement: marked.merge(references: ['cargo.md']))),
         check_request(product.merge(evidence_requirement: marked.merge(evidence: 'A different request.'))),
         check_request(product.merge(evidence_requirement: documents.merge(display: 'verbatim'))),
         check_request(product.merge(deliverable_requirement: [])),
         check_request(product.merge(deliverable_requirement: [condition.merge(format: 'draft')]))].each do |view|
          expect(view.review_request).to be_nil
          expect(view.reviewed[:concepts]).to be_empty
        end
        [reader, check_request(entry.merge(evidence_requirement: marked.merge(coverage: 'each_item')))].each do |view|
          input = view.review_request.fetch(:input)
          injected = { coverage: 'quoted_each_item', checks: [{ ref: input.fetch(:coverage_ref), supported: true }] }
          expect(view.reviewed(result: injected)[:concepts]).to be_empty
          regular = view.reviewed(result: injected.merge(coverage: 'each_item'))
          expect(regular.fetch(:concepts).first.fetch(:evidence_requirement)).not_to have_key(:display)
        end
      end
    end

    it 'binds one coverage choice to one complete product on the same ballot' do
      request = reader.review_request
      work = request.dig(:input, :candidates, 0)
      expect(request[:input][:coverage_ref]).to eq(work[:ref])
      expect(request[:schema][:required]).to match_array(%w[checks coverage])
      expect(request.dig(:schema, :properties, :coverage, :enum)).to match_array(%w[whole_work each_item none])
      expect(work[:evidence]).to eq(task)
      expect(work[:evidence_by_requirement]).to eq(deliverable_requirement: instructions, evidence_requirement: source, review_requirement: challenge)
      expect(work.dig(:proposal, :evidence_requirement, :scope)).to eq('item')
      accepted = { checks: [{ ref: work[:ref], supported: true }] }
      { 'whole_work' => 'work', 'each_item' => 'item' }.each do |coverage, scope|
        result = reader.reviewed(result: accepted.merge(coverage: coverage))
        expect(result[:concepts]).to contain_exactly(include(evidence_requirement:    documents.except(:evidence).merge(scope: scope),
                                                             review_requirement:      review.except(:evidence),
                                                             deliverable_requirement: condition.except(:evidence)))
        expect(result.inspect).not_to include('evidence_by_requirement', source, challenge, instructions)
      end
      expect(reader.review_request.dig(:input, :candidates, 0, :proposal, :evidence_requirement, :scope)).to eq('item')
      [accepted, accepted.merge(coverage: 'none'), accepted.merge(coverage: 'work'),
       accepted.merge(coverage: 'whole_work', 'coverage' => 'each_item'),
       accepted.merge(coverage: 'whole_work', checks: [{ ref: work[:ref], supported: false }])].each do |votes|
        expect(reader.reviewed(result: votes)[:concepts]).to be_empty
      end
    end

    it 'keeps distinct quotes on identical source lists and cannot reassign one coverage decision across products' do
      second = 'I need a reusable orchard checklist for seasonal fruit receipts.'
      other = 'Cite dock.md and cargo.md in the orchard plan.'
      shipment = entry.except(:review_requirement)
      orchard = shipment.merge(topic: 'orchard', value: 'Orchard checks for seasonal fruit receipts', evidence: second,
                               deliverable_requirement: condition.merge(evidence: second, criteria: []),
                               evidence_requirement: citations.merge(evidence: other))
      view = described_class.new(content: [instructions, source, second, other].join(' '))
      view.interpret(result: proposal.merge(concepts: [shipment, orchard]))
      request = view.review_request
      rows = request.dig(:input, :candidates)
      expect(rows.map { |row| row.dig(:evidence_by_requirement, :evidence_requirement) }).to eq([source, other])
      expect(request[:input]).not_to have_key(:coverage_ref)
      expect(request[:schema][:required]).to eq(['checks'])
      votes = rows.map { |row| { ref: row[:ref], supported: true } }
      expect(view.reviewed(result: { checks: votes, coverage: 'whole_work' })[:concepts]).to be_empty
    end

    it 'can keep a reviewed current check when the entire lasting request is refused' do
      question = 'What shows the shipment arrived?'
      diagnostic = 'Does the shipment have a signed receipt?'
      direction = { check: diagnostic, evidence: question, countercheck: '', ref: '' }
      view = described_class.new(content: "#{text} #{question}")
      view.interpret(result: proposal.merge(concepts: [entry], direction: direction))
      request = view.review_request
      rows = request.dig(:input, :candidates)
      expect(rows.map { |row| row[:group] }).to eq(%w[concepts direction])
      expect(request[:input][:coverage_ref]).to eq(rows.first[:ref])
      checks = rows.map { |row| { ref: row[:ref], supported: row[:group] == 'direction' } }
      approved = view.reviewed(result: { coverage: 'none', checks: checks.reverse })
      expect(approved).to include(concepts: [], direction: include(check: diagnostic))
      denied = view.reviewed(result: { coverage: 'whole_work', checks: checks.map { |row| row.merge(supported: false) } })
      expect(denied[:concepts]).to be_empty
      expect(denied).not_to have_key(:direction)
    end
  end

  it 'reviews a short current question against the one separately quoted product in the original language' do
    [
      [task, claim[:value], claim[:topic], 'What now?', 'Does each dispatch have a receipt?'],
      ['Necesito una lista de verificación para confirmar la recepción de cada envío de paquetes.', 'Comprobación de paquetes enviados',
       'envíos', '¿Y ahora?', '¿Hay constancia de recepción del envío?'],
      ['أحتاج إلى قائمة شاملة للتحقق من استلام الشحنة في كل مرة.', 'متابعة استلام الشحنة بدقة',
       'استلام الشحنة', 'ما أول فحص؟', 'هل توجد إيصالات استلام الشحنة؟']
    ].each do |quote, value, topic, ask, check|
      entry = claim.merge(value: value, topic: topic, evidence: quote, deliverable_requirement: condition.merge(evidence: quote, criteria: []))
      view = described_class.new(content: "#{quote} #{ask}")
      direction = { check: check, evidence: ask, countercheck: '', ref: '' }
      view.interpret(result: proposal.merge(concepts: [entry], direction: direction))
      rows = view.review_request.dig(:input, :candidates)
      expect(rows.map { |row| row[:group] }).to eq(%w[concepts direction])
      expect(rows.last).to include(evidence: ask, subject_evidence: quote, proposal: { check: check })
      expect(view.reviewed).not_to have_key(:direction)
      checks = rows.map { |row| { ref: row[:ref], supported: row[:group] == 'direction' } }
      result = view.reviewed(result: { checks: checks })
      expect(result).to include(concepts: [], direction: { check: check, countercheck: nil, ref: nil })
      expect(result.inspect).not_to include(quote, ask)
      expect(decision(view, approved: false)).not_to have_key(:direction)
    end
  end

  it 'rejects unsupported short checks, unverified subjects and ambiguous assignments' do
    ask = 'What now?'
    test = 'Does each dispatch have a receipt?'
    subject = claim.merge(deliverable_requirement: condition.merge(evidence: task, criteria: []))
    second = 'I need a recurring checklist for comparing seasonal prices.'
    alternate = claim.merge(topic: 'seasonal', value: 'Seasonal price comparison', evidence: second,
                            deliverable_requirement: condition.merge(evidence: second, criteria: []))
    [[test, [subject, alternate]], [test, []], [test, [subject.merge(confidence: 0)]],
     ['Show the invitation date', [subject]], ['Send each dispatch receipt now', [subject]],
     ['Does each dispatch have 23 receipts?', [subject]], ['Did the third party sign the contract?', [subject]]].each do |check, entries|
      view = described_class.new(content: "#{task} #{second} #{ask}")
      direction = { check: check, evidence: ask, countercheck: '', ref: '' }
      view.interpret(result: proposal.merge(concepts: entries, direction: direction))
      expect(decision(view)).not_to have_key(:direction), check
    end
  end

  it 'keeps an exact product amendment attached to the named prior and requires its own vote' do
    change = 'For the shipment dispatch I now need a reusable comparison of the missing receipts.'
    condition = { format: 'comparison', criteria: [], evidence: change }
    revision = claim.merge(action: 'correct', ref: 'p1', topic: '', value: '', evidence: change, deliverable_requirement: condition)
    reader = inspect_work(revision, content: change, prior: [record])
    expect(reader.review_request.dig(:input, :candidates)).to contain_exactly(include(prior: record.except(:source, :id)))
    expect(decision(reader)[:concepts]).to contain_exactly(include(action: 'correct', ref: record[:id], value: record[:value],
                                                                   deliverable_requirement: condition.except(:evidence)))
    [record.merge(held: true), record.merge(source: 'inferred'), record.merge(topic: 'gardening', value: 'Seed inventory')].each do |prior|
      expect(inspect_work(revision, content: change, prior: [prior]).review_request).to be_nil
    end
  end

  it 'resolves a direct statement about the same recently requested product before dispatch' do
    active = record.merge(topic: 'rehearsal', value: 'Audience arrival checklist for each rehearsal', same_thread: true)
    first = 'Have Plexus independently challenge the claim that the rehearsal checklist guarantees safe audience arrival.'
    second = 'Make the rehearsal work a checklist. State what counts as a clear stage. Describe the exit sign test.'
    [first, second, "#{first} #{second}"].each do |content|
      expect(described_class.new(content:, prior: [active]).requires_current_reply?).to be(true), content
    end
    ['Is there a rehearsal this week?', 'Which days do we reserve the hall?', 'I have a rehearsal today.',
     'Where is the rehearsal checklist?', 'Please make a checklist for the garden.'].each do |content|
      expect(described_class.new(content:, prior: [active]).requires_current_reply?).to be(false), content
    end
    [active.merge(same_thread: false), active.merge(source: 'inferred'), active.merge(held: true)].each do |row|
      expect(described_class.new(content: second, prior: [row]).requires_current_reply?).to be(false)
    end
    requirement = { kind: 'independent_challenge', claim: 'the rehearsal checklist guarantees safe audience arrival', evidence: first }
    delivery = { format: 'checklist', criteria: ['State what counts as a clear stage.', 'Describe the exit sign test.'], evidence: second }
    revision = claim.merge(action: 'correct', ref: 'p1', topic: '', value: '', evidence: first,
                           review_requirement: requirement, deliverable_requirement: delivery)
    reader = inspect_work(revision, content: "#{first} #{second}", prior: [active])
    expect(decision(reader)[:concepts]).to contain_exactly(include(topic: 'rehearsal', ref: active[:id],
                                                                   deliverable_requirement: delivery.except(:evidence)))
  end

  it 'retains a reviewed product in another language, with only explicitly stated criteria' do
    evidence = 'Necesito una lista de verificación para cada envío de paquetes.'
    part = 'Cantidad de paquetes'
    condition = { format: 'checklist', criteria: [part], evidence: evidence }
    data = claim.merge(topic: 'envíos', value: 'Comprobación de paquetes enviados', evidence: evidence, deliverable_requirement: condition)
    expect(decision(inspect_work(data, content: "#{evidence} Incluye Cantidad de paquetes."))[:concepts])
      .to contain_exactly(include(deliverable_requirement: condition.except(:evidence)))
    without_criterion = inspect_work(data, content: evidence, previous_response: part)
    expect(decision(without_criterion)[:concepts]).to contain_exactly(include(deliverable_requirement: { format: 'checklist', criteria: [] }))
  end

  it 'reviews only literal current conditions and never offers an invented restriction' do
    partial = condition.merge(criteria: [criteria.first, 'A fabricated deadline', 'timestamped'])
    view = inspect_work(claim.merge(deliverable_requirement: partial))
    rows = view.review_request.dig(:input, :candidates)
    expect(rows.first.dig(:proposal, :deliverable_requirement, :criteria)).to eq([criteria.first])
    expect(rows.inspect).not_to include('A fabricated deadline', 'timestamped')
    expect(decision(view, approved: false)[:concepts]).to be_empty
    expect(decision(view)[:concepts]).to contain_exactly(include(deliverable_requirement: { format: 'checklist', criteria: [criteria.first] }))
  end

  it 'rejects temporary, repeated and malformed conditions without accepting unrestricted work' do
    bad = [
      condition.merge(criteria: [criteria.first, criteria.first]), condition.merge(criteria: [' Receipt timestamp']),
      condition.merge(criteria: [1]), condition.merge(format: 'message'), condition.merge(method: 'perform'),
      condition.merge(evidence: 'a stitched quotation'), empty.merge(criteria: criteria), empty.merge(evidence: task)
    ]
    invalid = bad.map { |candidate| claim.merge(deliverable_requirement: candidate) }
    invalid.push(claim.merge(scope: 'turn'), claim.merge(kind: 'opportunity'), claim.merge(source: 'inferred'),
                 claim.merge(kind: 'preference'), claim.merge(confidence: 0.4))
    invalid.each do |entry|
      view = inspect_work(entry)
      expect(view.review_request).to be_nil
      expect(view.reviewed[:concepts]).to be_empty
    end
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: { max_items: 1 } } } }) do
      expect(inspect_work.reviewed[:concepts]).to be_empty
      expect(inspect_work.review_request).to be_nil
    end
    spaced = 'Receipt  timestamp'
    duplicate = condition.merge(criteria: [criteria.last, spaced])
    view = inspect_work(claim.merge(deliverable_requirement: duplicate), content: "#{text} #{spaced}.")
    expect(view.review_request).to be_nil
    expect(view.reviewed[:concepts]).to be_empty
    unrelated = 'Prepare a family vacation comparison.'
    wrong = condition.merge(format: 'comparison', criteria: [], evidence: unrelated)
    expect(inspect_work(claim.merge(deliverable_requirement: wrong), content: "#{text} #{unrelated}").review_request).to be_nil
  end

  context 'when a separately quoted product identifies the subject of a challenge' do
    let(:request_text) { 'For every shift I need a checklist for missing parcel receipts.' }
    let(:citation) { 'Use dock.md and cargo.md to support each item.' }
    let(:assessment) { 'Independently challenge the claim that a parcel scan proves delivery.' }
    let(:subject_text) { 'a parcel scan proves delivery' }
    let(:words) { [request_text, citation, assessment].join(' ') }
    let(:sources) { { coverage: 'whole_work', source_phrase: '', references: documents[:references], evidence: citation } }
    let(:fresh) do
      claim.merge(topic: 'missing parcel receipts', value: 'Shift checklist for missing receipts', evidence: request_text,
                  evidence_requirement: sources, review_requirement: review.merge(claim: subject_text, evidence: assessment),
                  deliverable_requirement: [condition.merge(criteria: [], evidence: request_text)])
    end

    it 'requires one vote on the complete current work and its source coverage' do
      view = inspect_work(fresh, content: words, project_context: true)
      ballot = view.review_request
      candidate = ballot.dig(:input, :candidates).fetch(0)
      expect(ballot.dig(:input, :coverage_ref)).to eq(candidate[:ref])
      expect(candidate).to include(purpose: 'deliverable', evidence_by_requirement: {
                                     deliverable_requirement: request_text, evidence_requirement: citation, review_requirement: assessment
                                   })
      expect(ballot.inspect).not_to include('review_coverage')
      expect(view.reviewed[:concepts]).to be_empty
      yes = [{ ref: candidate[:ref], supported: true }]
      no = [{ ref: candidate[:ref], supported: false }]
      [{ checks: yes }, { checks: no, coverage: 'each_item' }, { checks: yes, coverage: 'none' }].each do |result|
        expect(view.reviewed(result: result)[:concepts]).to be_empty
      end
      result = view.reviewed(result: { checks: yes, coverage: 'each_item' })
      expect(result[:concepts]).to contain_exactly(include(scope: 'project', value: fresh[:value], review_requirement: include(claim: subject_text),
                                                           evidence_requirement: include(scope: 'item', references: documents[:references]),
                                                           deliverable_requirement: { format: 'checklist', criteria: [] }))
      expect(result.inspect).not_to include('review_coverage')
      expect(result[:preferences]).to be_empty
    end

    it 'keeps the old whole-work ballot and never converts an unbound project into a standing need' do
      legacy = fresh.merge(scope: 'project', evidence_requirement: documents.merge(evidence: citation))
      scoped = inspect_work(legacy, content: words, project_context: true)
      expect(scoped.review_request[:input]).not_to have_key(:coverage_ref)
      expect(decision(scoped)[:concepts]).to contain_exactly(include(scope: 'project', evidence_requirement: include(scope: 'work')))
      unbound = inspect_work(legacy, content: words)
      expect(unbound.request.dig(:input, :project_context)).to be(false)
      expect(unbound.request[:system]).to include('omit project-only', 'source_phrase to ""')
      expect(unbound.review_request).to be_nil
      expect(unbound.reviewed[:concepts]).to be_empty
    end

    it 'withholds duplicate, unrelated, incomplete and stale evidence' do
      [fresh.merge(topic: 'missing receipts'), fresh.merge(deliverable_requirement: []),
       fresh.merge(scope: 'turn'), fresh.merge(source: 'inferred'), fresh.merge(ref: 'p1'),
       fresh.merge(review_coverage: true), fresh.merge(review_requirement: review)].each do |item|
        expect(inspect_work(item, content: words).review_request).to be_nil
      end
      [request_text, assessment].each do |repeated|
        expect(inspect_work(fresh, content: "#{words} #{repeated}").review_request).to be_nil
      end
      other = record.merge(topic: 'gardening', value: 'Plant the garden in spring')
      expect(inspect_work(fresh, content: words, prior: [other]).review_request).to be_nil
      view = described_class.new(content: words)
      view.interpret(result: proposal.merge(concepts: [fresh, fresh]))
      expect(view.review_request).to be_nil
    end
  end

  context 'when one current request produced two corrections' do
    let(:shipment) { record.merge(topic: 'dispatch confirmation', value: 'Verification of exactly one dispatch after a restart for missing shipment receipts') }
    let(:manual) { record.merge(id: 'b' * 64, topic: 'dispatch manual', value: 'Each shipment must cite the dock and cargo dispatch manuals') }
    let(:intro) { 'Prepare a reusable shipment checklist for missing shipment receipts' }
    let(:citation) { 'with citations to the dispatch manual in dock.md and cargo.md' }
    let(:review_text) { 'Get an independent review of the claim that a restart guarantees exactly one dispatch.' }
    let(:content) { "#{intro}, #{citation}. #{review_text}" }
    let(:correction) { claim.except(:deliverable_requirement).merge(action: 'correct', topic: '', value: '', cues: []) }
    let(:source_edit) do
      correction.merge(ref: 'p2', evidence: citation, evidence_requirement: documents.merge(source: '', scope: 'none', evidence: citation))
    end
    let(:review_edit) do
      correction.merge(ref: 'p1', evidence: review_text,
                       review_requirement: review.merge(claim: 'a restart guarantees exactly one dispatch', evidence: review_text))
    end

    private

    def split_work(prior: [shipment, manual], changes: [source_edit, review_edit], human: content)
      view = described_class.new(content: human, prior: prior)
      view.interpret(result: proposal.merge(concepts: changes, relevant_ids: %w[p1 p2], topic: 'shipment checklist'))
      view
    end

    it 'resolves a scoped source amendment before dispatch even on a new thread without scheduling unrelated mentions' do
      expect(split_work.requires_current_reply?).to be(true)
      [split_work(prior: [shipment]), split_work(prior: [shipment, manual.merge(held: true)]),
       split_work(prior: [shipment, manual.merge(source: 'inferred')]),
       split_work(human: 'I saw dock.md and cargo.md yesterday.'),
       split_work(human: content.sub('dock.md', 'private/dock.md')),
       split_work(human: content.sub('dock.md', 'unrelated.md'))].each do |view|
        expect(view.requires_current_reply?).to be(false)
      end
    end

    it 'binds all conditions only to the reviewed prior when both constituent votes agree' do
      [source_edit, review_edit].permutation.each do |items|
        view = split_work(changes: items)
        rows = view.review_request.dig(:input, :candidates)
        expect(rows.map { |row| row[:purpose] }).to match_array(%w[source_scope independent_challenge joint_work])
        joint = rows.last
        expect(joint).to include(prior: shipment.except(:id, :source), evidence: "#{intro}, #{citation}")
        expect(joint[:evidence_by_requirement]).to eq(deliverable_requirement: "#{intro}, #{citation}", evidence_requirement: citation,
                                                      review_requirement: review_text)
        expect(joint[:member_refs]).to match_array(rows.take(2).map { |row| row[:ref] })
        expect(rows.find { |row| row[:purpose] == 'source_scope' }[:prior]).to eq(manual.except(:id, :source))
        expect(joint.inspect).not_to include(shipment[:id], manual[:id])
        votes = rows.map { |row| { ref: row[:ref], supported: true } }
        expect(view.reviewed(result: { checks: votes.reverse })[:concepts])
          .to contain_exactly(include(ref: shipment[:id], topic: shipment[:topic], value: shipment[:value],
                                      deliverable_requirement: { format: 'checklist', criteria: [] },
                                      evidence_requirement: documents.except(:evidence),
                                      review_requirement: review_edit[:review_requirement].except(:evidence)))
        votes.each do |row|
          partial = votes.map { |vote| row == vote ? vote.merge(supported: false) : vote }
          expect(view.reviewed(result: { checks: partial })[:concepts]).to be_empty
        end
        expect(view.reviewed(result: { checks: votes.take(2) })[:concepts]).to be_empty
      end
    end

    it 'never redirects a challenge to an unrelated or unavailable prior' do
      other = shipment.merge(topic: 'garden planning', value: 'The garden needs seeds before planting')
      [other, shipment.merge(held: true), shipment.merge(scope: 'project')].each do |row|
        view = split_work(prior: [row, manual])
        conditions = decision(view)[:concepts]
        expect(conditions).not_to include(include(deliverable_requirement: anything))
        expect(conditions).not_to include(include(review_requirement: anything))
      end
    end

    it 'cannot create partial work when two earlier needs cover the same assignment' do
      duplicate = shipment.merge(id: 'c' * 64, topic: 'warehouse contingency')
      view = split_work(prior: [shipment, manual, duplicate])
      rows = view.review_request.dig(:input, :candidates)
      expect(rows.map { |row| row[:purpose] }).to match_array(%w[source_scope independent_challenge])
      expect(decision(view)[:concepts]).to be_empty
    end

    it 'uses the full document set to disambiguate a cited prior without trusting a shared filename prefix' do
      first = manual.merge(topic: 'safety manuals', value: 'Specific rules in the dock and cargo shipment safety manuals')
      several = record.merge(id: 'd' * 64, topic: 'orchard checklist', value: 'Inspect a cargo receipt before harvest')
      quote = 'with citations to orchard-dock-safety.md and orchard-cargo.md'
      documents = { scope: 'none', source: '', references: %w[orchard-dock-safety.md orchard-cargo.md], evidence: quote }
      source = source_edit.merge(evidence: quote, evidence_requirement: documents)
      body = "#{intro}, #{quote}. #{review_text}"
      view = split_work(prior: [shipment, first, several], changes: [source, review_edit], human: body)
      votes = view.review_request.dig(:input, :candidates)
      expect(votes.map { |item| item[:purpose] }).to match_array(%w[source_scope independent_challenge joint_work])
      expect(votes.find { |item| item[:purpose] == 'source_scope' }[:prior]).to eq(first.except(:id, :source))
      wrong = split_work(prior: [shipment, several, first], changes: [source, review_edit], human: body)
      expect(decision(wrong)[:concepts]).not_to include(include(evidence_requirement: anything))
    end

    it 'reviews a complete current request with a blank scope and a uniquely supported challenge' do
      citation = 'with a citation from dock.md and cargo.md'
      paragraph = "#{intro}, #{citation}"
      requirement = documents.merge(source: '', scope: 'none', evidence: citation)
      product = { format: 'checklist', criteria: ['missing shipment receipts', 'citation to dock.md'], evidence: intro }
      proposed = claim.merge(value: 'Reusable checklist for missing shipment receipts', evidence: paragraph,
                             evidence_requirement: requirement, review_requirement: review_edit[:review_requirement],
                             deliverable_requirement: product)
      text = "#{paragraph}. #{review_text}"
      view = inspect_work(proposed, content: text, prior: [shipment, manual])
      expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(purpose: 'deliverable'))
      expect(decision(view)[:concepts]).to contain_exactly(include(ref: nil, action: 'assert',
                                                                   deliverable_requirement: { format: 'checklist', criteria: ['missing shipment receipts'] },
                                                                   evidence_requirement: documents.except(:evidence),
                                                                   review_requirement: review_edit[:review_requirement].except(:evidence)))
      expect(inspect_work(proposed, content: text, prior: [manual]).review_request).to be_nil
      expect(inspect_work(proposed, content: text, prior: [shipment.merge(held: true)]).review_request).to be_nil
    end
  end

  it 'allows a contradictory source-only correction to reach review with its authenticated target intact' do
    quote = 'with a citation to each of these shipment sources: dock.md and cargo.md'
    narrowed = documents.merge(source: '', scope: 'none', evidence: quote)
    edit = claim.except(:deliverable_requirement).merge(action: 'correct', ref: 'p1', topic: '', value: '', evidence: quote,
                                                        evidence_requirement: narrowed)
    body = "Prepare the shipment checklist #{quote}."
    view = inspect_work(edit, content: body, prior: [record])
    expect(view.review_request.dig(:input, :candidates)).to contain_exactly(include(group: 'concepts', purpose: 'source_scope',
                                                                                    prior: record.except(:id, :source), evidence: quote))
    expect(decision(view, approved: false)[:concepts]).to be_empty
    expect(decision(view)[:concepts]).to contain_exactly(include(action: 'correct', ref: record[:id], value: record[:value],
                                                                 evidence_requirement: documents.except(:evidence)))
    [record.merge(held: true), record.merge(source: 'inferred'), record.merge(topic: 'gardening', value: 'Seed inventory')].each do |prior|
      expect(inspect_work(edit, content: body, prior: [prior]).review_request).to be_nil
    end
    expect(inspect_work(edit.merge(evidence: 'shipment checklist'), content: body, prior: [record]).review_request).to be_nil
  end

  it 'reviews the actual product proposed on an earlier qualified need without turning it into a preference' do
    statement = 'Prepare a reusable shipment checklist for each dispatch, with a citation to each shipment source: dock.md and cargo.md.'
    proof = 'citation to each shipment source: dock.md and cargo.md'
    documented = documents.merge(source: 'dock.md; cargo.md', scope: 'none', evidence: proof)
    legacy = claim.except(:deliverable_requirement).merge(evidence_requirement: documented, evidence: statement,
                                                          approach: 'checklist', review_requirement: review)
    reader = inspect_work(legacy, content: "#{statement} #{challenge}")
    expect(reader.review_request.dig(:input, :candidates)).to contain_exactly(include(purpose: 'deliverable'))
    expect(decision(reader, approved: false)[:concepts]).to be_empty
    accepted = decision(reader)
    expect(accepted[:concepts]).to contain_exactly(include(deliverable_requirement: { format: 'checklist', criteria: [] },
                                                           evidence_requirement: documents.except(:evidence), review_requirement: review.except(:evidence)))
    expect(accepted[:preferences]).to be_empty
    expect(accepted[:concepts].first).not_to have_key(:approach)
  end

  it 'uses the same whole sentence to review a product and adjacent literal citations on one prior' do
    task = 'Prepare a reusable checklist for missing delivery receipts'
    source = 'with a citation to each source, orchard-dock-safety.md and orchard-cargo.md'
    prior = record.merge(topic: 'safety standards', value: 'Each checklist item identifies the rule in the dock and cargo safety manuals')
    peer = record.merge(id: 'other', topic: 'orchard planning', value: 'Check cargo receipts before the harvest')
    citations = { source_phrase: '', coverage: 'whole_work', references: %w[orchard-dock-safety.md orchard-cargo.md], evidence: source }
    product = { format: 'checklist', evidence: task, criteria: [source] }
    amendment = claim.merge(ref: 'p1', action: 'correct', topic: '', value: '', evidence: source,
                            deliverable_requirement: product, evidence_requirement: citations)
    current = "#{task}, #{source}."
    reader = inspect_work(amendment, content: current, prior: [prior, peer])
    expect(reader.review_request.dig(:input, :candidates)).to contain_exactly(include(purpose: 'deliverable', prior: prior.except(:id, :source)))
    expect(decision(reader, approved: false)[:concepts]).to be_empty
    result = decision(reader).fetch(:concepts).fetch(0)
    expect(result).to include(action: 'correct', ref: prior[:id], deliverable_requirement: product.except(:evidence))
    expect(result[:evidence_requirement]).to include(references: citations[:references], scope: 'work')
    expect(result).not_to have_key(:review_requirement)
    expect(inspect_work(amendment, content: current, prior: [peer, prior]).review_request).to be_nil
    expect(inspect_work(amendment, content: "#{task}. Another document #{source}.", prior: [prior, peer]).review_request).to be_nil
  end
end
