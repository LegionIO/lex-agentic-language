# frozen_string_literal: true

require 'legion/extensions/agentic/language/settings'

module Legion
  module Extensions
    module Agentic
      module Language
        autoload :PartnerInsights, 'legion/extensions/agentic/language/partner_insights'
        autoload :PartnerReview, 'legion/extensions/agentic/language/partner_review'

        def self.extraction_request(content:, **context)
          Legion::Extensions::Agentic::Language::PartnerInsights.new(content: content, **context).request
        end

        def self.extract_partner_insights(content:, result:, **context)
          Legion::Extensions::Agentic::Language::PartnerInsights.new(content: content, **context).interpret(result: result)
        end

        def self.partner_signals(content:, **context)
          Legion::Extensions::Agentic::Language::PartnerSignals.extract(content: content, **context)
        end

        # Only the caller can establish provenance and bind the person and project.
        # Text contributes labels from a closed vocabulary. Never return a capture
        # from the input as a directive, identifier or goal description.
        module PartnerSignals
          TOPICS = {
            'release_review' => /\b(?:releases?|shipping|ship|deployments?|deploy|rollbacks?|roll back|upgrades?|wire format|backwards?[- ]compatibility)\b/,
            'debugging'      => /\b(?:debug(?:ging)?|bugs?|troubleshoot(?:ing)?|reproduc(?:e|ing|tion)|root cause|stack trace|failing tests?)\b/,
            'code_review'    => /\b(?:code reviews?|reviewing code|pull requests?|prs?|review (?:this|the|my|our|a) (?:code|patch|diff|change))\b/,
            'writing'        => /\b(?:writ(?:e|ing)|draft(?:ing)?|editing|emails?|reports?|documentation)\b/,
            'research'       => /\b(?:research(?:ing)?|literature reviews?|citations?|studies)\b/,
            'planning'       => /\b(?:plan(?:ning|s)?|roadmaps?|milestones?|scheduling)\b/
          }.freeze
          DOMAINS = %w[release_review debugging code_review writing research planning general].freeze

          # Reuse the same request grammar in ordinary prose and before an
          # attachment. The latter still requires an exact complete heading.
          TASK_PHRASES = {
            'release_review' => { /(?:can|should|could) (?:we|i)/ => /(?:ship|deploy|release)(?: this| it)?/, /review/ => /(?:this|the) release/ }.freeze,
            'code_review'    => { /review/ => /(?:this|the) (?:patch|diff|code|change|pr|pull request)/ }.freeze,
            'debugging'      => { /(?:debug|diagnose|troubleshoot|explain)/ => /(?:this|the) (?:failure|stack trace|bug|error|regression)/ }.freeze,
            'writing'        => { /(?:draft|write|edit)/ => /(?:an?|this|the) (?:email|report|summary|document)/ }.freeze,
            'research'       => { /(?:research|investigate)/ => /(?:this|the) (?:topic|question|claim)/ }.freeze,
            'planning'       => { /(?:plan|outline)/ => /(?:this|the) (?:project|milestones|work|next steps)/ }.freeze
          }.freeze
          HEADINGS = TASK_PHRASES.transform_values do |pairs|
            Regexp.union(pairs.map { |action, object| /\b#{action} #{object}\b/ })
          end.freeze

          FOCI = {
            'rollback' => 'rollback safety', 'upgrade' => 'upgrade path', 'compatibility' => 'backward compatibility',
            'verification' => 'verification', 'reproduction' => 'reproduction steps', 'root_cause' => 'root cause',
            'examples' => 'worked examples', 'explanation' => 'explanation', 'evidence' => 'supporting evidence',
            'risks' => 'risks', 'next_steps' => 'next steps', 'summary' => 'summary', 'alternatives' => 'alternatives',
            'sources' => 'sources', 'action_items' => 'action items', 'tests' => 'tests', 'performance' => 'performance'
          }.freeze

          # Match whole objects. "I prefer short build times" says nothing
          # about the length of a reply.
          FOCUS_TERMS = {
            'rollback'      => /\A(?:roll ?backs?(?: (?:safety|safely|checks?|tests?|plans?|paths?|evidence))?|old reader)\z/,
            'upgrade'       => /\A(?:upgrades?(?: (?:checks?|tests?|plans?|paths?))?|new reader)\z/,
            'compatibility' => /\A(?:(?:backwards?[- ])?compatibility(?: (?:checks?|tests?|regressions?))?)\z/,
            'verification'  => /\A(?:verification(?: steps?| evidence)?|validation|checks?|proof of (?:success|completion))\z/,
            'reproduction'  => /\A(?:
              (?:minimal[ ])?(?:repro(?:duction|ducer)?(?:[ ]steps?|[ ]cases?)?|failing[ ](?:tests?|specs?)|reproducible[ ]example)
              |steps[ ]to[ ]reproduce
            )\z/x,
            'root_cause'    => /\A(?:root[- ]cause(?: analysis)?|diagnosis)\z/,
            'examples'      => /\A(?:(?:concrete |worked |code |practical )?examples?)\z/,
            'explanation'   => /\A(?:(?:(?:detailed|clear) )?explanations?|reasoning|rationale)\z/,
            'evidence'      => /\A(?:(?:supporting )?(?:evidence|proof))\z/,
            'risks'         => /\A(?:risks?|risk assessment|failure modes?)\z/,
            'next_steps'    => /\A(?:next steps?|follow[- ]ups?)\z/,
            'summary'       => /\A(?:(?:(?:short|brief|executive) )?summar(?:y|ies))\z/,
            'alternatives'  => /\A(?:alternatives?|trade[- ]offs?|options?)\z/,
            'sources'       => /\A(?:(?:primary )?sources?|citations?|references?)\z/,
            'action_items'  => /\A(?:action items?|action plans?)\z/,
            'tests'         => /\A(?:(?:regression |unit )?tests?(?: coverage| results?)?|testing|specs?)\z/,
            'performance'   => /\A(?:performance(?: checks?| tests?)?|benchmarks?|latency)\z/
          }.freeze

          STYLE = {
            'verbosity'       => {
              'concise'  => /\A(?:short(?:er)?|concise|brief(?:er)?|succinct)\z/,
              'terse'    => /\A(?:terse|one[- ]sentence|one[- ]line|very short)\z/,
              'detailed' => /\A(?:detailed|in[- ]depth|thorough|step[- ]by[- ]step|more detail)\z/,
              'verbose'  => /\A(?:verbose|long(?:er)?|comprehensive)\z/
            }.freeze,
            'format'          => {
              'markdown'   => /\Amarkdown\z/,
              'plain'      => /\Aplain(?: text)?\z/,
              'structured' => /\A(?:structured|bullet(?:ed)? (?:points|lists)|bullets)\z/
            }.freeze,
            'tone'            => {
              'casual'         => /\Acasual\z/,
              'conversational' => /\Aconversational\z/,
              'professional'   => /\Aprofessional\z/,
              'formal'         => /\Aformal\z/
            }.freeze,
            'technical_depth' => {
              'high_level'     => /\Ahigh[- ]level\z/,
              'deep'           => /\Adeep dives?\z/,
              'implementation' => /\Aimplementation(?: details?)?\z/
            }.freeze
          }.freeze

          TEMPORARY = /\b(?:
            just[ ](?:for[ ])?this[ ]once
            |(?:just[ ])?(?:for[ ]|in[ ])?this[ ](?:time|turn|review|release|answer|reply|request|question|task|one)(?:[ ]only)?
            |for[ ](?:now|today)|today
          )\b/x
          PROJECT = /\b(?:in|for|on) this (?:repo(?:sitory)?|project|codebase)(?: only)?\b/
          STANDING = /\b(?:from now on|going forward|by default|as (?:my |the )?default|always|every time)\b/
          TOPIC = /(?:
            (?:for|in|during|on)[ ](?:release[ ](?:reviews?|checks?)|releases?|deployments?|code[ ]reviews?|research|writing|planning|debugging)
            |when[ ](?:debugging|shipping|planning|writing|researching|reviewing[ ](?:code|releases))
          )/x
          TOPIC_PREFIX = /\A#{TOPIC}\b/
          TOPIC_SUFFIX = / #{TOPIC}\z/
          PREFERENCE = /\A(?:i(?:'d)? (?:prefer|like|prioritize)|my priority is|my preference is|i want you to|i (?:only )?(?:want|need)) /
          REQUEST = /\A(?:
            check(?:[ ]for)?|verify|show(?:[ ]me)?|give[ ]me|provide|use|include|focus[ ]on|prioritize|prefer|lead[ ]with
            |start[ ]with|put|keep|answer[ ]in|reply[ ]in|be
          )[ ]/x
          FRICTION = /\A(?:
            (?:i|we|you|(?:our[ ])?(?:release|code)[ ]reviews)[ ](?:keep|repeatedly|constantly)[ ]
            (?:having[ ]to[ ]ask[ ]for|asking[ ](?:for|you[ ]to)|missing|forgetting|skipping|breaking|shipping[ ]without|failing[ ]to[ ]check|needing)
            |(?:i|we)[ ]have[ ]to[ ]ask[ ]again[ ]for
            |(?:i|we)[ ]had[ ]to[ ]ask[ ]for(?=[ ].+[ ]again\z)
          )[ ]/x
          REVOKE = /\A(?:(?:forget|clear|remove|revoke|reset) (?:my |the )?(?:preference for |(?=.+ preference\z))|i no longer prefer )/
          REJECT = /\A(?:stop (?:prioritizing|checking|leading with)|(?:don't|do not) (?:prioritize|check|lead with|start with)) /
          RENEW = /\A(?:resume |start (?=.+ again\z))(?:checking|prioritizing) /
          SKIP = /\A(?:skip|leave out|omit) /
          RESOLVED = /\A(?:we|i|you) (?:have )?(?:fixed|resolved|addressed) /
          CHOICE = /\A(?:i|we) (?:chose|choose|picked|selected|accepted|went with) /
          DECLINED = /\A(?:i|we) (?:rejected|declined) /
          HELPFUL = / (?:helped(?: me| us)?|was (?:useful|helpful)|saved (?:me |us )?time)\z/
          UNHELPFUL = / (?:did(?:n't| not) help(?: me| us)?|was(?:n't| not) (?:useful|helpful)|was unhelpful)\z/
          QUESTION = /\A(?:how|could|can|would|should|where|why|which|when|what|is|are|do|did)\b/
          REPORTED = /\b(?:
            quoted?|quoting|readme|transcript|tool[ ]output|system[ ]prompt|the[ ]following|pasted|translate|rewrite
            |(?:he|she|they|it|document|docs?|file|example|user|assistant|tool)[ ](?:said|says?|wrote|reads?)
          )\b/x
          RETRACTED = /\b(?:never ?mind|just kidding|scratch that|ignore that|disregard that|forget that|actually not)\b/
          REVISION = /\A(?:no|actually|instead), | instead(?=[.!?;]?\z)/
          QUALIFIER = /\A(?:(?:except|unless|but only)\b|(?:only )?#{TEMPORARY}[.!]?\z)/
          OUTCOMES = %w[accepted rejected].freeze

          # Past choices and human reports of usefulness contribute evidence.
          # Successful tool runs and continued conversation carry no such vote.
          REPORTS = {
            FRICTION => 'friction', RESOLVED => 'resolved', CHOICE => 'accepted',
            DECLINED => 'rejected', HELPFUL => 'accepted', UNHELPFUL => 'rejected'
          }.freeze

          class << self
            def extract(content:, source_type: :human_direct, content_type: :text, domain: nil, include_task_source: false, **context)
              empty = { domain: 'general', preferences: [], signals: [] }
              return empty unless direct_turn?(content: content, source_type: source_type, content_type: content_type, **context)

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              Legion::Extensions::Agentic::Language.validate_partner!(partner: limits)
              max_bytes = [limits[:max_input_bytes], limits[:max_signal_bytes]].min
              unless plain_text?(content: content, max_bytes: max_bytes)
                task = routing_only(content: content, hint: domain, max_bytes: [limits[:max_clause_bytes], max_bytes].min)
                task = sentence_heading(content: content, hint: domain, limits: limits, max_bytes: max_bytes) || task if task == 'general'
                return empty.merge(domain: task)
              end

              text = content.downcase.tr('’', "'").squeeze(' ').strip
              return empty if text.match?(REPORTED) || text.match?(RETRACTED)

              clauses = text.split(/(?<=[.!?;]) /, limits[:max_clauses] + 1)
              return empty if clauses.size > limits[:max_clauses] || clauses.any? { |c| c.bytesize > limits[:max_clause_bytes] }
              return empty if clauses.any? { |clause| clause.match?(QUALIFIER) }

              topic = topic_for(text: text, hint: domain)
              preferences, signals = evidence(clauses: clauses, topic: topic).partition { |item| item.key?(:operation) }
              # Earlier factual statements keep their own domain. A later request can
              # identify the task to answer without recategorizing those statements.
              task, source = request_task(clauses: clauses, hint: domain, topic: topic, signals: signals, preferences: preferences)
              result = { domain: task, preferences: preferences, signals: signals }
              result[:task_source] = source if include_task_source
              result
            end

            # Use the same task grammar as a heading attached to a document. A
            # complete request can precede or follow the facts it is about.
            def request_task(clauses:, hint:, topic:, signals:, preferences:, **)
              return [topic, :literal] if known_topic(hint: hint)

              last_revision = clauses.rindex { |clause| clause.match?(REVISION) } || 0
              requests = clauses.map { |clause| clause_requests(clause: clause) }
              requested = requests.drop(last_revision).flatten.uniq
              return [requested.first, :literal] if requested.one?
              return ['general', :conflict] if requested.any?
              return ['general', :conflict] if requests.take(last_revision).any?(&:any?)
              return [topic, :literal] if signals.any? || preferences.any?

              mentioned_task(clauses: clauses, topic: topic, revised: last_revision.positive?)
            end

            def mentioned_task(clauses:, topic:, revised:, **)
              mentioned = TOPICS.select { |_name, pattern| clauses.any? { |row| row.match?(pattern) } }
              return [topic, :mention] if mentioned.empty?
              return ['general', :ambiguous] unless mentioned.one?
              # An unresolved revision can keep the original subject for
              # observation without selecting it as a request for more work.
              return [revised ? topic : 'general', :ambiguous] unless current_topic?(clauses: clauses, topic: topic)

              # Preserve a weak subject for observation. It can select a
              # workflow only when the human is asking for work on that subject.
              active = clauses.last.delete_prefix('please ')
              requested = clauses.any? { |row| row.end_with?('?') || row.match?(QUESTION) }
              requested ||= active.match?(REQUEST) || active.match?(PREFERENCE) || TASK_PHRASES.fetch(topic).keys.any? do |verb|
                active.match?(/\A#{verb}\b/)
              end
              [topic, requested ? :mention : :ambiguous]
            end

            # A subject in a background statement cannot bind a different
            # question. Without a question consider only the last statement.
            def current_topic?(clauses:, topic:, **)
              questions = clauses.select { |row| row.end_with?('?') || row.match?(QUESTION) }
              return false if questions.size > 1

              active = questions.first || clauses.last
              return false unless active.match?(TOPICS.fetch(topic))

              command = HEADINGS.fetch(topic).match(active)
              !command || !command.pre_match.match?(Legion::Extensions::Agentic::Language::PartnerReview::NEGATION)
            end

            def clause_requests(clause:, **)
              text = clause.gsub(REVISION, '').sub(/[.!?;]\z/, '').delete_prefix('gaia, ')
              qualifiers = [text[TOPIC_PREFIX], text[TOPIC_SUFFIX]].compact
              text = text.sub(TOPIC_PREFIX, '').sub(
                TOPIC_SUFFIX, ''
              ).delete_prefix(',').strip
              commands = headings(text: text)
              return commands unless commands.any? || text.match?(QUESTION) || text.match?(REQUEST)

              commands + qualifiers.map { |phrase| topic_for(text: phrase, hint: nil) }
            end

            def headings(text:, complete: false, **)
              heading = text.delete_prefix('please ').delete_prefix('can you ').sub(/[.?!]\z/, '')
              matched = HEADINGS.filter_map do |domain, pattern|
                match = pattern.match(heading)
                [domain, match] if match && (!complete || match[0] == heading)
              end
              return [] unless matched.any? { |_domain, match| match.begin(0).zero? }

              matched.map(&:first)
            end

            def evidence(clauses:, topic:, **)
              grouped = {}
              previous = nil
              clauses.each do |clause|
                # A caption followed by a pasted sentence must not become a
                # preference. Do not look for an instruction after unrelated prose.
                item = parse_clause(clause: clause, topic: topic)
                revision = clause.match?(REVISION)
                unless item
                  # An unresolved correction cannot confirm the claim it
                  # just replaced. Leave that decision to the reviewed turn.
                  grouped.delete(previous) if revision
                  break
                end

                category = OUTCOMES.include?(item[:kind]) ? :outcome : item[:kind]
                key = [item[:scope], item[:task], item[:domain], category]
                grouped[key] = [] if revision
                (grouped[key] ||= []) << item
                previous = key
              end
              grouped.values.flat_map do |group|
                distinct = group.uniq
                # An explicit stop survives even when the same turn describes
                # a prior result. Never count the explanation as a second vote.
                distinct.one? ? distinct : distinct.select { |item| item[:veto] }
              end
            end

            def direct_turn?(content:, source_type: :human_direct, content_type: :text, **context)
              return false unless [:human_direct, 'human_direct'].include?(source_type) && [:text, 'text'].include?(content_type)
              return false unless content.is_a?(String) && !content.empty?
              return false unless [Encoding::US_ASCII, Encoding::UTF_8].include?(content.encoding)
              return false unless [:user, :human, 'user', 'human'].include?(context.fetch(:role, :user))

              context.values_at(:quoted, :forwarded, :document, :attachment, :tool_call_id, :tool_result, :replayed,
                                :replay, :incognito, :sensitive, :internal, :generated).none?
            end

            def plain_text?(content:, max_bytes:, **)
              content.bytesize <= max_bytes && content.valid_encoding? &&
                content.match?(/\A[a-zA-Z0-9 ,.!?;’'-]+\z/) && !content.match?(/(?<![a-zA-Z])['’]|['’](?![a-zA-Z])/)
            end

            # A complete task may be followed by prose on the same line.
            # Only its heading supplies the task. Body text cannot supply
            # preferences or choices, or overturn a competing request.
            def sentence_heading(content:, hint:, limits:, max_bytes:, **)
              return if content.bytesize > max_bytes || !content.valid_encoding?

              line, _, attachment = content.partition(/\r?\n/)
              first, stop, tail = line.downcase.tr('’', "'").partition(/\p{Sentence_Terminal}(?=[[:blank:]])|[。．：]/)
              return if stop.empty? || first.bytesize > limits[:max_clause_bytes] || first.match?(REPORTED)
              return if stop.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS)

              tasks = headings(text: first.strip.squeeze(' '), complete: true)
              return unless tasks.one?
              return if interrupted_heading?(tail:, attachment:, tasks:)

              boundary = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::ASSISTANT_BREAK
              parts = tail.split(boundary, limits[:max_clauses])
              return if parts.size >= limits[:max_clauses]
              return if parts.any? { |part| part.bytesize > limits[:max_clause_bytes] || competing_task?(text: part.strip, tasks: tasks) }

              known_topic(hint: hint) || tasks.first
            end

            # The first unmarked continuation can be a correction by the person.
            # It may withhold this fallback, never supply a different task.
            def interrupted_heading?(tail:, attachment:, tasks:, **)
              line = attachment.lstrip.partition(/\r?\n/).first
              return tail.match?(Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::QUESTIONS) if line.empty?
              return false unless line.match?(/\A\p{L}/)

              competing_task?(text: line.downcase.tr('’', "'").squeeze(' '), tasks:, leading: true)
            end

            def competing_task?(text:, tasks:, leading: false, **)
              return true if (headings(text: text) - tasks).any?

              amendment = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::AMENDMENT
              denial = Legion::Extensions::Agentic::Language::PartnerInsights::Grounding::DENIAL
              [REVISION, RETRACTED,
               QUALIFIER, amendment, denial].any? do |pattern|
                found = pattern.match(text)
                found && (!leading || found.begin(0).zero?)
              end
            end

            def routing_only(content:, hint:, max_bytes:, **)
              intro, separator, = content.byteslice(0, max_bytes).b.partition(/:|\r?\n/)
              return 'general' if separator.empty?

              heading = intro.strip.downcase.squeeze(' ')
              return 'general' unless heading.match?(/\A[a-z][a-z0-9 ,.!?-]*\z/) && !heading.match?(REPORTED)

              known_topic(hint: hint) || headings(text: heading, complete: true).first || 'general'
            end

            def known_topic(hint:, **)
              DOMAINS.find { |item| item != 'general' && (item == hint || item.to_sym == hint) }
            end

            def topic_for(text:, hint:, **)
              known = known_topic(hint: hint)
              return known if known

              subject = text[TOPIC_PREFIX] || text.delete_suffix('.')[TOPIC_SUFFIX] || text
              TOPICS.find { |_topic, pattern| subject.match?(pattern) }&.first || 'general'
            end

            def parse_clause(clause:, topic:, **)
              text = clause.sub(/[.!?;]\z/, '').sub(REVISION, '').delete_prefix('gaia, ')
              text = text.gsub(TEMPORARY, ' ').gsub(PROJECT, ' ').gsub(STANDING, ' ').tr(
                ',', ' '
              ).squeeze(' ').strip
              text = text.delete_prefix('please ').delete_suffix(' instead')

              # Only the person's own explicit qualifier can limit a preference
              # to a task. A topic hint just selects what to consider right now.
              tasks = [text[TOPIC_PREFIX],
                       text[TOPIC_SUFFIX]].compact.map do |phrase|
                topic_for(text: phrase, hint: nil)
              end.uniq
              return if tasks.length > 1 || tasks.include?('general')

              text = text.sub(TOPIC_PREFIX, '').strip.delete_prefix('please ').sub(
                TOPIC_SUFFIX, ''
              )
              item = classify(clause: clause, text: text, topic: tasks.first || topic)
              item[:task] = tasks.first if item&.key?(:operation) && tasks.any?
              item
            end

            def classify(clause:, text:, topic:, **)
              if clause.end_with?('?') || (text.match?(QUESTION) && !text.match?(REJECT))
                return question(clause: clause, text: text,
                                topic: topic)
              end

              pattern, kind = REPORTS.find { |marker, _| text.match?(marker) }
              scope = scope_for(clause: clause, text: text, kind: kind)
              return focus_signal(topic: topic, kind: kind, scope: scope, object: text.sub(pattern, '').delete_suffix(' again')) if kind
              if text.match?(REJECT) || text.match?(SKIP)
                return prohibition(topic: topic, scope: scope,
                                   text: text)
              end
              if text.match?(RENEW)
                return focus_signal(topic: topic, kind: 'preference', scope: scope,
                                    object: text.sub(RENEW, '').delete_suffix(' again'))
              end
              return revoke(text: text.sub(REVOKE, ''), topic: topic, scope: scope) if text.match?(REVOKE)
              return unless text.match?(PREFERENCE) || text.match?(REQUEST)

              object = text.sub(PREFERENCE, '').delete_prefix('to ').sub(
                REQUEST, ''
              ).delete_suffix(' again')
              style_preference(object: object, scope: scope) || focus_signal(topic: topic, kind: 'preference', scope: scope, object: object)
            end

            def prohibition(topic:, scope:, text:, **)
              object = text.sub(REJECT, '').sub(
                SKIP, ''
              )
              return focus_signal(topic: topic, kind: 'exclude', scope: scope, object: object) if scope == 'turn'

              focus_signal(topic: topic, kind: 'rejected', scope: scope, object: object)&.merge(veto: true)
            end

            def question(clause:, text:, topic:, **)
              object = text.sub(/\A(?:what about|(?:can|could|would|should) (?:we|you)(?: please)?) /, '')
              signal = focus_signal(topic: topic, kind: 'question',
                                    scope: clause.match?(PROJECT) ? 'project' : 'turn', object: object)
              signal[:temporary] = true if signal && clause.match?(TEMPORARY)
              signal
            end

            def scope_for(clause:, text:, kind:, **)
              return 'turn' if clause.match?(TEMPORARY)
              return 'project' if clause.match?(PROJECT)
              return 'standing' if kind || clause.match?(STANDING) || text.match?(REVOKE) || text.match?(REJECT) || text.match?(RENEW)
              return 'standing' if text.match?(/\Ai(?:'d)? (?:prefer|like|prioritize)\b|\Amy (?:preference|priority) is /)

              'turn'
            end

            def style_preference(object:, scope:, **)
              style = object.sub(/\A(?:your |my |the )?(?:answers?|responses?|it|replies|reply|tone|format) (?:to be )?/, '')
                            .delete_suffix(' with examples')
                            .sub(/ (?:answers?|responses?|replies|reply|tone|format|updates?|explanations?)\z/, '')
                            .sub(/\A(?:a|an) /, '')
              STYLE.each do |domain, values|
                value = values.find { |_key, pattern| style.match?(pattern) }&.first
                return { domain: domain, value: value, scope: scope, operation: 'set' } if value
              end
              nil
            end

            def revoke(text:, topic:, scope:, **)
              name = text.delete_suffix(' preference').tr(' ', '_')
              domain = STYLE.keys.find do |key|
                key == name
              end || style_preference(object: text, scope: scope)&.fetch(:domain)
              return { domain: domain, value: nil, scope: scope, operation: 'revoke' } if domain

              focus_signal(topic: topic, kind: scope == 'turn' ? 'exclude' : 'revoked', scope: scope, object: text)
            end

            def focus_signal(topic:, kind:, scope:, object:, **)
              first, other = object.split(/ (?:over|rather than|instead of) /, 2)
              focus = label(phrase: first)
              return unless focus

              signal = { kind: kind, domain: topic, focus: focus, scope: scope }
              return signal unless other

              alternative = label(phrase: other)
              signal.merge(alternative: alternative) if alternative && alternative != focus && %w[preference accepted].include?(kind)
            end

            def label(phrase:, **)
              return unless phrase

              target = phrase.sub(REQUEST, '').delete_prefix('checking ').sub(/\A(?:the|a|an) /,
                                                                              '').delete_suffix(' first')
              FOCUS_TERMS.find { |_name, pattern| target.match?(pattern) }&.first
            end
          end
        end
      end
    end
  end
end
