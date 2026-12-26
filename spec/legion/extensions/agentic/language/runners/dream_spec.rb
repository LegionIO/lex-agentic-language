# frozen_string_literal: true

require 'legion/extensions/agentic/language/runners/dream'

RSpec.describe Legion::Extensions::Agentic::Language::Runners::Dream do
  let(:language) { Legion::Extensions::Agentic::Language }
  let(:id) { 'a' * 64 }
  let(:calls) { [] }

  after { language.bind_dream_review!(handler: nil) }

  it 'declares only the local review operation without exposing the binding, a route or a tool' do
    definitions = {}
    dsl = Module.new do
      define_method(:definition) { |name, **metadata| definitions[name] = metadata }
    end
    stub_const('Legion::Extensions::Definitions', dsl)
    runner = stub_const('Legion::Extensions::Agentic::Language::Runners::Dream', Module.new)
    load 'legion/extensions/agentic/language/runners/dream.rb'
    expect(runner.public_instance_methods(false)).to eq([:review])
    expect(runner.methods(false)).to be_empty
    expect(runner.skip_routes).to eq([:review])
    expect(language.remote_invocable?).to be(false)
    expect(language.mcp_tools?).to be(false)
    expect(definitions.keys).to eq([:review])
    expect(definitions[:review]).to include(remote_invocable: false, mcp_exposed: false,
                                            inputs: { operation_id: { type: :string, required: true } },
                                            outputs: { success: { type: :boolean }, status: { type: %i[symbol string] }, reason: { type: :symbol } })
  end

  it 'forwards only a validated opaque operation and the optional task ID and returns only completion' do
    language.bind_dream_review!(handler: lambda do |**args|
      calls << args
      { success: true, status: :reviewed, evidence: ['private'], narration: 'private', task_id: 12 }
    end)
    result = described_class.review(operation_id: id, task_id: 12, identity: 'spoof', handler: 'spoof', evidence: ['untrusted'])
    expect(result).to eq(success: true, status: :reviewed)
    expect(described_class.review(operation_id: 'b' * 64, task_id: nil)).to eq(result)
    expect(calls).to eq([{ operation_id: id, task_id: 12 }, { operation_id: 'b' * 64 }])
  end

  it 'never dispatches malformed identifiers, caller-selected handlers or jobs without a host' do
    expect(described_class.review(operation_id: id, handler: -> { raise })).to eq(success: false, status: :inactive)
    expect { language.bind_dream_review!(handler: 'not callable') }.to raise_error(ArgumentError)
    language.bind_dream_review!(handler: ->(**) { raise 'unexpected callback' })
    [nil, 'text', 'G' * 64, 'a' * 65, "a\n", {}, []].each do |invalid|
      expect(described_class.review(operation_id: invalid)).to eq(success: false, status: :stale)
    end
    expect(described_class.review(operation_id: id, task_id: { raw: 'data' })).to eq(success: false, status: :stale)
  end

  it 'runs the reserved narration once and offers its result only to the local commit callback' do
    narrator = lambda do |**args|
      calls << args
      { success: true, narrative: 'Scoped reflection' }
    end
    commit = lambda do |narration:|
      calls << narration
      { success: true, status: :reviewed, private: 'local' }
    end
    language.bind_dream_review!(handler: lambda do |operation_id:, &review|
      calls << operation_id
      review.call(narrator: narrator, context: { identity: 'owner' }, selection: { proposal: 1 }, commit: commit)
    end)
    result = described_class.review(operation_id: id, identity: 'other', commit: -> { raise }, narrator: -> { raise })
    expect(result).to eq(success: true, status: :reviewed)
    expect(calls).to eq([id, { state: nil, signals: [], prior_results: { proposal: 1 }, identity: 'owner' },
                         { success: true, narrative: 'Scoped reflection' }])
  end

  it 'rejects an old job before committing if the host is rebound during inference' do
    handler = lambda do |operation_id:, &review|
      calls << operation_id
      narrator = lambda do |**|
        language.bind_dream_review!(handler: handler)
        { success: true, narrative: 'Outdated' }
      end
      review.call(narrator: narrator, context: {}, selection: {}, commit: ->(**) { raise 'stale write' })
    end
    language.bind_dream_review!(handler: handler)
    expect(described_class.review(operation_id: id)).to eq(success: false, status: :stale)
    expect(calls).to eq([id])
  end

  it 'discards in-flight completion after shutdown or a fresh binding of the same host' do
    handler = lambda do |operation_id:|
      language.bind_dream_review!(handler: nil)
      language.bind_dream_review!(handler: handler) if operation_id == id
      { success: true, status: :reviewed }
    end
    language.bind_dream_review!(handler: handler.method(:call))
    expect(described_class.review(operation_id: id)).to eq(success: false, status: :stale)
    expect(described_class.review(operation_id: id)).to eq(success: false, status: :stale)
    expect(described_class.review(operation_id: 'b' * 64)).to eq(success: false, status: :stale)
    expect(described_class.review(operation_id: id)).to eq(success: false, status: :inactive)
  end

  it 'keeps a replacement host active when the old host finishes shutting down' do
    old = ->(**) { raise 'detached host' }
    current = ->(**) { { success: true, status: :reviewed } }
    language.bind_dream_review!(handler: old)
    language.bind_dream_review!(handler: current)
    expect(language.unbind_dream_review!(handler: old)).to be(false)
    expect(described_class.review(operation_id: id)).to eq(success: true, status: :reviewed)
    expect(language.unbind_dream_review!(handler: current)).to be(true)
    expect(described_class.review(operation_id: id)).to eq(success: false, status: :inactive)
  end

  context 'when the host tracks a review' do
    let(:task) { { task_id: 42, runner_class: described_class.name, function: 'review' } }

    before do
      stub_const('Legion::Context', Module.new)
      allow(Legion::Context).to receive(:current_task_context).and_return(task)
    end

    def tracked(**outcome)
      language.bind_dream_review!(handler: ->(**) { outcome })
      described_class.review(operation_id: id, task_id: 42)
    end

    it 'keeps tracked receipts as canonical strings and standalone receipts as symbols' do
      expect(tracked(success: false, status: :stale)[:status]).to be_a(String)
      expect(described_class.review(operation_id: id)[:status]).to be_a(Symbol)
    end
    it 'skips obsolete work and a repeated journal without claiming success or exposing its contents' do
      expect(tracked(success: false, status: :stale, details: 'body')).to eq(success: false, status: 'task.skipped', reason: :stale)
      expect(tracked(success: false, status: :skipped, reason: :repeated_dream, narrative: 'body'))
        .to eq(success: false, status: 'task.skipped', reason: :repeated_dream)
      expect(described_class.review(operation_id: id)).to eq(success: false, status: :deferred)
    end

    it 'cancels an inactive host without misclassifying malformed requests' do
      expect(described_class.review(operation_id: id, task_id: 42)).to eq(success: false, status: 'task.cancelled', reason: :inactive)
      expect(described_class.review(operation_id: 'bad', task_id: 42)).to eq(success: false, status: :stale)
      expect(tracked(success: false, status: :inactive)).to eq(success: false, status: 'task.cancelled', reason: :inactive)
    end

    it 'keeps expired, deferred, inconsistent and failed attempts visible' do
      %i[expired deferred failed].each do |status|
        expect(tracked(success: false, status: status)).to eq(success: false, status: status)
      end
      expect(tracked(success: false, status: :skipped, reason: :unknown)).to eq(success: false, status: :failed)
      expect(tracked(success: false, status: :stale, error: :failed_write)).to eq(success: false, status: :failed)
      expect(tracked(success: true, status: :reviewed)).to eq(success: true, status: :reviewed)
      failure = IOError.new('provider timeout')
      language.bind_dream_review!(handler: ->(**) { raise failure })
      expect { described_class.review(operation_id: id, task_id: 42) }.to(raise_error { |error| expect(error).to equal(failure) })
    end

    it 'requires the actual task, runner and function while preserving standalone receipts' do
      language.bind_dream_review!(handler: ->(**) { { success: false, status: :stale } })
      [nil, task.merge(task_id: 88), task.merge(function: 'another'), task.merge(runner_class: 'Another')].each do |wrong|
        allow(Legion::Context).to receive(:current_task_context).and_return(wrong)
        expect(described_class.review(operation_id: id, task_id: 42)).to eq(success: false, status: :stale)
      end
    end
  end

  it 'passes only known failure states and rejects inconsistent or unrecognized receipts' do
    %i[stale inactive deferred expired failed].each do |status|
      language.bind_dream_review!(handler: ->(**) { { success: false, status: status, details: 'private' } })
      expect(described_class.review(operation_id: id)).to eq(success: false, status: status)
    end
    [nil, false, 'data', { success: false, status: :reviewed }, { success: true, status: :reviewed, error: 'private' },
     { success: true, status: :queued }, { success: false, status: 'private' }].each do |outcome|
      language.bind_dream_review!(handler: ->(**) { outcome })
      expect(described_class.review(operation_id: id)).to eq(success: false, status: :failed)
    end
  end
end
