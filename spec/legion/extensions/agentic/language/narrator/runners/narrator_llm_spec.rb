# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language::Narrator::Runners::Narrator, 'LLM integration' do
  let(:client) { Legion::Extensions::Agentic::Language::Narrator::Client.new }

  def completed_response(content:, **)
    Legion::LLM::Inference::Response.build(request_id: 'request', conversation_id: 'dialogue', message: { role: :assistant, content: content },
                                           stop: { reason: :end_turn })
  end

  it 'reads a completed inference response and makes one service call' do
    allow(Legion::LLM).to receive(:started?).and_return(true)
    completed = completed_response(content: 'I see a pattern.')
    expect(Legion::LLM).to receive(:chat).once.with(hash_including(
                                                      messages: [hash_including(role: :user, content: a_string_including('Valence'))],
                                                      system: a_string_including('narrator'),
                                                      caller: hash_including(requested_by: hash_including(type: :service)), debate: false
                                                    )).and_return(completed)
    result = client.narrate(tick_results: { emotional_evaluation: { valence: 0.6 } }, cognitive_state: {})
    expect(result).to include(narrative: 'I see a pattern.', source: :llm)
  end

  describe '#narrate with LLM available' do
    before do
      completed = completed_response(content: 'I feel a deep sense of focus and possibility.')
      allow(Legion::LLM).to receive(:started?).and_return(true)
      allow(Legion::LLM).to receive(:chat).and_return(completed)
    end

    it 'uses the same configured missing values as mechanical narration without inventing an observation' do
      missing = { valence: -0.7, arousal: 0, confidence: 0.8, memory_health: 0, reflection_health: 0.25, curiosity: 0.6 }
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { missing_metrics: missing } } } }) do
        idle = client.narrate
        expect(idle).to include(mood: :subdued)
        expect(idle[:sections][:emotion]).to include('distressed', 'low-activity')
        expect(idle[:sections][:memory]).to include('in cognitive distress')
        expect(Legion::LLM).not_to have_received(:chat)

        expected_prompt = a_string_including(
          'Valence: 0.0', 'Arousal: 0', 'Intensity: 0.6', 'Confidence: 0.8', 'Health: 0', 'Cognitive health: 0.25'
        )
        client.narrate(tick_results: { emotional_evaluation: { valence: 0.0 } })
        expect(Legion::LLM).to have_received(:chat).once.with(hash_including(
                                                                messages: [hash_including(role:    :user,
                                                                                          content: expected_prompt)]
                                                              ))
      end
    end

    it 'returns source: :llm when LLM narrate succeeds' do
      result = client.narrate(
        tick_results:    { emotional_evaluation: { valence: 0.6, arousal: 0.7 } },
        cognitive_state: {}
      )
      expect(result[:source]).to eq(:llm)
    end

    it 'returns the LLM narrative string when there is meaningful cognitive data' do
      result = client.narrate(tick_results: { emotional_evaluation: { valence: 0.6 } }, cognitive_state: {})
      expect(result[:narrative]).to eq('I feel a deep sense of focus and possibility.')
    end

    it 'still includes mood and timestamp' do
      result = client.narrate(tick_results: {}, cognitive_state: {})
      expect(result[:mood]).to be_a(Symbol)
      expect(result[:timestamp]).to be_a(Time)
    end

    it 'appends to journal' do
      client.narrate(tick_results: { emotional_evaluation: { valence: 0.6 } }, cognitive_state: {})
      expect(client.journal.size).to eq(1)
    end

    it 'uses the mechanical pipeline for empty idle narration' do
      expect(Legion::LLM).not_to receive(:chat)

      result = client.narrate(tick_results: {}, cognitive_state: {})

      expect(result).not_to have_key(:source)
      expect(result[:narrative]).to be_a(String)
    end

    it 'does not invoke an LLM for dream provenance and phase bookkeeping alone' do
      expect(Legion::LLM).not_to receive(:chat)

      result = client.narrate(
        tick_results:    { tick_seq: 42, memory_consolidation: { success: true },
                           emotional_evaluation: { status: :completed } },
        cognitive_state: { source: :dream }
      )

      expect(result).not_to have_key(:source)
      expect(client.current_narrative[:narrative]).to eq(result[:narrative])
    end

    it 'narrates an explicitly observed zero rather than treating it as missing input' do
      answer = completed_response(content: 'A quiet moment.')
      expect(Legion::LLM).to receive(:chat).with(hash_including(
                                                   messages: [hash_including(role: :user, content: include('Valence: 0.0'))]
                                                 )).and_return(answer)

      result = client.narrate(
        tick_results:    { emotional_evaluation: { valence: 0.0 } },
        cognitive_state: { source: :dream }
      )

      expect(result[:source]).to eq(:llm)
    end
  end

  describe '#narrate with LLM available but narrate returns nil' do
    before do
      allow(Legion::LLM).to receive(:started?).and_return(true)
      allow(Legion::LLM).to receive(:chat).and_return(nil)
    end

    it 'defers an unusable active reply without writing a mechanical entry' do
      result = client.narrate(tick_results: { emotional_evaluation: { valence: 0.6 } }, cognitive_state: {})
      expect(result).to eq(success: false, status: :deferred, reason: :unusable_narration)
      expect(client.journal.size).to eq(0)
    end
  end

  describe '#narrate when LLM is unavailable' do
    before do
      allow(Legion::LLM).to receive(:started?).and_return(false)
      expect(Legion::LLM).not_to receive(:chat)
    end

    it 'labels an observed offline narration as mechanical' do
      result = client.narrate(tick_results: { emotional_evaluation: { valence: 0.6 } })
      expect(result).to include(success: true, source: :mechanical)
    end

    it 'keeps the empty idle summary without a source key' do
      result = client.narrate(tick_results: {}, cognitive_state: {})
      expect(result).not_to have_key(:source)
      expect(result[:narrative]).to be_a(String)
    end

    it 'still generates mood and timestamp' do
      result = client.narrate(tick_results: {}, cognitive_state: {})
      expect(result[:mood]).to be_a(Symbol)
      expect(result[:timestamp]).to be_a(Time)
    end
  end
end
