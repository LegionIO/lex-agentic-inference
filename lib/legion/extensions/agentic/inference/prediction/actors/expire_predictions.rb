# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/inference/settings'
require 'legion/extensions/agentic/inference/prediction/runners/prediction'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Prediction
          module Actor
            class ExpirePredictions < Legion::Extensions::Actors::Every
              def runner_class
                Legion::Extensions::Agentic::Inference::Prediction::Runners::Prediction
              end

              def runner_function
                'expire_stale_predictions'
              end

              def time(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :prediction)
                seconds = config[:prediction][:expiration_interval_seconds]
                log.debug { "action=schedule runner=#{runner_function} interval_seconds=#{seconds}" }
                seconds
              end

              def run_now?
                false
              end

              def use_runner?
                false
              end

              def check_subtask?
                false
              end

              def generate_task?
                false
              end
            end
          end
        end
      end
    end
  end
end
