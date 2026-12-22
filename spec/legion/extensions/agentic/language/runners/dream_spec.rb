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
                                            inputs: { operation_id: { type: :string, required: true } })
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
