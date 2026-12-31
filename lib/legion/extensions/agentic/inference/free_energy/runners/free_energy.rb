# frozen_string_literal: true

require 'legion/logging'

module Legion
  module Extensions
    module Agentic
      module Inference
        module FreeEnergy
          module Runners
            module FreeEnergy
              include Legion::Logging::Helper
              include Helpers::Constants
              include Legion::Extensions::Helpers::Lex if defined?(Legion::Extensions::Helpers::Lex)

              def add_generative_belief(content:, domain: :general, prediction: {}, precision: DEFAULT_PRECISION, **)
                belief = engine.add_belief(content: content, domain: domain, prediction: prediction, precision: precision)
                unless belief
                  log.warn('action=add_generative_belief reason=limit_reached')
                  return { success: false, reason: :limit_reached }
                end

                log.info { "action=add_generative_belief belief_id=#{belief.id} precision=#{belief.precision}" }
                { success: true, belief_id: belief.id, precision: belief.precision }
              end

              def observe_outcome(belief_id:, observation:, **)
                belief = engine.observe(belief_id: belief_id, observation: observation)
                unless belief
                  log.warn('action=observe_outcome reason=not_found')
                  return { success: false, reason: :not_found }
                end

                log.info { "action=observe_outcome belief_id=#{belief_id} error=#{belief.prediction_error.round(4)}" }
                {
                  success:          true,
                  belief_id:        belief_id,
                  prediction_error: belief.prediction_error.round(4),
                  free_energy:      belief.free_energy.round(4),
                  surprising:       belief.surprising?,
                  surprise_label:   belief.surprise_label
                }
              end

              def minimize_free_energy(belief_id:, mode: :perceptual, **)
                result = engine.minimize(belief_id: belief_id, mode: mode)
                unless result
                  log.warn('action=minimize_free_energy reason=minimize_failed')
                  return { success: false, reason: :not_found }
                end

                log.info { "action=minimize_free_energy belief_id=#{belief_id} mode=#{mode}" }
                if mode == :active
                  { success: true, mode: :active }.merge(result)
                else
                  { success: true, mode: :perceptual, belief_id: result.id, prediction: result.prediction }
                end
              end

              def compute_free_energy(**)
                log.debug { "action=compute_free_energy beliefs=#{engine.beliefs.size}" }
                {
                  success:             true,
                  total_free_energy:   engine.total_free_energy.round(4),
                  surprise_level:      engine.surprise_level,
                  high_surprise_count: engine.high_surprise_beliefs.size
                }
              end

              def surprise_assessment(**)
                log.debug { "action=surprise_assessment beliefs=#{engine.beliefs.size}" }
                {
                  success:         true,
                  surprise_level:  engine.surprise_level,
                  most_surprising: engine.most_surprising,
                  most_precise:    engine.most_precise
                }
              end

              def high_surprise_beliefs(**)
                beliefs = engine.high_surprise_beliefs
                log.debug { "action=high_surprise_beliefs count=#{beliefs.size}" }
                { success: true, beliefs: beliefs, count: beliefs.size }
              end

              def domain_free_energy(domain:, **)
                log.debug { "action=domain_free_energy beliefs=#{engine.beliefs.size}" }
                {
                  success:      true,
                  domain:       domain,
                  free_energy:  engine.domain_free_energy(domain: domain).round(4),
                  belief_count: engine.domain_beliefs(domain: domain).size
                }
              end

              def update_free_energy(**)
                engine.decay_stale
                log.debug { "action=update_free_energy beliefs=#{engine.beliefs.size}" }
                { success: true }.merge(engine.to_h)
              end

              def free_energy_stats(**)
                log.debug { "action=free_energy_stats beliefs=#{engine.beliefs.size}" }
                { success: true }.merge(engine.to_h)
              end

              private

              def engine
                @engine ||= Helpers::FreeEnergyEngine.new
              end
            end
          end
        end
      end
    end
  end
end
