# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Language
        class PartnerInsights
          # A proposed challenge is a constraint on one request. Only a
          # separate vote can admit it. It never grants access to a reviewer.
          module ReviewRequirements
            private

            def qualify_review!(item)
              review = record(item[:review_requirement], %i[kind claim evidence])
              return false unless review

              if review == { kind: 'none', claim: '', evidence: '' }
                item.delete(:review_requirement)
                return true
              end

              limits = Legion::Extensions::Agentic::Language.settings[:partner]
              return false unless review[:kind] == 'independent_challenge' && item[:scope] != 'turn' && explicit_work?(item, limits)

              @qualified_work = true
              return false unless evidence?(review.merge(kind: 'question')) && !denied?(review[:evidence])
              return false if source_revision?(item) && !item[:evidence_requirement] && item[:evidence] != review[:evidence]

              claim = review[:claim]
              return false unless safe_label?(claim, limits[:max_value_bytes]) && claim == claim.strip
              return false unless named_in?(claim, review[:evidence], phrase: true) && sufficient_words?(review[:evidence].sub(claim, ''))

              item[:review_requirement] = review.except(:evidence)
              true
            end

            # Older proposals sometimes cite documents as support for a
            # previous need and describe the challenge as new work. Neither
            # can transfer authority. Offer one independently reviewed
            # candidate only when the current task ties both together.
            def propose_combined_work!(turn, proposals, limits)
              return if @qualified_work || !turn[:topic]

              work = turn[:concepts].select { |row| row[:ref].nil? && row[:scope] != 'turn' && explicit_work?(row, limits) }
              return unless work.one?

              item = work.first
              subject = reference_terms(turn[:topic]) & reference_terms(item[:value])
              sources = proposals.grep(Hash).filter_map do |raw|
                proof = document_proposal(raw, item[:scope])
                next unless proof

                sentence = source_statement(proof[:evidence])
                [proof, sentence] if (reference_terms(sentence) & (subject - @reference_ignored)).size >= limits[:min_restatement_terms]
              end
              return if sources.empty?

              # Never retain a bare task because the attached conditions
              # were ambiguous, stale or unsupported.
              turn[:concepts].delete(item)
              return unless sources.one?

              proof, sentence = sources.first
              return unless authorized_labels?(proof)

              reviewed = combined_work(item, turn[:topic], proof, limits)
              return unless reviewed

              @evidence[reviewed] = sentence
              turn[:concepts] << reviewed
            end

            def document_proposal(raw, scope)
              return unless field(raw, :action) == 'support'

              item = concept_fields(raw)
              return unless item && item.values_at(:scope, :source, :topic, :value) == [scope, 'inferred', '', '']
              return unless ReferenceLinks::NEEDS.include?(item[:kind])
              return unless Legion::Extensions::Agentic::Language::PartnerInsights::Contract.valid_confidence?(item: item)

              return unless evidence?(item.merge(kind: 'question'))

              item if item[:evidence].match?(EvidenceRequirements::DOCUMENT)
            end

            def authorized_labels?(item)
              prior = reference(item[:ref])
              return false unless prior && prior[:source] == 'explicit' && prior[:kind] == item[:kind] && prior[:scope] == item[:scope]

              names = item[:evidence].scan(EvidenceRequirements::DOCUMENT)
              names == item[:cues] && @human.scan(EvidenceRequirements::DOCUMENT) == names
            end

            def source_statement(quote)
              prefix = @human[0...@human.index(quote)].split(Grounding::CLAUSE_BREAK, -1).last
              "#{prefix}#{quote}".strip
            end

            def combined_work(item, topic, proof, limits)
              names = proof[:cues]
              source = document_span(names, proof[:evidence], limits)
              return unless source

              quote = @evidence.fetch(item)
              subject = reference_terms(item[:value]) - @reference_ignored
              clauses = item[:cues].select do |cue|
                quote.include?(cue) && (reference_terms(cue) & subject).size >= limits[:min_restatement_terms]
              end
              return unless clauses.one?

              proposal = item.merge(topic: topic, evidence: quote,
                                    evidence_requirement: { source: source, scope: 'work', references: names, evidence: proof[:evidence] },
                                    review_requirement: { kind: 'independent_challenge', claim: clauses.first, evidence: quote })
              return unless qualify_work!(proposal) && qualify_review!(proposal) && grounded_fact?(proposal, nil)

              proposal.except(:evidence)
            end
          end
        end
      end
    end
  end
end
