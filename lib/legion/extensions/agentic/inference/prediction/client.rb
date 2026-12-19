# frozen_string_literal: true

require 'legion/extensions/agentic/inference/prediction/helpers/modes'
require 'legion/extensions/agentic/inference/prediction/helpers/prediction_store'
require 'legion/extensions/agentic/inference/prediction/runners/prediction'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          class Client
            include Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction

            def initialize(prediction_stores: nil, **)
              @prediction_stores = prediction_stores || {}
            end
          end
        end
      end
    end
  end
end
