# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language::Narrator::Helpers::LlmEnhancer do
  describe '.available?' do
    context 'when Legion::LLM is not defined' do
      it 'returns false' do
        hide_const('Legion::LLM')
        expect(described_class.available?).to be false
      end
    end

    context 'when only the optional helper namespace has loaded' do
      it 'stays offline until the inference gateway loads' do
        stub_const('Legion::LLM', Module.new)
        expect(described_class.available?).to be(false)
      end
    end

    context 'when Legion::LLM is defined but not started' do
      it 'returns false' do
        llm_double = double('Legion::LLM', started?: false)
        stub_const('Legion::LLM', llm_double)
        expect(described_class.available?).to be false
      end
    end

    context 'when Legion::LLM is started' do
      it 'returns true' do
        llm_double = double('Legion::LLM', started?: true)
        stub_const('Legion::LLM', llm_double)
        expect(described_class.available?).to be true
      end
    end

    context 'when Legion::LLM raises an error' do
      it 'does not hide a broken readiness implementation' do
        stub_const('Legion::LLM', Module.new)
        allow(Legion::LLM).to receive(:started?).and_raise(NoMethodError, 'broken readiness')
        expect { described_class.available? }.to raise_error(NoMethodError, 'broken readiness')
      end
    end
  end

  describe '.narrate' do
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
        llm_double = double('Legion::LLM', started?: true)
        allow(llm_double).to receive(:chat).and_return(double(message: { content: 'I feel alert and curious about what lies ahead.' }))
        stub_const('Legion::LLM', llm_double)

        result = described_class.narrate(sections_data: sections_data)
        expect(result).to be_a(String)
        expect(result).to eq('I feel alert and curious about what lies ahead.')
      end

      it 'sends instructions with the prompt in one native request' do
        llm_double = double('Legion::LLM', started?: true)
        allow(llm_double).to receive(:chat).and_return(double(message: { content: 'native narrative' }))
        stub_const('Legion::LLM', llm_double)

        described_class.narrate(sections_data: sections_data)

        expected_caller = hash_including(class: described_class.name, requested_by: hash_including(type: :service, credential: :internal))
        expect(llm_double).to have_received(:chat).once.with(hash_including(
                                                               message: a_string_including('Valence'), system: described_class::SYSTEM_PROMPT, tools: [],
                                                               tool_choice: { mode: :none }, debate: false,
                                                               caller: expected_caller
                                                             ))
      end
    end

    it 'accepts only textual content from a completed message' do
      stub_const('Legion::LLM', Module.new)
      allow(Legion::LLM).to receive(:started?).and_return(true)
      [nil, {}, { content: [] }, { content: '   ' }, { content: "\xFF" }].each do |message|
        allow(Legion::LLM).to receive(:chat).and_return(double(message: message))
        expect(described_class.narrate(sections_data: sections_data)).to be_nil
      end
    end

    it 'can be called directly without a host gateway' do
      hide_const('Legion::LLM')
      expect(described_class.narrate(sections_data: sections_data)).to be_nil
    end

    context 'when LLM returns nil response' do
      it 'returns nil' do
        llm_double = double('Legion::LLM', started?: true)
        allow(llm_double).to receive(:chat).and_return(nil)
        stub_const('Legion::LLM', llm_double)

        result = described_class.narrate(sections_data: sections_data)
        expect(result).to be_nil
      end
    end

    context 'when an error occurs' do
      before do
        stub_const('Legion::LLM', Module.new)
        stub_const('Legion::LLM::LLMError', Class.new(StandardError))
        stub_const('Legion::LLM::Errors', Module.new)
        stub_const('Legion::LLM::Errors::InvalidRequest', Class.new(Legion::LLM::LLMError))
        stub_const('Legion::LLM::Errors::InvalidRoutingContext', Class.new(Legion::LLM::LLMError))
        stub_const('Legion::LLM::Errors::CapabilityUnsupported', Class.new(Legion::LLM::LLMError))
        allow(Legion::LLM).to receive(:started?).and_return(true)
        allow(Legion::LLM).to receive(:chat).and_raise(IOError, 'connection failed')
        allow(described_class).to receive(:handle_exception)
      end

      it 'reports each original provider failure at warning level' do
        2.times { expect(described_class.narrate(sections_data: sections_data)).to be_nil }
        expect(described_class).to have_received(:handle_exception)
          .with(an_instance_of(IOError), level: :warn, operation: 'language.narrator.narrate').twice
      end

      it 'propagates invalid request, routing and capability contracts' do
        [Legion::LLM::Errors::InvalidRequest, Legion::LLM::Errors::InvalidRoutingContext,
         Legion::LLM::Errors::CapabilityUnsupported].each do |error|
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
        llm_double = double('Legion::LLM', started?: true)
        allow(llm_double).to receive(:chat).and_return(double(message: { content: 'Everything seems quiet.' }))
        stub_const('Legion::LLM', llm_double)

        result = described_class.narrate(sections_data: {})
        expect(result).to eq('Everything seems quiet.')
      end
    end
  end
end
