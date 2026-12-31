# frozen_string_literal: true

require 'legion/logging'

require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/bayesian/helpers/belief'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Bayesian
          module Helpers
            class BeliefNetwork
              include Legion::Logging::Helper

              attr_reader :beliefs

              def initialize(**)
                @beliefs = {}
                @admission = Mutex.new
              end

              def add_belief(content:, domain:, prior: nil, **)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                @admission.synchronize do
                  return nil if @beliefs.size >= config[:bayesian][:max_hypotheses]

                  belief = Legion::Extensions::Agentic::Inference::Bayesian::Helpers::Belief.new(content: content, domain: domain, prior: prior)
                  @beliefs[belief.id] = belief
                end
              end

              def update_belief(belief_id:, evidence_id:, likelihood:, **)
                belief = @beliefs[belief_id]
                return nil unless belief

                belief.update(likelihood: likelihood, evidence_id: evidence_id)
                belief
              end

              def batch_update(evidence_id:, likelihoods:, **)
                return {} if likelihoods.empty?

                updated = likelihoods.filter_map do |belief_id, likelihood|
                  update_belief(belief_id: belief_id, evidence_id: evidence_id, likelihood: likelihood)
                end

                total = updated.sum(&:posterior)
                updated.to_h { |belief| [belief.id, belief.normalize!(total: total)] }
              end

              def most_probable(domain: nil, limit: nil, **)
                ranked(domain: domain, limit: limit) { |belief| -belief.posterior }
              end

              def least_probable(domain: nil, limit: nil, **)
                ranked(domain: domain, limit: limit, &:posterior)
              end

              def by_domain(domain:, **)
                @beliefs.values.select { |b| b.domain == domain }
              end

              def posterior_distribution(domain: nil, **)
                subset = filtered(domain)
                total  = subset.sum(&:posterior)
                return {} if total.zero?

                subset.to_h { |b| [b.id, b.posterior / total] }
              end

              def information_gain(belief_id:, likelihood:, **)
                belief = @beliefs[belief_id]
                return 0.0 unless belief

                kl_divergence(belief.posterior, belief.projected_posterior(likelihood: likelihood))
              end

              def entropy(domain: nil, **)
                dist = posterior_distribution(domain: domain)
                return 0.0 if dist.empty?

                -dist.values.sum do |prob|
                  next 0.0 if prob <= 0.0

                  prob * Math.log2(prob)
                end
              end

              def decay_all(**)
                @beliefs.values.count(&:decay!)
              end

              def count(**)
                @beliefs.size
              end

              def to_h(**)
                {
                  belief_count: @beliefs.size,
                  beliefs:      @beliefs.transform_values(&:to_h)
                }
              end

              private

              def ranked(domain:, limit:, &)
                if limit.nil?
                  config = Legion::Extensions::Agentic::Inference.settings
                  Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :bayesian)
                  limit = config[:bayesian][:ranking_limit]
                end
                log.debug { "action=ranked domain_filter=#{!domain.nil?} limit=#{limit} available=#{@beliefs.size}" }
                filtered(domain).sort_by(&).first(limit.clamp(0, @beliefs.size))
              end

              def filtered(domain)
                return @beliefs.values if domain.nil?

                by_domain(domain: domain)
              end

              def kl_divergence(prior_p, post_p)
                prior_q = 1.0 - prior_p
                post_q  = 1.0 - post_p

                # Subtract logs to keep ratios finite even at very small configured floors.
                term1 = post_p * (Math.log2(post_p) - Math.log2(prior_p))
                term2 = post_q * (Math.log2(post_q) - Math.log2(prior_q))
                [term1 + term2, 0.0].max
              end
            end
          end
        end
      end
    end
  end
end
