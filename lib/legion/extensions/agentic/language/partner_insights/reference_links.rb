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

            RETRIEVAL = /
              \A[¿ ]*(?:
                (?:(?:can|could|would)[ ]you[ ])?(?:please[ ])?(?:show(?:[ ]me)?|display|paste|retrieve|give[ ]me|let[ ]me[ ]see)[ ](?:the|that|your|my)[ ]|
                (?:por[ ]favor,?[ ])?(?:mu[eé]strame|ens[eé]ñame|dame|puedes[ ]mostrarme)[ ](?:la|el|las|los|esa|ese)[ ]|
                (?:montre-moi|affiche|donne-moi|zeig[ ]mir)[ ]|
                (?:请|請)(?:显示|顯示|出示|给我看|給我看)|
                (?:前に|先ほど|以前).+(?:見せて|表示して|提示して)(?:ください)?[。？?]?\z
              )
            /ix
            PREPARED = /
              \b(?:prepared|saved|completed|previous|earlier|finished|drafted|already[ ]made|preparaste|guardaste|anterior|
                terminaste|préparé|préparée|enregistré|vorbereitet|erstellt|preparou)\b
              |(?:作成した|準備した|准备好|準備好)
            /ix
            # Portuguese can omit the recipient and inflect the saved-state
            # marker. Match the entire requested object against a verified
            # title or its original scoped objective.
            NAMED_DISPLAY = /
              \A(?:por[ ]favor,?[ ])?mostre(?:-me)?[ ]+(?<object>.+?)[ ]+
              (?:anterior|que[ ]+(?:voc[eê][ ]+)?preparou|(?:que[ ]+fic(?:ou|aram)[ ]+)?salv[ao]s?)[.!?]?\z
            /x
            CONFLICT = /\b(?:not|never|don't|instead|unless|except|no|nunca|salvo|pero|pas|nicht|nein|não)\b|(?:不要|别|別|ないで)/i

            # This is only a wording check. The host verifies ownership,
            # readiness and current source receipts before supplying a title.
            def self.requested_title?(content:, title:, **origin)
              return false unless Legion::Extensions::Agentic::Language::PartnerSignals.direct_turn?(content:, **origin)

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              boundary = Legion::Extensions::Agentic::Defense::EpistemicVigilance
              return false unless boundary.eligible_text?(text: content, max_bytes: limits[:max_input_bytes])
              return false unless boundary.safe_label?(text: title, max_bytes: limits[:max_value_bytes])
              return false unless title == title.strip && prepared_request?(text: content.strip)

              label, text = [title, content].map { |value| value.strip.unicode_normalize(:nfkc).downcase(:fold) }
              if (display = text.match(NAMED_DISPLAY))
                object = display[:object]
                return object == label || object.sub(/\A[ao]s? +/, '') == label
              end

              pattern = Regexp.escape(label)
              phrase = if label.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT)
                         %r{(?<![/\\])#{pattern}(?![/\\])}
                       else
                         %r{(?<![\p{L}\p{M}\p{N}_./\\-])#{pattern}(?![\p{L}\p{M}\p{N}_/\\-]|\.\p{L})}
                       end
              # The title itself cannot supply the request to show saved work.
              remaining = text.sub(phrase, ' ')
              remaining != text && prepared_request?(text: remaining.strip, title_lookup: false)
            end

            def self.prepared_request?(text:, title_lookup: true, **)
              return false unless text.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding?

              quoted = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUOTED
              clause_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::CLAUSE_BREAK
              text = text.unicode_normalize(:nfkc).downcase(:fold)
              return false if text.match?(quoted) || text.split(clause_break).size != 1
              if title_lookup && (display = text.match(NAMED_DISPLAY))
                return !display[:object].match?(CONFLICT)
              end

              text.match?(RETRIEVAL) && text.match?(PREPARED) && !text.match?(CONFLICT)
            end

            # Asking about a subject alone never requests earlier work.
            def work_requested?
              return false unless @prepared_request

              !@requested_object || @titled_goals&.one? || matching_products.one?
            end

            # Overlap admits only a candidate to the existing semantic review.
            # It establishes neither an instruction to display nor permission.
            def objective_recall_candidate?
              return false if @prepared_request || @incomplete_prior || @clarification

              matches = matching_products
              matches.one? && matches.first[:source] && matches.first[:scope] == (@project_context ? 'project' : 'standing')
            end

            def prepared_request?
              return false if @incomplete_prior || @clarification || @references.values.none? { |row| row[:kind] == 'goal' }

              Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks.prepared_request?(text: @human.strip)
            end

            # Use the title only for the person who supplied it in this
            # request. Do not add title terms to ordinary product ranking.
            def match_requested_titles(prior, limits)
              @prepared_request = prepared_request?
              return unless @prepared_request

              @requested_object = @human.strip.unicode_normalize(:nfkc).downcase(:fold)[NAMED_DISPLAY,
                                                                                        :object]
              matches = prior.each_with_index.filter_map do |raw, index|
                ref = "p#{index + 1}"
                row = @references[ref]
                next unless row && row[:kind] == 'goal' && row[:source] && row[:scope] == (@project_context ? 'project' : 'standing')

                title = field(raw, :verified_title)
                next unless safe_label?(title, limits[:max_value_bytes])
                next unless Legion::Extensions::Agentic::Language::PartnerInsights::ReferenceLinks.requested_title?(content: @human, title: title)

                [ref, title]
              end
              return if matches.empty?

              if matches.one?
                ref, title = matches.first
                @references[ref] = @references.fetch(ref).merge(value: title.dup.freeze)
              end
              @titled_goals = matches.map { |ref,| @references.fetch(ref) }
            end

            def requested_work(raw, turn)
              item = record(raw, %i[ref evidence])
              return unless item && item[:evidence] == @human && evidence?(item.merge(kind: 'question'))

              target = reference(item[:ref])
              return unless target && target[:kind] == 'goal' && target[:source]
              return unless target[:scope] == (@project_context ? 'project' : 'standing')
              return unless turn[:relevant_ids].include?(target[:id])
              return unless matching_products == [target]

              candidate = { ref: target[:id], kind: 'goal', scope: target[:scope], evidence: item[:evidence] }
              candidate[:review_only] = true if @recall_offered
              candidate
            end

            def matching_products
              return @titled_goals if @titled_goals

              query = reference_terms(@human) - @reference_ignored
              goals = @references.values.select do |row|
                next unless row[:kind] == 'goal'

                product = reference_terms(row[:value]) - reference_terms(row[:topic])
                product.intersect?(query)
              end
              return goals.select { |row| named_objective?(row) } if @requested_object
              return goals.reject { |row| partial_subject?(row) } if goals.size <= 1

              # A shared product requires a complete subject in the current
              # request. Rank all matching goals before trusting the nomination.
              best_matches(goals, @human).select do |row|
                subject = reference_terms(row[:topic])
                subject.any? && (subject - query).empty?
              end
            end

            # A single available product does not establish that a
            # partially matching topic is the subject being requested.
            def partial_subject?(row)
              words = terms(@human) - @reference_ignored
              subject = terms(row[:topic]).uniq
              return false if (subject - words).empty?
              return true if subject.intersect?(words)

              subject.intersect?(terms(row[:value])) && !corroborated_objective?(row)
            end

            # A person's name for the product can differ from a goal's
            # shorthand topic. Require the same scoped source to confirm
            # both the objective and a distinct cue already on that goal.
            def corroborated_objective?(row)
              claims = @references.values.select do |prior|
                NEEDS.include?(prior[:kind]) && prior.values_at(:scope, :source,
                                                                :topic) == row.values_at(
                                                                  :scope, :source, :topic
                                                                )
              end
              return false unless claims.one? && row[:source]

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              description = requested_description
              support = reference_terms(claims.first[:value]) - @reference_ignored
              return false if description.size < limits[:min_restatement_terms] || (description - support).any?

              objective = reference_terms(row[:value])
              details = objective & description
              return false if details.size < limits[:min_evidence_words] || details.first != description.first || details != (description & objective)

              cues = @reference_cues.fetch(row[:id], [])
              context = description - details
              context.any? && (context - cues).empty? && details.intersect?(cues)
            end

            # Only the display instruction is removable. In Spanish the
            # person may ask for the whole product before the saved marker.
            def requested_description
              object = @human.strip.unicode_normalize(:nfkc).downcase(:fold).sub(
                RETRIEVAL, ''
              )
              object = object.sub(/(?<=\p{L}) +complet[ao]s? +que +(?=#{PREPARED})/o,
                                  ' ')
              product, _, context = object.partition(PREPARED)
              return [] if terms(product).empty? && terms(context.split.first.to_s).empty?

              # A version, sign or single-letter qualifier must not vanish
              # when converting a name to terms for ordinary ranking.
              text = "#{product} #{context}"
              return [] if text.scan(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::INQUIRY_TERMS).any? { |token| token.size == 1 }

              terms(text).uniq
            end

            # A verified title may differ from the complete task the
            # person originally named. Both subject and object must agree.
            def named_objective?(row)
              return false unless row[:source] && row[:scope] == (@project_context ? 'project' : 'standing')

              object = @requested_object.sub(/\A[ao]s? +/, '')
              subject = row[:topic].unicode_normalize(:nfkc).downcase(:fold)
              objective = row[:value].unicode_normalize(:nfkc).downcase(:fold)
              named_in?(subject, object, phrase: true) && named_in?(object, objective, phrase: true)
            end

            def reference_terms(text)
              terms(text).uniq.reject do |word|
                @filler.key?(word) || (word.length < 3 && !word.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::COMPACT_SCRIPT))
              end
            end

            def relevant_references(aliases)
              rows = @references.values
              ranked = best_matches(rows, @human, allow_cues: true) { conversational_matches(rows, @human) }
              ranked |= @titled_goals if @titled_goals&.one?
              aliases.filter_map { |ref| reference(ref) }.uniq & ranked
            end

            # A diagnostic can test one aspect of a request touching several
            # needs. Only terms already present in the current human input can
            # resolve the tie, and the reviewer must approve that pairing.
            def diagnostic_reference(item, nominated, limits)
              ref = item[:ref]
              target = reference(ref)
              return unless target && target[:source]

              peers = @references.values
              return if peers.count { |row| row.slice(:kind, :topic, :scope) == target.slice(:kind, :topic, :scope) } > 1
              return [target, false] if relevant_references([ref]) == [target]
              return unless nominated.include?(ref) && target[:source] == 'explicit' && NEEDS.include?(target[:kind])
              return unless target[:scope] == (@project_context ? 'project' : 'standing')
              return unless safe_label?(item[:check], limits[:max_evidence_bytes], check: true)

              [target, true] if tied_subject?(item, target, peers, limits)
            end

            def tied_subject?(item, target, peers, limits)
              query = reference_terms(@human) - @reference_ignored
              scores = peers.group_by { |row| match_strength(row, query, false, true) }
              leaders = scores.fetch(scores.keys.max)
              return false unless leaders.size > 1 && leaders.include?(target)

              subject = reference_terms(target[:topic])
              matched = query & reference_terms(item[:check])
              return false unless subject.intersect?(reference_terms(item[:evidence])) && (subject & matched).size >= limits[:min_restatement_terms]

              best_matches(peers, item[:check]) == [target]
            end

            # A concise summary can omit the very terms a person uses to
            # return to a subject. Only use scoped historical cues locally,
            # never to authorize a correction or in the model's prior text.
            def remember_cues(id, labels)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return unless labels.is_a?(Array) && labels.size <= limits[:max_cues]

              @reference_cues[id] = labels.flat_map do |label|
                safe_label?(label, limits[:max_cue_bytes]) ? reference_terms(label) : []
              end.uniq.freeze
            end

            def grounded_reference?(prior, quote)
              peers = @references.values.select { |row| row[:kind] == prior[:kind] }
              candidates = best_matches(peers, quote, review: true) do
                @previous ? best_matches(peers, @previous) : conversational_matches(peers, quote)
              end
              candidates.one? && candidates.first == prior
            end

            # Denying a need can itself affirm that the work has ended.
            # Only a fully named, explicit prior may reach that review.
            def mark_discontinued_need!(turn)
              return unless @single_concept && !@clarification && turn[:concepts].one?

              row = turn[:concepts].first
              return unless row.values_at(:kind, :action, :source) == %w[need resolved explicit]

              prior = @references.values.find { |entry| entry[:id] == row[:ref] }
              return unless current_condition_target?(prior) && prior[:source] == 'explicit'
              return if assistant_echo? || turn.values_at(:preferences, :signals).any?(&:any?)

              grammar = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding
              return unless grammar.echo_text(text: @evidence.fetch(row)) == grammar.echo_text(text: @human)

              object = discontinued_subject(@human.unicode_normalize(:nfkc).downcase(:fold).strip)
              row[:pending_resolution] = true if object && entire_work?(prior, object)
            end

            # A criterion can contain every word of the topic. The object
            # itself must be the topic or a continuous part of the work.
            def entire_work?(prior, object)
              return false unless named_in?(prior[:topic].downcase(:fold), object, phrase: true)

              words = terms(object)
              words.any? && (words == terms(prior[:topic]) || terms(prior[:value]).each_cons(words.size).include?(words))
            end

            def discontinued_subject(text)
              assistant_break = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
              return unless text.lines.one? && text.split(assistant_break).one?
              return if text.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS) ||
                        text.match?(Legion::Extensions::Agentic::Language::PartnerSignals::REVOKE) ||
                        text.match?(Legion::Extensions::Agentic::Language::PartnerSignals::TEMPORARY)

              denial = text.match(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::DENIAL)
              ending = text.match(WITHDRAWN)
              return unless denial && ending && denial.end(0) > ending.begin(0) && ending.end(0) > denial.begin(0)

              prefix = text[0...[ending.begin(0), denial.begin(0)].min]
              first_person = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::FIRST_PERSON
              denial.post_match.strip if prefix.sub(first_person, '').empty?
            end

            # A reply can omit the subject already named in one delivered
            # question. Only the prior and the human's new words can support
            # the scoped correction. Independent review still checks meaning.
            def linked_revision?(item:, prior:, **)
              return false unless @clarification&.key?(:question) && @references.one? && @clarification[:ref] == item[:ref]
              return false unless item[:kind] == 'preference' && item[:action] == 'correct' && prior[:source] == 'explicit'
              return false unless substantive_reply?(text: item[:evidence])
              return false unless safe_label?(item[:value], Legion::Extensions::Agentic::Language.settings[:partner][:max_value_bytes])

              retained = terms(prior[:topic]) | terms(prior[:value])
              revised = terms(item[:value])
              added = revised - retained
              support = terms(item[:evidence]) - @reference_ignored
              revised.intersect?(retained) && added.any? && (added - support).empty?
            end

            def conversational_matches(rows, text)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return [] if @reply_omitted
              return [] unless reference_terms(text.gsub(CONTINUATION, '')).empty?

              current = rows.select { |row| row[:same_thread] }
              if @previous
                matches = best_matches(rows, @previous)
                return matches if matches.any?
              end
              return [] unless text.match?(CONTINUATION)

              current.size <= limits[:max_continuation_references] && current.map { |item| item[:topic] }.uniq.one? ? current : []
            end

            def best_matches(rows, text, review: false, allow_cues: false, **)
              return [] if rows.empty?

              query = reference_terms(text)
              scores = rows.group_by { |row| match_strength(row, query, review, allow_cues) }
              best = scores.keys.max
              # Never fall back to a different record when policy rejects a
              # match or the original wording left multiple candidates tied.
              return yield if best.zero? && block_given?
              return [] if best < Legion::Extensions::Agentic::Language.settings[:partner][:min_match_strength]

              matches = scores.fetch(best)
              filtered = query - @reference_ignored
              return [] if filtered != query && matches.any? { |row| match_strength(row, filtered, review, allow_cues) < best }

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
              supported = anchors.flat_map { |source| reference_terms(source) } - @reference_ignored
              return false unless words.intersect?(supported)

              missing = words - supported
              missing.empty? || @references.values.none? do |row|
                missing.intersect?(reference_terms(row[:topic]) + reference_terms(row[:value]))
              end
            end

            # A second description of a need can arrive as a fresh assertion.
            # A shared subject only nominates a target. The ordinary support
            # checks and independent vote still decide whether to retain it.
            def repeated_assertion(item:, **)
              return item unless item[:action] == 'assert' && item[:ref] == '' && item[:source] == 'inferred'
              return item unless NEEDS.include?(item[:kind]) && item[:scope] != 'turn' && @references.any?
              return unless grounded_fact?(item, nil)

              topic = terms(item[:topic])
              description = terms(item[:value])
              matches = @references.select do |_, row|
                NEEDS.include?(row[:kind]) && row[:scope] == item[:scope] &&
                  matching_description?(prior: row, topic: topic, description: description)
              end
              return item if matches.empty?
              return unless matches.one?

              ref, target = matches.first
              return unless target[:source] == 'inferred'

              linked = item.merge(action: 'support', ref: ref)
              linked if Legion::Extensions::Agentic::Language::PartnerInsights::Contract.valid_confidence?(item: linked)
            end

            def matching_description?(prior:, topic:, description:, **)
              subject = terms(prior[:topic])
              return false unless topic.intersect?(subject)

              details = reference_terms(prior[:value]) - subject
              details.intersect?(description) || terms(prior[:value]) == description
            end

            # A restatement can be independent support for the same obstacle,
            # including a need paraphrased as an opportunity. Mentioning a
            # record, acknowledging it or relying on the assistant is insufficient.
            def support?(item, prior)
              return false unless prior && prior[:kind] != 'goal' && item[:scope] == prior[:scope]
              return false unless same_meaning_group?(item, prior)
              return false if item[:evidence].match?(WITHDRAWN) || denied?(item[:evidence]) || copied?(
                prior[:value], item[:evidence]
              )
              return false unless grounded_restatement?(item, prior)

              proposed = item[:topic] != '' || item[:value] != ''
              !proposed || grounded_fact?(item, nil)
            end

            def same_meaning_group?(item, prior)
              return true if prior[:kind] == item[:kind]

              prior[:source] == 'inferred' && NEEDS.include?(prior[:kind]) && NEEDS.include?(item[:kind])
            end

            def grounded_restatement?(item, prior)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              peers = @references.values.select { |row| same_meaning_group?(item, row) }
              quote = item[:evidence]
              return false unless best_matches(peers, quote) == [prior]

              seen = reference_terms(quote) - @reference_ignored
              subject = reference_terms(prior[:topic])
              detail = reference_terms(prior[:value]) - subject
              subject.intersect?(seen) && detail.intersect?(seen) && seen.size >= limits[:min_restatement_terms]
            end
          end
        end
      end
    end
  end
end
