# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Abductive
          module Actor
            class UpdateAbductiveReasoning < Legion::Extensions::Actors::Every
              def runner_class
                Legion::Extensions::Agentic::Inference::Abductive::Runners::AbductiveReasoning
              end

              def runner_function
                'update_abductive_reasoning'
              end

              def time(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :abductive)
                seconds = config[:abductive][:update_interval_seconds]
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
