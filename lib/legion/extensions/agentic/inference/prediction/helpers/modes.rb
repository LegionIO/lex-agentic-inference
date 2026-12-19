# frozen_string_literal: true

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          module Helpers
            module Modes
              # Four reasoning modes (spec: prediction-engine-spec.md)
              REASONING_MODES = %i[fault_localization functional_mapping boundary_testing counterfactual].freeze

              module_function

              def valid_mode?(mode:, **)
                REASONING_MODES.include?(mode)
              end

              def valid_confidence?(value:, **)
                value.nil? || (value.is_a?(Numeric) && value.real? && value.finite? && value.between?(0, 1))
              end
            end
          end
        end
      end
    end
  end
end
