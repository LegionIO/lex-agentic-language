# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language::Narrator::Runners::Narrator do
  let(:client) { Legion::Extensions::Agentic::Language::Narrator::Client.new }

  describe '#narrate' do
    it 'generates and stores a narrative entry' do
      result = client.narrate(
        tick_results:    {
          emotional_evaluation: { valence: 0.6, arousal: 0.7 },
          sensory_processing:   { spotlight: 2, peripheral: 3 }
        },
        cognitive_state: {
          curiosity: { intensity: 0.5, active_count: 2, top_question: 'What is happening?' }
        }
      )

      expect(result[:narrative]).to be_a(String)
      expect(result[:narrative]).to include('spotlight')
      expect(result[:mood]).to be_a(Symbol)
      expect(result[:timestamp]).to be_a(Time)
      expect(result[:sections]).to be_a(Hash)
    end

    it 'appends to journal' do
      client.narrate(tick_results: {}, cognitive_state: {})
      expect(client.journal.size).to eq(1)
    end

    it 'accumulates entries over multiple narrations' do
      3.times { client.narrate(tick_results: {}, cognitive_state: {}) }
      expect(client.journal.size).to eq(3)
    end
  end

  it 'uses the active capacity and per-view defaults for normal narration without overriding explicit limits' do
    narrator = { max_journal_size: 3, recent_entries_limit: 1, mood_history_limit: 0 }
    Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: narrator } } }) do
      expect(client.narrator_stats).to include(journal_size: 0, capacity: 3)
      4.times { client.narrate }
      expect(client.narrator_stats).to include(journal_size: 3, capacity: 3)
      expect(client.recent_entries).to include(count: 1, total: 3)
      expect(client.recent_entries(limit: 2)[:count]).to eq(2)
      expect(client.mood_history[:count]).to eq(0)
      expect(client.mood_history(limit: 10)[:count]).to eq(3)
    end
    expect(client.narrator_stats).to include(journal_size: 3, capacity: 500)
    expect(client.mood_history[:count]).to eq(3)
  end

  it 'applies partial mood and prose thresholds without changing the label vocabulary' do
    state = { emotional_evaluation: { valence: 0.25, arousal: 0.5 }, gut_instinct: { signal: 0.2 } }
    expect(client.narrate(tick_results: state)).to include(mood: :neutral)
    narrator = { mood_thresholds:  { valence: 0.2, active: 0.45 },
                 prose_thresholds: { high_valence: 0.2, gut: 0.1, intensity: { high: 0.45 }, health: { excellent: 0.95 } } }
    Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: narrator } } }) do
      entry = client.narrate(tick_results: state, cognitive_state: { prediction: { confidence: 0.5 }, memory: { health: 0.92 } })
      expect(entry[:mood]).to eq(:energized)
      expect(entry[:sections][:emotion]).to include('highly alert', 'engaged and optimistic', 'something important')
      expect(entry[:sections][:prediction]).to include('I am confident')
      expect(entry[:sections][:memory]).to include('functioning well')
    end
    expect(client.narrate(tick_results: state)).to include(mood: :neutral)
  end

  it 'rejects invalid scores before rendering or appending to the journal' do
    [
      { missing_metrics: { memory_health: false } }, { mood_thresholds: { active: Float::NAN } },
      { prose_thresholds: { gut: -1 } }, { prose_thresholds: { intensity: { high: 0.2 } } },
      { prose_thresholds: { health: { poor: 1.1 } } }
    ].each do |narrator|
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: narrator } } }) do
        expect { client.narrate }.to raise_error(ArgumentError)
      end
    end
    expect(client.journal.size).to eq(0)
  end

  describe 'reflection data for LLM narration' do
    it 'maps reflection unacted_count to pending_adaptations' do
      data = Legion::Extensions::Agentic::Language::Narrator::Helpers::Synthesizer.llm_reflection_data(reflection: { health: 0.7, unacted_count: 3 })

      expect(data[:health]).to eq(0.7)
      expect(data[:pending_adaptations]).to eq(3)
    end
  end

  describe '#recent_entries' do
    before do
      5.times { |i| client.narrate(tick_results: { emotional_evaluation: { valence: i * 0.2 } }, cognitive_state: {}) }
    end

    it 'returns recent entries' do
      result = client.recent_entries(limit: 3)
      expect(result[:entries].size).to eq(3)
      expect(result[:count]).to eq(3)
      expect(result[:total]).to eq(5)
    end

    it 'returns all when fewer than limit' do
      result = client.recent_entries(limit: 20)
      expect(result[:entries].size).to eq(5)
    end
  end

  describe '#entries_since' do
    it 'returns entries after timestamp' do
      client.narrate(tick_results: {}, cognitive_state: {})
      cutoff = Time.now.utc
      sleep 0.01
      client.narrate(tick_results: {}, cognitive_state: {})

      result = client.entries_since(since: cutoff)
      expect(result[:count]).to eq(1)
    end
  end

  describe '#mood_history' do
    before do
      client.narrate(
        tick_results:    { emotional_evaluation: { valence: 0.5, arousal: 0.8 } },
        cognitive_state: {}
      )
      client.narrate(
        tick_results:    { emotional_evaluation: { valence: -0.5, arousal: 0.8 } },
        cognitive_state: {}
      )
      client.narrate(
        tick_results:    { emotional_evaluation: { valence: 0.5, arousal: 0.8 } },
        cognitive_state: {}
      )
    end

    it 'returns all mood history without filter' do
      result = client.mood_history
      expect(result[:count]).to eq(3)
    end

    it 'filters by specific mood' do
      result = client.mood_history(mood: :energized)
      result[:entries].each { |e| expect(e[:mood]).to eq(:energized) }
    end
  end

  describe '#current_narrative' do
    it 'returns the most recent narrative' do
      client.narrate(tick_results: { emotional_evaluation: { valence: 0.3 } }, cognitive_state: {})
      result = client.current_narrative
      expect(result[:narrative]).to be_a(String)
      expect(result[:mood]).to be_a(Symbol)
      expect(result[:age_seconds]).to be >= 0
    end

    it 'returns default when empty' do
      result = client.current_narrative
      expect(result[:narrative]).to include('No cognitive activity')
      expect(result[:mood]).to eq(:dormant)
    end
  end

  describe '#narrator_stats' do
    it 'returns stats for empty journal' do
      stats = client.narrator_stats
      expect(stats[:journal_size]).to eq(0)
      expect(stats[:capacity]).to eq(Legion::Extensions::Agentic::Language.settings[:narrator][:max_journal_size])
    end

    it 'tracks mood distribution' do
      3.times do
        client.narrate(tick_results: { emotional_evaluation: { valence: 0.5, arousal: 0.8 } }, cognitive_state: {})
      end
      stats = client.narrator_stats
      expect(stats[:journal_size]).to eq(3)
      expect(stats[:dominant_mood]).to eq(:energized)
      expect(stats[:mood_counts][:energized]).to eq(3)
    end
  end
end
