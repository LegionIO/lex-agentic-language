# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # A model can nominate a candidate from this snapshot. It cannot
          # supply its own record ID or make unrelated information relevant.
          module ReferenceLinks
            NEEDS = %w[need opportunity].freeze
            FILLER = %w[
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
            CONTINUATION = /
              \b(?:this[ ]one|that[ ]one|that|those|the[ ](?:first|other|same|second)[ ]one|it|instead|again|continue|more|
                ese|esa|eso|esto|aquel|aquella|otra[ ]vez|celui|celle|cela|ça|encore|das|dieses|wieder)\b
              |(?:それ|これ|あれ|これで|那个|那個|这个|這個|그것|이것|ذلك|هذا)
            /ix
            WITHDRAWN = /
              \b(?:no[ ]longer|already[ ](?:fixed|resolved|solved)|ya[ ]no|ya[ ](?:resuelto|solucionado)|
                plus[ ]de[ ]problème|déjà[ ](?:réglé|résolu)|nicht[ ]mehr|schon[ ]gelöst)\b
              |(?:已经解决|已解决|已解決|解決済み|もう必要ない)
            /ix

            private

            def reference_terms(text)
              @filler ||= FILLER.to_h { |word| [root(word), true] }.freeze
              terms(text).uniq.reject do |word|
                @filler.key?(word) || (word.length < 3 && !word.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT))
              end
            end

            def relevant_references(aliases)
              rows = @references.values
              ranked = best_matches(rows, @human, allow_cues: true)
              ranked = conversational_matches(rows, @human) if ranked.empty?
              aliases.filter_map { |ref| reference(ref) }.uniq & ranked
            end

            # A concise summary can omit the very terms a person uses to
            # return to a subject. Only use scoped historical cues locally,
            # never to authorize a correction or in the model's prior text.
            def remember_cues(id, labels)
              return unless labels.is_a?(Array) && labels.size <= Legion::Extensions::Agentic::Language::PartnerInsights::MAX_CUES

              @reference_cues[id] = labels.flat_map do |label|
                safe_label?(label, 64) ? reference_terms(label) : []
              end.uniq.freeze
            end

            def grounded_reference?(prior, quote)
              peers = @references.values.select { |row| row[:kind] == prior[:kind] }
              candidates = best_matches(peers, quote, review: true)
              candidates = best_matches(peers, @previous) if candidates.empty? && @previous
              candidates = conversational_matches(peers, quote) if candidates.empty? && !@previous
              candidates.one? && candidates.first == prior
            end

            def conversational_matches(rows, text)
              return [] unless reference_terms(text.gsub(CONTINUATION, '')).empty?

              current = rows.select { |row| row[:same_thread] }
              if @previous
                matches = best_matches(rows, @previous)
                return matches if matches.any?
              end
              return [] unless text.match?(CONTINUATION)

              current.size <= 2 && current.map { |item| item[:topic] }.uniq.one? ? current : []
            end

            def best_matches(rows, text, review: false, allow_cues: false)
              return [] if rows.empty?

              query = reference_terms(text)
              return [] if query.empty?

              scores = rows.group_by { |row| match_strength(row, query, review, allow_cues) }
              best = scores.keys.max
              return [] if best.zero?

              matches = scores.fetch(best)
              return [] if best < 4 && matches.map { |row| row[:topic] }.uniq.size > 1
              return specific_topics(matches) if best == 4 && matches.size > 1

              matches
            end

            # "Inventory reports" is more specific than "reports". Do not
            # choose between different topics that each match in full.
            def specific_topics(rows)
              by_terms = rows.group_by { |row| reference_terms(row[:topic]) }
              by_terms.reject do |topic, _|
                by_terms.keys.any? { |other| other.size > topic.size && (topic - other).empty? }
              end.values.flatten
            end

            # Full topic alignment outranks a shared word in the value. A
            # partial, ambiguous match never authorizes the model's favorite.
            def match_strength(row, query, review, allow_cues)
              subject = reference_terms(row[:topic])
              matches = subject & query
              return 4 if matches.any? && matches.size == subject.size
              return 3 if matches.size >= 2

              details = reference_terms(row[:value]) & query
              return 2 if matches.any? && (query.one? || (details - matches).any?)
              return 1 if details.size >= 2 || ((review || query.one?) && details.any? { |word| word.size >= 5 })

              if allow_cues
                contextual = @reference_cues.fetch(row[:id], []) & query
                return 1 if (contextual | details | matches).size >= 2 && contextual.any?
              end

              0
            end

            # Omit cues that could reintroduce an unrelated prior by appending
            # a novel search term to a word from the human.
            def supported_query?(label, anchors)
              words = reference_terms(label)
              supported = anchors.flat_map { |source| reference_terms(source) }
              return false unless words.intersect?(supported)

              missing = words - supported
              missing.empty? || @references.values.none? do |row|
                missing.intersect?(reference_terms(row[:topic]) + reference_terms(row[:value]))
              end
            end

            # A restatement can be independent support for the same obstacle,
            # including a need paraphrased as an opportunity. Mentioning a
            # record, acknowledging it or relying on the assistant is insufficient.
            def support?(item, prior)
              return false unless prior && prior[:kind] != 'goal' && item[:scope] == prior[:scope]
              return false unless same_meaning_group?(item, prior)
              return false if item[:evidence].match?(WITHDRAWN) || denied?(item[:evidence]) || copied?(prior[:value], item[:evidence])
              return false unless grounded_restatement?(item, prior)

              proposed = item[:topic] != '' || item[:value] != ''
              !proposed || grounded_fact?(item, nil)
            end

            def same_meaning_group?(item, prior)
              return true if prior[:kind] == item[:kind]

              prior[:source] == 'inferred' && NEEDS.include?(prior[:kind]) && NEEDS.include?(item[:kind])
            end

            def grounded_restatement?(item, prior)
              peers = @references.values.select { |row| same_meaning_group?(item, row) }
              quote = item[:evidence]
              return false unless best_matches(peers, quote) == [prior]

              seen = reference_terms(quote)
              subject = reference_terms(prior[:topic])
              detail = reference_terms(prior[:value]) - subject
              subject.intersect?(seen) && detail.intersect?(seen) && seen.size > 2
            end
          end
        end
      end
    end
  end
end
