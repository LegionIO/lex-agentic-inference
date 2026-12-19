# frozen_string_literal: true

require 'securerandom'
require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Runners
            module HypothesisTesting
              # Clients also run without the optional LegionIO extension host.
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              # A runner host can extend this module without calling Client#initialize.
              # Guard lookup and erasure from the first call while keeping registries host-local.
              ENGINE_REGISTRY_LOCK = Mutex.new
              private_constant :ENGINE_REGISTRY_LOCK

              def propose_hypothesis(description:, domain: 'general', identity: nil, agent_id: nil,
                                     prior: Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::Constants::PRIOR_DEFAULT, **)
                engine = hypothesis_engine(identity: identity, agent_id: agent_id)
                h = engine.propose(description: description, domain: domain, prior: prior)
                log.debug "[hypothesis_testing] proposed id=#{h.id[0..7]} prior=#{h.prior}"
                {
                  hypothesis_id:    h.id,
                  description:      h.description,
                  domain:           h.domain,
                  prior:            h.prior,
                  posterior:        h.posterior,
                  status:           h.status,
                  confidence_label: h.confidence_label
                }
              end

              def test_hypothesis(hypothesis_id:, evidence_strength:, supporting: true, evidence_id: nil, identity: nil, agent_id: nil, **)
                return { tested: false, reason: :missing_evidence_id } if (agent_id || identity) && evidence_id.nil?

                h = hypothesis_engine(identity: identity, agent_id: agent_id).test_hypothesis(
                  hypothesis_id:     hypothesis_id,
                  evidence_id:       evidence_id,
                  evidence_strength: evidence_strength,
                  supporting:        supporting
                )
                return { tested: false, reason: h } if h.is_a?(Symbol)

                unless h
                  log.debug '[hypothesis_testing] test failed: hypothesis not found'
                  return { tested: false, reason: :not_found }
                end

                log.info "[hypothesis_testing] tested #{hypothesis_id[0..7]} " \
                         "supporting=#{supporting} strength=#{evidence_strength} " \
                         "posterior=#{h.posterior.round(4)} status=#{h.status}"
                {
                  tested:           true,
                  hypothesis_id:    h.id,
                  posterior:        h.posterior,
                  evidence_count:   h.evidence_count,
                  status:           h.status,
                  confidence_label: h.confidence_label
                }
              end

              def evaluate_hypothesis(hypothesis_id:, identity: nil, agent_id: nil, **)
                h = hypothesis_engine(identity: identity, agent_id: agent_id).evaluate(hypothesis_id: hypothesis_id)
                unless h
                  log.debug '[hypothesis_testing] evaluate failed: hypothesis not found'
                  return { found: false }
                end

                log.debug "[hypothesis_testing] evaluated #{hypothesis_id[0..7]} status=#{h.status}"
                {
                  found:            true,
                  hypothesis_id:    h.id,
                  status:           h.status,
                  posterior:        h.posterior,
                  confidence_label: h.confidence_label,
                  evidence_count:   h.evidence_count
                }
              end

              def competing_hypotheses(domain:, identity: nil, agent_id: nil, **)
                hypotheses = hypothesis_engine(identity: identity, agent_id: agent_id).competing_hypotheses(domain: domain)
                log.debug "[hypothesis_testing] competing count=#{hypotheses.size}"
                {
                  domain:     domain,
                  count:      hypotheses.size,
                  hypotheses: hypotheses.map(&:to_h)
                }
              end

              def most_confident_hypotheses(limit: 5, identity: nil, agent_id: nil, **)
                hypotheses = hypothesis_engine(identity: identity, agent_id: agent_id).most_confident(limit: limit)
                log.debug "[hypothesis_testing] most_confident count=#{hypotheses.size}"
                {
                  count:      hypotheses.size,
                  hypotheses: hypotheses.map(&:to_h)
                }
              end

              def hypothesis_report(identity: nil, agent_id: nil, **)
                report = hypothesis_engine(identity: identity, agent_id: agent_id).hypothesis_report
                log.debug "[hypothesis_testing] report total=#{report[:total]} " \
                          "confirmation_rate=#{report[:confirmation_rate].round(4)}"
                report
              end

              def hypothesis(hypothesis_id:, identity: nil, agent_id: nil, **)
                h = hypothesis_engine(identity: identity, agent_id: agent_id).hypotheses[hypothesis_id]
                return { found: false } unless h

                { found: true, hypothesis: h.to_h }
              end

              alias get_hypothesis hypothesis

              def erase_partner!(identity:, agent_id: nil, **)
                key = hypothesis_key(identity: identity, agent_id: agent_id)
                removed = ENGINE_REGISTRY_LOCK.synchronize { @hypothesis_engines&.delete(key) }
                { erased: true, count: removed ? removed.hypotheses.size : 0 }
              end

              private

              def hypothesis_key(identity:, agent_id:)
                [agent_id, identity].map do |value|
                  next if value.nil?
                  raise ArgumentError, 'blank hypothesis owner' if value.to_s.strip.empty?

                  value.to_s.dup.freeze
                end.freeze
              end

              def hypothesis_engine(identity: nil, agent_id: nil)
                key = hypothesis_key(identity: identity, agent_id: agent_id)
                ENGINE_REGISTRY_LOCK.synchronize do
                  @hypothesis_engines ||= {}
                  @hypothesis_engines[key] ||= Legion::Extensions::Agentic::Inference::HypothesisTesting::Helpers::HypothesisEngine.new
                end
              end
            end
          end
        end
      end
    end
  end
end
