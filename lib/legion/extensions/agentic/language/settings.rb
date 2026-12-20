# frozen_string_literal: true

require 'legion/settings'

module Legion
  module Extensions
    module Agentic
      module Language
        extend Legion::Settings::Helper

        def self.default_settings(**)
          {
            narrator: {
              dream_history_limit: 3, dream_item_limit: 4,
              dream_item_bytes: 768, dream_narrative_bytes: 1536, dream_prompt_bytes: 8192
            },
            partner:  {
              max_input_bytes: 8192, max_request_bytes: 32_768, max_prior: 10,
              max_previous_response_bytes: 2048, max_reply_bytes: 320,
              max_items: 4, max_cues: 6, max_topic_bytes: 120, max_value_bytes: 320,
              max_cue_bytes: 64, max_evidence_bytes: 768,
              max_signal_bytes: 4096, max_clauses: 8, max_clause_bytes: 384,
              min_assert_confidence: 0.5, min_action_confidence: 0.8, min_approach_confidence: 0.8,
              min_evidence_words: 2, min_distinct_ratio: 0.5, min_coverage: 1.0 / 3, min_compact_coverage: 0.2,
              min_match_strength: 1, min_restatement_terms: 3, max_continuation_references: 2,
              copy_word_threshold: 6, copy_char_threshold: 20,
              stop_words: %w[
                the this that for are with please need want like always prefer again would user their at my we it of in
                an and our your as me am is be to on from was they can have some any
                para las los una del por que quiero necesito prefiero gusta el en la de un con ese esa eso esta este mi no
                al nos se su sus cada entre como si
                les des pour avec mon une du le je veux toujours prefere cette
                die und das ein eine den der mit ich auf für möchte
                uma com dos preciso da do eu
              ],
              reference_stop_words: %w[
                about actually again already are as at can could do did for from have help how if in is it like me might more now
                of on one or our please should show some still tell than that their them there these this those us was what when
                which why will with would you your yes yesterday
                algo ayuda ayudame ayudarme ayudar cada como cual cuando donde es esta está esto hacer hay me mejor nada otra otro para por puede puedes
                que qué quiero realidad si sobre tan te tener tengo tiempo una vez ya podemos preparar preparamos preparaste
                prepare preparation day week weekly today tomorrow monday tuesday wednesday thursday friday saturday sunday
                dia día semana semanal hoy manana mañana lunes martes miércoles jueves viernes sabado sábado domingo
                au avec ca ce cela celui celle cette dans est et il la le les lui mais me mieux moi nous ou pas plus pour quel
                quelle sur tu une vous
              ]
            }
          }
        end
      end
    end
  end
end
