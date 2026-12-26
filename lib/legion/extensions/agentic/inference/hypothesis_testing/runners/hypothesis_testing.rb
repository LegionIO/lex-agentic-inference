# frozen_string_literal: true

require 'legion/logging'
require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/hypothesis_engine'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          module Runners
            module HypothesisTesting
              # Standalone clients and GAIA hosts share these operations.
              extend self
              include Legion::Logging::Helper

              # A runner host can extend this module without calling Client#initialize.
              # Guard lookup and erasure from the first call while keeping registries host-local.
              ENGINE_REGISTRY_LOCK = Mutex.new.freeze
              private_constant :ENGINE_REGISTRY_LOCK

              def propose_hypothesis(description:, domain: nil, identity: nil, agent_id: nil, prior: nil, **)
                engine = hypothesis_engine(identity: identity, agent_id: agent_id)
                row = engine.propose(description: description, domain: domain, prior: prior, snapshot: true)
                log.info "[hypothesis_testing] proposed id=#{row[:id]} prior=#{row[:prior]}"
                row.slice(:description, :domain, :prior, :posterior, :status, :confidence_label).merge(hypothesis_id: row[:id])
              end

              def test_hypothesis(hypothesis_id:, evidence_strength:, supporting: true, evidence_id: nil, identity: nil, agent_id: nil, **)
                if evidence_id.nil? && !(agent_id.nil? && identity.nil?)
                  log.warn('action=test_hypothesis reason=missing_evidence_id')
                  return { tested: false, reason: :missing_evidence_id }
                end

                row = hypothesis_engine(identity: identity, agent_id: agent_id).test_hypothesis(
                  hypothesis_id:     hypothesis_id,
                  evidence_id:       evidence_id,
                  evidence_strength: evidence_strength,
                  supporting:        supporting,
                  snapshot:          true
                )
                if row.is_a?(Symbol)
                  log.warn { "action=test_hypothesis reason=#{row}" }
                  return { tested: false, reason: row }
                end

                unless row
                  log.warn '[hypothesis_testing] test failed: hypothesis not found'
                  return { tested: false, reason: :not_found }
                end

                log.info "[hypothesis_testing] tested #{hypothesis_id} " \
                         "supporting=#{supporting} strength=#{evidence_strength} " \
                         "posterior=#{row[:posterior].round(4)} status=#{row[:status]}"
                row.slice(:posterior, :evidence_count, :status, :confidence_label).merge(tested: true, hypothesis_id: row[:id])
              end

              def evaluate_hypothesis(hypothesis_id:, identity: nil, agent_id: nil, **)
                row = hypothesis_engine(identity: identity, agent_id: agent_id).evaluate(hypothesis_id: hypothesis_id, snapshot: true)
                unless row
                  log.warn '[hypothesis_testing] evaluate failed: hypothesis not found'
                  return { found: false }
                end

                message = "[hypothesis_testing] evaluated #{hypothesis_id} status=#{row[:status]}"
                if %i[confirmed disconfirmed].include?(row[:status])
                  log.info message
                else
                  log.debug message
                end
                row.slice(:status, :posterior, :confidence_label, :evidence_count).merge(found: true, hypothesis_id: row[:id])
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

              def most_confident_hypotheses(limit: nil, identity: nil, agent_id: nil, **)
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
                row = hypothesis_engine(identity: identity, agent_id: agent_id).hypothesis(hypothesis_id: hypothesis_id)
                unless row
                  log.warn('action=hypothesis reason=not_found')
                  return { found: false }
                end

                log.debug { "action=hypothesis found=true status=#{row[:status]}" }
                { found: true, hypothesis: row }
              end

              alias get_hypothesis hypothesis

              def erase_partner!(identity:, agent_id: nil, **)
                key = hypothesis_key(identity: identity, agent_id: agent_id)
                removed = ENGINE_REGISTRY_LOCK.synchronize { @hypothesis_engines&.delete(key) }
                count = removed ? removed.size : 0
                log.info { "action=erase_hypotheses count=#{count}" }
                { erased: true, count: count }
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
