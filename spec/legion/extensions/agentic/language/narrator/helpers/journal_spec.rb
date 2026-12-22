# frozen_string_literal: true

RSpec.describe Legion::Extensions::Agentic::Language::Narrator::Helpers::Journal do
  subject(:journal) { described_class.new }

  let(:entry) do
    { timestamp: Time.now.utc, narrative: 'I am alert.', mood: :energized, sections: {} }
  end

  describe '#append' do
    it 'adds an entry' do
      journal.append(entry)
      expect(journal.size).to eq(1)
    end

    it 'returns the appended entry' do
      result = journal.append(entry)
      expect(result[:narrative]).to eq('I am alert.')
    end

    it 'keeps the configured history while retaining the absolute bound across scopes' do
      max = Legion::Extensions::Agentic::Language.settings[:narrator][:max_journal_size]
      expect(max).to eq(500)
      (max + 10).times { |i| journal.append(entry.merge(narrative: "Entry #{i}")) }
      expect(journal.size).to eq(max)
      expect(journal.entries.first[:narrative]).to eq('Entry 10')
      journal.append(entry.merge(scope: 'private'))
      expect(journal.size).to eq(max)
      expect(journal.entries.size).to eq(max - 1)
      expect(journal.entries(scope: 'private').size).to eq(1)
    end

    it 'limits the current scope without evicting unrelated entries and reads every overlay on an existing journal' do
      journal.append(entry.merge(scope: 'other'))
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { max_journal_size: 2, recent_entries_limit: 1 } } } }) do
        3.times { |i| journal.append(entry.merge(narrative: "Entry #{i}")) }
        expect(journal.entries.map { |row| row[:narrative] }).to eq(['Entry 1', 'Entry 2'])
        expect(journal.recent.map { |row| row[:narrative] }).to eq(['Entry 2'])
        expect(journal.stats).to include(total: 2, capacity: 2)
        expect(journal.stats(scope: 'other')).to include(total: 1)
        expect(Thread.new { journal.stats[:capacity] }.value).to eq(500)
      end
      expect(journal.stats).to include(total: 2, capacity: 500)
      expect(journal.recent.size).to eq(2)
    end

    it 'applies narrower retention before a mood filter and never writes with zero capacity' do
      journal.append(entry.merge(mood: :energized))
      journal.append(entry.merge(mood: :dormant))
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { max_journal_size: 1 } } } }) do
        expect(journal.by_mood(:energized)).to be_empty
        expect(journal.stats).to include(total: 1, capacity: 1, moods: { dormant: 1 })
      end
      Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { max_journal_size: 0 } } } }) do
        journal.append(entry.merge(narrative: 'Unrecorded'))
        expect(journal.entries).to be_empty
        expect(journal.stats).to include(total: 0, capacity: 0)
      end
      expect(journal.size).to eq(2)
      expect(journal.entries.last[:mood]).to eq(:dormant)
    end

    it 'keeps simultaneous request budgets separate when two identities share a journal' do
      shared = journal
      sample = entry
      writers = { 'one' => 1, 'two' => 2 }.map do |owner, budget|
        Thread.new do
          Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { max_journal_size: budget } } } }) do
            8.times { |index| shared.append(sample.merge(scope: owner, narrative: "#{owner} #{index}")) }
            shared.stats(scope: owner)
          end
        end
      end
      expect(writers.map(&:value)).to match([include(total: 1, capacity: 1), include(total: 2, capacity: 2)])
      expect(shared.entries(scope: 'one').map { |item| item[:narrative] }).to eq(['one 7'])
      expect(shared.entries(scope: 'two').map { |item| item[:narrative] }).to eq(['two 6', 'two 7'])
      expect(shared.entries).to be_empty
    end

    it 'rejects invalid or unsafe capacities before recording anything' do
      [-1, 501, false, 0.5, '2'].each do |size|
        Legion::Settings.with_overlay(extensions: { agentic: { language: { narrator: { max_journal_size: size } } } }) do
          expect { journal.append(entry) }.to raise_error(ArgumentError, /max_journal_size/)
          expect { journal.stats }.to raise_error(ArgumentError, /max_journal_size/)
        end
      end
      expect(journal.size).to eq(0)
    end
  end

  describe '#recent' do
    it 'returns last N entries' do
      5.times { |i| journal.append(entry.merge(narrative: "Entry #{i}")) }
      result = journal.recent(limit: 3)
      expect(result.size).to eq(3)
      expect(result.last[:narrative]).to eq('Entry 4')
    end

    it 'returns all entries when fewer than limit' do
      2.times { |i| journal.append(entry.merge(narrative: "Entry #{i}")) }
      expect(journal.recent(limit: 10).size).to eq(2)
    end
  end

  describe '#since' do
    it 'returns entries after a timestamp' do
      old = entry.merge(timestamp: Time.now.utc - 3600)
      recent_entry = entry.merge(timestamp: Time.now.utc)

      journal.append(old)
      journal.append(recent_entry)

      cutoff = Time.now.utc - 1800
      result = journal.since(cutoff)
      expect(result.size).to eq(1)
    end
  end

  describe '#by_mood' do
    it 'filters entries by mood' do
      journal.append(entry.merge(mood: :energized))
      journal.append(entry.merge(mood: :dormant))
      journal.append(entry.merge(mood: :energized))

      result = journal.by_mood(:energized)
      expect(result.size).to eq(2)
    end
  end

  describe '#stats' do
    it 'returns empty stats for empty journal' do
      stats = journal.stats
      expect(stats[:total]).to eq(0)
      expect(stats[:moods]).to eq({})
    end

    it 'returns mood distribution and timestamps' do
      journal.append(entry.merge(mood: :energized))
      journal.append(entry.merge(mood: :neutral))
      journal.append(entry.merge(mood: :energized))

      stats = journal.stats
      expect(stats[:total]).to eq(3)
      expect(stats[:moods][:energized]).to eq(2)
      expect(stats[:moods][:neutral]).to eq(1)
      expect(stats).to have_key(:oldest)
      expect(stats).to have_key(:newest)
    end
  end

  describe '#clear' do
    it 'removes all entries' do
      3.times { journal.append(entry) }
      journal.clear
      expect(journal.size).to eq(0)
    end
  end
end
