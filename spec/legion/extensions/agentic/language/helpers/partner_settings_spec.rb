# frozen_string_literal: true

require 'legion/extensions/agentic/language/helpers/partner_settings'

RSpec.describe Legion::Extensions::Agentic::Language::Helpers::PartnerSettings do
  let(:configured) { {} }
  let(:language) { { partner: configured } }

  before do
    allow(Legion::Settings).to receive(:[]).and_call_original
    allow(Legion::Settings).to receive(:[]).with(:extensions).and_return({ agentic: { language: language } })
  end

  it 'uses the same defaults before host setup and after nested settings are installed' do
    language.clear
    expect(described_class.current).to eq(Legion::Extensions::Agentic::Language.default_settings[:partner])
    expect(language).to be_empty
    language[:partner] = { max_prior: 2 }
    expect(described_class.current).to include(max_prior: 2, max_input_bytes: 8192, max_request_bytes: 32_768, max_evidence_bytes: 768)
    expect(language).to eq(partner: { max_prior: 2 })
  end

  it 'freezes normalized snapshots without modifying operator arrays or losing baseline stop words' do
    configured.merge!(stop_words: ['LÍNEA'.dup], reference_stop_words: %w[Registro])
    snapshot = described_class.current
    configured[:stop_words].first.replace('nueva')
    expect(snapshot).to be_frozen
    expect(snapshot[:stop_words]).to be_frozen
    expect(snapshot[:stop_words]).to all(be_frozen)
    expect(snapshot[:stop_words]).to include('línea', 'the')
    expect(snapshot[:reference_stop_words]).to include('registro', 'about')
    expect(described_class.current[:stop_words]).to include('nueva')
  end

  it 'rejects invalid settings, widened budgets, lower evidence requirements and malformed vocabularies' do
    language[:partner] = false
    expect { described_class.current }.to raise_error(ArgumentError, /partner/)
    language[:partner] = configured
    {
      max_input_bytes: [0, 8193, '500', 2.0, false], max_request_bytes: [nil, 32_769], max_items: [0, 5], max_cues: [-1, 7], max_prior: [-1, 11],
      max_previous_response_bytes: [2049], max_reply_bytes: [321], max_topic_bytes: [121], max_value_bytes: [321],
      max_cue_bytes: [65], max_evidence_bytes: [769], max_signal_bytes: [4097], max_clauses: [9], max_clause_bytes: [385],
      min_assert_confidence: [Float::NAN, 0.49], min_action_confidence: [0.79, Float::INFINITY], min_approach_confidence: [0.79, 1.01],
      min_distinct_ratio: [0.4], min_coverage: [0.3], min_compact_coverage: [0.1], min_match_strength: [0, 5],
      min_evidence_words: [1], min_restatement_terms: [2], max_continuation_references: [3], copy_word_threshold: [7], copy_char_threshold: [21],
      stop_words: [nil, 'a', ['two words'], ['a'] * 513, ["\xFF"]], reference_stop_words: [[1], ['a' * 65]]
    }.each do |key, invalid|
      invalid.each do |value|
        configured.replace(key => value)
        expect { described_class.current }.to raise_error(ArgumentError, /partner\.#{key}/)
      end
    end
  end

  it 'rejects a full offline turn when any clause or the whole turn exceeds its budget' do
    content = 'I prefer concise answers. Actually, I prefer detailed answers.'
    expect(Legion::Extensions::Agentic::Language.partner_signals(content: content)[:preferences]).to contain_exactly(include(value: 'detailed'))
    { max_clauses: 1, max_clause_bytes: 26, max_input_bytes: 30, max_signal_bytes: 30 }.each do |key, value|
      configured.replace(key => value)
      expect(Legion::Extensions::Agentic::Language.partner_signals(content: content)).to include(preferences: [], signals: [])
    end
    configured.replace(max_clause_bytes: 10)
    expect(Legion::Extensions::Agentic::Language.partner_signals(content: "Review this patch:\ntext")[:domain]).to eq('general')
  end
end
