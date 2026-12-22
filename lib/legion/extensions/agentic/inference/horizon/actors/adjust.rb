# frozen_string_literal: true

require 'legion/extensions/actors/every'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Horizon
          module Actor
            class Adjust < Legion::Extensions::Actors::Every
              def runner_class
                Legion::Extensions::Agentic::Inference::Horizon::Runners::CognitiveHorizon
              end

              def runner_function
                'horizon_status'
              end

              def time
                seconds = 60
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
