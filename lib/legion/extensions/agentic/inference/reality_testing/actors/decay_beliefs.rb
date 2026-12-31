# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module RealityTesting
          module Actor
            class DecayBeliefs < Legion::Extensions::Actors::Every
              def runner_class
                Legion::Extensions::Agentic::Inference::RealityTesting::Runners::RealityTesting
              end

              def runner_function
                'decay_beliefs'
              end

              def time(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :reality_testing)
                seconds = config[:reality_testing][:decay_interval_seconds]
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
