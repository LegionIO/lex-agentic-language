# frozen_string_literal: true

require 'legion/extensions/agentic/language/settings'

RSpec.describe Legion::Extensions::Agentic::Language, 'settings' do
  let(:configured) { {} }

  around do |example|
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: configured } } }) { example.run }
  end

  it 'registers the same defaults for standalone readers and reloads, preserving explicit settings and siblings' do
    modules = Legion::Settings.get.merged_modules
    expect(modules[:extensions][:agentic][:language]).to eq(described_class.default_settings)
    expect(described_class.settings[:partner]).to eq(described_class.default_settings[:partner])
    expect(described_class.settings[:partner]).to include(max_recent_messages: 8, max_recent_bytes: 16_384)

    loader = Legion::Settings::Loader.new
    loader.settings[:extensions][:agentic] = { language: { partner: { max_prior: 2 }, narrator: { dream_history_limit: 0 } },
                                               sibling:  { enabled: false } }
    loader.load_module_settings(modules)
    agentic = loader[:extensions][:agentic]
    expect(agentic[:language][:partner]).to eq(described_class.default_settings[:partner].merge(max_prior: 2))
    expect(agentic[:language][:narrator]).to eq(described_class.default_settings[:narrator].merge(dream_history_limit: 0))
    expect(agentic[:sibling]).to eq(enabled: false)
  end

  it 'isolates thread-local limits and never creates a nested reader configuration' do
    configured[:max_prior] = 0
    reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(content: 'I need help with piano practice.')
    expect(reader.request.dig(:schema, :properties, :relevant_ids, :maxItems)).to eq(0)
    expect(Thread.new { described_class.settings[:partner][:max_prior] }.value).to eq(10)
    expect(described_class.settings.keys).not_to include(:partner_signals, :partner_insights, :partner_review)
    expect(configured).to eq(max_prior: 0)
  end

  it 'keeps mandatory exclusions immutable, preserves operator words and detects an in-flight vocabulary change' do
    configured.merge!(stop_words: ['LÍNEA'.dup], reference_stop_words: %w[Registro])
    reader = Legion::Extensions::Agentic::Language::PartnerInsights.new(content: 'Necesito una línea de trabajo.')
    expect(reader.request).not_to be_nil
    expect(described_class::REQUIRED_STOP_WORDS).to be_frozen
    expect(described_class::REQUIRED_STOP_WORDS).to all(be_frozen)
    expect(described_class::REQUIRED_STOP_WORDS).to include('the')
    expect(described_class::REQUIRED_REFERENCE_STOP_WORDS).to include('about')
    expect(configured).to eq(stop_words: %w[LÍNEA], reference_stop_words: %w[Registro])
    configured[:stop_words].first.replace('nueva')
    expect(reader.request).to be_nil
    expect(described_class.settings[:partner][:stop_words]).to include('nueva')
  end

  it 'rejects a false partner section and missing values instead of rebuilding defaults while reading' do
    Legion::Settings.with_overlay(extensions: { agentic: { language: { partner: false } } }) do
      expect { described_class.partner_signals(content: 'I prefer short answers.') }.to raise_error(ArgumentError, /partner/)
    end
    expect { described_class.validate_partner!(partner: {}) }.to raise_error(ArgumentError, /partner.max_input_bytes/)
  end

  it 'rejects invalid settings, widened budgets, lower evidence requirements and malformed vocabularies' do
    {
      max_input_bytes: [0, 8193, '500', 2.0, false], max_request_bytes: [nil, 32_769], max_items: [0, 5], max_cues: [-1, 7], max_prior: [-1, 11],
      max_recent_messages: [-1, 33, nil, '8', 1.0, true], max_recent_bytes: [-1, 32_769, false, 1.5, '200'],
      max_previous_response_bytes: [2049], max_reply_bytes: [321], max_topic_bytes: [121], max_value_bytes: [321],
      max_cue_bytes: [65], max_evidence_bytes: [769], max_signal_bytes: [4097], max_clauses: [9], max_clause_bytes: [385],
      min_assert_confidence: [Float::NAN, 0.49], min_action_confidence: [0.79, Float::INFINITY], min_approach_confidence: [0.79, 1.01],
      min_distinct_ratio: [0.4], min_coverage: [0.3], min_compact_coverage: [0.1], min_match_strength: [0, 5],
      min_evidence_words: [1], min_restatement_terms: [2], max_continuation_references: [3], copy_word_threshold: [7], copy_char_threshold: [21],
      stop_words: [nil, 'a', ['two words'], ['a'] * 513, ["\xFF"]], reference_stop_words: [[1], ['a' * 65]], clarifications_enabled: [nil, 'true', 1]
    }.each do |key, invalid|
      invalid.each do |value|
        partner = described_class.default_settings[:partner].merge(key => value)
        expect { described_class.validate_partner!(partner: partner) }.to raise_error(ArgumentError, /partner\.#{key}/)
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
