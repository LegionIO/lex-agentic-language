# frozen_string_literal: true

require 'timeout'

RSpec.describe Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer do
  def response(message:, stop: { reason: :end_turn }, tools: [], **)
    message = { role: :assistant }.merge(message) if message.is_a?(Hash)
    Legion::LLM::Inference::Response.build(request_id: 'request', conversation_id: 'dialogue', message: message, stop: stop, tools: tools)
  end

  describe '.available?' do
    it 'follows the gateway lifecycle without starting inference' do
      allow(Legion::LLM).to receive(:started?).and_return(false, true, false)
      expect(Legion::LLM).not_to receive(:chat)
      expect(described_class.available?).to be(false)
      expect(described_class.available?).to be(true)
      expect(described_class.available?).to be(false)
    end

    it 'does not hide a broken readiness implementation' do
      allow(Legion::LLM).to receive(:started?).and_raise(NoMethodError, 'broken readiness')
      expect { described_class.available? }.to raise_error(NoMethodError, 'broken readiness')
    end
  end

  describe '.narrate' do
    before { allow(Legion::LLM).to receive(:started?).and_return(true) }

    let(:sections_data) do
      {
        emotion:    { valence: 0.6, arousal: 0.7, gut: nil },
        curiosity:  { intensity: 0.5, wonder_count: 3, top_wonder: 'What is next?' },
        prediction: { confidence: 0.8, pending: 2, mode: :causal },
        memory:     { trace_count: 42, health: 0.9 },
        attention:  { spotlight: 4, peripheral: 2, focused_domains: ['planning'] },
        reflection: { health: 0.95, pending_adaptations: 1 }
      }
    end

    context 'when LLM returns a response' do
      it 'returns the response content as a string' do
        completed = response(message: { role: :assistant, content: 'I feel alert and curious about what lies ahead.' })
        allow(Legion::LLM).to receive(:chat).and_return(completed)

        result = described_class.narrate(sections_data: sections_data)
        expect(result).to be_a(String)
        expect(result).to eq('I feel alert and curious about what lies ahead.')
      end

      it 'sends canonical messages with instructions in one native request' do
        request = nil
        allow(Legion::LLM).to receive(:chat) do |**options|
          request = options
          response(message: { content: 'native narrative' })
        end

        described_class.narrate(sections_data: sections_data)

        expected_caller = hash_including(class: described_class.name, mode: :narrator, extension: 'lex-agentic-language',
                                         operation: :narrate, requested_by: { type: :service, identity: 'gaia:mind', credential: :internal })
        expect(Legion::LLM).to have_received(:chat).once.with(hash_including(
                                                                messages: [hash_including(role: :user, content: a_string_including('Valence'))],
                                                                system: described_class::SYSTEM_PROMPT, debate: false,
                                                                caller: expected_caller
                                                              ))
        expect(request.keys).not_to include(:message, :schema, :tools, :tool_choice)
      end
    end

    it 'accepts only textual content from a completed message' do
      [nil, {}, { content: [] }, { content: '   ' }, { content: "\xFF" }].each do |message|
        allow(Legion::LLM).to receive(:chat).and_return(response(message: message))
        expect(described_class.narrate(sections_data: sections_data)).to be_nil
      end
    end

    it 'requires a completed assistant reply after any tool rounds' do
      message = { content: 'A partial observation.' }
      %i[end_turn stop_sequence].each do |reason|
        allow(Legion::LLM).to receive(:chat).and_return(response(message: message, stop: { reason: reason }))
        expect(described_class.narrate(dream_prompt: 'Evidence')).to eq(message[:content])
      end
      rejected = [nil, { message: message }, response(message: message.merge(role: :user)), response(message: message, tools: [{ id: 'call' }]),
                  response(message: message, stop: nil), response(message: message, stop: {})]
      [:max_tokens, :content_filter, :tool_use, :error, nil, :unknown, 'end_turn'].each do |reason|
        rejected << response(message: message, stop: { reason: reason })
      end
      rejected.each do |answer|
        allow(Legion::LLM).to receive(:chat).and_return(answer)
        expect(described_class.narrate(dream_prompt: 'Evidence')).to be_nil
      end
    end

    it 'accepts final assistant text after a completed native tool call' do
      tool = Legion::Extensions::Llm::Canonical::ToolCall.build(name: 'legion.read', source: :registry,
                                                                status: :success, result: { observation: 'present' })
      allow(Legion::LLM).to receive(:chat).and_return(response(message: { content: 'The record is present.' }, tools: [tool]))

      expect(described_class.narrate(dream_prompt: 'Current evidence')).to eq('The record is present.')
    end

    it 'does not treat a pending tool call as a final answer' do
      tool = Legion::Extensions::Llm::Canonical::ToolCall.build(name: 'legion.read', source: :client)
      allow(Legion::LLM).to receive(:chat).and_return(response(message: { content: 'Looking it up.' }, tools: [tool]))

      expect(described_class.narrate(dream_prompt: 'Current evidence')).to be_nil
    end

    it 'can be called directly while the host gateway is stopped' do
      allow(Legion::LLM).to receive(:started?).and_return(false)
      expect(Legion::LLM).not_to receive(:chat)
      expect(described_class.narrate(sections_data: sections_data)).to be_nil
    end

    it 'reserves output for dreams only and passes the complete prompt without a routing override' do
      prompt = '試験結果' * 20_000
      requests = []
      allow(Legion::LLM).to receive(:chat) do |**options|
        requests << options
        response(message: { content: 'One observation.' })
      end
      Legion::Settings.with_overlay(llm: { max_output_tokens: 64_000 }) do
        described_class.narrate(dream_prompt: prompt)
        described_class.narrate(sections_data: sections_data)
      end
      expect(requests.size).to eq(2)
      expect(requests.first).to include(messages: [{ role: :user, content: prompt }], system: described_class::DREAM_PROMPT,
                                        tokens: { max: 32_768 }, debate: false)
      expect(requests.first.keys).not_to include(:message, :schema, :tools, :tool_choice)
      expect(requests.first.slice(:model, :provider, :tier, :instance).compact).to be_empty
      expect(requests.last).not_to have_key(:tokens)
    end

    it 'uses the smaller live host limit and omits tokens entirely for an inherited budget' do
      requests = []
      allow(Legion::LLM).to receive(:chat) do |**options|
        requests << options
        response(message: { content: 'A result.' })
      end
      [2048, 8192, nil].each do |limit|
        config = { agentic: { language: { narrator: { dream_max_output_tokens: limit } } } }
        Legion::Settings.with_overlay(extensions: config, llm: { max_output_tokens: 4096 }) do
          described_class.narrate(dream_prompt: 'Current evidence')
        end
      end
      expect(requests.map { |options| options[:tokens] }).to eq([{ max: 2048 }, { max: 4096 }, nil])
      expect(requests.last).not_to have_key(:tokens)
    end

    it 'rejects malformed dream budgets before dispatch' do
      expect(Legion::LLM).not_to receive(:chat)
      [0, -1, 2.5, '4096', false].each do |limit|
        settings = { agentic: { language: { narrator: { dream_max_output_tokens: limit } } } }
        Legion::Settings.with_overlay(extensions: settings) do
          expect { described_class.narrate(dream_prompt: 'Current evidence') }.to raise_error(ArgumentError, /dream_max_output_tokens/)
        end
      end
    end

    context 'when LLM returns nil response' do
      it 'returns nil' do
        allow(Legion::LLM).to receive(:chat).and_return(nil)

        result = described_class.narrate(sections_data: sections_data)
        expect(result).to be_nil
      end
    end

    context 'when an error occurs' do
      before do
        allow(described_class).to receive(:handle_exception)
      end

      it 'propagates the original transport and provider failures to the job owner' do
        [IOError.new('connection failed'), Timeout::Error.new('timeout'), Legion::LLM::ProviderError.new('test failure')].each do |error|
          allow(Legion::LLM).to receive(:chat).and_raise(error)
          expect { described_class.narrate(sections_data: sections_data) }.to(raise_error { |raised| expect(raised).to equal(error) })
        end
        expect(described_class).not_to have_received(:handle_exception)
      end

      it 'propagates invalid request, routing and capability contracts' do
        [Legion::LLM::Errors::InvalidRequest.new, Legion::LLM::Errors::InvalidRoutingContext.new,
         Legion::LLM::Errors::CapabilityUnsupported.new(provider: 'test', capability: :chat)].each do |error|
          allow(Legion::LLM).to receive(:chat).and_raise(error)
          expect { described_class.narrate(sections_data: sections_data) }.to raise_error(error)
        end
        expect(described_class).not_to have_received(:handle_exception)
      end

      it 'surfaces a programming error instead of choosing mechanical narration' do
        allow(Legion::LLM).to receive(:chat).and_raise(NoMethodError, 'unexpected chat API')
        expect { described_class.narrate(sections_data: sections_data) }.to raise_error(NoMethodError)
      end
    end

    context 'with empty sections_data' do
      it 'does not raise and returns a string when LLM responds' do
        allow(Legion::LLM).to receive(:chat).and_return(response(message: { content: 'Everything seems quiet.' }))

        result = described_class.narrate(sections_data: {})
        expect(result).to eq('Everything seems quiet.')
      end
    end
  end
end
