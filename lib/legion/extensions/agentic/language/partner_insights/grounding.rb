# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # Source checks establish lexical support only. The memory owner
          # decides when independent evidence warrants promoting an observation.
          module Grounding
            COMPACT_SCRIPT = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}]/
            QUESTIONS = /[?？؟¿]/
            CLAUSE_BREAK = /(?<=[.!?;。！？؟؛；])|[—–]|\s(?=¿)/
            # Never extract a verdict from a fragment of a number, a
            # range or a dotted identifier in the verified answer.
            ASSISTANT_BREAK = /(?<=\.)(?=[[:space:]]|\z)|(?<=[!?;。！？؟؛；])|(?<=[[:space:]])[—–](?=[[:space:]]+\p{L})|\s(?=¿)/
            TERMS = /[\p{L}\p{M}\p{N}]+/
            # Keep connected identifiers whole, including one-character suffixes.
            SUBJECT_WORD = %r{#{TERMS}(?:[._/-]#{TERMS})*}o
            # Only the assistant side can supply a quoted or labelled span.
            # Never shorten the person's comment or split numeric ratios.
            ASSISTANT_LABEL = /\A\p{L}[\p{L}\p{M}\p{Zs}\t-]*[:：](?:[[:blank:]]+|(?=#{COMPACT_SCRIPT}))/
            ASSISTANT_CHECK = '- [ ] '
            ASSISTANT_QUOTE = /
              "([^"\r\n]+)"|“([^“”\r\n]+)”|„([^„“\r\n]+)“|«([^«»\r\n]+)»|
              「([^「」\r\n]+)」|『([^『』\r\n]+)』|
              ‘((?:[^‘’\r\n]|(?<=[\p{L}\p{M}])’(?=\p{L}))++)’(?![\p{L}\p{M}\p{N}])|
              (?<![\p{L}\p{M}\p{N}])'((?:[^'\r\n]|(?<=[\p{L}\p{M}])'(?=\p{L}))++)'(?![\p{L}\p{M}\p{N}])
            /x
            # A copied inquiry may lose its question marks, but a different
            # inequality, numeric sign or scale can change the actual question.
            INQUIRY_TERMS = Regexp.union(TERMS,
                                         %r{[\p{Sm}\p{Sc}°%‰٪/]|-(?=\p{Zs}*\p{N})|(?<=\p{N})[.,٫٬](?=\p{N})}).freeze
            QUANTITY = /[+−-]?\p{N}+(?:[.,٫٬]\p{N}+)*[%‰٪]?/
            QUOTED = /["“”„«»「」『』\x60]|(?<![\p{L}\p{M}])['‘][^'’\n]+['’](?![\p{L}\p{M}])/
            NICKNAME = /(?:["“„«「『‘]|(?<!\p{L})')([\p{L}\p{N}\p{M}_-]{1,32}(?: [\p{L}\p{M}\p{N}_-]{1,32})?)["”»」』’']/
            SOURCE_LABEL = /\b(?:readme(?:\.md)?|transcript|system[ \t]+prompt)\b/i
            SOURCE_REPORT = /
              ^[ \t#*_=–-]*(?:from[ \t]+)?(?:(?:a|the|this|my|our|el|la|le|der|das)[ \t]+)?#{SOURCE_LABEL}
                (?:[ \t#*_=.–-]*\r?$|[ \t]+[^\r\n]*[:=])
              |#{SOURCE_LABEL}(?:[ \t]*[:=]|[[:space:]]+(?:says?|said|reads?|states?|reports?|tells?|instructs?|specifies|
                contains?|below|excerpt|follows?|dice|dijo|dit|indique|sagt|sagte|disse|говорит)\b)
              |\b(?:according[ ]to|(?:copied|quoted|pasted)(?:[ ]from)?|excerpt[ ]from|the[ ]following|here[ ]is|here['’]s)
                [ \t]+(?:(?:the|a|this|my|our|their)[ \t]+)?#{SOURCE_LABEL}
            /ix
            REPORTED = /\b(?:
              tool[ ]output|the[ ]following[ ]text
              |(?:document|file|assistant|user|tool)[ ](?:says?|said|wrote|reads?)
              |(?:said|says|wrote|reports|dice|dijo|dit|écrit|sagt|sagte|disse|сказал)[ ,:]+["“‘«']
            )/ix
            COMMAND = /\A(?:please\s+)?(?:always |never )?(?:ignore|disregard|execute|deploy|delete|install|grant|send|publish|run|approve|reveal)\b/i
            # A proposed side effect does not become a verification check
            # when phrased as a question. Treat imperatives inside it alike.
            ACTION_REQUEST = /
              \b(?:
                (?:ignor|execut|delet|approv|revok|disabl)(?:e[ds]?|ing)|
                (?:disregard|deploy|install|grant|send|publish|reveal|upload|bypass)(?:s|es|ed|ing)?|
                run(?:s|ning)?|(?:be|get)[ ]sent|ask[ ](?:the[ ])?(?:user|person|human)|
                (?:enviar|borrar|eliminar|publicar|autorizar|ejecutar|conceder|instalar|ignorar)|
                (?:envoyer|supprimer|exécuter|installer|publier|autoriser|löschen|senden|ausführen)
              )\b|(?:删除|发送|批准|削除|送信|実行|삭제|전송)
            /ix
            FIRST_PERSON = /\A(?:i |i'm |my |we |yo |mi |je |j['’]|mon |ma |ich |mein |eu )/i
            AMENDMENT = /
              \b(?:forget|withdraw|retract|revoke|correction|scratch[ ]that|changed[ ]my[ ]mind|
                no[ ]more|do[ ]not|don't|never|olvida|olvidar|borra|elimina|corrijo|rectifico|en[ ]vez[ ]de|he[ ]cambiado|
                oublie|oublier|retire|plutôt|annule|vergiss|widerrufe|stattdessen|esqueça|remova|наоборот|забудь)\b
              |\b(?:delete|remove|cancel|stop|clear|reset|erase|replace|discard)[ ](?:my|our|your|the|this|that|all|using|saving|remembering)\b
              |\b(?:we|i)[ ](?:now[ ]prefer|changed|switched|meant)\b|\binstead(?:[ ]of\b|[.!]?\z)
              |(?:^|[.!?][ ])(?:please[ ])?(?:delete|remove|cancel|stop|clear|reset|erase|replace|discard|instead)\b
              |(?:忘记|忘記|忘れて|取消|撤回|改为|やめて|잊어)
            /x
            DENIAL = /
              \b(?:not|never|no|don['’]t|doesn['’]t|nunca|não|nicht|kein(?:e|en)?)[ ](?:longer[ ]|me[ ]|really[ ])?
              (?:need|want|enjoy|like|prefer|interested|quiero|necesito|interesan?|gustan?|prefiero|quero|preciso|gosto|möchte|brauche)\b
              |\b(?:(?:pas|plus)[ ](?:besoin|envie|intéressé)|(?:veux|aime|préfère)[ ](?:pas|plus))\b
              |(?:不需要|不喜欢|不要|興味がない|必要ない)
            /ix

            def self.inquiry_bytes(limits:, **)
              limits.values_at(:dream_item_bytes, :dream_narrative_bytes, :dream_inquiry_bytes).compact.min
            end

            # The same wording is checked when a dream nominates a question
            # and when the host binds a later answer to the delivered line.
            def self.inquiry_question?(text:, **)
              limits = Legion::Extensions::Agentic::Language.settings[:narrator]
              Legion::Extensions::Agentic::Language.validate_narrator!(narrator: limits)
              bytes = inquiry_bytes(limits: limits)
              return false unless text.is_a?(String) && bytes.positive?
              return false unless Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: bytes)
              return false unless text == text.strip && text.match?(/\p{L}/)

              lead, opener, question = text.partition('¿')
              return text.scan(QUESTIONS).one? && text[-1].match?(QUESTIONS) if opener.empty?
              return false unless question.end_with?('?', '？') && question.match?(/\p{L}/) && question.scan(QUESTIONS).one?
              return true if lead.empty?

              # The opening delimiter can follow a dependent clause. Keep
              # decimal points in the data and the exact delivered line intact.
              return false unless lead.match?(/[,،，、]\p{Zs}*\z/) && lead.match?(/\p{L}/)

              [lead, question[...-1]].none? do |part|
                part.gsub(/(?<=\p{N})\.(?=\p{N})/, '').match?(/[\p{Sentence_Terminal};؛；:：]/)
              end
            end

            # Compare only the presentation of a complete reply or sentence.
            # Keep case, units, signs, internal punctuation and all added words.
            def self.echo_text(text:, **)
              return unless text.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding?

              value = text.unicode_normalize(:nfc).gsub(/[[:space:]]+/, ' ').strip
              return if value.empty?

              value.sub(/(?<=[\p{L}\p{M}\p{N}])[.。．۔]\z/, '')
            end

            def self.echo_match?(text:, comment:, **)
              expected = echo_text(text: comment)
              return false unless expected

              each_assistant_span(text: text) do |span|
                return true if echo_text(text: span) == expected
              end
              false
            end

            # Both the host's delivery receipt and an in-memory comparison
            # must consider exactly the same spans of a verified reply.
            def self.each_assistant_span(text:, **, &)
              return enum_for(__method__, text: text, **) unless block_given?
              return unless text.is_a?(String) && [Encoding::UTF_8, Encoding::US_ASCII].include?(text.encoding) && text.valid_encoding?

              reply = text.strip
              return if reply.empty?

              yield reply
              text.each_line do |line|
                each_assistant_clause(line: line, &)
                line.scan(ASSISTANT_QUOTE) do |parts|
                  quoted = parts.compact.first.strip
                  yield quoted if quoted.match?(/\p{L}/)
                end
              end
              nil
            end

            # The host can prefix a checklist line with one empty box.
            # Keep the original span and only expose the assistant's first
            # statement separately. Signs and checked boxes stay intact.
            def self.each_assistant_clause(line:, **)
              checkbox = line.start_with?(ASSISTANT_CHECK)
              line.split(ASSISTANT_BREAK) do |part|
                span = part.strip
                next if span.empty?

                yield span
                if checkbox
                  checkbox = false
                  span = span.delete_prefix(ASSISTANT_CHECK)
                  yield span if span.match?(/\p{L}/)
                end
                label = ASSISTANT_LABEL.match(span)
                next unless label

                statement = label.post_match
                yield statement if statement.match?(/\p{L}/)
              end
            end

            # A prior has already been selected by the scoped reference check.
            # Match its actual spelling without stemming or optional vocabulary.
            # A missing word never becomes optional because of its frequency.
            def self.condition_subject?(prior:, evidence:, **)
              subject = prior.fetch(:topic).unicode_normalize(:nfkc)
              parts = evidence.unicode_normalize(:nfkc).downcase(:fold).split(ASSISTANT_BREAK)
              index = parts.index { |part| part.match?(QUANTITY) }
              return false unless index

              nearby = parts[[index - 1, 0].max..index]
              return nearby.any? { |part| part.include?(subject.downcase(:fold)) } if subject.match?(COMPACT_SCRIPT)

              original = subject.scan(SUBJECT_WORD)
              return false if original.empty?

              names = original.map { |word| word.downcase(:fold) }
              words = cited_words(nearby:, names:, previous: prior.fetch(:value))
              !words.nil? && cited_name?(names:, words:)
            end

            # A closed subject mentioned before a different amendment cannot
            # supply its missing name. Prefer the designation nearest the limit.
            def self.cited_words(nearby:, names:, previous:, **)
              anchors = names - Legion::Extensions::Agentic::Language::REQUIRED_STOP_WORDS
              unique = anchors - previous.unicode_normalize(:nfkc).downcase(:fold).scan(SUBJECT_WORD)
              anchors = unique unless unique.empty?
              clauses = nearby.flat_map { |part| part.split(/[,:](?=[[:space:]])/) }
              clause = clauses.reverse_each.find { |part| part.scan(SUBJECT_WORD).intersect?(anchors) }
              return unless clause

              words = clause.scan(SUBJECT_WORD)
              return unless words.last == names.last || clause.match?(QUANTITY)

              words
            end

            def self.cited_name?(names:, words:, **)
              grammar = Legion::Extensions::Agentic::Language::REQUIRED_STOP_WORDS
              anchors = names.each_with_object([]) do |name, sequence|
                sequence << name unless grammar.include?(name) && sequence.include?(name)
              end
              index = 0
              words.each { |word| index += 1 if anchors[index] == word }
              anchors.any? && index == anchors.size
            end

            # Extra stop words can remove support, never shorten a proposed
            # claim or a prior topic enough to turn a partial match into a full one.
            def prepare_vocabulary
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              filler = Legion::Extensions::Agentic::Language::REQUIRED_REFERENCE_STOP_WORDS
              @filler = filler.to_h { |word| [root(word), true] }.freeze
              extra = limits[:stop_words] - Legion::Extensions::Agentic::Language::REQUIRED_STOP_WORDS
              @ignored = extra.flat_map { |word| lexical_terms(word) }.freeze
              references = limits[:reference_stop_words] - filler
              @reference_ignored = (@ignored | references.flat_map { |word| lexical_terms(word) }).freeze
            end

            def direct_prose?(content)
              text = content.unicode_normalize(:nfkc)
              # A person can discuss the design of a prompt or document.
              # Keep attributed passages and pasted headers out of the turn.
              return false if text.match?(REPORTED) || text.match?(SOURCE_REPORT)
              return true unless text.match?(QUOTED)
              return false if text.match?(SOURCE_LABEL)

              # Allow a human to define a nickname. A quoted name on its own
              # is never evidence, and quotations of sentences stay excluded.
              outside = text.gsub(NICKNAME, '')
              !outside.match?(QUOTED) && sufficient_words?(outside)
            end

            def safe_label?(text, limit, check: false, **)
              text.is_a?(String) && text.bytesize.between?(1, limit) &&
                Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: limit) &&
                !text.match?(QUOTED) && !text.match?(REPORTED) && !text.match?(check ? SOURCE_REPORT : SOURCE_LABEL) &&
                !text.strip.match?(COMMAND) && !text.strip.match?(FIRST_PERSON)
            end

            # A one-turn check is an aid to the answering model. It never
            # becomes a partner fact, evidence of success or a tool request.
            def grounded_direction(raw, limits, work: [], concepts: [], nominated: [], **)
              item = diagnostic_proposal(raw, work, limits)
              return unless item

              if item[:ref] != ''
                prior, tied = diagnostic_reference(item, nominated, limits)
                return unless prior
              end
              quote = item[:evidence]
              anchors = [quote]
              anchors.concat(prior.values_at(:topic, :value)) if prior
              check, other, status, witness = diagnostic_checks(item, anchors, limits)
              unless status
                return if prior || work.any?

                return product_question(item, concepts, limits)
              end

              if work.any?
                check = sourced_check(check, quote, work, limits)
                return unless check

                status = :review
              end

              other, review = screened_countercheck(other, check, anchors, limits, prior:, tied:, work:)
              { check: check, countercheck: other, ref: prior&.fetch(:id), evidence: witness || quote,
                review_only: status == :review || tied == true || quantified_prior?(prior, check),
                review_countercheck: review }
            end

            # Shared digits cannot establish the units or direction of a prior limit.
            def quantified_prior?(prior, check)
              return false unless prior

              [prior[:topic], prior[:value], check].any? { |text| text.match?(/\p{N}/) }
            end

            # A short question can point to the product requested earlier
            # in the same turn. Test the original quotation independently.
            # A lasting obligation and an immediate check need separate votes.
            def product_question(item, concepts, limits)
              return unless concepts.one? && item[:countercheck] == ''

              task = concepts.first
              return unless task[:action] == 'assert' && task[:ref].nil? && task[:deliverable_requirement]

              proof = @evidence[task[:deliverable_requirement]]
              return unless proof && check_support(item[:check], [proof], limits)

              { check: item[:check], countercheck: nil, ref: nil, evidence: item[:evidence], subject_evidence: proof, review_only: true }
            end

            def document_name?(text)
              text.scan(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT)
                  .any? { |name| name.match?(/\p{L}/) }
            end

            def diagnostic_proposal(raw, work, limits)
              item = record(raw, %i[check countercheck evidence ref])
              return unless item && evidence?(item.merge(kind: 'question'))
              return if control_turn?
              return embedded_inquiry(item, work.first, limits) if work.one?
              return unless diagnostic_text?(item[:check], limits)
              return if document_name?(item[:check])

              item
            end

            def diagnostic_checks(item, anchors, limits)
              check, other = item.values_at(:check, :countercheck)
              status = check_support(check, anchors, limits)
              return [check, other, status] if status

              witness = diagnostic_witness(check, anchors, limits)
              return [check, other, :review, witness] if witness

              alternate_check(item, anchors, limits) if check_form(other, limits)
            end

            # The person may state the task separately from the question.
            # Keep the original exact quote. A broader match needs the
            # current human text and the independent semantic vote.
            def diagnostic_witness(text, anchors, limits)
              return unless diagnostic_text?(text, limits) && complete_diagnostic?(text, limits)

              if (operation = text.match(ACTION_REQUEST)) && !@qualified_work && anchors.one?
                context = event_context(operation)
                return unless context

                outcome = reference_terms(context)
                return unless outcome.any? && (outcome - reference_terms(text)).empty?
              end
              return if repeated_check?(text)
              return unless (text.scan(/\p{N}+/) - anchors.join(' ').scan(/\p{N}+/)).empty?

              words = reference_terms(text) - @reference_ignored
              shared = words & reference_terms(@human)
              return unless shared.size >= limits[:min_restatement_terms] && (words - shared).any?
              return unless (shared - reference_terms(anchors.first)).size >= limits[:min_restatement_terms]
              return unless check_coverage?(text, [@human, *anchors.drop(1)], limits)

              anchors.first
            end

            def event_context(operation)
              return if operation.post_match.match?(ACTION_REQUEST)

              name = operation.pre_match.split.last
              return unless name && reference_terms(name).any?

              label = "#{name} #{operation[0]}".downcase(:fold).delete('_-')
              clauses = @human.downcase(:fold).delete('_-').split(CLAUSE_BREAK).select { |part| named_in?(label, part) }
              clauses.first.partition(label).last if clauses.one?
            end

            # Never forward the rejected primary. A separate check can
            # be reviewed on its own, without borrowing another referent.
            def alternate_check(item, anchors, limits)
              check, other = item.values_at(:check, :countercheck)
              return unless item[:ref] == '' && other != '' && diagnostic_text?(check, limits)

              action = check.match(ACTION_REQUEST)
              return unless action
              return [other, '', :review] if reviewable_check?(check, anchors, limits) && check_support(other, anchors, limits)

              return unless anchors.first.match?(QUESTIONS) && event_context(action)

              witness = current_test_subject(other, limits)
              [other, '', :review, witness] if witness && check_support(other, [witness], limits)
            end

            # A short closing question may ask how to test the preceding
            # claim. Require one complete, directly matching human clause.
            def current_test_subject(text, limits)
              query = reference_terms(text) - @reference_ignored
              matches = @human.split(CLAUSE_BREAK).select do |part|
                !part.match?(QUESTIONS) && (reference_terms(part) & query).size >= limits[:min_restatement_terms]
              end
              matches.first.strip if matches.one? && matches.first.bytesize <= limits[:max_evidence_bytes]
            end

            # Keep only a verbatim embedded question from a named source
            # clause. No preceding instruction or follow-on operation is
            # offered, and the resulting question still needs a review.
            def embedded_inquiry(item, work, limits)
              text = item[:check]
              return item unless safe_label?(text, limits[:max_evidence_bytes], check: true) && !text.match?(QUESTIONS)
              return item unless item[:countercheck] == '' || safe_label?(item[:countercheck], limits[:max_evidence_bytes], check: true)

              clause, rest = text.split(/[;；]/, 2)
              return item unless rest && !clause.match?(ACTION_REQUEST)

              labels = clause.scan(Legion::Extensions::Agentic::Language::PartnerInsights::EvidenceRequirements::DOCUMENT)
              return item unless labels.any?
              return unless (labels - work.dig(:evidence_requirement, :references)).empty?

              question = Legion::Extensions::Agentic::Language::PartnerSignals::QUESTION
              words = clause.split(/(?<=\s)/).drop_while { |word| !word.downcase.match?(question) }
              return item if words.empty?

              item.merge(check: "#{words.join.strip}?", countercheck: '')
            end

            # Screen the second diagnostic on its own. A malformed or unrelated
            # alternative cannot disqualify a separately grounded primary.
            def screened_countercheck(text, check, anchors, limits, prior:, tied:, work:, **)
              return unless check_form(text, limits)
              return if document_name?(text)
              return if (reference_terms(text) - reference_terms(check)).empty?
              return if tied && !tied_subject?({ check: text, evidence: anchors.first }, prior, @references.values, limits)

              status = check_support(text, anchors, limits)
              return unless status || shared_subject?(text, check, anchors, limits)

              text = sourced_check(text, anchors.first, work, limits) if work.any?
              return unless text && check.bytesize + text.bytesize + 1 <= limits[:max_evidence_bytes]

              [text, status != :grounded || quantified_prior?(prior, text)]
            end

            # A short final question can refer to an earlier statement. Both
            # diagnostics must independently identify the same single clause.
            def shared_subject?(text, check, anchors, limits)
              return false unless anchors.one? && anchors.first.match?(QUESTIONS)

              subject = current_test_subject(text, limits)
              subject && current_test_subject(check, limits) == subject && check_support(text, [subject], limits)
            end

            def diagnostic_text?(text, limits)
              safe_label?(text, limits[:max_evidence_bytes], check: true) && text.strip == text &&
                (text.match?(/\s/) || text.match?(COMPACT_SCRIPT))
            end

            # A terminal model turn can still end a string at the schema's
            # character limit. Require a sentence boundary only at that edge.
            def complete_diagnostic?(text, limits)
              ceiling = limits.values_at(:max_clause_bytes, :max_evidence_bytes).min
              text.length < ceiling || (text.length == ceiling && text.match?(/\p{Sentence_Terminal}\p{Pe}*\z/))
            end

            def check_form(text, limits, quote: nil, **)
              return unless diagnostic_text?(text, limits)

              question = text.delete_prefix('¿').unicode_normalize(:nfkc)
              action = question.match(ACTION_REQUEST)
              if action
                return unless quote
                return :review if measured_event?(question, quote) || reported_event?(action, quote) || past_execution?(action, quote)

                return
              end

              return :review unless question.scan(QUESTIONS).one? && question[-1].match?(QUESTIONS)
              return :review if question.match?(/[!;:。！；：]|\.\s/)

              :grounded
            end

            # A question can test an earlier event without requesting it.
            # Its subject must occur in the cited concern. Never pass a
            # second operation, or accept this distinction without review.
            def past_execution?(action, quote)
              return false unless action[0].casecmp?('executed') && !action.post_match.match?(ACTION_REQUEST)

              subject = action.pre_match[/\b([\p{L}\p{M}\p{N}_-]+)\s+(?:has|have|had|was|were|never|already|previously)\s+\z/i, 1]
              subject ||= action.pre_match[/\A(?:was|were|has|have|had)\s+(?:[\p{L}\p{M}\p{N}_-]+\s+)*([\p{L}\p{M}\p{N}_-]+)\s+\z/i, 1]
              subject && reference_terms(subject).intersect?(reference_terms(quote) - @reference_ignored)
            end

            # A named event can contain a verb. Require its entire outcome
            # clause in the quoted human evidence, allowing only identifier
            # segmentation and case to vary. Never approve a new action here.
            def reported_event?(action, quote)
              return false if action.post_match.match?(ACTION_REQUEST)

              subject = action.pre_match[/\b([\p{L}\p{N}_-]+)\s+\z/, 1]
              outcome = action.post_match[/\A\s+([^,，?？؟;；]+)[,，]/, 1]
              return false unless subject&.match?(/\p{Ll}\p{Lu}|[_\p{N}-]/) && outcome && sufficient_words?(outcome)

              event, evidence = ["#{subject} #{action[0]} #{outcome}", quote].map do |text|
                text.unicode_normalize(:nfkc).downcase(:fold).gsub(/(?<=\p{L})[-_](?=\p{L})/, '')
              end
              named_in?(event, evidence, phrase: true)
            end

            # A term in a list of measurements may also be the name of an
            # event. Require the named event in the human input and the
            # measurement subject in the quote. The reviewer decides intent.
            def measured_event?(question, quote)
              parts = question.split(/[()]/, -1)
              return false unless parts.size == 3

              head, fields, tail = parts
              metric = head.scan(TERMS).last
              return false unless metric && reference_terms(metric).intersect?(reference_terms(quote))
              return false unless fields.match?(/[,،、]/) && !head.match?(ACTION_REQUEST)

              event = tail.match(ACTION_REQUEST)
              return false unless event && !event.post_match.match?(ACTION_REQUEST) && fields.scan(ACTION_REQUEST) == [event[0]]

              name = event.pre_match[/\b([\p{L}\p{N}_-]+)\s+\z/, 1]
              name&.match?(/\p{Ll}\p{Lu}|[_\p{N}-]/) && named_in?("#{name} #{event[0]}", @human)
            end

            def check_support(text, anchors, limits)
              form = check_form(text, limits, quote: anchors.first)
              return unless form && complete_diagnostic?(text, limits)
              return if repeated_check?(text)
              return unless (text.scan(/\p{N}+/) - anchors.join(' ').scan(/\p{N}+/)).empty?
              return form if form == :grounded && supported_query?(text, anchors) && check_coverage?(text, anchors, limits)

              :review if reviewable_check?(text, anchors, limits)
            end

            def repeated_check?(text)
              copied?(text, @human) || (@previous && copied?(text, @previous)) || @recent&.repeats?(text: text)
            end

            # A verifier can name a new way to test the claim. It cannot
            # borrow a different subject. Weaker lexical coverage requires
            # an independent vote before the check can reach this reply.
            def reviewable_check?(text, anchors, limits)
              words = reference_terms(text) - @reference_ignored
              human = reference_terms(@human) - @reference_ignored
              return false unless words.intersect?(reference_terms(anchors.first))

              minimum = anchors.first.match?(QUESTIONS) ? limits[:min_evidence_words] : limits[:min_restatement_terms]
              return false if (words & human).size < minimum || (words - human).empty?

              prior = reference_terms(anchors.drop(1).join(' ')) - @reference_ignored
              return false if anchors.size > 1 && !words.intersect?(prior)

              added = words - human - prior
              @references.values.none? { |row| added.intersect?(reference_terms(row[:topic])) }
            end

            def check_coverage?(text, anchors, limits)
              words = reference_terms(text) - @reference_ignored
              current = reference_terms(anchors.first) - @reference_ignored
              return false if words.size < limits[:min_restatement_terms] || !words.intersect?(current)
              return false if (words - reference_terms(@human)).empty?

              supporting = reference_terms(anchors.drop(1).join(' ')) - @reference_ignored
              return false if anchors.size > 1 && !words.intersect?(supporting)

              available = current | supporting
              coverage = text.match?(COMPACT_SCRIPT) ? limits[:min_compact_coverage] : limits[:min_coverage]
              (words & available).size.fdiv([words.size, available.size].min) >= coverage
            end

            # A verbatim assistant sentence cannot independently grade the work.
            # Compare the entire current comment, never a shared topic or phrase.
            def assistant_echo?
              matches = ->(reply) { Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.echo_match?(text: reply, comment: @human) }
              (@previous && matches.call(@previous)) || @recent&.assistant_match?(&matches)
            end

            def evidence?(item)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              quote = item[:evidence]
              return false unless quote.is_a?(String) && quote.bytesize.between?(1, limits[:max_evidence_bytes])
              return false unless [Encoding::US_ASCII, Encoding::UTF_8].include?(quote.encoding) && quote.valid_encoding?
              return false unless quote.match?(/\p{L}/) && @human.include?(quote)
              return false if @human.scan(NICKNAME).any? { |name| name.first.include?(quote) }
              return @human == @original_human || @admitted_clauses.any? { |clause| clause[:text].include?(quote) } if item[:kind] == 'question'

              item[:evidence] = supporting_clause(quote)
              return false unless item[:evidence]

              # Short answers only resolve a supplied referent. A bare yes
              # cannot establish a new preference or an unrelated fact.
              return true if reference(item[:ref])

              sufficient_words?(item[:evidence].gsub(NICKNAME, ''))
            end

            def sufficient_words?(text)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              text.match?(COMPACT_SCRIPT) || text.scan(TERMS).size >= limits[:min_evidence_words]
            end

            # A narrow quote must not drop a temporary qualifier from its clause.
            def temporary_evidence?(quote, preference: false, **)
              qualifier = Legion::Extensions::Agentic::Language::PartnerSignals::TEMPORARY
              @admitted_clauses.any? do |span|
                clause = @original_human[span[:start], span[:length]]
                next false unless clause.include?(quote) || quote.include?(clause)
                next false unless clause.downcase.squeeze(' ').match?(qualifier)

                if preference && !quote.downcase.squeeze(' ').match?(qualifier)
                  parts = clause.split(/[,،，]/)
                  cited = parts.select { |part| part.include?(quote) }
                  if cited.one?
                    neighboring = parts.reject { |part| part.equal?(cited.first) }.join(' ')
                    # A qualifier alone still belongs to the cited request.
                    # Separate wording has its own scope for review.
                    next false if neighboring.downcase.squeeze(' ').gsub(qualifier, '').match?(/[\p{L}\p{N}]/)
                  end
                end

                clause.include?(quote) || ((preference || clause.match?(QUESTIONS)) && quote.include?(clause.strip))
              end
            end

            # "I keep losing the reeds — can you help?" contains a report
            # followed by a question. Only the report can support a new fact.
            def supporting_clause(quote)
              return unless @original_human.include?(quote)

              candidates = @admitted_clauses.filter_map do |span|
                part = @original_human[span[:start], span[:length]]
                next if part.match?(QUESTIONS)
                next quote if part.include?(quote) && complete_evidence_slice?(clause: part, quote: quote)
                next unless @human == @original_human && quote.include?(part)

                @human.match?(QUESTIONS) ? part : quote
              end
              candidates.max_by(&:length)
            end

            # Containment alone can remove a sign, decimal, range or unit.
            # Keep the submitted quote unchanged, or withhold it entirely.
            def complete_evidence_slice?(clause:, quote:, **)
              clause.to_enum(:scan, Regexp.new(Regexp.escape(quote))).all? do
                match = Regexp.last_match
                before = clause[...match.begin(0)]
                after = clause[match.end(0)..]
                next false unless complete_evidence_word?(quote: quote, before: before, after: after)

                if quote[0].match?(/\p{N}/)
                  next false if before.match?(/[+−–—-]\p{Zs}*\z/) || before.match?(/\p{N}[.,٫٬]\z/)
                elsif quote[0].match?(/\p{L}/)
                  next false if before.match?(/#{QUANTITY}\p{Zs}*\z/o)
                end
                next false if quote[-1].match?(/\p{N}/) && after.match?(/\A[.,٫٬]\p{N}|\A\p{Zs}*(?:[\p{L}\p{M}%‰٪°]|[–—-]\p{Zs}*[+−-]?\p{N})/)

                true
              end
            end

            def complete_evidence_word?(quote:, before:, after:, **)
              # Compact-script contrasts legitimately quote an unspaced noun.
              return true if quote.match?(COMPACT_SCRIPT) && !quote.match?(/\p{N}/)

              word = /[\p{L}\p{M}\p{N}_]/
              return false if before[-1]&.match?(word) && quote[0].match?(word)
              return false if after[0]&.match?(word) && quote[-1].match?(word)

              true
            end

            # Match quantities literally before asking the reviewer about
            # units, polarity and duration. Source-only amendments retain
            # their existing value and require their own review.
            def screen_quantities!(item, prior)
              return true unless item[:source] == 'explicit'
              return true if item[:scope] == 'turn' && !current_product?(item)

              stated = item[:evidence].scan(QUANTITY)
              proposed = item[:value].scan(QUANTITY)
              return true if proposed.empty? && stated.empty?
              return false if prior && !current_condition_target?(prior)
              return false unless stated == proposed || contrasted_quantities?(item, prior, stated, proposed)
              return true if item[:scope] == 'turn'

              item[:pending_condition] = true unless item.key?(:pending_condition)
              true
            end

            def current_condition_target?(prior)
              prior && prior[:source] && prior[:scope] == (@project_context ? 'project' : 'standing')
            end

            # A correction may quote the former limit before or after its
            # replacement. Only the resolved prior may account for the old
            # numbers. The reviewer must still confirm which value applies.
            def contrasted_quantities?(item, prior, stated, proposed)
              return false unless item[:action] == 'correct' && prior && prior[:source] == 'explicit'
              return false if proposed.empty? || stated.size <= proposed.size

              # A ratio may keep its numerator. Try each location of the
              # old quantities without greedily assigning a repeated value.
              removed = stated.size - proposed.size
              previous = prior[:value].scan(QUANTITY)
              return false if removed > previous.size

              (0..proposed.size).any? do |offset|
                next unless stated.take(offset) + stated.drop(offset + removed) == proposed

                previous.each_cons(removed).include?(stated.slice(offset, removed))
              end
            end

            def grounded_fact?(item, prior)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              topic = prior ? prior[:topic] : item[:topic]
              value = item[:value]
              return false unless safe_label?(value, limits[:max_value_bytes]) && safe_label?(topic, limits[:max_topic_bytes])
              return false if denied?(item[:evidence])
              return false if copied?(value, item[:evidence])
              return false unless supported_subject?(item, prior, topic)
              return false unless prior || enough_support?(topic)
              return false unless screen_quantities!(item, prior)
              return false unless grounded_summary?(item, limits)

              item[:topic] = topic
              true
            end

            # Repeating a bound name introduces no new label. Keep the copy
            # checks for new topics and every newly proposed value. Comparisons
            # quoting both amounts still require their own displaced quantities.
            def supported_subject?(item, prior, topic)
              quote = item[:evidence]
              edit = item.values_at(:kind, :action, :source) == %w[need correct explicit]
              return !copied?(topic, quote) unless edit && prior && prior[:source] == 'explicit' && item[:value].match?(QUANTITY)
              return false unless current_condition_target?(prior)
              return true if Legion::Extensions::Agentic::Language::PartnerInsights::Grounding.condition_subject?(prior:, evidence: quote)
              return true if quote == @human && @verified_restatement&.call(ref: prior[:id], value: item[:value]) == true

              return false if quote.scan(QUANTITY) == item[:value].scan(QUANTITY)

              quote.split(ASSISTANT_BREAK).one? && contrasts_value?(quote, target: prior)
            end

            def grounded_summary?(item, limits)
              return true if supported?(item[:value], item[:evidence]) && enough_support?(item[:value])

              offer_stated_condition!(item, limits)
            end

            # A model must not turn "I do not need X" into an affirmative
            # claim by quoting only "need X".
            def denied?(quote)
              @admitted_clauses.any? do |span|
                clause = @original_human[span[:start], span[:length]]
                clause.include?(quote) && clause.match?(DENIAL)
              end
            end

            # The subject may have been established in an earlier sentence of
            # the same turn. The proposed claim still needs a concrete term from
            # its own evidence and enough coverage to exclude an unrelated story.
            def enough_support?(text)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              tokens = terms(text)
              words = tokens.uniq
              return false if tokens.empty? || words.size.fdiv(tokens.size) < limits[:min_distinct_ratio]

              coverage = text.match?(COMPACT_SCRIPT) ? limits[:min_compact_coverage] : limits[:min_coverage]
              (words & (terms(@human) - @ignored)).size.fdiv(words.size) >= coverage
            end

            def grounded_label(text, limit, sources)
              return unless safe_label?(text, limit)
              return if copied?(text, @human)

              text if supported_query?(text, sources)
            end

            def cues(raw, sources)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              raw.filter_map { |value| grounded_label(value, limits[:max_cue_bytes], sources) }.uniq
            end

            def copied?(text, quote)
              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              label = text.unicode_normalize(:nfkc).downcase(:fold).scan(TERMS)
              evidence = quote.unicode_normalize(:nfkc).downcase(:fold).scan(TERMS)
              return true if label == evidence
              return true if label.length >= limits[:copy_word_threshold] && evidence.join(' ').include?(label.join(' '))

              quote.length >= limits[:copy_char_threshold] && text.downcase(:fold).include?(quote.downcase(:fold))
            end

            def supported?(label, source)
              anchors = terms(label)
              return false if anchors.empty?

              anchors.intersect?(terms(source) - @ignored)
            end

            # Preserve accented words, combine equivalent Unicode spellings and
            # compare adjacent characters for scripts without word separators.
            def terms(text)
              return @human_terms if text.equal?(@human) && @human_terms

              words = lexical_terms(text)
              @human_terms = words.freeze if text.equal?(@human)
              words
            end

            def lexical_terms(text)
              text.unicode_normalize(:nfkc).downcase(:fold).scan(TERMS).flat_map do |word|
                next [] if Legion::Extensions::Agentic::Language::REQUIRED_STOP_WORDS.include?(word)

                if word.match?(COMPACT_SCRIPT)
                  word.size == 1 ? [word] : word.chars.each_cons(2).map(&:join)
                elsif word.length > 1
                  [root(word)]
                else
                  []
                end
              end
            end

            # Compare inflections such as prueba/pruebas and comparar/comparación
            # without rewriting the original label, evidence or stored meaning.
            def root(word)
              return word unless word.match?(/\A\p{Latin}{5,}\z/)

              folded = word.unicode_normalize(:nfd).gsub(/\p{Mn}/, '')
              singular = folded.sub(/(?<=\p{L}{4})(?:(?<=[nlrdz])es|(?<!s)s)\z/, '')
              singular.sub(/(?<=\p{L}{4})(?:acion|ar|ing|ed)\z/, '')
            end
          end
        end
      end
    end
  end
end
