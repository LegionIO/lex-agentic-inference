# frozen_string_literal: true

require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/constants'
require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/hypothesis'
require 'legion/extensions/agentic/inference/hypothesis_testing/helpers/hypothesis_engine'
require 'legion/extensions/agentic/inference/hypothesis_testing/runners/hypothesis_testing'

module Legion
  module Extensions
    module Agentic
      module Inference
        module HypothesisTesting
          class Client
            include Legion::Extensions::Agentic::Inference::HypothesisTesting::Runners::HypothesisTesting

            def initialize(**)
              @hypothesis_engines = {}
            end
          end
        end
      end
    end
  end
end
