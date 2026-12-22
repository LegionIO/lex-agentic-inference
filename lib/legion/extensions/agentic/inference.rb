# frozen_string_literal: true

require 'legion/extensions/agentic/inference/version'
require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/forecast_evaluation'
require 'legion/extensions/agentic/inference/coherence'
require 'legion/extensions/agentic/inference/debugging'
require 'legion/extensions/agentic/inference/horizon'
require 'legion/extensions/agentic/inference/gravity'
require 'legion/extensions/agentic/inference/momentum'
require 'legion/extensions/agentic/inference/abductive'
require 'legion/extensions/agentic/inference/analogical'
require 'legion/extensions/agentic/inference/argument_mapping'
require 'legion/extensions/agentic/inference/bayesian'
require 'legion/extensions/agentic/inference/belief_revision'
require 'legion/extensions/agentic/inference/causal_attribution'
require 'legion/extensions/agentic/inference/causal_reasoning'
require 'legion/extensions/agentic/inference/counterfactual'
require 'legion/extensions/agentic/inference/hypothesis_testing'
require 'legion/extensions/agentic/inference/prediction'
require 'legion/extensions/agentic/inference/predictive_coding'
require 'legion/extensions/agentic/inference/predictive_processing'
require 'legion/extensions/agentic/inference/free_energy'
require 'legion/extensions/agentic/inference/intuition'
require 'legion/extensions/agentic/inference/schema'
require 'legion/extensions/agentic/inference/expectation_violation'
require 'legion/extensions/agentic/inference/uncertainty_tolerance'
require 'legion/extensions/agentic/inference/reality_testing'
require 'legion/extensions/agentic/inference/affordance'
require 'legion/extensions/agentic/inference/enactive_cognition'
require 'legion/extensions/agentic/inference/perceptual_inference'
require 'legion/extensions/agentic/inference/magnet'

module Legion
  module Extensions
    module Agentic
      module Inference
        extend Legion::Extensions::Core if Legion::Extensions.const_defined? :Core, false

        def self.transport_required?(**) = false
        def self.skills_required?(**) = false
        def self.remote_invocable?(**) = false
        def self.mcp_tools?(**) = false
        def self.mcp_tools_deferred?(**) = false
        def self.sticky_tools?(**) = false
      end
    end
  end
end
