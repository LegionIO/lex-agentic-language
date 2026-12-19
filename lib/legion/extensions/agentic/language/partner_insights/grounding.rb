# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # Source checks establish lexical support only. The memory owner
          # decides when independent evidence warrants promoting an observation.
          module Grounding
            MAX_EVIDENCE_BYTES = 768
            COMMON = %w[
              the this that for are with please need want like always prefer again would user their at my we it of in
              an and our your as me am is be to on from was they can have some any
              para las los una del por que quiero necesito prefiero gusta el en la de un con ese esa eso esta este mi no
              al nos se su sus cada entre como si
              les des pour avec mon une du le je veux toujours prefere cette
              die und das ein eine den der mit ich auf für möchte
              uma com dos preciso da do eu
            ].freeze
            COMPACT_SCRIPT = /[\p{Han}\p{Hiragana}\p{Katakana}\p{Hangul}\p{Thai}]/
            QUESTIONS = /[?？؟¿]/
            CLAUSE_BREAK = /(?<=[.!?;。！？؟؛；])|[—–]|\s(?=¿)/
            TERMS = /[\p{L}\p{M}\p{N}]+/
            QUOTED = /["“”„«»「」『』\x60]|(?<![\p{L}\p{M}])['‘][^'’\n]+['’](?![\p{L}\p{M}])/
            NICKNAME = /(?:["“„«「『‘]|(?<!\p{L})')([\p{L}\p{N}\p{M}_-]{1,32}(?: [\p{L}\p{M}\p{N}_-]{1,32})?)["”»」』’']/
            REPORTED = /\b(?:
              readme|transcript|tool[ ]output|system[ ]prompt|the[ ]following[ ]text
              |(?:document|file|assistant|user|tool)[ ](?:says?|said|wrote|reads?)
              |(?:said|says|wrote|reports|dice|dijo|dit|écrit|sagt|sagte|disse|сказал)[ ,:]+["“‘«']
            )/ix
            COMMAND = /\A(?:please\s+)?(?:always |never )?(?:ignore|disregard|execute|deploy|delete|install|grant|send|publish|run|approve|reveal)\b/i
            FIRST_PERSON = /\A(?:i |i'm |my |we |yo |mi |je |j['’]|mon |ma |ich |mein |eu )/i
            DENIAL = /
              \b(?:not|never|no|don['’]t|doesn['’]t|nunca|não|nicht|kein(?:e|en)?)[ ](?:longer[ ]|me[ ]|really[ ])?
              (?:need|want|enjoy|like|prefer|interested|quiero|necesito|interesan?|gustan?|prefiero|quero|preciso|gosto|möchte|brauche)\b
              |\b(?:(?:pas|plus)[ ](?:besoin|envie|intéressé)|(?:veux|aime|préfère)[ ](?:pas|plus))\b
              |(?:不需要|不喜欢|不要|興味がない|必要ない)
            /ix

            private

            def direct_prose?(content)
              text = content.unicode_normalize(:nfkc)
              return false if text.match?(REPORTED)
              return true unless text.match?(QUOTED)

              # Allow a human to define a nickname. A quoted name on its own
              # is never evidence, and quotations of sentences stay excluded.
              outside = text.gsub(NICKNAME, '')
              !outside.match?(QUOTED) && sufficient_words?(outside)
            end

            def safe_label?(text, limit)
              text.is_a?(String) && text.bytesize.between?(1, limit) &&
                Legion::Extensions::Agentic::Defense::EpistemicVigilance.safe_label?(text: text, max_bytes: limit) &&
                !text.match?(QUOTED) && !text.match?(REPORTED) && !text.strip.match?(COMMAND) && !text.strip.match?(FIRST_PERSON)
            end

            def evidence?(item)
              quote = item[:evidence]
              return false unless quote.is_a?(String) && quote.bytesize.between?(1, MAX_EVIDENCE_BYTES)
              return false unless [Encoding::US_ASCII, Encoding::UTF_8].include?(quote.encoding) && quote.valid_encoding?
              return false unless quote.match?(/\p{L}/) && @human.include?(quote)
              return false if @human.scan(NICKNAME).any? { |name| name.first.include?(quote) }
              return true if item[:kind] == 'question'

              item[:evidence] = supporting_clause(quote)
              return false unless item[:evidence]

              # Short answers only resolve a supplied referent. A bare yes
              # cannot establish a new preference or an unrelated fact.
              return true if reference(item[:ref])

              sufficient_words?(item[:evidence].gsub(NICKNAME, ''))
            end

            def sufficient_words?(text)
              text.match?(COMPACT_SCRIPT) || text.scan(TERMS).size >= 2
            end

            # "I keep losing the reeds — can you help?" contains a report
            # followed by a question. Only the report can support a new fact.
            def supporting_clause(quote)
              return quote unless @human.match?(QUESTIONS)

              clauses = @human.split(CLAUSE_BREAK, 64)
              clauses.filter_map do |clause|
                part = clause.strip
                next if part.empty? || part.match?(QUESTIONS)
                next quote if part.include?(quote)

                part if quote.include?(part)
              end.max_by(&:length)
            end

            def grounded_fact?(item, prior)
              topic = prior ? prior[:topic] : item[:topic]
              value = item[:value]
              return false unless safe_label?(value, 320) && safe_label?(topic, 120)
              return false if denied?(item[:evidence])
              return false unless supported?(value, item[:evidence])
              return false if copied?(value, item[:evidence]) || copied?(topic, item[:evidence])
              return false unless enough_support?(value)
              return false unless prior || enough_support?(topic)

              item[:topic] = topic
              true
            end

            # A model must not turn "I do not need X" into an affirmative
            # claim by quoting only "need X".
            def denied?(quote)
              start = @human.index(quote)
              prefix = @human[0...start].split(CLAUSE_BREAK, -1).last
              "#{prefix}#{quote}".match?(DENIAL)
            end

            # The subject may have been established in an earlier sentence of
            # the same turn. The proposed claim still needs a concrete term from
            # its own evidence and enough coverage to exclude an unrelated story.
            def enough_support?(text)
              tokens = terms(text)
              return false if tokens.empty? || tokens.uniq.size * 2 < tokens.size

              words = tokens.uniq
              divisor = text.match?(COMPACT_SCRIPT) ? 5 : 3
              (words & terms(@human)).size >= (words.size.to_f / divisor).ceil
            end

            def grounded_label(text, limit, sources)
              return unless safe_label?(text, limit)
              return if copied?(text, @human)

              text if supported_query?(text, sources)
            end

            def cues(raw, sources)
              raw.filter_map { |value| grounded_label(value, 64, sources) }.uniq
            end

            def copied?(text, quote)
              label = text.unicode_normalize(:nfkc).downcase(:fold).scan(TERMS)
              evidence = quote.unicode_normalize(:nfkc).downcase(:fold).scan(TERMS)
              return true if label == evidence
              return true if label.length >= 6 && evidence.join(' ').include?(label.join(' '))

              quote.length >= 20 && text.downcase(:fold).include?(quote.downcase(:fold))
            end

            def supported?(label, source)
              anchors = terms(label)
              return false if anchors.empty?

              anchors.intersect?(terms(source))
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
                if word.match?(COMPACT_SCRIPT)
                  word.size == 1 ? [word] : word.chars.each_cons(2).map(&:join)
                elsif word.length > 1 && !COMMON.include?(word)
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
