# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module BeliefRevision
          module Runners
            module BeliefRevision
              include Legion::Logging::Helper
              include Helpers::Constants
              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def add_belief(proposition:, domain: :general, credence: DEFAULT_CREDENCE, **)
                belief = network.add_belief(proposition: proposition, domain: domain, credence: credence)
                unless belief
                  log.warn('action=add_belief reason=limit_reached')
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=add_belief belief_id=#{belief.id} credence=#{belief.credence}" }
                { success: true, belief_id: belief.id, credence: belief.credence.round(4) }
              end

              def submit_evidence(belief_id:, evidence_type:, content:, direction: :support,
                                  weight: EVIDENCE_WEIGHT, source: :unknown, **)
                ev = network.add_evidence(
                  belief_id: belief_id, evidence_type: evidence_type, content: content,
                  direction: direction, weight: weight, source: source
                )
                unless ev
                  log.warn('action=submit_evidence reason=not_found_or_full')
                  return { success: false, reason: :not_found_or_full }
                end

                belief = network.beliefs[belief_id]
                log.info { "action=submit_evidence evidence_id=#{ev.id} belief_id=#{belief_id} credence=#{belief.credence}" }
                { success: true, evidence_id: ev.id, belief_credence: belief.credence.round(4) }
              end

              def link_beliefs(from_id:, to_id:, link_type:, **)
                result = network.link_beliefs(from_id: from_id, to_id: to_id, link_type: link_type)
                unless result
                  log.warn('action=link_beliefs reason=invalid_or_limit')
                  return { success: false, reason: :invalid_or_limit }
                end

                log.info { "action=link_beliefs from=#{from_id} to=#{to_id} type=#{link_type}" }
                { success: true, from: from_id, to: to_id, link_type: link_type }
              end

              def revise_belief(belief_id:, new_credence:, **)
                belief = network.revise_belief(belief_id: belief_id, new_credence: new_credence)
                unless belief
                  log.warn('action=revise_belief reason=not_found')
                  return { success: false, reason: :not_found }
                end

                log.info { "action=revise_belief belief_id=#{belief_id} state=#{belief.state}" }
                { success: true, belief_id: belief_id, credence: belief.credence.round(4), state: belief.state }
              end

              def belief_status(belief_id:, **)
                belief = network.beliefs[belief_id]
                unless belief
                  log.warn('action=belief_status reason=not_found')
                  return { success: false, reason: :not_found }
                end

                log.debug { "action=belief_status state=#{belief.state}" }
                { success: true }.merge(belief.to_h)
              end

              def find_contradictions(**)
                pairs = network.contradictions
                log.debug { "action=find_contradictions count=#{pairs.size}" }
                { success: true, contradictions: pairs, count: pairs.size }
              end

              def beliefs_in_domain(domain:, **)
                beliefs = network.beliefs_in(domain: domain)
                log.debug { "action=beliefs_in_domain count=#{beliefs.size}" }
                { success: true, beliefs: beliefs, count: beliefs.size }
              end

              def coherence_report(**)
                log.debug { "action=coherence_report links=#{network.links.size}" }
                { success: true, coherence: network.coherence_score.round(4),
                  believed: network.believed.size, disbelieved: network.disbelieved.size,
                  entrenched: network.entrenched.size, contradictions: network.contradictions.size }
              end

              def update_belief_revision(**)
                network.decay_all
                log.debug { "action=update_belief_revision beliefs=#{network.beliefs.size}" }
                { success: true }.merge(network.to_h)
              end

              def belief_revision_stats(**)
                log.debug { "action=belief_revision_stats links=#{network.links.size} beliefs=#{network.beliefs.size}" }
                { success: true }.merge(network.to_h)
              end

              private

              def network
                @network ||= Helpers::BeliefNetwork.new
              end
            end
          end
        end
      end
    end
  end
end
