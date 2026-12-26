# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Agentic
      module Language
        extend Legion::Settings::Helper

        # No journal may retain more than 500 entries across all scopes.
        JOURNAL_SIZE_RANGE = (0..500)

        # Fixed safety bounds. The recent dialogue defaults leave room to
        # adjust context within the existing per-request byte ceiling.
        PARTNER_MAXIMUMS = {
          max_input_bytes: (1..8192), max_request_bytes: (1..32_768), max_prior: (0..10),
          max_recent_messages: (0..32), max_recent_bytes: (0..32_768),
          max_previous_response_bytes: (0..2048), max_reply_bytes: (0..320),
          max_items: (1..4), max_cues: (0..6), max_topic_bytes: (1..120), max_value_bytes: (1..320),
          max_cue_bytes: (1..64), max_evidence_bytes: (1..768),
          max_signal_bytes: (1..4096), max_clauses: (1..8), max_clause_bytes: (1..384),
          max_continuation_references: (0..2), copy_word_threshold: (1..6), copy_char_threshold: (1..20)
        }.freeze
        PARTNER_MINIMUMS = {
          min_assert_confidence: (0.5..1.0), min_action_confidence: (0.8..1.0), min_approach_confidence: (0.8..1.0),
          min_evidence_words: (2..64), min_distinct_ratio: (0.5..1.0), min_coverage: ((1.0 / 3)..1.0),
          min_compact_coverage: (0.2..1.0), min_match_strength: (1..4), min_restatement_terms: (3..64)
        }.freeze

        # Operators may add exclusions but cannot remove these grammar terms.
        REQUIRED_STOP_WORDS = %w[
          the this that for are with please need want like always prefer again would user their at my we it of in
          an and our your as me am is be to on from was they can have some any
          para las los una del por que quiero necesito prefiero gusta el en la de un con ese esa eso esta este mi no
          al nos se su sus cada entre como si
          les des pour avec mon une du le je veux toujours prefere cette
          die und das ein eine den der mit ich auf für möchte
          uma com dos preciso da do eu
        ].freeze
        REQUIRED_REFERENCE_STOP_WORDS = %w[
          about actually again already are as at can could do did for from have help how if in is it like me might more now
          of on one or our please should show some still tell than that their them there these this those us was what when
          which why will with would you your yes yesterday
          algo ayuda ayudame ayudarme ayudar cada como cual cuando donde es esta está esto hacer hay me mejor nada otra otro para por puede puedes
          que qué quiero realidad si sobre tan te tener tengo tiempo una vez ya podemos preparar preparamos preparaste
          prepare preparation day week weekly today tomorrow monday tuesday wednesday thursday friday saturday sunday
          dia día semana semanal hoy manana mañana lunes martes miércoles jueves viernes sabado sábado domingo
          au avec ca ce cela celui celle cette dans est et il la le les lui mais me mieux moi nous ou pas plus pour quel
          quelle sur tu une vous
        ].freeze

        def self.default_settings(**)
          {
            inner_speech: { decay_interval_seconds: 60 },
            narrator:     {
              max_journal_size: JOURNAL_SIZE_RANGE.end, recent_entries_limit: 10, mood_history_limit: 20,
              dream_history_limit: 12, dream_item_limit: 16, dream_max_output_tokens: 32_768,
              dream_item_bytes: nil, dream_narrative_bytes: nil, dream_prompt_bytes: nil, dream_inquiry_bytes: 768,
              missing_metrics: {
                valence: 0.0, arousal: 0.5, curiosity: 0.0, confidence: 0.0, memory_health: 1.0, reflection_health: 1.0
              },
              mood_thresholds: { valence: 0.3, active: 0.5, alert: 0.7, dormant: 0.2 },
              prose_thresholds: {
                gut: 0.3, high_valence: 0.5, low_valence: 0.1,
                intensity: { high: 0.7, medium: 0.4, low: 0.1 },
                health: { excellent: 0.9, good: 0.7, fair: 0.5, poor: 0.3 }
              }
            },
            partner:      PARTNER_MAXIMUMS.transform_values(&:end).merge(
              PARTNER_MINIMUMS.transform_values(&:begin),
              max_recent_messages: 8, max_recent_bytes: 16_384,
              stop_words: REQUIRED_STOP_WORDS.dup, reference_stop_words: REQUIRED_REFERENCE_STOP_WORDS.dup, clarifications_enabled: true
            )
          }
        end

        def self.validate_narrator!(narrator:, **)
          raise ArgumentError, 'narrator must be a hash' unless narrator.is_a?(Hash)

          %i[max_journal_size recent_entries_limit mood_history_limit dream_history_limit].each do |key|
            value = narrator[key]
            next if value.is_a?(Integer) && JOURNAL_SIZE_RANGE.cover?(value)

            raise ArgumentError, "#{key} must be an integer in #{JOURNAL_SIZE_RANGE}"
          end
          %i[dream_item_limit dream_item_bytes dream_narrative_bytes dream_prompt_bytes dream_max_output_tokens].each do |key|
            next if key != :dream_item_limit && narrator[key].nil?

            raise ArgumentError, "#{key} must be a positive integer" unless narrator[key].is_a?(Integer) && narrator[key].positive?
          end
          unless narrator[:dream_inquiry_bytes].is_a?(Integer) && narrator[:dream_inquiry_bytes] >= 0
            raise ArgumentError, 'dream_inquiry_bytes must be a nonnegative integer'
          end

          prose = narrator[:prose_thresholds]
          raise ArgumentError, 'prose_thresholds must be a hash' unless prose.is_a?(Hash)

          validate_scores!(name: :missing_metrics, scores: narrator[:missing_metrics],
                           keys: %i[valence arousal curiosity confidence memory_health reflection_health])
          validate_scores!(name: :mood_thresholds, scores: narrator[:mood_thresholds], keys: %i[valence active alert dormant])
          validate_scores!(name: :prose_thresholds, scores: prose, keys: %i[gut high_valence low_valence])
          validate_scores!(name: :intensity, scores: prose[:intensity], keys: %i[high medium low], ordered: true)
          validate_scores!(name: :health, scores: prose[:health], keys: %i[excellent good fair poor], ordered: true)
          raise ArgumentError, 'high_valence must be at least low_valence' if prose[:high_valence] < prose[:low_valence]
          raise ArgumentError, 'alert must be at least dormant' if narrator[:mood_thresholds][:alert] < narrator[:mood_thresholds][:dormant]

          true
        end

        def self.validate_scores!(name:, scores:, keys:, ordered: false, **)
          raise ArgumentError, "#{name} must be a hash" unless scores.is_a?(Hash)

          keys.each do |key|
            minimum = name == :missing_metrics && key == :valence ? -1 : 0
            score = scores[key]
            next if (score.is_a?(Integer) || score.is_a?(Float)) && score.between?(minimum, 1)

            raise ArgumentError, "#{name}.#{key} must be in #{minimum}..1"
          end
          return unless ordered && scores.values_at(*keys).each_cons(2).any? { |higher, lower| higher < lower }

          raise ArgumentError, "#{name} thresholds must be in descending order"
        end
        private_class_method :validate_scores!

        def self.validate_partner!(partner:, **)
          raise ArgumentError, 'partner must be a hash' unless partner.is_a?(Hash)

          [PARTNER_MAXIMUMS, PARTNER_MINIMUMS].each do |bounds|
            bounds.each do |key, range|
              value = partner[key]
              valid = value.is_a?(Integer) || (range.begin.is_a?(Float) && value.is_a?(Float) && value.finite?)
              raise ArgumentError, "partner.#{key} must be in #{range}" unless valid && range.cover?(value)
            end
          end
          %i[stop_words reference_stop_words].each do |key|
            words = partner[key]
            next if words.is_a?(Array) && words.size <= 512 && words.all? { |word| valid_word?(word: word) }

            raise ArgumentError, "partner.#{key} must contain at most 512 single words of at most 64 bytes"
          end
          raise ArgumentError, 'partner.clarifications_enabled must be boolean' unless [true, false].include?(partner[:clarifications_enabled])

          true
        end

        def self.valid_word?(word:, **)
          word.is_a?(String) && word.bytesize.between?(1, 64) && [Encoding::UTF_8, Encoding::US_ASCII].include?(word.encoding) &&
            word.valid_encoding? && word.match?(/\A[\p{L}\p{N}\p{M}]+\z/)
        end

        private_class_method :valid_word?
      end
    end
  end
end

# GAIA can require the language readers before extension discovery.
Legion::Settings.get.load_module_settings(extensions: { agentic: { language: Legion::Extensions::Agentic::Language.default_settings } })
