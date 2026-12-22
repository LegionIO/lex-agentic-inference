# frozen_string_literal: true

require 'securerandom'
require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/bayesian/helpers/constants'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Bayesian
          module Helpers
            class Belief
              attr_reader :id, :content, :domain, :prior, :posterior,
                          :evidence_history, :update_count, :created_at, :last_updated_at

              def initialize(content:, domain:, prior: nil, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                limits = config[:bayesian]
                prior = limits[:prior_default] if prior.nil?
                raise ArgumentError, 'prior must be finite and real' unless prior.is_a?(Numeric) && prior.real? && prior.finite?

                @id               = SecureRandom.uuid
                @content          = content
                @domain           = domain
                @prior            = prior.clamp(limits[:prior_floor], limits[:prior_ceiling])
                @posterior        = @prior
                @evidence_history = []
                @update_count     = 0
                @created_at       = Time.now.utc
                @last_updated_at  = @created_at
              end

              def update(likelihood:, evidence_id:, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                limits = config[:bayesian]
                clamped_likelihood = likelihood.clamp(limits[:likelihood_floor], limits[:likelihood_ceiling])
                @posterior = posterior_after(likelihood: clamped_likelihood, limits: limits)
                @update_count    += 1
                @last_updated_at  = Time.now.utc

                @evidence_history << {
                  evidence_id:     evidence_id,
                  likelihood:      clamped_likelihood,
                  posterior_after: @posterior
                }
                excess = @evidence_history.size - limits[:max_history]
                @evidence_history.shift(excess) if excess.positive?

                @posterior
              end

              def projected_posterior(likelihood:, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                limits = config[:bayesian]
                clamped = likelihood.clamp(limits[:likelihood_floor], limits[:likelihood_ceiling])
                posterior_after(likelihood: clamped, limits: limits)
              end

              def decay!(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                limits = config[:bayesian]
                return false if limits[:decay_rate].zero?

                shift = (@posterior - @prior) * limits[:decay_rate]
                @posterior = (@posterior - shift).clamp(limits[:prior_floor], limits[:prior_ceiling])
                @last_updated_at = Time.now.utc
                true
              end

              def normalize!(total:, **)
                raise ArgumentError, 'total must be finite and positive' unless total.is_a?(Numeric) && total.real? && total.finite? && total.positive?

                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                limits = config[:bayesian]
                @posterior = (@posterior / total).clamp(limits[:prior_floor], limits[:prior_ceiling])
              end

              def log_odds(**)
                Math.log(@posterior / (1.0 - @posterior))
              end

              def confidence_label(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :confidence_thresholds)
                thresholds = config[:confidence_thresholds]
                labels = Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Constants::CONFIDENCE_LABELS
                labels.find { |label| label == :doubtful || @posterior >= thresholds[label] }
              end

              def surprise(observation_likelihood:, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                # An observation with probability one has exactly zero surprise.
                clamped = observation_likelihood.clamp(config[:bayesian][:likelihood_floor], 1.0)
                -Math.log2(clamped)
              end

              def reset_to_prior!(**)
                @posterior       = @prior
                @update_count    = 0
                @evidence_history = []
                @last_updated_at  = Time.now.utc
                @posterior
              end

              def stale?(threshold: nil, **)
                if threshold.nil?
                  config = Legion::Extensions::Agentic::Inference.settings
                  Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                  threshold = config[:bayesian][:stale_seconds]
                end
                (Time.now.utc - @last_updated_at) > threshold
              end

              def to_h(**)
                {
                  id:               @id,
                  content:          @content,
                  domain:           @domain,
                  prior:            @prior,
                  posterior:        @posterior,
                  confidence_label: confidence_label,
                  log_odds:         log_odds,
                  update_count:     @update_count,
                  evidence_history: @evidence_history,
                  created_at:       @created_at,
                  last_updated_at:  @last_updated_at
                }
              end

              private

              def posterior_after(likelihood:, limits:)
                evidence = likelihood * @posterior
                marginal = evidence + ((1.0 - likelihood) * (1.0 - @posterior))
                (evidence / marginal).clamp(limits[:prior_floor], limits[:prior_ceiling])
              end
            end
          end
        end
      end
    end
  end
end
