# frozen_string_literal: true

require 'legion/extensions/actors/every'
require 'legion/extensions/agentic/inference/settings'

module Legion
  module Extensions
    module Agentic
      module Inference
        module Affordance
          module Actor
            class Scan < Legion::Extensions::Actors::Every
              def time(**)
                config = Legion::Extensions::Agentic::Inference.settings
                Legion::Extensions::Agentic::Inference.validate_settings!(config: config, section: :affordance)
                seconds = config[:affordance][:scan_interval_seconds]
                log.debug { "action=schedule runner=#{runner_function} interval_seconds=#{seconds}" }
                seconds
              end

              def use_runner?
                false
              end

              def runner_function
                :update_affordances
              end

              def runner_class
                Legion::Extensions::Agentic::Inference::Affordance::Runners::Affordance
              end
            end
          end
        end
      end
    end
  end
end
