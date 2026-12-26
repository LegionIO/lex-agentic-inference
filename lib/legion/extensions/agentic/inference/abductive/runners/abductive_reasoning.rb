# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Abductive
          module Runners
            module AbductiveReasoning
              include Legion::Logging::Helper
              include Legion::Extensions::Helpers::Lex if Legion::Extensions.const_defined?(:Helpers, false) &&
                                                          Legion::Extensions::Helpers.const_defined?(:Lex, false)

              def record_observation(content:, domain:, surprise_level: :notable, context: {}, **)
                unless Helpers::Constants::SURPRISE_LEVELS.include?(surprise_level)
                  log.warn('action=record_observation reason=invalid_surprise_level')
                  return { success: false, error: :invalid_surprise_level,
                           valid_levels: Helpers::Constants::SURPRISE_LEVELS }
                end

                obs = engine.record_observation(
                  content:        content,
                  domain:         domain,
                  surprise_level: surprise_level,
                  context:        context
                )
                log.info "[abductive_reasoning] observation recorded: id=#{obs.id} " \
                         "domain=#{domain} surprise=#{surprise_level}"
                { success: true, observation: obs.to_h }
              end

              def generate_hypothesis(content:, observation_ids:, domain:, simplicity:,
                                      explanatory_power:, prior_probability: nil, **)
                prior = prior_probability || Helpers::Constants::DEFAULT_PLAUSIBILITY
                hyp = engine.generate_hypothesis(
                  content:           content,
                  observation_ids:   observation_ids,
                  domain:            domain,
                  simplicity:        simplicity,
                  explanatory_power: explanatory_power,
                  prior_probability: prior
                )
                log.info "[abductive_reasoning] hypothesis generated: id=#{hyp.id} " \
                         "domain=#{domain} score=#{hyp.overall_score.round(3)}"
                { success: true, hypothesis: hyp.to_h }
              end

              def evaluate_hypothesis(hypothesis_id:, **)
                result = engine.evaluate_hypothesis(hypothesis_id: hypothesis_id)
                if result[:found] == false
                  log.warn "[abductive_reasoning] evaluate: not found id=#{hypothesis_id}"
                  return { success: false, error: :not_found }
                end

                log.debug "[abductive_reasoning] evaluate: id=#{hypothesis_id} " \
                          "score=#{result[:score].round(3)} rank=#{result[:rank]} label=#{result[:quality_label]}"
                { success: true }.merge(result)
              end

              def add_hypothesis_evidence(hypothesis_id:, supporting:, **)
                result = engine.add_evidence(hypothesis_id: hypothesis_id, supporting: supporting)
                if result[:found] == false
                  log.warn "[abductive_reasoning] add_evidence: not found id=#{hypothesis_id}"
                  return { success: false, error: :not_found }
                end

                log.info "[abductive_reasoning] evidence added: id=#{hypothesis_id} " \
                         "supporting=#{supporting} state=#{result[:state]}"
                { success: true }.merge(result)
              end

              def best_explanation(observation_id:, **)
                hyp = engine.best_explanation(observation_id: observation_id)
                if hyp
                  log.debug "[abductive_reasoning] best_explanation: obs=#{observation_id} " \
                            "hyp=#{hyp.id} score=#{hyp.overall_score.round(3)}"
                  { success: true, found: true, hypothesis: hyp.to_h }
                else
                  log.debug "[abductive_reasoning] best_explanation: obs=#{observation_id} none found"
                  { success: true, found: false }
                end
              end

              def competing_hypotheses(observation_id:, **)
                ranked = engine.competing_hypotheses(observation_id: observation_id)
                log.debug "[abductive_reasoning] competing_hypotheses: obs=#{observation_id} count=#{ranked.size}"
                { success: true, hypotheses: ranked.map(&:to_h), count: ranked.size }
              end

              def refute_hypothesis(hypothesis_id:, **)
                result = engine.refute_hypothesis(hypothesis_id: hypothesis_id)
                if result[:found] == false
                  log.warn "[abductive_reasoning] refute: not found id=#{hypothesis_id}"
                  return { success: false, error: :not_found }
                end

                log.info "[abductive_reasoning] hypothesis refuted: id=#{hypothesis_id}"
                { success: true }.merge(result)
              end

              def unexplained_observations(**)
                observations = engine.unexplained_observations
                log.debug "[abductive_reasoning] unexplained_observations: count=#{observations.size}"
                { success: true, observations: observations.map(&:to_h), count: observations.size }
              end

              def update_abductive_reasoning(**)
                decayed = engine.decay_stale
                pruned  = engine.prune_refuted
                log.debug "[abductive_reasoning] update cycle: decayed=#{decayed} pruned=#{pruned}"
                { success: true, decayed: decayed, pruned: pruned }
              end

              def abductive_reasoning_stats(**)
                stats = engine.to_h
                log.debug "[abductive_reasoning] stats: #{stats.inspect}"
                { success: true }.merge(stats)
              end

              private

              def engine
                @engine ||= Helpers::AbductionEngine.new
              end
            end
          end
        end
      end
    end
  end
end
